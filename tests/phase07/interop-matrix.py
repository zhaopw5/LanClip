#!/usr/bin/env python3
"""Phase 07-F — protocol-level interop matrix runner (Windows instance x simulated Android role).

NO Android device/emulator exists on this machine, so this script exercises the *Android role* at
the wire-protocol level only.  It does NOT replace a real Android client for UI/navigation/foreground
/rotation/share/paste checks; those stay 未验证 until a device/emulator is available.

It talks to an ALREADY RUNNING isolated Windows instance (old baseline or new build) and uses only
v1 endpoints.  It can read a pairing code from a file or reuse a token file; tokens are never printed.

Usage:
  python tests/phase07/interop-matrix.py --label old-old --windows old --android-role old \
      --base-url http://127.0.0.1:PORT --pair-code-file .tmp/phase07/run/ROLE/paircode.txt \
      --out .tmp/phase07/logs/interop-old-old.json
  # or: --token-file <file with 64-hex token>
Options: --check-clipboard (reads back Windows clipboard text; writes happen anyway because POST
/api/clips writes the clipboard) ; --no-clipboard-restore.
The caller must snapshot/restore the system clipboard around the run (stress/interop write it).
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import io
import json
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(ROOT / "tests"))
import qa_protocol as q  # reuse Client + clipboard helpers from the earlier QA suite

PASS, FAIL, NOTES = [], [], []


def ok(n, _d=""):
    PASS.append(n); print(f"PASS  {n}")


def fail(n, d=""):
    FAIL.append((n, d)); print(f"FAIL  {n}  {d}")


def note(s):
    NOTES.append(s); print(f"NOTE  {s}")


def check(n, c, d=""):
    (ok if c else fail)(n, d)
    return c


def make_png(w=48, h=32):
    from PIL import Image
    img = Image.new("RGB", (w, h), (36, 86, 150))
    b = io.BytesIO(); img.save(b, format="PNG"); return b.getvalue()


def main() -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass
    ap = argparse.ArgumentParser()
    ap.add_argument("--label", required=True, help="e.g. old-old / new-old / old-new / new-new")
    ap.add_argument("--windows", choices=["old", "new"], required=True)
    ap.add_argument("--android-role", choices=["old", "new"], required=True)
    ap.add_argument("--base-url", required=True)
    ap.add_argument("--pair-code-file")
    ap.add_argument("--token-file")
    ap.add_argument("--out")
    ap.add_argument("--check-clipboard", action="store_true")
    ap.add_argument("--no-clipboard-restore", action="store_true")
    args = ap.parse_args()
    tag = "QA-07F-" + args.label + "-" + "".join(__import__("random").choice("abcdefghjkmnpqrstuvwxyz23456789") for _ in range(6))
    base = args.base_url.rstrip("/")
    token = ""
    if args.token_file and Path(args.token_file).exists():
        token = Path(args.token_file).read_text(encoding="utf-8").strip()
    c = q.Client(base, token or None)
    started = time.time()
    clip_before = None
    try:
        if not token:
            if not args.pair_code_file or not Path(args.pair_code_file).exists():
                fail("need --pair-code-file or --token-file"); raise SystemExit(1)
            code = Path(args.pair_code_file).read_text(encoding="utf-8").strip()
            s, _, _, b = c.call("POST", "/api/pair", {"code": code, "deviceName": f"QA-07F-{args.label}-Phone", "platform": "android"}, token=None)
            if not check("pair with on-screen code -> 200", s == 200 and b and b.get("ok"), f"{s} {b}"):
                raise SystemExit(1)
            token = b["token"]; c.token = token
            note("paired a synthetic device via pair code (code/token not printed)")
        if not args.no_clipboard_restore:
            try:
                clip_before = q.clipboard_get_text()
                note(f"clipboard snapshot text length={len(clip_before)} (not printed)")
            except Exception as e:
                note("clipboard snapshot failed: " + str(e))

        # 1. ping (old/new clients both check protocol == 1; unknown fields ignored)
        s, _, _, b = c.call("GET", "/api/ping", token=None)
        check("ping -> protocol 1, app LanClip", s == 200 and b and b.get("protocol") == 1 and b.get("app") == "LanClip", f"{s} {b}")
        note(f"ping version={b.get('version') if b else None} serverName={b.get('serverName') if b else None}")
        # 2. info
        s, _, _, info = c.call("GET", "/api/info")
        check("info with token -> 200 + protocol 1 + latestSeq int", s == 200 and info.get("protocol") == 1 and isinstance(info.get("latestSeq"), int), f"{s} {info}")
        caps = info.get("capabilities") if isinstance(info, dict) else None
        note(f"info capabilities={caps!r} securePort={info.get('securePort') if isinstance(info, dict) else None} (phase-07 expectation: absent / no file capability)")
        base_seq = info["latestSeq"]
        # 3. text zh + emoji + newline
        txt = f"{tag} 中文 😀 emoji\n第二行"
        u16 = len(txt.encode("utf-16-le")) // 2
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": txt, "clientId": tag + "-text"})
        clip = (b or {}).get("clip") or {}
        check("POST text (zh+emoji+newline) -> 201 fields", s == 201 and clip.get("text") == txt and clip.get("chars") == u16 and clip.get("size") == len(txt.encode("utf-8")) and clip.get("sha256") == hashlib.sha256(txt.encode()).hexdigest() and clip.get("source") == "phone", f"{s} {b}")
        seq1 = clip.get("seq", -1)
        if args.check_clipboard:
            time.sleep(0.5)
            got = q.clipboard_get_text()
            check("Windows clipboard holds the phone text", got.replace("\r\n", "\n") == txt.replace("\r\n", "\n"))
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": txt, "clientId": tag + "-text"})
        check("same clientId replay -> 200 original clip", s == 200 and b.get("clip", {}).get("id") == clip.get("id"), f"{s}")
        # 4. image + media
        png = make_png()
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "image", "mime": "image/png", "dataBase64": base64.b64encode(png).decode(), "clientId": tag + "-img"})
        img = (b or {}).get("clip") or {}
        check("POST image -> 201 48x32 sha match", s == 201 and img.get("width") == 48 and img.get("height") == 32 and img.get("sha256") == hashlib.sha256(png).hexdigest(), f"{s} {b}")
        s, _, raw, _ = c.call("GET", f"/api/media/{img.get('id')}")
        check("media download exact bytes", s == 200 and raw == png, f"{s} {len(raw) if raw else raw}")
        # 5. long poll wake
        cur = img.get("seq", seq1)
        res = {}
        def poll():
            res["v"] = c.call("GET", f"/api/clips?after={cur}&wait=15", timeout=30) + (time.monotonic(),)
        th = threading.Thread(target=poll); th.start(); time.sleep(0.8)
        t0 = time.monotonic()
        wake = f"{tag} long-poll wake"
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": wake})
        th.join(timeout=20)
        v = res.get("v")
        elapsed = (v[4] - t0) if v else 99
        check("long poll wakes on new clip (after=cursor&wait=15)", v is not None and v[0] == 200 and any(x.get("seq") == b.get("clip", {}).get("seq") for x in v[3].get("clips", [])) and elapsed < 6, f"elapsed={elapsed:.2f} status={v[0] if v else None}")
        last = b.get("clip", {}).get("seq", cur)
        # 6. no echo after phone writes (2.6s)
        time.sleep(2.6)
        s, _, _, after = c.call("GET", f"/api/clips?after={last}&limit=100")
        check("no pc echo clips after phone text/image (2.6s)", s == 200 and after.get("clips") == [], f"{[x.get('source') for x in (after or {}).get('clips', [])]}")
        # 7. history read from the seq that was the latest when this interop run started
        #    (after=0&limit=100 only returns the oldest 100 when >100 clips exist; paginate instead)
        s, _, _, h = c.call("GET", f"/api/clips?after={base_seq}&limit=100")
        seqs = [x.get("seq") for x in h.get("clips", [])]
        check("history read after=baseSeq ascending & contains our clips", s == 200 and seqs == sorted(seqs) and seq1 in seqs and img.get("seq") in seqs, f"{seqs[:5]}..{seqs[-3:] if seqs else []}")
        result = {"label": args.label, "windows": args.windows, "androidRole": args.android_role, "protocolLevelOnly": True,
                  "note": "Android role is a simulated protocol client; no real Android device/emulator exists. Not a real two-device interop conclusion.",
                  "baseUrl": base, "tag": tag, "startedAt": started, "durationSec": round(time.time() - started, 1),
                  "passed": PASS, "failed": FAIL, "notes": NOTES, "baseSeq": base_seq}
    finally:
        if clip_before is not None and not args.no_clipboard_restore:
            try:
                q.set_clipboard_text(clip_before)
                back = q.clipboard_get_text()
                note(f"clipboard restored (readback ok={back == clip_before})")
            except Exception as e:
                note("CLIPBOARD RESTORE FAILED: " + str(e))
        if args.out:
            out = Path(args.out); out.parent.mkdir(parents=True, exist_ok=True)
            try:
                out.write_text(json.dumps(locals().get("result", {"label": args.label, "passed": PASS, "failed": FAIL, "notes": NOTES}), ensure_ascii=False, indent=2), encoding="utf-8")
            except Exception as e:
                print("could not write --out:", e)
    print(f"\nRESULT {args.label}: passed={len(PASS)} failed={len(FAIL)} notes={len(NOTES)}")
    for n, d in FAIL:
        print("  FAIL -", n, "|", d)
    return 0 if not FAIL else 1


if __name__ == "__main__":
    raise SystemExit(main())
