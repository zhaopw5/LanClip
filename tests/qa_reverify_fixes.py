#!/usr/bin/env python3
"""Spot-check the rebuilt dist\\LanClip-win-x64 build (12:53+) against the reported findings.

Runs its own instance on 127.0.0.1:18769 with --data-dir .tmp/qa-data-new (never touches 18765/18766/18768).
Verifies, on the rebuilt binary:
  * truncated / header-only PNGs now rejected (400) while valid PNG/JPEG still accepted
  * a real user WinForms copy within 2 s after a phone-driven clipboard write is now captured
  * raw Win32 EmptyClipboard+SetClipboardData notifications that arrive while the clipboard is
    still empty: does the 'neither text nor an image' drop still happen?
  * idempotency survives a restart (persisted clip metadata)
  * corrupt history.json: latestSeq resets to 0 but next seq continues at the old high-water mark (seq.txt)
Changes only the Windows clipboard (text). Never prints a token or clipboard text.
"""
from __future__ import annotations

import base64
import hashlib
import json
import shutil
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tests"))
import qa_protocol as q  # noqa: E402

EXE = ROOT / "dist" / "LanClip-win-x64" / "LanClip.exe"
DATA = ROOT / ".tmp" / "qa-data-new"
PORT = 18769
BASE = f"http://127.0.0.1:{PORT}"


def sha(t: str) -> str:
    return hashlib.sha256(t.encode("utf-8")).hexdigest()


def start():
    p = subprocess.Popen([str(EXE), "--data-dir", str(DATA), "--port", str(PORT), "--minimized"],
                         cwd=str(ROOT), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    end = time.time() + 25
    while time.time() < end:
        if p.poll() is not None:
            raise RuntimeError(f"exited early code={p.returncode}")
        try:
            with urllib.request.urlopen(BASE + "/api/ping", timeout=1.5) as r:
                if r.status == 200:
                    return p
        except Exception:
            time.sleep(0.25)
    p.kill()
    raise RuntimeError("dist build did not start listening")


def stop(p):
    try:
        p.kill()
        p.wait(timeout=10)
    except Exception:
        pass
    time.sleep(0.4)


def main() -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass
    check, ok, fail, obs = q.check, q.ok, q.fail, q.obs
    if not EXE.exists():
        print("missing " + str(EXE))
        return 2
    token = hashlib.sha256(b"qa-new-build-token").hexdigest()
    if DATA.exists():
        shutil.rmtree(DATA)
    (DATA / "logs").mkdir(parents=True)
    (DATA / "media").mkdir(exist_ok=True)
    now = int(time.time() * 1000)
    (DATA / "devices.json").write_text(json.dumps([{"id": "d_bbbbbbbbbbbbbbbb", "name": "QA New Build", "platform": "android",
                                                     "tokenHash": sha(token), "pairedAt": now, "lastSeenAt": now}]), encoding="utf-8")
    (DATA / "settings.json").write_text(json.dumps({"language": "zh", "port": PORT, "serverName": "QA-NewBuild", "autoStart": False,
                                                    "selectedHost": "192.168.137.1"}), encoding="utf-8")
    q.set_clipboard_text("QA-NEW-PREEXISTING-CLIPBOARD")
    proc = start()
    c = q.Client(BASE, token)
    try:
        s, _, _, b = c.call("GET", "/api/ping", token=None)
        check("new build: ping & serverName from settings", s == 200 and b.get("serverName") == "QA-NewBuild", f"{s} {b}")
        s, _, _, b = c.call("GET", "/api/info")
        check("new build: seeded token works, latestSeq=0", s == 200 and b.get("latestSeq") == 0, f"{s} {b}")
        time.sleep(2.8)
        s, _, _, b = c.call("GET", "/api/clips?after=0&limit=100")
        check("new build: pre-existing clipboard not uploaded at startup", b["clips"] == [], str(len(b["clips"])))

        # ---------------- 1. image validation (old build accepted truncated PNGs)
        png = q.make_png(64, 48)
        for name, data, exp in [
            ("100-byte header-only PNG", png[:100], 400),
            ("50% truncated PNG", png[: len(png) // 2], 400),
            ("PNG missing IEND", png[:-12], 400),
            ("valid PNG", png, 201),
            ("valid JPEG", q.make_jpeg(40, 30), 201),
        ]:
            mime = "image/jpeg" if name == "valid JPEG" else "image/png"
            s, _, _, b = c.call("POST", "/api/clips", {"kind": "image", "mime": mime, "dataBase64": base64.b64encode(data).decode()})
            check(f"new build: image {name} -> {exp}", s == exp, f"{s} {b.get('error') if isinstance(b, dict) else b}")

        # ---------------- 2. echo race: real WinForms copy within 2 s after phone write must be captured
        time.sleep(2.2)
        cur = q.latest_seq(c)
        remote = "QA-NEW-REMOTE-ECHO-RACE-" + "r" * 10
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": remote})
        rseq = b["clip"]["seq"] if s == 201 else -1
        user = "QA-NEW-USER-COPY-WITHIN-GUARD-" + "u" * 10
        t0 = time.monotonic()
        q.ps_set_text(user)
        dt = time.monotonic() - t0
        time.sleep(max(0.2, 2.5 - (time.monotonic() - t0)))
        s, _, _, after = c.call("GET", f"/api/clips?after={rseq}&limit=100")
        captured = any(x.get("text") == user for x in after["clips"])
        obs(f"new build echo-race: WinForms copy completed {dt * 1000:.0f} ms after POST returned; captured={captured}")
        check("new build: user copy within 2 s after phone write IS captured (2 s guard removed)", captured,
              f"copy at {dt * 1000:.0f} ms; clips after remote: {[(x['seq'], x['source'], x.get('text') == user) for x in after['clips']]}")
        # no echo clip of the phone text itself
        echo = [x for x in after["clips"] if x.get("text") == remote and x["source"] == "pc"]
        check("new build: phone text itself is not echoed back as a pc clip", echo == [], str([x["seq"] for x in echo]))

        # ---------------- 3. raw Win32 writer: notification while clipboard is empty
        time.sleep(2.2)
        base = q.latest_seq(c)
        missed = 0
        for i in range(6):
            t = f"QA-NEW-NATIVE-PROBE-{i}-" + "n" * 8
            q.set_clipboard_text(t)
            time.sleep(0.9)
            s, _, _, b = c.call("GET", f"/api/clips?after={base}&limit=100")
            got = [x for x in b["clips"] if x.get("text") == t]
            if got:
                base = got[0]["seq"]
            else:
                missed += 1
        log = (DATA / "logs" / "clipboard.log").read_text(encoding="utf-8", errors="replace")
        neither = log.count("contains neither text nor an image")
        obs(f"new build native-writer probe: {missed}/6 copies missed; 'neither text nor an image' log lines={neither} (expected >0 if the transient-empty notification is still dropped)")
        if missed == 0:
            check("new build: raw Win32 clipboard copies all captured (6/6)", True)
        else:
            fail("new build: raw Win32 clipboard copies all captured (6/6)",
                 f"{missed}/6 missed; {neither} 'neither text nor an image' events — no retry when update arrives before content is ready (ClipboardService.cs:135)")

        # ---------------- 4. idempotency across restart
        cid = "qa-new-idem-" + "x" * 8
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": "QA-NEW-IDEM-TEXT", "clientId": cid})
        idem = b["clip"] if s == 201 else None
        check("new build: idempotency seed clip created", s == 201 and idem, f"{s} {b}")
        stop(proc)
        proc = start()
        c = q.Client(BASE, token)
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": "QA-NEW-IDEM-TEXT", "clientId": cid})
        check("new build: clientId replay after restart -> 200 original (persisted idempotency)",
              s == 200 and idem is not None and b.get("clip", {}).get("id") == idem["id"], f"{s} {(b or {}).get('clip', {}).get('id')} vs {idem and idem['id']}")

        # ---------------- 5. corrupt history: high-water mark preserved via seq.txt
        s, _, _, info = c.call("GET", "/api/info")
        hi = info["latestSeq"]
        stop(proc)
        (DATA / "history.json").write_text('{"nextSeq": 1, "clips": [ {"id": "broken"', encoding="utf-8")
        proc = start()
        c = q.Client(BASE, token)
        s, _, _, info = c.call("GET", "/api/info")
        check("new build: corrupt history -> starts empty (latestSeq=0)", s == 200 and info.get("latestSeq") == 0, f"{s} {info}")
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": "QA-NEW-AFTER-CORRUPT"})
        check("new build: after corrupt history, seq continues at old high-water mark (no reset)",
              s == 201 and b["clip"]["seq"] == hi + 1, f"{s} seq={(b or {}).get('clip', {}).get('seq')} expected {hi + 1}")
        check("new build: seq.txt high-water file exists", (DATA / "seq.txt").exists() and (DATA / "seq.txt").read_text(encoding="utf-8").strip().isdigit())
        try:
            applog = (DATA / "logs" / "app.log").read_text(encoding="utf-8", errors="replace")
            check("new build: corrupt load logged with high-water mark note", "sequence high-water mark preserved" in applog)
        except Exception as e:
            obs("app.log: " + str(e))
    finally:
        stop(proc)
    print("\n" + "=" * 60)
    print(f"passed={len(q.PASS)} failed={len(q.FAIL)} notes={len(q.OBS)}")
    for n, d in q.FAIL:
        print("  FAIL -", n, "|", d)
    return 0 if not q.FAIL else 1


if __name__ == "__main__":
    sys.exit(main())
