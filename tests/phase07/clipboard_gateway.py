#!/usr/bin/env python3
"""Phase 07-R1 / R1-1 — Python clipboard safety gateway + in-memory substitute.

DEFAULT POLICY: tests never touch the daily desktop OS clipboard.  `SystemClipboardGateway` denies
read/write/restore unless an independent test session / VM is attested by BOTH env vars:
    LANCLIP_CLIPBOARD_ISOLATION=independent-session  and  LANCLIP_CLIPBOARD_VM=1
Denied calls increment counters and throw `ClipboardAccessDenied` WITHOUT calling any OS API.
`LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` is the new-program seam; it never authorises this process to
use the OS clipboard.

No snapshot of pre-existing/real clipboard content is read or saved by default.  `InMemoryClipboard`
is a substitute that models no-text / image / file-list / multi-format / read errors / a user copy
during the test / restore failure / child exit.  `decide_restore()` never blind-writes: unsupported
formats, changed content, exited child or a failed restore all return a FAILED decision instead.

This is the only Python module in tests/phase07 allowed to call the OS clipboard helpers from
`qa_protocol` (and only in an attested isolated session / VM).
"""
from __future__ import annotations

import dataclasses
import hashlib
import json
import os
import time
from typing import Any, Callable

ENV_ISOLATION = "LANCLIP_CLIPBOARD_ISOLATION"
ENV_VM = "LANCLIP_CLIPBOARD_VM"
ENV_SEAM = "LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD"

# Evidence whitelist: only these keys may ever be written to a result/log/evidence file.
EVIDENCE_KEYS = ("kinds", "lengths", "sha256_prefix", "generation", "captured_at", "status", "reason", "wrote")


def isolated_session_attested(env: dict[str, str] | None = None) -> bool:
    e = os.environ if env is None else env
    return e.get(ENV_ISOLATION) == "independent-session" and e.get(ENV_VM) == "1"


def seam_requested(env: dict[str, str] | None = None) -> bool:
    e = os.environ if env is None else env
    return e.get(ENV_SEAM) == "1"


# New-build OS-clipboard suppression seam evidence (R1-3/R1-5): the build must log these lines when
# LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1 is set, and must never log the real listener registration.
SEAM_ACTIVE_PATTERNS = (
    "test seams active: suppressOsClipboard=True",
    "clipboard format listener skipped: OS clipboard suppressed by test seam",
    "osClipboardSuppressed=True",
)
SEAM_REMOTE_APPLY_PATTERN = "phone clip stored; OS clipboard apply suppressed by test seam"
SEAM_FORBIDDEN_PATTERNS = (
    "clipboard format listener registered",
    "phone clip applied to PC clipboard",
    "wrote text to PC clipboard",
    "wrote image to PC clipboard",
)


def verify_seam_evidence(data_dir: str | os.PathLike[str], require_remote_apply: bool = False) -> tuple[bool, str]:
    """Read-only check of <dataDir>/logs for the new-build suppression seam.  No clipboard access.

    Returns (ok, detail). ok requires: seam-active log lines in app/clipboard/server logs, a real
    remote-clip POST path evidence line, and NO real OS-clipboard listener/write lines.
    """
    from pathlib import Path
    logs = Path(data_dir) / "logs"
    joined = ""
    for name in ("app.log", "clipboard.log", "server.log"):
        p = logs / name
        if p.exists():
            joined += "\n" + p.read_text(encoding="utf-8", errors="replace")
    missing = [s for s in SEAM_ACTIVE_PATTERNS if s not in joined]
    if require_remote_apply and SEAM_REMOTE_APPLY_PATTERN not in joined:
        missing.append(SEAM_REMOTE_APPLY_PATTERN)
    forbidden = [s for s in SEAM_FORBIDDEN_PATTERNS if s in joined]
    if missing:
        return False, f"seam evidence missing: {missing}"
    if forbidden:
        return False, f"real OS clipboard access lines present: {forbidden}"
    return True, ("seam active: suppressOsClipboard=True; listener skipped; no real listener/write lines"
                  + ("; remote apply suppressed" if require_remote_apply else ""))


class ClipboardGuardError(RuntimeError):
    """Base for guard/substitute errors (a test that sees this must FAIL, not silently continue)."""


class ClipboardAccessDenied(ClipboardGuardError):
    pass


class ClipboardReadError(ClipboardGuardError):
    pass


class ClipboardRestoreFailed(ClipboardGuardError):
    pass


@dataclasses.dataclass
class GuardCounters:
    os_reads: int = 0
    os_writes: int = 0
    os_restores: int = 0
    denied_reads: int = 0
    denied_writes: int = 0
    denied_restores: int = 0

    @property
    def os_calls(self) -> int:
        return self.os_reads + self.os_writes + self.os_restores

    @property
    def denied(self) -> int:
        return self.denied_reads + self.denied_writes + self.denied_restores

    def line(self, isolated: bool, seam: bool | None = None) -> str:
        if seam is None:
            seam = seam_requested()
        return (f"CLIPBOARD_GUARD: safeMode={not isolated}; osClipboardCalls={self.os_calls}; "
                f"osReads={self.os_reads}; osWrites={self.os_writes}; osRestores={self.os_restores}; "
                f"imageOps=0; snapshots=0; deniedAttempts={self.denied}; isolatedSession={isolated}; "
                f"seamRequested={seam}")


def _default_os_backend(op: str, payload: Any = None) -> Any:
    """Only called in an attested independent test session / VM. Uses the old QA clipboard helpers."""
    import sys
    from pathlib import Path
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
    import qa_protocol as q  # local import keeps default mode free of any clipboard client setup
    if op == "read":
        return q.clipboard_get_text()
    if op in ("write", "restore"):
        q.set_clipboard_text(str(payload or ""))
        return True
    raise NotImplementedError(op)


class SystemClipboardGateway:
    """All OS clipboard access in Python tests goes through this gateway (default = deny)."""

    def __init__(self, os_backend: Callable[[str, Any], Any] | None = None, env: dict[str, str] | None = None):
        self.counters = GuardCounters()
        self._os_backend = os_backend or _default_os_backend
        self._isolated = isolated_session_attested(env)
        self._seam = seam_requested(env)

    def _deny(self, op: str) -> None:
        if op == "read":
            self.counters.denied_reads += 1
        elif op == "write":
            self.counters.denied_writes += 1
        else:
            self.counters.denied_restores += 1
        raise ClipboardAccessDenied(
            f"CLIPBOARD_GUARD_DENIED: system clipboard '{op}' blocked in default safe mode "
            "(no independent test session attestation). No OS clipboard call was made.")

    @property
    def isolated(self) -> bool:
        return self._isolated

    def read_text(self) -> str:
        if not self._isolated:
            self._deny("read")
        self.counters.os_reads += 1
        return str(self._os_backend("read", None) or "")

    def write_text(self, text: str) -> bool:
        if not self._isolated:
            self._deny("write")
        self.counters.os_writes += 1
        return bool(self._os_backend("write", text))

    def restore(self, text: str) -> bool:
        if not self._isolated:
            self._deny("restore")
        self.counters.os_restores += 1
        return bool(self._os_backend("restore", text))

    def line(self) -> str:
        return self.counters.line(self._isolated, self._seam)


@dataclasses.dataclass
class ClipboardSnapshot:
    kinds: frozenset[str] = frozenset()
    text: str | None = None
    image: str | None = None
    files: tuple[str, ...] = ()
    rich: str | None = None
    generation: int = 1
    captured_at: float = dataclasses.field(default_factory=time.time)

    def evidence_view(self) -> dict[str, Any]:
        """Whitelist-only view for logs/evidence: never raw text/image/files/base64, only shape."""
        lengths: dict[str, int] = {}
        sha: dict[str, str] = {}
        if self.text is not None:
            lengths["text"] = len(self.text); sha["text"] = hashlib.sha256(self.text.encode("utf-8")).hexdigest()[:12]
        if self.image is not None:
            lengths["image"] = len(self.image); sha["image"] = hashlib.sha256(self.image.encode("utf-8")).hexdigest()[:12]
        if self.files:
            lengths["files"] = len(self.files)
        if self.rich is not None:
            lengths["rich"] = len(self.rich)
        return {"kinds": sorted(self.kinds), "lengths": lengths, "sha256_prefix": sha,
                "generation": self.generation, "captured_at": round(self.captured_at, 3)}


@dataclasses.dataclass
class InMemoryClipboard:
    """Substitute clipboard: format set + read errors + a user copy during the test + restore failure."""
    kinds: set[str] = dataclasses.field(default_factory=set)
    text: str | None = None
    image: str | None = None
    files: list[str] = dataclasses.field(default_factory=list)
    rich: str | None = None
    generation: int = 1
    fail_read: bool = False
    fail_restore: bool = False
    restore_writes: int = 0

    def set_content(self, kind: str, value: Any = None) -> None:
        self.kinds.add(kind)
        if kind == "text":
            self.text = str(value); self.image = None; self.files = []; self.rich = None
        elif kind == "image":
            self.image = str(value); self.text = None; self.files = []; self.rich = None
        elif kind == "files":
            self.files = list(value or []); self.text = None; self.image = None; self.rich = None
        elif kind == "rich":
            self.rich = str(value); self.text = None; self.image = None; self.files = []
        self.generation += 1

    def user_copies(self, kind: str, value: Any = None) -> None:
        """Simulate the user copying new content while a test is running."""
        self.set_content(kind, value)

    def read(self) -> ClipboardSnapshot:
        if self.fail_read:
            raise ClipboardReadError("simulated clipboard read failure (CLIPBOARD_BUSY)")
        return ClipboardSnapshot(kinds=frozenset(self.kinds), text=self.text, image=self.image,
                                 files=tuple(self.files), rich=self.rich, generation=self.generation)

    def write_text(self, text: str) -> None:
        if self.fail_restore:
            raise ClipboardRestoreFailed("simulated clipboard restore failure")
        self.restore_writes += 1
        self.kinds = {"text"}; self.text = text; self.image = None; self.files = []; self.rich = None
        self.generation += 1


def decide_restore(snapshot: ClipboardSnapshot | None, clipboard: InMemoryClipboard | None,
                   child_alive: bool = True, restorable_kinds: frozenset[str] = frozenset({"text"})) -> dict[str, Any]:
    """Decide whether a saved snapshot may be written back.  NEVER blind-writes.

    Returns {status, wrote, reason}. status in: restored / failed_no_snapshot / failed_child_exited /
    failed_unsupported_formats / failed_content_changed / failed_restore.
    Any status other than `restored` means the test case must be treated as FAILED.
    """
    if snapshot is None:
        return {"status": "failed_no_snapshot", "wrote": False, "reason": "no snapshot captured; refusing to write"}
    if not child_alive:
        return {"status": "failed_child_exited", "wrote": False, "reason": "test child process already exited; refusing to write"}
    unsupported = sorted(set(snapshot.kinds) - set(restorable_kinds))
    if unsupported:
        return {"status": "failed_unsupported_formats", "wrote": False,
                "reason": f"cannot faithfully restore formats {unsupported}; refusing to write"}
    if clipboard is None:
        return {"status": "failed_no_snapshot", "wrote": False, "reason": "no clipboard handle"}
    if clipboard.generation != snapshot.generation:
        return {"status": "failed_content_changed", "wrote": False,
                "reason": "clipboard changed during the test (user/third party); refusing to overwrite"}
    try:
        clipboard.write_text(snapshot.text or "")
    except ClipboardRestoreFailed as e:
        return {"status": "failed_restore", "wrote": False, "reason": str(e)}
    return {"status": "restored", "wrote": True, "reason": "text-only snapshot restored after generation check"}


def evidence_is_whitelisted(record: dict[str, Any]) -> bool:
    return all(k in EVIDENCE_KEYS for k in record.keys())
