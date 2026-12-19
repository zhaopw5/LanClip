#!/usr/bin/env python3
"""Phase 07-F / R1-1 — protocol-level stress runner for an isolated LanClip Windows instance.

DEFAULT SAFE MODE: this script does NOT touch the OS clipboard and does NOT send any request.
`POST /api/clips` makes the Windows server write the system clipboard, so this scenario may only run:
  * in an attested independent test session / VM: LANCLIP_CLIPBOARD_ISOLATION=independent-session
    + LANCLIP_CLIPBOARD_VM=1, OR
  * against a new build whose OS-clipboard suppression seam (LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1)
    is implemented and verified — NOT yet available; that path is reported as SKIP for now.
Without one of those, the script prints `SKIP ...` + a CLIPBOARD_GUARD line and exits 0 before any
network request.  No snapshot of the clipboard is read/saved; nothing is restored.

Scenarios (renamed: "pages" was misleading — it only polled HTTP endpoints, never navigated the UI):
  * protocol-poll / read-loop : ping + info + clips poll round-trips   --protocol-polls N (default 100)
  * continuous text sync       : POST /api/clips (zh / emoji / longer)  --texts N (default 100)
  * disconnect/recover         : close an in-flight long poll, check health --reconnect N (default 10)
Samples the Windows process working set / private bytes / threads / handles (--pid) where available.

UI-only scenarios (real 100 page switches, tray hide/restore 30, launch/exit 10, Android foreground
20) are NOT covered here; see tests/phase07/README.md and docs/roadmap/07-regression-matrix.md.

Usage (isolated session/VM only):
  python tests/phase07/stress-protocol.py --base-url http://127.0.0.1:PORT --token-file TOKENFILE \
      --pid <LanClip pid> --protocol-polls 100 --texts 100 --reconnect 10 --out <json>
Default invocation (safe): prints SKIP, sends nothing, touches no clipboard.
"""
from __future__ import annotations

import argparse
import json
import random
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(ROOT / "tests"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import qa_protocol as q  # HTTP client only; no clipboard function is called by this script
import clipboard_gateway as cg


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
    ap.add_argument("--base-url")
    ap.add_argument("--token-file")
    ap.add_argument("--pid", type=int, default=0)
    ap.add_argument("--protocol-polls", type=int, default=100, help="HTTP protocol poll round-trips (NOT UI navigation)")
    ap.add_argument("--pages", type=int, default=None, help="DEPRECATED alias of --protocol-polls (kept for old logs only)")
    ap.add_argument("--texts", type=int, default=100)
    ap.add_argument("--reconnect", type=int, default=10)
    ap.add_argument("--label", default="stress")
    ap.add_argument("--out")
    ap.add_argument("--seam-mode", action="store_true", help="R1-5 new-build safe mode: server runs with LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1; requires --data-dir and env LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1")
    ap.add_argument("--data-dir", help="data dir of the NEW build instance (to verify seam log evidence; read-only)")
    args = ap.parse_args()
    gateway = cg.SystemClipboardGateway()
    polls = args.protocol_polls
    if args.pages is not None:
        print("NOTE  --pages is a deprecated alias for --protocol-polls (protocol polling only; it does not navigate any UI page)")
        polls = args.pages

    # ---- R1-1 default safe gate: before touching the network or any clipboard API ----
    # R1-5 seam mode: new build runs with LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1 (no OS clipboard in the
    # child); this test process itself still makes zero OS clipboard calls (gateway stays default-deny).
    seam_mode = bool(args.seam_mode and cg.seam_requested() and args.data_dir)
    seam_ok, seam_detail = (cg.verify_seam_evidence(args.data_dir) if seam_mode else (False, "seam mode not requested"))
    if not cg.isolated_session_attested() and not (seam_mode and seam_ok):
        reason = ("default safe mode: POST /api/clips would make the Windows server write the OS clipboard; "
                  "this scenario runs only in an attested independent test session/VM "
                  "(LANCLIP_CLIPBOARD_ISOLATION=independent-session + LANCLIP_CLIPBOARD_VM=1) or with the "
                  "new-build OS-clipboard suppression seam (LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1, not yet "
                  "integrated/verified). No request was sent; no OS clipboard access; no snapshot.")
        if args.seam_mode:
            reason = ("--seam-mode requested but seam evidence is not satisfied: env=" + str(cg.seam_requested())
                      + ", data_dir=" + str(args.data_dir) + ", check=" + seam_detail + ". No request was sent; no OS clipboard access.")
        print(f"SKIP stress-protocol.py : {reason}")
        print(gateway.line())
        if args.out:
            try:
                out = Path(args.out); out.parent.mkdir(parents=True, exist_ok=True)
                out.write_text(json.dumps({"label": args.label, "entry": "stress-protocol.py", "status": "SKIP", "reason": reason,
                                           "guard": gateway.counters.__dict__, "guardLine": gateway.line()}, indent=2), encoding="utf-8")
            except Exception as e:
                print("could not write --out:", e)
        return 0

    if not args.base_url or not args.token_file:
        print("--base-url and --token-file are required in an isolated session"); return 2
    base = args.base_url.rstrip("/")
    token = Path(args.token_file).read_text(encoding="utf-8").strip()
    if not token:
        print("empty token file"); return 2
    c = q.Client(base, token)
    tag = "QA-07F-STRESS-" + "".join(random.choice("abcdefghjkmnpqrstuvwxyz23456789") for _ in range(6))
    res = {"label": args.label, "baseUrl": base, "startedAt": time.time(),
           "requested": {"protocol_polls": polls, "texts": args.texts, "reconnect": args.reconnect},
           "scenarios": {}, "errors": [], "clipboardGuard": gateway.line()}
    if seam_mode:
        res["seamEvidenceBefore"] = seam_detail
        print(f"SEAM_MODE new-build OS clipboard suppressed: {seam_detail}; test process OS clipboard calls=0")
    print(gateway.line())
    try:
        res["processBefore"] = ps_sample(args.pid)

        # ---- scenario 1: protocol-poll / read-loop (HTTP only, NOT UI page navigation) ----
        t0 = time.monotonic(); fails = 0
        for i in range(polls):
            s1, _, _, b1 = c.call("GET", "/api/ping", token=None)
            s2, _, _, b2 = c.call("GET", "/api/info")
            s3, _, _, b3 = c.call("GET", "/api/clips?limit=50")
            if not (s1 == 200 and s2 == 200 and s3 == 200 and b1 and b2 and b3 and "clips" in b3):
                fails += 1; res["errors"].append({"scenario": "protocol_poll", "i": i, "status": [s1, s2, s3]})
        res["scenarios"]["protocol_poll"] = {"attempted": polls, "failed": fails, "elapsedSec": round(time.monotonic() - t0, 2)}
        print(f"PROTOCOL-POLL attempted={polls} failed={fails} elapsed={res['scenarios']['protocol_poll']['elapsedSec']}s (HTTP reads only; not page navigation)")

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
        got = []; after = start_seq
        for _ in range(20):
            s, _, _, b = c.call("GET", f"/api/clips?after={after}&limit=100")
            if s != 200:
                break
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

        # ---- scenario 3: disconnect/recover ----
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

        time.sleep(2.6)
        s, _, _, b = c.call("GET", f"/api/clips?after={cur}&limit=100")
        echo = [x for x in (b or {}).get("clips", []) if x.get("source") == "pc"]
        res["final"] = {"pingStatus": c.call("GET", "/api/ping", token=None)[0], "latestSeq": (c.call("GET", "/api/info")[3] or {}).get("latestSeq"),
                        "echoAfterLastPhoneClip": len(echo), "historyCount": len((c.call("GET", "/api/clips?limit=100")[3] or {}).get("clips", []))}
        res["processAfter"] = ps_sample(args.pid)
        if seam_mode:
            s_ok, s_detail = cg.verify_seam_evidence(args.data_dir, require_remote_apply=True)
            res["seamEvidenceAfter"] = s_detail
            print(f"SEAM_EVIDENCE_AFTER: ok={s_ok} {s_detail}")
            if not s_ok:
                res["errors"].append({"scenario": "seam-evidence-after", "error": s_detail})
    finally:
        res["durationSec"] = round(time.time() - res["startedAt"], 2)
        res["clipboardGuard"] = gateway.line()   # no snapshot/restore by this script (isolated session only)
        if args.out:
            out = Path(args.out); out.parent.mkdir(parents=True, exist_ok=True); out.write_text(json.dumps(res, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"\nRESULT {args.label}: protocol_poll={res['scenarios'].get('protocol_poll')} texts={res['scenarios'].get('texts')} reconnect={res['scenarios'].get('reconnect')} errors={len(res['errors'])}")
        print(gateway.line())
    ok = (not res["errors"]) and res["scenarios"].get("protocol_poll", {}).get("failed", 1) == 0 and res["scenarios"].get("reconnect", {}).get("recovered", -1) == args.reconnect
    if "texts" in res["scenarios"]:
        t = res["scenarios"]["texts"]; ok = ok and t["failed"] == 0 and t["seqContiguousExpected"] and t["noDuplicates"] and t["noPcEcho"] and t["ordered"]
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
