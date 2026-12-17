#!/usr/bin/env python3
"""Independent QA / black-box protocol tests for LanClip (Windows server + fake Android client).

This complements tests/e2e_smoke.py (which is leave-unmodified).  It DOES change the Windows
clipboard (text and images only; no backup is read).  It never prints or writes to the report
the pairing code / token / clipboard payloads it handles: only lengths, hashes and statuses.

Usage (QA instance on 127.0.0.1:18766, data dir .tmp/qa-data):
  python tests/qa_protocol.py pair   --pair-code-file .tmp/qa-paircode.txt
  python tests/qa_protocol.py main
  python tests/qa_protocol.py pair2  --pair-code-file tests/qa_newcode.txt
  python tests/qa_protocol.py all

`pair` performs the destructive pairing tests (consumes the current code and rate-limits the
LAN source IP for 60 s, NOT 127.0.0.1).  `main` needs the token saved by `pair` in
tests/qa_state.json.  `pair2` optionally verifies that the *rotated* code (read from the QA
window UI) can pair a second device.  Run the phases in that order.

Only stdlib + Pillow (already used by e2e_smoke.py) are required.
"""
from __future__ import annotations

import argparse
import base64
import ctypes
import hashlib
import io
import json
import os
import random
import re
import socket
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from ctypes import wintypes
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STATE_FILE = ROOT / "tests" / "qa_state.json"
DEFAULT_CODE_FILE = ROOT / ".tmp" / "qa-paircode.txt"
QA_DATA = ROOT / ".tmp" / "qa-data"
QA_LOGS = QA_DATA / "logs"

PASS: list[str] = []
FAIL: list[tuple[str, str]] = []
OBS: list[str] = []


def ok(name: str):
    PASS.append(name)
    print(f"PASS  {name}")


def fail(name: str, detail: str = ""):
    FAIL.append((name, detail))
    print(f"FAIL  {name}  {detail}")


def obs(text: str):
    OBS.append(text)
    print(f"NOTE  {text}")


def check(name: str, cond: bool, detail: str = ""):
    if cond:
        ok(name)
    else:
        fail(name, detail)
    return cond


# --------------------------------------------------------------------------- http

class Client:
    def __init__(self, base: str, token: str | None = None):
        self.base = base.rstrip("/")
        self.token = token
        self.opener = urllib.request.build_opener(NoRedirect())

    def call(self, method: str, path: str, body=None, token=..., headers: dict | None = None,
             timeout: float = 40.0, raw: bool = False):
        """Returns (status, headers(lower-case dict), raw_bytes, parsed_json_or_None)."""
        url = self.base + path
        data = None
        hdrs = {"Accept": "application/json", "User-Agent": "LanClip-QA/1.0"}
        hdrs.update(headers or {})
        if isinstance(body, (bytes, bytearray)):
            data = bytes(body)
            hdrs.setdefault("Content-Type", "application/json; charset=utf-8")
        elif body is not None:
            data = json.dumps(body, ensure_ascii=False).encode("utf-8")
            hdrs.setdefault("Content-Type", "application/json; charset=utf-8")
        use = self.token if token is ... else token
        if use:
            hdrs["Authorization"] = f"Bearer {use}"
        req = urllib.request.Request(url, data=data, headers=hdrs, method=method)
        try:
            with self.opener.open(req, timeout=timeout) as r:
                content = r.read()
                resp_headers = {k.lower(): v for k, v in r.headers.items()}
                status = r.status
        except urllib.error.HTTPError as e:
            content = e.read()
            resp_headers = {k.lower(): v for k, v in e.headers.items()}
            status = e.code
        except Exception as e:  # connection reset / timeout / remote disconnect
            return 0, {"x-exception": type(e).__name__ + ": " + str(e)[:120]}, b"", None
        parsed = None
        if not raw:
            try:
                parsed = json.loads(content)
            except Exception:
                parsed = None
        return status, resp_headers, content, parsed


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def state_load() -> dict:
    try:
        return json.loads(STATE_FILE.read_text(encoding="utf-8"))
    except Exception:
        return {}


def state_save(st: dict):
    tmp = STATE_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(st, indent=2), encoding="utf-8")
    tmp.replace(STATE_FILE)


def load_token(st: dict) -> str | None:
    t = st.get("token")
    if not t:
        return None
    c = Client(st.get("base", "http://127.0.0.1:18766"), t)
    s, _, _, b = c.call("GET", "/api/info")
    return t if s == 200 and isinstance(b, dict) and b.get("ok") else None


# --------------------------------------------------------------------------- win32 clipboard

user32 = ctypes.WinDLL("user32", use_last_error=True)
kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
CF_UNICODETEXT = 13
GMEM_MOVEABLE = 0x0002

kernel32.GlobalAlloc.argtypes = [wintypes.UINT, ctypes.c_size_t]
kernel32.GlobalAlloc.restype = ctypes.c_void_p
kernel32.GlobalLock.argtypes = [ctypes.c_void_p]
kernel32.GlobalLock.restype = ctypes.c_void_p
kernel32.GlobalUnlock.argtypes = [ctypes.c_void_p]
kernel32.GlobalUnlock.restype = wintypes.BOOL
kernel32.GlobalFree.argtypes = [ctypes.c_void_p]
kernel32.GlobalFree.restype = ctypes.c_void_p
user32.OpenClipboard.argtypes = [wintypes.HWND]
user32.OpenClipboard.restype = wintypes.BOOL
user32.EmptyClipboard.restype = wintypes.BOOL
user32.CloseClipboard.restype = wintypes.BOOL
user32.SetClipboardData.argtypes = [wintypes.UINT, ctypes.c_void_p]
user32.SetClipboardData.restype = ctypes.c_void_p
user32.RegisterClipboardFormatW.argtypes = [wintypes.LPCWSTR]
user32.RegisterClipboardFormatW.restype = wintypes.UINT


def _alloc(payload: bytes) -> int:
    h = kernel32.GlobalAlloc(GMEM_MOVEABLE, len(payload))
    if not h:
        raise OSError("GlobalAlloc failed")
    p = kernel32.GlobalLock(h)
    ctypes.memmove(p, payload, len(payload))
    kernel32.GlobalUnlock(h)
    return h


def _open_clipboard():
    for _ in range(40):
        if user32.OpenClipboard(None):
            return
        time.sleep(0.025)
    raise OSError("could not open clipboard")


def set_clipboard_text(text: str, markers: list[tuple[str, bytes]] | None = None):
    """Set CF_UNICODETEXT plus optional raw clipboard formats (name -> bytes), atomically."""
    data = text.encode("utf-16-le") + b"\x00\x00"
    handles = []
    _open_clipboard()
    try:
        user32.EmptyClipboard()
        h = _alloc(data)
        if user32.SetClipboardData(CF_UNICODETEXT, h):
            handles.append(h)
        else:
            kernel32.GlobalFree(h)
        for name, payload in markers or []:
            fmt = user32.RegisterClipboardFormatW(name)
            hm = _alloc(payload)
            if user32.SetClipboardData(fmt, hm):
                handles.append(hm)
            else:
                kernel32.GlobalFree(hm)
    finally:
        user32.CloseClipboard()
    return len(handles)


def ps(script: str) -> str:
    prefix = ("$OutputEncoding=[Console]::OutputEncoding=[Text.Encoding]::UTF8; "
              "Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing; ")
    r = subprocess.run(["powershell.exe", "-Sta", "-NoProfile", "-Command", prefix + script],
                       capture_output=True, timeout=40)
    if r.returncode != 0:
        raise RuntimeError(r.stderr.decode("utf-8", "replace")[:400])
    return r.stdout.decode("utf-8", "replace")


def clipboard_get_text() -> str:
    return ps("[Console]::Out.Write([System.Windows.Forms.Clipboard]::GetText())")


def ps_set_text(text: str) -> None:
    """Set clipboard text through WinForms/OLE (reliable update notification; ~0.4 s process start)."""
    enc = base64.b64encode(text.encode("utf-8")).decode("ascii")
    ps("$t=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('" + enc + "')); "
       "[System.Windows.Forms.Clipboard]::SetText($t)")


def clipboard_image_size(client: Client, after: int, timeout: float = 3.0):
    """Wait for a new PC image clip after `after` and return it, or None."""
    end = time.time() + timeout
    while time.time() < end:
        s, _, _, b = client.call("GET", f"/api/clips?after={after}&limit=100")
        if s == 200:
            for c in b["clips"]:
                if c["kind"] == "image" and c["source"] == "pc":
                    return c
        time.sleep(0.15)
    return None


def wait_clip(client: Client, after: int, pred, timeout: float = 4.0):
    end = time.time() + timeout
    seen = []
    while time.time() < end:
        s, _, _, b = client.call("GET", f"/api/clips?after={after}&limit=100")
        if s == 200:
            seen = b["clips"]
            for c in seen:
                if pred(c):
                    return c
        time.sleep(0.15)
    return None


def latest_seq(c: Client) -> int:
    s, _, _, b = c.call("GET", "/api/info")
    assert s == 200, (s, b)
    return int(b["latestSeq"])


def digest(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def run_clipboard_suite(c: Client):
    """Clipboard sync: sensitive markers, 2 s guard echo race, PC text/image capture, echo suppression."""
    # ---------------------------------------------------------------- clipboard sync: sensitive markers / echo
    cur = latest_seq(c)

    def cap_after(after: int, text: str, timeout: float = 4.0):
        return wait_clip(c, after, lambda x: x.get("kind") == "text" and x.get("text") == text and x.get("source") == "pc", timeout)

    def copy_and_capture(after: int, text: str, timeout: float = 5.0, markers=None):
        """Copy via WinForms/OLE (or native when markers are needed) and wait for the PC clip.
        Retries once because a raw Win32 EmptyClipboard+SetClipboardData writer can race the
        clipboard listener (see qa_report: 'clipboard update ... neither text nor an image')."""
        for attempt in range(2):
            if markers:
                set_clipboard_text(text, markers)
            else:
                ps_set_text(text)
            got = cap_after(after, text, timeout)
            if got is not None:
                return got
        return None

    # baseline: normal copy must be captured (proves listener still works before marker tests)
    normal1 = unique("plain-before-markers")
    got = copy_and_capture(cur, normal1)
    check("sensitive: baseline plain-text copy is captured", got is not None, "plain copy not captured")
    if got:
        cur = got["seq"]
    # CanIncludeInClipboardHistory = DWORD 0 (canonical "no history" marker)
    sen1 = unique("marked-no-history")
    set_clipboard_text(sen1, [("CanIncludeInClipboardHistory", b"\x00\x00\x00\x00")])
    check("sensitive: CanIncludeInClipboardHistory=0 is skipped", wait_no_new(c, cur, 1.5), "marked text was captured")
    # ExcludeClipboardContentFromMonitorProcessing present
    sen2 = unique("marked-no-monitor")
    set_clipboard_text(sen2, [("ExcludeClipboardContentFromMonitorProcessing", b"\x00\x00\x00\x00")])
    check("sensitive: ExcludeClipboardContentFromMonitorProcessing is skipped", wait_no_new(c, cur, 1.5), "marked text was captured")
    # CanIncludeInClipboardHistory = 1 must NOT be skipped
    allow = unique("marked-allow-history")
    got = copy_and_capture(cur, allow, timeout=3.5, markers=[("CanIncludeInClipboardHistory", b"\x01\x00\x00\x00")])
    check("sensitive: CanIncludeInClipboardHistory=1 is still captured", got is not None, "allowed marked text was not captured")
    if got:
        cur = got["seq"]
    # listener recovers after marked copies
    normal2 = unique("plain-after-markers")
    got = copy_and_capture(cur, normal2)
    check("sensitive: plain copy after marked copies is captured", got is not None, "listener stuck after marker tests")
    if got:
        cur = got["seq"]

    # echo race: a real user copy (WinForms/OLE SetText, like a normal app) made within 2 s after a
    # programmatic (phone) write is swallowed by OnClipboardUpdate's unconditional 2 s guard.
    def guard_lines() -> int:
        try:
            return (QA_LOGS / "clipboard.log").read_text(encoding="utf-8", errors="replace").count(
                "ignore clipboard event inside programmatic-write guard window")
        except Exception:
            return 0

    tested = False
    for attempt in range(2):
        time.sleep(2.4)
        cur = latest_seq(c)
        remote = unique(f"remote-echo-race-{attempt}")
        g0 = guard_lines()
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": remote})
        assert s == 201, (s, b)
        remote_seq = b["clip"]["seq"]
        user_copy = unique(f"user-copy-within-guard-{attempt}")
        t0 = time.monotonic()
        ps_set_text(user_copy)
        dt = time.monotonic() - t0
        still = clipboard_get_text()
        time.sleep(max(0.2, 2.6 - (time.monotonic() - t0)))
        s, _, _, after = c.call("GET", f"/api/clips?after={remote_seq}&limit=100")
        captured = any(x.get("text") == user_copy for x in after["clips"])
        g1 = guard_lines()
        obs(f"echo-race attempt {attempt}: user copy set in {dt * 1000:.0f} ms after POST returned; "
            f"clipboard readback ok={still == user_copy}; guard-ignore log lines +{g1 - g0}; captured={captured}")
        if still != user_copy or dt >= 1.9:
            continue  # copy did not complete inside the guard; retry
        tested = True
        if captured:
            obs("echo race not reproduced this run (user copy captured; timing may have exceeded the guard)")
        else:
            fail("echo race: user copy within 2 s after a phone-driven clipboard write is captured",
                 f"not captured: WinForms copy completed {dt * 1000:.0f} ms after POST returned, clipboard holds it, "
                 f"guard-ignore lines +{g1 - g0}, after={remote_seq}")
        break
    if not tested:
        obs("echo race: could not place a reliable user copy inside the 2 s guard (PowerShell startup too slow)")
    # the same copy after the 2 s guard is captured (WinForms/OLE copy, retried once)
    later = unique("user-copy-after-guard")
    time.sleep(0.4)
    got = copy_and_capture(latest_seq(c), later, timeout=5.0)
    check("echo race: user copy after the 2 s guard is captured", got is not None, "later copy not captured")

    # PC image capture
    cur = latest_seq(c)
    from PIL import Image
    pc_png = make_png(96, 64, (120, 40, 60), "PC QA")
    tmp_img = ROOT / "tests" / "qa_tmp_pc_image.png"
    tmp_img.write_bytes(pc_png)
    ps(f"$i=[System.Drawing.Image]::FromFile('{str(tmp_img).replace(chr(39), chr(39) * 2)}'); [System.Windows.Forms.Clipboard]::SetImage($i); $i.Dispose()")
    pc_img = wait_clip(c, cur, lambda x: x["kind"] == "image" and x["source"] == "pc", 4.0)
    check("clipboard: PC image copy is captured (image/png, 96x64)", pc_img is not None and pc_img["width"] == 96 and pc_img["height"] == 64 and pc_img["mime"] == "image/png", str(pc_img)[:160])
    # duplicate copy of the same image must not create another clip
    time.sleep(0.6)
    if pc_img:
        cur = pc_img["seq"]
        ps(f"$i=[System.Drawing.Image]::FromFile('{str(tmp_img).replace(chr(39), chr(39) * 2)}'); [System.Windows.Forms.Clipboard]::SetImage($i); $i.Dispose()")
        check("clipboard: identical consecutive PC image does not create a second clip", wait_no_new(c, cur, 1.6), "duplicate PC image clip appeared")
    try:
        tmp_img.unlink()
    except Exception:
        pass
    # phone echo: image written to clipboard must not echo back as pc clip
    time.sleep(2.3)
    cur = latest_seq(c)
    phone_png = make_png(80, 50, (20, 120, 80), "Phone QA")
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "image", "mime": "image/png", "dataBase64": base64.b64encode(phone_png).decode()})
    if s == 201:
        pseq = b["clip"]["seq"]
        time.sleep(2.6)
        s, _, _, after = c.call("GET", f"/api/clips?after={pseq}&limit=100")
        check("echo: phone image written to clipboard produces no pc echo clip", after["clips"] == [], f"{len(after['clips'])} extra")
    else:
        fail("echo: phone image post", f"{s} {b}")



# --------------------------------------------------------------------------- pairing phase

def phase_pair(args, st: dict) -> bool:
    base = args.base_url
    lan = args.lan_url
    code_file = Path(args.pair_code_file)
    code = code_file.read_text(encoding="utf-8").strip()
    anon = Client(base)
    lan_anon = Client(lan)

    # reachability of both source-IP views
    s, _, _, b = anon.call("GET", "/api/ping", token=None)
    check("pair: ping on loopback", s == 200 and b and b.get("protocol") == 1, f"{s} {b}")
    s2, _, _, b2 = lan_anon.call("GET", "/api/ping", token=None)
    if s2 == 200:
        ok("pair: ping via LAN address (separate source IP for rate-limit test)")
    else:
        fail("pair: ping via LAN address", f"{s2} {b2}; LAN rate-limit test cannot use a second IP")
        return False

    # --- invalid payloads must NOT consume the code or count as a failure ---
    bad_payloads = [
        ("empty object", {}),
        ("missing deviceName", {"code": code, "platform": "android"}),
        ("deviceName 49 chars", {"code": code, "deviceName": "d" * 49, "platform": "android"}),
        ("deviceName whitespace", {"code": code, "deviceName": "   ", "platform": "android"}),
        ("platform ios", {"code": code, "deviceName": "QA Phone", "platform": "ios"}),
        ("code as number", {"code": int(code), "deviceName": "QA Phone", "platform": "android"}),
    ]
    for name, payload in bad_payloads:
        s, _, _, b = anon.call("POST", "/api/pair", payload, token=None)
        check(f"pair: {name} -> 400 bad_request", s == 400 and b and b.get("error") == "bad_request", f"{s} {b}")
    s, _, _, b = anon.call("POST", "/api/pair", b"{not json", token=None)
    check("pair: malformed JSON -> 400 bad_request", s == 400 and b and b.get("error") == "bad_request", f"{s} {b}")
    s, _, _, b = anon.call("POST", "/api/pair", {"code": code, "deviceName": "QA Phone", "platform": "ANDROID"},
                           token=None)
    check("pair: platform ANDROID (case) accepted; code still unconsumed", s == 200 and b and b.get("ok"), f"{s} {b}")
    if not (s == 200 and b and b.get("ok")):
        return False
    token = b["token"]
    device_id = b["deviceId"]
    check("pair: token is 64 lowercase hex", bool(re.fullmatch(r"[0-9a-f]{64}", token)))
    check("pair: deviceId is d_ + 16 hex", bool(re.fullmatch(r"d_[0-9a-f]{16}", device_id)))
    check("pair: protocol/version/serverName present", b.get("protocol") == 1 and b.get("version") == "0.1.0" and b.get("serverName") == "ZPW", str({k: b.get(k) for k in ("protocol", "version", "serverName")}))
    st.update({"token": token, "deviceId": device_id, "base": base})
    state_save(st)

    # token works
    authed = Client(base, token)
    s, _, _, b = authed.call("GET", "/api/info")
    check("pair: issued token authenticates /api/info", s == 200 and b.get("deviceId") == device_id, f"{s} {b}")

    # --- old code invalid after rotation ---
    s, _, _, b = anon.call("POST", "/api/pair", {"code": code, "deviceName": "QA Phone 2", "platform": "android"}, token=None)
    check("pair: old code rejected after rotation (invalid_code)", s == 400 and b and b.get("error") == "invalid_code", f"{s} {b}")
    old_ok = (s == 400 and b and b.get("error") == "invalid_code")

    # --- rate limit on LAN source IP ---
    wrong = [f"{(int(code) + 100 + i) % 1000000:06d}" for i in range(6)]
    # ensure none equals the (unknown, rotated) current code by construction they differ from old code
    statuses = []
    for w in wrong[:5]:
        s, _, _, b = lan_anon.call("POST", "/api/pair", {"code": w, "deviceName": "QA RateLimit", "platform": "android"}, token=None)
        statuses.append((s, (b or {}).get("error")))
    check("pair: attempts 1-4 -> 400 invalid_code", statuses[:4] == [(400, "invalid_code")] * 4, str(statuses[:4]))
    check("pair: 5th failure -> 429 rate_limited", statuses[4] == (429, "rate_limited"), str(statuses[4]))
    s, _, _, b = lan_anon.call("POST", "/api/pair", {"code": wrong[5], "deviceName": "QA RateLimit", "platform": "android"}, token=None)
    check("pair: still rate-limited right after block", s == 429 and b.get("error") == "rate_limited", f"{s} {b}")
    st["lan_block_started"] = time.time()
    state_save(st)

    # rotation confirmed through the loopback bucket: old code is invalid_code, not rate_limited
    if old_ok:
        s, _, _, b = anon.call("POST", "/api/pair", {"code": code, "deviceName": "QA Phone 3", "platform": "android"}, token=None)
        check("pair: rate limit is per source IP (loopback still gets invalid_code, not 429)",
              s == 400 and b and b.get("error") == "invalid_code", f"{s} {b}")
    s, _, _, b = authed.call("GET", "/api/info")
    check("pair: rate limit does not affect authenticated API", s == 200, f"{s} {b}")
    return True


def phase_pair2(args, st: dict) -> bool:
    base = args.base_url
    code_file = Path(args.pair_code_file)
    if not code_file.exists():
        fail("pair2: new code file exists", str(code_file))
        return False
    code = code_file.read_text(encoding="utf-8").strip()
    anon = Client(base)
    s, _, _, b = anon.call("POST", "/api/pair", {"code": code, "deviceName": "QA Second Device", "platform": "android"}, token=None)
    if not (s == 200 and b and b.get("ok")):
        fail("pair2: rotated code from UI pairs a second device", f"{s} {b}")
        return False
    ok("pair2: rotated code from UI pairs a second device")
    t2, d2 = b["token"], b["deviceId"]
    check("pair2: second device has distinct id/token", d2 != st.get("deviceId") and t2 != st.get("token") and len(t2) == 64)
    st["token2"] = t2
    st["deviceId2"] = d2
    state_save(st)
    c2 = Client(base, t2)
    c1 = Client(base, st["token"])
    s, _, _, b = c2.call("GET", "/api/info")
    check("pair2: second token authenticates, deviceName echoed", s == 200 and b.get("deviceName") == "QA Second Device", f"{s} {b}")
    s, _, _, b = c1.call("GET", "/api/info")
    check("pair2: first token still valid after second pairing", s == 200 and b.get("deviceId") == st.get("deviceId"), f"{s} {b}")
    # old rotated code invalid now
    s, _, _, b = anon.call("POST", "/api/pair", {"code": code, "deviceName": "QA Second Device", "platform": "android"}, token=None)
    check("pair2: rotated code is single-use", s == 400 and b.get("error") == "invalid_code", f"{s} {b}")
    # idempotency key is scoped by device
    cid = "qa-device-scope-" + args.run
    s1, _, _, b1 = c1.call("POST", "/api/clips", {"kind": "text", "text": "device scoped " + args.run + " A", "clientId": cid})
    s2, _, _, b2 = c2.call("POST", "/api/clips", {"kind": "text", "text": "device scoped " + args.run + " B", "clientId": cid})
    check("pair2: same clientId from two devices creates two clips (device-scoped idempotency)",
          s1 == 201 and s2 == 201 and b1["clip"]["id"] != b2["clip"]["id"], f"{s1} {s2}")
    s3, _, _, b3 = c1.call("POST", "/api/clips", {"kind": "text", "text": "device scoped " + args.run + " A", "clientId": cid})
    check("pair2: replay from the same device returns 200 original", s3 == 200 and b3["clip"]["id"] == b1["clip"]["id"], f"{s3}")
    return True


# --------------------------------------------------------------------------- main phase

RUN = "qa-" + "".join(random.choice("abcdefghjkmnpqrstuvwxyz23456789") for _ in range(8))


def unique(tag: str) -> str:
    return f"[QA {RUN}] {tag}"


def wait_no_new(c: Client, after: int, secs: float = 1.2):
    time.sleep(secs)
    s, _, _, b = c.call("GET", f"/api/clips?after={after}&limit=100")
    return s == 200 and b["clips"] == []


def make_png(w: int, h: int, color=(30, 80, 150), marker="QA") -> bytes:
    from PIL import Image, ImageDraw
    img = Image.new("RGB", (w, h), color)
    d = ImageDraw.Draw(img)
    d.rectangle((4, 4, w - 5, h - 5), outline=(255, 255, 255), width=2)
    d.text((10, max(2, h // 2 - 4)), marker[: max(1, w // 8)], fill=(255, 255, 255))
    out = io.BytesIO()
    img.save(out, format="PNG")
    return out.getvalue()


def make_jpeg(w: int, h: int) -> bytes:
    from PIL import Image
    img = Image.new("RGB", (w, h), (200, 120, 40))
    out = io.BytesIO()
    img.save(out, format="JPEG", quality=85)
    return out.getvalue()


def phase_main(args, st: dict) -> bool:
    global RUN
    base = st.get("base", args.base_url)
    token = load_token(st)
    if token is None:
        fail("main: stored token valid", "no valid token; run `pair` phase first")
        return False
    c = Client(base, token)
    anon = Client(base)

    # ---------------------------------------------------------------- ping/info/auth
    s, h, raw, b = anon.call("GET", "/api/ping", token=None)
    check("ping: 200 JSON with app/protocol/version/serverName",
          s == 200 and b and b["app"] == "LanClip" and b["protocol"] == 1 and b["version"] == "0.1.0" and "serverName" in b, f"{s} {b}")
    check("ping: no auth required; no Server header", "server" not in h, str(h.get("server")))
    s, _, _, b = c.call("GET", "/api/ping")
    check("ping: ignores bearer token", s == 200 and b.get("ok") is True, f"{s}")

    info_cases = [
        ("no Authorization header", None, None),
        ("empty bearer", "Bearer ", None),
        ("wrong 64-hex token", "0" * 64, None),
        ("63-char token", "a" * 63, None),
        ("65-char token", "a" * 65, None),
        ("non-hex token", "g" * 64, None),
        ("token in wrong scheme (Basic)", None, "Basic " + token),
        ("valid token with extra suffix", None, f"Bearer {token} extra"),
        ("valid token in query only", None, None),
    ]
    for name, tok, hdr in info_cases:
        headers = {"Authorization": hdr} if hdr else None
        path = "/api/info" + (f"?token={token}" if name.startswith("valid token in query") else "")
        s, _, _, b = anon.call("GET", path, token=tok, headers=headers)
        check(f"auth /api/info: {name} -> 401 unauthorized", s == 401 and b and b.get("error") == "unauthorized", f"{s} {b}")
    s, _, _, b = anon.call("GET", "/api/info", headers={"Authorization": "bearer " + token})
    check("auth: scheme is case-insensitive ('bearer <token>' accepted)", s == 200, f"{s}")
    s, _, _, b = anon.call("GET", "/api/info", headers={"Authorization": "Bearer   " + token + "  "})
    check("auth: surrounding whitespace around token tolerated", s == 200, f"{s}")
    s, _, _, b = c.call("GET", "/api/info")
    check("info: fields ok/latestSeq/deviceId/deviceName",
          s == 200 and b.get("ok") and b.get("protocol") == 1 and b.get("deviceId") == st.get("deviceId") and b.get("deviceName") and isinstance(b.get("latestSeq"), int), str({k: b.get(k) for k in ("ok", "protocol", "deviceId", "deviceName", "latestSeq")}))
    check("info: no token/secret fields leaked in response", "token" not in b and "tokenHash" not in b, str(list(b.keys())))

    # auth on every protected endpoint
    for method, path, payload in [("GET", "/api/clips", None), ("POST", "/api/clips", {"kind": "text", "text": "x"}),
                                  ("GET", "/api/media/c_0123456789abcdef", None)]:
        s, _, _, b = anon.call(method, path, payload, token=None)
        check(f"auth: {method} {path} without token -> 401", s == 401 and b and b.get("error") == "unauthorized", f"{s} {b}")
        s, _, _, b = anon.call(method, path, payload, token="0" * 64)
        check(f"auth: {method} {path} wrong token -> 401", s == 401 and b and b.get("error") == "unauthorized", f"{s} {b}")

    # ---------------------------------------------------------------- baseline + history cursor semantics
    s, _, _, base_page = c.call("GET", "/api/clips?limit=100")
    check("clips: baseline query 200 with clips/cursor/latestSeq", s == 200 and base_page.get("ok") is True and isinstance(base_page.get("clips"), list), f"{s}")
    latest0 = base_page["latestSeq"]
    seqs = [x["seq"] for x in base_page["clips"]]
    check("clips: ascending seq; latestSeq == last seq", seqs == sorted(seqs) and (not seqs or seqs[-1] == latest0), f"{seqs[:3]}..{seqs[-3:] if seqs else []} vs {latest0}")

    # create three text clips
    texts = [unique("cursor-A"), unique("cursor-B"), unique("cursor-C")]
    made = []
    for i, t in enumerate(texts):
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": t})
        if s != 201:
            fail(f"clips: create cursor clip {i}", f"{s} {b}")
            return False
        clip = b["clip"]
        made.append(clip)
        check(f"clips: created clip {i} schema", bool(re.fullmatch(r"c_[0-9a-f]{16}", clip["id"])) and clip["kind"] == "text"
              and clip["text"] == t and clip["source"] == "phone" and clip["chars"] == len(t.encode("utf-16-le")) // 2
              and clip["size"] == len(t.encode("utf-8")) and clip["sha256"] == digest(t.encode("utf-8"))
              and clip["sourceName"] == st.get("deviceName", "QA Phone"), str({k: clip.get(k) for k in ("seq", "chars", "size", "source")}))
        pts = time.time() * 1000
        check(f"clips: createdAt (ms epoch) plausible for clip {i}", abs(clip["createdAt"] - pts) < 30000, f"{clip['createdAt']}")
    s1, s2, s3 = [x["seq"] for x in made]
    check("clips: seq strictly increasing", s2 == s1 + 1 and s3 == s2 + 1, f"{s1},{s2},{s3}")

    s, _, _, b = c.call("GET", f"/api/clips?after={s1 - 1}&limit=2")
    check("clips: after & limit=2 returns the next 2 ascending; cursor=2nd; latestSeq=latest",
          s == 200 and [x["seq"] for x in b["clips"]] == [s1, s2] and b["cursor"] == s2 and b["latestSeq"] >= s3, f"{s} {[(x['seq']) for x in (b or {}).get('clips', [])]} cursor={b.get('cursor')}")
    s, _, _, b = c.call("GET", f"/api/clips?after={b['cursor']}&limit=2")
    check("clips: next page continues after cursor", s == 200 and [x["seq"] for x in b["clips"]][0] == s3 and b["cursor"] == s3, f"{s} {[x['seq'] for x in b['clips']]}")
    s, _, _, b = c.call("GET", "/api/clips?after=0&limit=1")
    check("clips: after=0 returns earliest clip (seq 1)", s == 200 and len(b["clips"]) == 1 and b["clips"][0]["seq"] == 1 and b["cursor"] == 1, f"{s} {[x['seq'] for x in b.get('clips', [])]}")
    s, _, _, b = c.call("GET", "/api/clips?limit=2")
    check("clips: no after returns latest 2 ascending; cursor=last; latestSeq=last",
          s == 200 and [x["seq"] for x in b["clips"]] == [s2, s3] and b["cursor"] == s3 and b["latestSeq"] == s3, f"{s} {[x['seq'] for x in b['clips']]} {b.get('cursor')} {b.get('latestSeq')}")
    s, _, _, b = c.call("GET", f"/api/clips?after={s3}")
    check("clips: after=latest -> empty, cursor=after, latestSeq=after", s == 200 and b["clips"] == [] and b["cursor"] == s3 and b["latestSeq"] == s3, f"{s} {b}")
    s, _, _, b = c.call("GET", f"/api/clips?after={s3 + 1000}")
    obs(f"after > latestSeq ({s3 + 1000}): status={s} cursor={b.get('cursor') if b else None} latestSeq={b.get('latestSeq') if b else None} (cursor echoes the future value)")
    check("clips: after > latest returns empty", s == 200 and b["clips"] == [], f"{s} {b}")
    s, _, _, b = c.call("GET", f"/api/clips?after={s3}&limit=100")
    check("clips: limit=100 accepted", s == 200, f"{s} {b}")
    for bad in ["limit=0", "limit=101", "limit=-1", "limit=abc", "limit=1.5", "after=-1", "after=abc",
                "after=99999999999999999999", "wait=-1", "wait=26", "wait=abc", "limit="]:
        s, _, _, b = c.call("GET", "/api/clips?" + bad)
        # "limit=" empty is treated as absent by the server; everything else is 400
        if bad == "limit=":
            obs("limit= (empty) treated as absent; returns 200 instead of 400")
            continue
        check(f"clips: ?{bad} -> 400 bad_request", s == 400 and b and b.get("error") == "bad_request", f"{s} {b}")

    # ---------------------------------------------------------------- text boundaries & encoding
    exact = "a" * 100000
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": exact}, timeout=60)
    check("text: exactly 100000 ASCII chars -> 201", s == 201 and b["clip"]["chars"] == 100000 and b["clip"]["size"] == 100000, f"{s} {(b or {}).get('error')}")
    if s == 201:
        s3 = b["clip"]["seq"]
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": "a" * 100001})
    check("text: 100001 chars -> 413 too_large", s == 413 and b and b.get("error") == "too_large", f"{s} {b}")
    emoji = "\U0001F600" * 50000  # 50000 code points == 100000 UTF-16 units
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": emoji}, timeout=60)
    check("text: 50000 emoji (100000 UTF-16 units) -> 201 with chars=100000, size=200000",
          s == 201 and b["clip"]["chars"] == 100000 and b["clip"]["size"] == 200000, f"{s} {b.get('error') if b else None}")
    emoji_clip = b["clip"] if s == 201 else None
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": "\U0001F600" * 50001})
    check("text: 50001 emoji (100002 UTF-16 units) -> 413", s == 413 and b and b.get("error") == "too_large", f"{s} {b}")

    # Response JSON escaping: System.Text.Json default escapes non-ASCII as \\uXXXX (6 bytes/unit).
    if emoji_clip:
        s, _, raw, b = c.call("GET", f"/api/clips?after={emoji_clip['seq'] - 1}&limit=1", raw=True)
        n = len(raw)
        obs(f"response size for one 100000-UTF-16-unit emoji clip: {n} bytes (JSON escaped) vs {len(emoji.encode('utf-8'))} UTF-8 raw bytes")
        if n > 500000:
            obs("server escapes non-ASCII (\\uXXXX): 50 such clips in one page can exceed the Android ApiClient 24 MiB JSON cap (50 x ~%d KB)" % (n // 1024))
    # Chinese boundary
    zh = "汉" * 100000
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": zh}, timeout=60)
    check("text: 100000 Chinese chars -> 201; chars=100000, size=300000", s == 201 and b["clip"]["chars"] == 100000 and b["clip"]["size"] == 300000, f"{s} {b.get('error') if b else None}")
    if s == 201:
        s, _, raw, _ = c.call("GET", f"/api/clips?after={b['clip']['seq'] - 1}&limit=1", raw=True)
        obs(f"server JSON bytes for 100k Chinese chars: {len(raw)} (raw UTF-8 300000)")
    # whitespace & line endings preserved
    tricky = "  leading\tand trailing  \r\nline2\nline3\rline4  "
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": tricky})
    check("text: tabs/CRLF/leading+trailing whitespace preserved in history", s == 201 and b["clip"]["text"] == tricky, f"{s} {b.get('clip', {}).get('text')!r}")
    if s == 201:
        try:
            got = clipboard_get_text()
            check("text: Windows clipboard holds the exact text incl. CRLF", got == tricky, f"len {len(got)} vs {len(tricky)}")
        except Exception as e:
            fail("text: read back clipboard", str(e))
    # text kind errors
    for name, payload, status, err in [
        ("empty text", {"kind": "text", "text": ""}, 400, "bad_request"),
        ("missing text", {"kind": "text"}, 400, "bad_request"),
        ("text wrong type", {"kind": "text", "text": 5}, 400, "bad_request"),
        ("unknown kind", {"kind": "video", "text": "x"}, 400, "bad_request"),
        ("missing kind", {"text": "x"}, 400, "bad_request"),
        ("array body", [1, 2, 3], 400, "bad_request"),
        ("null body", b"null", 400, "bad_request"),
    ]:
        s, _, _, b = c.call("POST", "/api/clips", payload)
        check(f"text: {name} -> {status} {err}", s == status and b and b.get("error") == err, f"{s} {b}")
    s, _, _, b = c.call("POST", "/api/clips", b"not json")
    check("body: malformed JSON -> 400 bad_request", s == 400 and b and b.get("error") == "bad_request", f"{s} {b}")
    s, _, _, b = c.call("POST", "/api/clips", b"")
    check("body: empty body -> 400 bad_request", s == 400 and b and b.get("error") == "bad_request", f"{s} {b}")
    s, _, _, b = c.call("POST", "/api/clips", b'{"kind":"text","text":"x",}')
    check("body: trailing comma -> 400 bad_request", s == 400 and b and b.get("error") == "bad_request", f"{s} {b}")
    s, _, _, b = c.call("POST", "/api/clips", b'{"kind":"text","text":"' + b"\\u0041" * 1 + b'"}')
    check("body: \\u escape decodes", s == 201 and b["clip"]["text"] == "A", f"{s} {b}")

    # ---------------------------------------------------------------- images & media
    png = make_png(64, 48, marker="QA image")
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "image", "mime": "image/png", "dataBase64": base64.b64encode(png).decode()})
    img_clip = b["clip"] if s == 201 else None
    check("image: valid PNG -> 201; width/height/mime/sha/size",
          s == 201 and img_clip and img_clip["kind"] == "image" and img_clip["mime"] == "image/png" and img_clip["width"] == 64
          and img_clip["height"] == 48 and img_clip["size"] == len(png) and img_clip["sha256"] == digest(png) and img_clip["source"] == "phone", f"{s} {b}")
    if img_clip:
        s, _, raw, _ = c.call("GET", f"/api/media/{img_clip['id']}")
        check("media: 200 returns exact bytes", s == 200 and raw == png, f"{s} len={len(raw)}")
        s, h, raw, _ = c.call("GET", f"/api/media/{img_clip['id']}")
        check("media: Content-Type=image/png", h.get("content-type", "").startswith("image/png"), h.get("content-type"))
        check("media: ETag quoted sha256 & Cache-Control immutable", h.get("etag") == f'"{img_clip["sha256"]}"' and "immutable" in h.get("cache-control", "") and "private" in h.get("cache-control", ""), f"{h.get('etag')} {h.get('cache-control')}")
        etag = h.get("etag")
        for name, val, exp in [("exact", etag, 304), ("weak", "W/" + etag, 304), ("star", "*", 304), ("list", '"nope", ' + etag, 304), ("mismatch", '"deadbeef"', 200)]:
            s, h2, raw2, _ = c.call("GET", f"/api/media/{img_clip['id']}", headers={"If-None-Match": val})
            check(f"media: If-None-Match {name} -> {exp}", s == exp and (exp != 304 or raw2 == b""), f"{s} len={len(raw2)}")
            if exp == 304 and name == "exact":
                check("media: 304 carries ETag, no body", h2.get("etag") == etag and raw2 == b"", f"{h2.get('etag')}")
        s, _, _, b = c.call("GET", f"/api/media/{img_clip['id']}", token=None, headers={"If-None-Match": etag})
        check("media: If-None-Match without auth -> 401 (auth before 304)", s == 401 and b and b.get("error") == "unauthorized", f"{s} {b}")
        s, _, _, b = c.call("GET", f"/api/media/{img_clip['id']}", token="0" * 64)
        check("media: wrong token -> 401", s == 401 and b and b.get("error") == "unauthorized", f"{s}")
        s, _, _, b = c.call("POST", f"/api/media/{img_clip['id']}", {"x": 1})
        check("media: POST -> 405 method_not_allowed", s == 405 and b and b.get("error") == "method_not_allowed", f"{s} {b}")
        s, h, _, b = c.call("GET", f"/api/media/{img_clip['id']}", headers={"Range": "bytes=0-9"})
        check("media: Range ignored -> full 200", s == 200 and b is None, f"{s} {h.get('content-range')}")
        s, _, _, b = c.call("GET", f"/api/media/{img_clip['id'][:-1]}")
        check("media: unknown id -> 404 not_found", s == 404 and b and b.get("error") == "not_found", f"{s} {b}")
        s, _, _, b = c.call("GET", "/api/media/c_0000000000000000")
        check("media: valid-shaped unknown id -> 404", s == 404, f"{s}")
        for name, mid in [("text clip id", made[0]["id"]), ("traversal", "..%2f..%2fdevices.json"),
                          ("encoded slash id", "c_0000000000000000%2f.."), ("uppercase", img_clip["id"].upper()),
                          ("short", "c_1"), ("long", "c_" + "0" * 100)]:
            s, _, _, b = c.call("GET", f"/api/media/{mid}")
            check(f"media: {name} -> 404 JSON", s == 404 and b and b.get("error") == "not_found", f"{s} {str(b)[:100]}")
        # auth matrix for a text clip id
        s, _, _, b = c.call("GET", f"/api/media/{made[0]['id']}")
        check("media: text clip id -> 404", s == 404 and b.get("error") == "not_found", f"{s} {b}")

    # image error handling
    jpeg = make_jpeg(40, 30)
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "image", "mime": "image/jpeg", "dataBase64": base64.b64encode(jpeg).decode()})
    check("image: valid JPEG -> 201 mime=image/jpeg", s == 201 and b["clip"]["mime"] == "image/jpeg" and b["clip"]["width"] == 40 and b["clip"]["height"] == 30, f"{s} {b}")
    jpeg_clip = b["clip"] if s == 201 else None
    if jpeg_clip:
        s, h, _, _ = c.call("GET", f"/api/media/{jpeg_clip['id']}")
        check("media: JPEG Content-Type=image/jpeg", s == 200 and h.get("content-type", "").startswith("image/jpeg"), f"{s} {h.get('content-type')}")
    # declared MIME vs actual bytes
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "image", "mime": "image/png", "dataBase64": base64.b64encode(jpeg).decode()})
    if s == 201 and b["clip"]["mime"] == "image/jpeg":
        obs("image: declared image/png with JPEG bytes is accepted and stored/served as image/jpeg (sniffed MIME wins; permissive, not a spec violation)")
    else:
        obs(f"image: declared image/png with JPEG bytes -> {s} {b.get('error') if b else None} mime={b.get('clip', {}).get('mime') if b else None}")

    cases = [
        ("empty dataBase64", {"kind": "image", "mime": "image/png", "dataBase64": ""}, 400, "bad_request"),
        ("missing dataBase64", {"kind": "image", "mime": "image/png"}, 400, "bad_request"),
        ("dataBase64 wrong type", {"kind": "image", "mime": "image/png", "dataBase64": 123}, 400, "bad_request"),
        ("mime missing", {"kind": "image", "dataBase64": base64.b64encode(png).decode()}, 400, "bad_request"),
        ("mime image/gif + gif bytes", {"kind": "image", "mime": "image/gif", "dataBase64": base64.b64encode(b"GIF89a" + b"\x00" * 20).decode()}, 400, "unsupported_media"),
        ("mime image/svg+xml", {"kind": "image", "mime": "image/svg+xml", "dataBase64": base64.b64encode(b"<svg/>").decode()}, 400, "unsupported_media"),
        ("mime image/png; charset=x", {"kind": "image", "mime": "image/png; charset=x", "dataBase64": base64.b64encode(png).decode()}, 400, "unsupported_media"),
        ("invalid base64", {"kind": "image", "mime": "image/png", "dataBase64": "not-base64!!!"}, 400, "bad_request"),
        ("base64 valid but not image", {"kind": "image", "mime": "image/png", "dataBase64": base64.b64encode(b"this is not a png").decode()}, 400, "bad_request"),
        ("40-byte PNG stub", {"kind": "image", "mime": "image/png", "dataBase64": base64.b64encode(png[:40]).decode()}, 400, "bad_request"),
        ("PNG signature only", {"kind": "image", "mime": "image/png", "dataBase64": base64.b64encode(png[:8] + b"\x00" * 100).decode()}, 400, "bad_request"),
        ("JPEG signature + garbage", {"kind": "image", "mime": "image/jpeg", "dataBase64": base64.b64encode(b"\xff\xd8\xff" + b"x" * 200).decode()}, 400, "bad_request"),
    ]
    for name, payload, exp_s, exp_e in cases:
        s, _, _, b = c.call("POST", "/api/clips", payload)
        check(f"image: {name} -> {exp_s} {exp_e}", s == exp_s and b and b.get("error") == exp_e, f"{s} {b}")
    # KNOWN BUG (see qa_report.md): GDI+ accepts truncated / header-only PNGs, so corrupted
    # images enter history and are broadcast. 100 bytes = PNG signature + IHDR only (no IDAT).
    stubs = [("50% truncated PNG", png[: len(png) // 2]), ("100-byte header-only PNG (no IDAT)", png[:100]),
             ("PNG missing IEND", png[:-12])]
    for name, data in stubs:
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "image", "mime": "image/png", "dataBase64": base64.b64encode(data).decode()})
        check(f"image: {name} is rejected as bad_request (KNOWN BUG: GDI+ accepts it)", s == 400 and b and b.get("error") == "bad_request",
              f"accepted {s}, clip seq={(b or {}).get('clip', {}).get('seq')}, size={(b or {}).get('clip', {}).get('size')}")

    # 10 MiB boundary: a valid PNG padded with trailing bytes after IEND.
    # GDI+ tolerates trailing bytes; this gives a valid decoded image with an exact byte size.
    TenMiB = 10 * 1024 * 1024
    base_png = make_png(16, 16)
    ten = base_png + b"\x00" * (TenMiB - len(base_png))
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "image", "mime": "image/png", "dataBase64": base64.b64encode(ten).decode()}, timeout=120)
    if s == 201:
        ok("size: exactly 10 MiB PNG (padded) -> 201")
        ten_clip = b["clip"]
        s, _, raw, _ = c.call("GET", f"/api/media/{ten_clip['id']}", timeout=60)
        check("size: 10 MiB media round-trips byte-identically", s == 200 and len(raw) == TenMiB and digest(raw) == ten_clip["sha256"], f"{s} {len(raw)}")
        if ten_clip["size"] != TenMiB:
            fail("size: 10 MiB clip size field", str(ten_clip["size"]))
    else:
        obs(f"10 MiB padded PNG was rejected: {s} {b if b else ''}; 10 MiB exact boundary not exercised with a valid image")
    over = base_png + b"\x00" * (TenMiB + 1 - len(base_png))
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "image", "mime": "image/png", "dataBase64": base64.b64encode(over).decode()}, timeout=120)
    check("size: 10 MiB + 1 bytes image -> 413 too_large", s == 413 and b and b.get("error") == "too_large", f"{s} {b}")

    # 16 MiB request body cap (text of 17 MiB => body ~17 MiB)
    big_text = "b" * (17 * 1024 * 1024)
    s, _, _, b = c.call("POST", "/api/clips", json.dumps({"kind": "text", "text": big_text}).encode(), timeout=120)
    if s == 413 and b and b.get("error") == "too_large":
        ok("size: >16 MiB request body -> 413 too_large JSON")
    elif s == 0:
        # Kestrel rejects with 413 while the client is still uploading; the client can see a
        # connection reset instead of the response. The server log proves the rejection.
        tail = (QA_LOGS / "server.log").read_text(encoding="utf-8", errors="replace")[-4000:]
        check("size: >16 MiB request body rejected by server with 413 (client may see a reset)",
              "rejected: POST /api/clips status=413" in tail, f"status=0 and no 413 in server.log tail")
    else:
        fail("size: >16 MiB request body -> 413 too_large JSON", f"{s} {b}")
    obs(f"oversize body response: status={s} error={(b or {}).get('error') if isinstance(b, dict) else None}")
    # just under 16 MiB but invalid JSON => 400, not 413
    s, _, _, b = c.call("POST", "/api/clips", b'{"kind":"text","text":"' + b"c" * (16 * 1024 * 1024 - 64) + b'"}', timeout=120)
    check("size: <16 MiB body over 100k limit -> 413 too_large (char check, not body cap)", s == 413 and b and b.get("error") == "too_large", f"{s} {b}")

    # ---------------------------------------------------------------- idempotency
    cid = "qa-idem-" + RUN
    t1 = unique("idem-1")
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": t1, "clientId": cid})
    idem_clip = b["clip"] if s == 201 else None
    check("idem: first post with clientId -> 201", s == 201 and idem_clip, f"{s} {b}")
    if idem_clip:
        cur = latest_seq(c)
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": t1, "clientId": cid})
        check("idem: replay -> 200 with same clip/seq; no new clip", s == 200 and b["clip"]["id"] == idem_clip["id"] and b["clip"]["seq"] == idem_clip["seq"] and latest_seq(c) == cur, f"{s} {b}")
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": unique("different payload"), "clientId": cid})
        check("idem: same clientId + different payload still replays original (200)", s == 200 and b["clip"]["id"] == idem_clip["id"], f"{s} {b}")
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": t1, "clientId": cid + "-other"})
        check("idem: different clientId -> 201 new clip", s == 201 and b["clip"]["id"] != idem_clip["id"], f"{s}")
    cid64 = ("q" * (64 - len(RUN)) + RUN)  # exactly 64 chars, unique per run
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": unique("cid64"), "clientId": cid64})
    check("idem: 64-char clientId accepted", s == 201, f"{s} {b}")
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": unique("cid65"), "clientId": "q" * 65})
    check("idem: 65-char clientId -> 400 bad_request", s == 400 and b and b.get("error") == "bad_request", f"{s} {b}")
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": unique("cid-number"), "clientId": 12})
    obs(f"idem: non-string clientId (number) is treated as absent -> {s} (permissive; not a failure)")
    # whitespace clientId is trimmed -> same key as trimmed
    cidw = "qa-ws-" + RUN
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": unique("cid-ws"), "clientId": "  " + cidw + "  "})
    ws_clip = b["clip"] if s == 201 else None
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": unique("cid-ws2"), "clientId": cidw})
    check("idem: clientId is trimmed for matching", ws_clip is not None and s == 200 and b["clip"]["id"] == ws_clip["id"], f"{s}")
    # a failed first request must not poison the key
    cidf = "qa-fail-" + RUN
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": "", "clientId": cidf})
    s2, _, _, b2 = c.call("POST", "/api/clips", {"kind": "text", "text": unique("recovered"), "clientId": cidf})
    check("idem: failed request does not poison the clientId (next valid post -> 201)", s == 400 and s2 == 201, f"{s} {s2}")

    # ---------------------------------------------------------------- long polling
    cur = latest_seq(c)
    t0 = time.monotonic()
    s, _, _, b = c.call("GET", f"/api/clips?wait=5", timeout=20)
    dt = time.monotonic() - t0
    check("longpoll: wait without after returns immediately (200, <1.0s)", s == 200 and dt < 1.0, f"{s} {dt:.2f}s")
    t0 = time.monotonic()
    s, _, _, b = c.call("GET", f"/api/clips?after={cur}&wait=2", timeout=20)
    dt = time.monotonic() - t0
    check("longpoll: empty after=latest waits ~2s then returns empty cursor=after", s == 200 and b["clips"] == [] and b["cursor"] == cur and 1.8 <= dt <= 4.0, f"{s} {dt:.2f}s {b}")
    t0 = time.monotonic()
    s, _, _, b = c.call("GET", f"/api/clips?after=0&wait=2", timeout=20)
    dt = time.monotonic() - t0
    check("longpoll: wait with new content pending returns immediately", s == 200 and len(b["clips"]) > 0 and dt < 1.0, f"{s} {dt:.2f}s")

    # wake on phone POST with 3 concurrent waiters
    cur = latest_seq(c)
    results = []
    lock = threading.Lock()

    def poller(i):
        t = time.monotonic()
        st2, _, _, b2 = c.call("GET", f"/api/clips?after={cur}&wait=15", timeout=25)
        with lock:
            results.append((i, st2, b2, time.monotonic() - t))

    ths = [threading.Thread(target=poller, args=(i,)) for i in range(3)]
    for t in ths:
        t.start()
    time.sleep(0.8)
    tpost = time.monotonic()
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": unique("wake-all-3")})
    wake_seq = b["clip"]["seq"] if s == 201 else -1
    for t in ths:
        t.join(timeout=18)
    woke = [r for r in results if r[1] == 200 and any(x["seq"] == wake_seq for x in r[2]["clips"])]
    lat = max((r[3] for r in woke), default=99)
    check("longpoll: 3 concurrent waiters all wake on one POST (<3s)", len(woke) == 3 and lat < 5.0, f"woke={len(woke)} max={lat:.2f}s results={[(r[0], r[1], len(r[2]['clips']) if isinstance(r[2], dict) else None, round(r[3], 2)) for r in results]}")
    # wake on a PC clipboard copy (WinForms/OLE SetText; wait for a quiet window first because the
    # clipboard is shared with other LanClip instances / agents on this desktop)
    woken_ok = False
    for attempt in range(2):
        time.sleep(2.4)  # let the 2 s programmatic-write guard after the POST above expire
        cur = latest_seq(c)
        for _ in range(6):
            time.sleep(0.6)
            nxt = latest_seq(c)
            if nxt == cur:
                break
            cur = nxt
        after_val = cur
        res = {}

        def poller2(after_val=after_val):
            t = time.monotonic()
            res["v"] = c.call("GET", f"/api/clips?after={after_val}&wait=15", timeout=25) + (time.monotonic() - t,)

        th = threading.Thread(target=poller2)
        th.start()
        time.sleep(0.5)
        pc_text = unique(f"pc-wake-{attempt}")
        ps_set_text(pc_text)
        th.join(timeout=18)
        v = res.get("v")
        if v is not None and v[0] == 200 and any(x.get("text") == pc_text and x["source"] == "pc" for x in v[3]["clips"]) and v[4] < 6.0:
            woken_ok = True
            cur = next(x["seq"] for x in v[3]["clips"] if x.get("text") == pc_text)
            break
        obs(f"pc-wake attempt {attempt}: poll returned {v[0] if v else None} in "
            f"{round(v[4], 2) if v else None}s with {len(v[3]['clips']) if v else 0} clips; "
            f"other clipboard writer or missed capture — retrying")
    check("longpoll: wakes on a PC clipboard copy (source=pc)", woken_ok, "no PC copy wake observed in a quiet window")
    cur = latest_seq(c)
    time.sleep(2.4)  # let the 2s programmatic-write guard expire (see echo-race test)
    # wait with after > latest: documented behavior observation
    t0 = time.monotonic()
    s, _, _, b = c.call("GET", f"/api/clips?after={cur + 1000}&wait=1", timeout=20)
    dt = time.monotonic() - t0
    obs(f"longpoll with after=latest+1000&wait=1: {dt:.2f}s, cursor={b.get('cursor') if b else None}, latestSeq={b.get('latestSeq') if b else None}")

    # cancellation: raw socket long poll, close it; server must stay healthy and log the cancel
    cur = latest_seq(c)
    raw_req = (f"GET /api/clips?after={cur}&wait=20 HTTP/1.1\r\nHost: 127.0.0.1\r\n"
               f"Authorization: Bearer {token}\r\nConnection: close\r\n\r\n").encode()
    sock = socket.create_connection(("127.0.0.1", 18766), timeout=5)
    sock.sendall(raw_req)
    time.sleep(0.8)
    sock.close()
    time.sleep(0.8)
    s, _, _, b = c.call("GET", "/api/info")
    check("longpoll: client abort is handled; server stays healthy", s == 200, f"{s}")
    try:
        log = (QA_LOGS / "server.log").read_text(encoding="utf-8", errors="replace")
        check("longpoll: cancelled request logged without stack trace", "cancelled by client" in log, "no 'cancelled by client' in server.log")
    except Exception as e:
        obs("could not read QA server.log: " + str(e))

    # ---------------------------------------------------------------- HTTP methods/routes/headers
    for name, method, path, exp_s, exp_e in [
        ("unknown /api route", "GET", "/api/nope", 404, "not_found"),
        ("unknown root route", "GET", "/nope", 404, "not_found"),
        ("wrong method POST /api/ping", "POST", "/api/ping", 405, "method_not_allowed"),
        ("wrong method PUT /api/clips", "PUT", "/api/clips", 405, "method_not_allowed"),
        ("wrong method DELETE /api/clips", "DELETE", "/api/clips", 405, "method_not_allowed"),
        ("wrong method GET /api/pair", "GET", "/api/pair", 405, "method_not_allowed"),
        ("wrong method POST /api/info", "POST", "/api/info", 405, "method_not_allowed"),
    ]:
        s, h, _, b = c.call(method, path, None if method == "GET" else {"x": 1})
        check(f"routes: {name} -> {exp_s} {exp_e}", s == exp_s and isinstance(b, dict) and b.get("error") == exp_e, f"{s} {str(b)[:120]}")
    s, h, _, b = c.call("OPTIONS", "/api/clips", headers={"Origin": "http://evil.example", "Access-Control-Request-Method": "GET"})
    check("cors: OPTIONS preflight is not granted (no Access-Control-Allow-Origin)", "access-control-allow-origin" not in h, f"{s} {dict((k, v) for k, v in h.items() if 'access-control' in k)}")
    s, h, _, b = anon.call("GET", "/api/ping", headers={"Origin": "http://evil.example"})
    check("cors: no Access-Control-Allow-Origin on normal response", "access-control-allow-origin" not in h)
    s, h, _, b = c.call("GET", "/api/clips?limit=1")
    check("headers: JSON content-type utf-8", "application/json" in h.get("content-type", "") and "utf-8" in h.get("content-type", "").lower(), h.get("content-type"))
    check("headers: no Server header", "server" not in h, str(h.get("server")))
    # path tricks: double slash, dot segments, case, trailing slash, HEAD
    for name, path in [("trailing slash /api/ping/", "/api/ping/"), ("case /api/PING", "/api/PING"),
                       ("double slash //api/ping", "//api/ping"), ("dot /api/./ping", "/api/./ping")]:
        s, _, raw, b = anon.call("GET", path, token=None, raw=True)
        obs(f"route {name}: status={s} body={(raw[:80])!r}")
    s, h, raw, _ = _do_head(anon)
    obs(f"HEAD /api/ping -> status={s}, body bytes={len(raw)}, allow={h.get('allow')}")
    s, h, _, b = c.call("DELETE", f"/api/media/{img_clip['id'] if img_clip else 'c_0000000000000000'}")
    check("routes: DELETE /api/media/{id} -> 405", s == 405 and b and b.get("error") == "method_not_allowed", f"{s} {b}")
    s, _, raw, _ = c.call("GET", "/api/clips?limit=1", raw=True)
    check("protocol: no prettified/unsafe JSON quirks (valid UTF-8 JSON)", isinstance(json.loads(raw), dict))

    run_clipboard_suite(c)

    # ---------------------------------------------------------------- log hygiene
    secrets = {"token": token, "old_pair_code": ""}
    try:
        oldcode = DEFAULT_CODE_FILE.read_text(encoding="utf-8").strip() if DEFAULT_CODE_FILE.exists() else ""
        if oldcode:
            secrets["old_pair_code"] = oldcode
    except Exception:
        pass
    try:
        nc = (ROOT / "tests" / "qa_newcode.txt").read_text(encoding="utf-8").strip()
        if nc:
            secrets["new_pair_code"] = nc
    except Exception:
        pass
    if st.get("token2"):
        secrets["token2"] = st["token2"]
    sentinel = "[QA " + RUN + "]"
    hits = []
    tot = 0
    try:
        for f in sorted(QA_LOGS.glob("*.log*")):
            data = f.read_text(encoding="utf-8", errors="replace")
            tot += len(data)
            for label, sec in secrets.items():
                if sec and sec in data:
                    hits.append(f"{f.name}: {label}")
            if sentinel in data:
                hits.append(f"{f.name}: clipboard text sentinel")
            if "dataBase64" in data:
                hits.append(f"{f.name}: dataBase64")
            if re.search(r"Bearer\s+[A-Za-z0-9]{20,}", data):
                hits.append(f"{f.name}: Bearer value")
    except Exception as e:
        obs("log scan error: " + str(e))
    check(f"logs: no token / pairing code / clipboard text / image data in logs ({tot} bytes scanned)", not hits, str(hits))
    try:
        for f in sorted(QA_LOGS.glob("*.log")):
            first = f.read_text(encoding="utf-8", errors="replace").splitlines()[:1]
            if first:
                check(f"logs: {f.name} starts with timestamp [LEVEL]", bool(re.match(r"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3} \[(INFO|WARN|ERROR)\] ", first[0])), first[0][:80])
    except Exception as e:
        obs("log format read error: " + str(e))

    # ---------------------------------------------------------------- device/state files
    try:
        dev = json.loads((QA_DATA / "devices.json").read_text(encoding="utf-8"))
        raw = (QA_DATA / "devices.json").read_text(encoding="utf-8")
        check("storage: devices.json stores tokenHash (sha256) and no plaintext token",
              isinstance(dev, list) and len(dev) >= 1 and all(re.fullmatch(r"[0-9a-f]{64}", d.get("tokenHash", "")) for d in dev)
              and token not in raw and all("token" not in d or d.get("token") in (None, "") for d in dev), str([list(d.keys()) for d in dev])[:200])
        check("storage: tokenHash == sha256(token) for current device", any(d.get("tokenHash") == hashlib.sha256(token.encode()).hexdigest() for d in dev))
    except Exception as e:
        fail("storage: devices.json inspectable", str(e))

    print("\n" + "=" * 60)
    print(f"RUN {RUN}: {len(PASS)} passed, {len(FAIL)} failed, {len(OBS)} notes")
    if FAIL:
        print("FAILURES:")
        for n, d in FAIL:
            print("  -", n, "|", d)
    return not FAIL


def _do_head(client: Client):
    req = urllib.request.Request(client.base + "/api/ping", method="HEAD")
    try:
        with client.opener.open(req, timeout=15) as r:
            return r.status, {k.lower(): v for k, v in r.headers.items()}, r.read(), None
    except urllib.error.HTTPError as e:
        return e.code, {k.lower(): v for k, v in e.headers.items()}, e.read(), None
    except Exception as e:
        return 0, {"x-exception": type(e).__name__}, b"", None


def main() -> int:
    global RUN
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass
    ap = argparse.ArgumentParser()
    ap.add_argument("phase", nargs="?", default="all", choices=["pair", "main", "pair2", "clipboard", "all"])
    ap.add_argument("--base-url", default="http://127.0.0.1:18766")
    ap.add_argument("--lan-url", default="http://192.168.137.1:18766")
    ap.add_argument("--pair-code-file", default=str(DEFAULT_CODE_FILE))
    ap.add_argument("--run", default=RUN)
    args = ap.parse_args()
    RUN = args.run
    st = state_load()
    if args.phase in ("pair", "all"):
        if load_token(st) is not None:
            print("NOTE  token already present and valid; skipping pairing phase (use pair2 to test the new code)")
        else:
            if not phase_pair(args, st):
                print("PAIR PHASE FAILED")
                return 1
    if args.phase in ("pair2",):
        if not phase_pair2(args, st):
            return 1
    if args.phase == "clipboard":
        token = load_token(st)
        if token is None:
            fail("clipboard: stored token valid", "run `pair` phase first")
            return 1
        c = Client(st.get("base", args.base_url), token)
        run_clipboard_suite(c)
        print(f"\nRESULT phase=clipboard passed={len(PASS)} failed={len(FAIL)}")
        return 0 if not FAIL else 1
    ok_all = True
    if args.phase in ("main", "all"):
        ok_all = phase_main(args, st)
    print(f"\nRESULT phase={args.phase} passed={len(PASS)} failed={len(FAIL)}")
    return 0 if (ok_all and not FAIL) else 1


if __name__ == "__main__":
    sys.exit(main())
