#!/usr/bin/env python3
"""Phase 07-F — protocol-level stress runner for an isolated LanClip Windows instance.

Runs the server-side parts of the 07-F stress scenarios:
  * page round-trips (ping/info/clips)          --pages N      (default 100)
  * continuous text sync (zh/emoji/long-ish)     --texts N      (default 100)
  * disconnect/recover via closed long polls     --reconnect N  (default 10)
It samples the Windows process working set / private bytes / thread count before & after (--pid).

It does NOT cover UI-only scenarios (navigation switching, tray hide/restore 30, launch/exit 10,
Android foreground 20) — those need the new build/scripts or a real Android device; see
tests/phase07/README.md and docs/roadmap/07-regression-matrix.md §5.

Writes text clips via POST /api/clips, which makes the server write the Windows clipboard; the script
snapshots the clipboard TEXT first and restores it in finally (if it was text; otherwise restore is
skipped and reported).  Never prints text bodies beyond synthetic lengths/hashes; never prints token.

Usage:
  python tests/phase07/stress-protocol.py --base-url http://127.0.0.1:PORT --token-file TOKENFILE \
      --pid <LanClip pid> --out .tmp/phase07/logs/stress-<label>.json
"""
from __future__ import annotations

import argparse
import hashlib
import json
import random
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(ROOT / "tests"))
import qa_protocol as q  # Client + clipboard helpers


def ps_sample(pid: int):
    if not pid:
        return None
    cmd = ("$p=Get-Process -Id %d -ErrorAction SilentlyContinue; if($p){ '{0}|{1}|{2}|{3}' -f $p.WorkingSet64,$p.PrivateMemorySize64,$p.Threads.Count,$p.HandleCount } else { 'gone' }" % pid)
    try:
        r = subprocess.run(["powershell.exe", "-NoProfile", "-Command", cmd], capture_output=True, timeout=15)
        out = r.stdout.decode("utf-8", "replace").strip()
        if out and out != "gone":
            a = out.split("|")
            return {"workingSetBytes": int(a[0]), "privateBytes": int(a[1]), "threads": int(a[2]), "handles": int(a[3])}
        return {"gone": True} if out == "gone" else None
    except Exception:
        return None


def main() -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass
    ap = argparse.ArgumentParser()
    ap.add_argument("--base-url", required=True)
    ap.add_argument("--token-file")
    ap.add_argument("--pid", type=int, default=0)
    ap.add_argument("--pages", type=int, default=100)
    ap.add_argument("--texts", type=int, default=100)
    ap.add_argument("--reconnect", type=int, default=10)
    ap.add_argument("--label", default="stress")
    ap.add_argument("--out")
    ap.add_argument("--no-clipboard-restore", action="store_true")
    args = ap.parse_args()
    base = args.base_url.rstrip("/")
    token = Path(args.token_file).read_text(encoding="utf-8").strip() if args.token_file else ""
    if not token:
        print("--token-file required"); return 2
    c = q.Client(base, token)
    tag = "QA-07F-STRESS-" + "".join(random.choice("abcdefghjkmnpqrstuvwxyz23456789") for _ in range(6))
    res = {"label": args.label, "baseUrl": base, "startedAt": time.time(), "requested": {"pages": args.pages, "texts": args.texts, "reconnect": args.reconnect}, "scenarios": {}, "errors": []}
    clip_before = None; clip_ok = None
    try:
        if not args.no_clipboard_restore:
            try:
                clip_before = q.clipboard_get_text()
                print(f"NOTE  clipboard text snapshot length={len(clip_before)} (not printed)")
            except Exception as e:
                print("NOTE  clipboard snapshot failed:", e)
        res["processBefore"] = ps_sample(args.pid)

        # ---- scenario 1: page round trips (ping + info + clips latest) ----
        t0 = time.monotonic(); fails = 0
        for i in range(args.pages):
            s1, _, _, b1 = c.call("GET", "/api/ping", token=None)
            s2, _, _, b2 = c.call("GET", "/api/info")
            s3, _, _, b3 = c.call("GET", "/api/clips?limit=50")
            if not (s1 == 200 and s2 == 200 and s3 == 200 and b1 and b2 and b3 and "clips" in b3):
                fails += 1; res["errors"].append({"scenario": "pages", "i": i, "status": [s1, s2, s3]})
        res["scenarios"]["pages"] = {"attempted": args.pages, "failed": fails, "elapsedSec": round(time.monotonic() - t0, 2)}
        print(f"PAGES attempted={args.pages} failed={fails} elapsed={res['scenarios']['pages']['elapsedSec']}s")

        # ---- scenario 2: continuous text sync ----
        s, _, _, info = c.call("GET", "/api/info")
        start_seq = info.get("latestSeq", 0)
        seqs = []; t0 = time.monotonic(); fails = 0
        for i in range(args.texts):
            if i % 10 == 0:
                txt = f"{tag} 中文 🙂 第{i}条 " + "长文本" * 40
            elif i % 3 == 0:
                txt = f"{tag} emoji 😀😃😄 #{i}"
            else:
                txt = f"{tag} text #{i}"
            s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": txt, "clientId": f"{tag}-t{i}"})
            if s == 201 and b and b.get("clip"):
                seqs.append(b["clip"]["seq"])
            else:
                fails += 1; res["errors"].append({"scenario": "texts", "i": i, "status": s})
            if i % 20 == 0:
                time.sleep(0.02)
        text_elapsed = time.monotonic() - t0
        # read back all with after pages (limit max 100)
        got = []; after = start_seq
        read_ok = True
        for _ in range(20):
            s, _, _, b = c.call("GET", f"/api/clips?after={after}&limit=100")
            if s != 200:
                read_ok = False; break
            cl = b.get("clips", [])
            if not cl:
                break
            got += cl; after = cl[-1]["seq"]
            if after >= (seqs[-1] if seqs else start_seq):
                break
        got_seqs = [x["seq"] for x in got]
        ordered = got_seqs == sorted(got_seqs)
        no_dup = len(got_seqs) == len(set(got_seqs))
        expected = list(range(start_seq + 1, start_seq + 1 + args.texts)) if args.texts else []
        contiguous = seqs == expected
        no_echo = all(x.get("source") == "phone" for x in got)
        res["scenarios"]["texts"] = {"attempted": args.texts, "failed": fails, "createdSeqs": len(seqs), "firstSeq": seqs[0] if seqs else None,
                                     "lastSeq": seqs[-1] if seqs else None, "seqContiguousExpected": contiguous, "readBackCount": len(got_seqs),
                                     "ordered": ordered, "noDuplicates": no_dup, "noPcEcho": no_echo, "elapsedSec": round(text_elapsed, 2)}
        print(f"TEXTS attempted={args.texts} failed={fails} seqs={len(seqs)} contiguous={contiguous} readback={len(got_seqs)} ordered={ordered} nodup={no_dup} noecho={no_echo} elapsed={text_elapsed:.2f}s")

        # ---- scenario 3: disconnect/recover (close an in-flight long poll, then verify health) ----
        t0 = time.monotonic(); okn = 0
        cur = (seqs[-1] if seqs else start_seq)
        hostport = base.replace("http://", "").split("/")[0]
        host, port = hostport.rsplit(":", 1)
        for i in range(args.reconnect):
            try:
                s = socket.create_connection((host, int(port)), timeout=5)
                req = (f"GET /api/clips?after={cur}&wait=15 HTTP/1.1\r\nHost: {host}\r\nAuthorization: Bearer {token}\r\nConnection: close\r\n\r\n").encode()
                s.sendall(req); time.sleep(0.35); s.close()
                time.sleep(0.25)
                s2, _, _, b2 = c.call("GET", f"/api/clips?after={cur}&limit=10")
                if s2 == 200 and b2.get("clips") == []:
                    okn += 1
                else:
                    res["errors"].append({"scenario": "reconnect", "i": i, "status": s2})
            except Exception as e:
                res["errors"].append({"scenario": "reconnect", "i": i, "error": type(e).__name__ + ": " + str(e)[:100]})
        res["scenarios"]["reconnect"] = {"attempted": args.reconnect, "recovered": okn, "elapsedSec": round(time.monotonic() - t0, 2)}
        print(f"RECONNECT attempted={args.reconnect} recovered={okn} elapsed={res['scenarios']['reconnect']['elapsedSec']}s")

        # final health + no echo check
        time.sleep(2.6)
        s, _, _, b = c.call("GET", f"/api/clips?after={cur}&limit=100")
        echo = [x for x in (b or {}).get("clips", []) if x.get("source") == "pc"]
        res["final"] = {"pingStatus": c.call("GET", "/api/ping", token=None)[0], "latestSeq": (c.call("GET", "/api/info")[3] or {}).get("latestSeq"),
                        "echoAfterLastPhoneClip": len(echo), "historyCount": len((c.call("GET", "/api/clips?limit=100")[3] or {}).get("clips", []))}
        res["processAfter"] = ps_sample(args.pid)
    finally:
        res["durationSec"] = round(time.time() - res["startedAt"], 2)
        if clip_before is not None and not args.no_clipboard_restore:
            try:
                q.set_clipboard_text(clip_before)
                clip_ok = (q.clipboard_get_text() == clip_before)
                print(f"NOTE  clipboard restored (readback ok={clip_ok})")
            except Exception as e:
                print("NOTE  CLIPBOARD RESTORE FAILED:", e); res["errors"].append({"scenario": "clipboard-restore", "error": str(e)[:120]})
        res["clipboardRestored"] = clip_ok
        if args.out:
            out = Path(args.out); out.parent.mkdir(parents=True, exist_ok=True); out.write_text(json.dumps(res, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"\nRESULT {args.label}: pages={res['scenarios'].get('pages')} texts={res['scenarios'].get('texts')} reconnect={res['scenarios'].get('reconnect')} errors={len(res['errors'])}")
    # success criteria: no errors and all requested counts recovered
    ok = (not res["errors"]) and res["scenarios"].get("pages", {}).get("failed", 1) == 0 and res["scenarios"].get("reconnect", {}).get("recovered", -1) == args.reconnect
    if "texts" in res["scenarios"]:
        t = res["scenarios"]["texts"]; ok = ok and t["failed"] == 0 and t["seqContiguousExpected"] and t["noDuplicates"] and t["noPcEcho"] and t["ordered"]
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
