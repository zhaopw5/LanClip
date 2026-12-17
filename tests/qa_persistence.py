#!/usr/bin/env python3
"""Persistence / restart / recovery / limit tests on a SEPARATE scratch instance.

Never touches the QA instance on 18766 (or 18765).  It launches LanClip.exe itself on
127.0.0.1:18768 with --data-dir .tmp/qa-data-scratch and --minimized, seeds devices.json with a
known test token (sha256 only), and exercises:

  * startup does not auto-upload the clipboard that existed before launch
  * history/media/devices/settings survive a restart; seq continues
  * history cap 200 + prune
  * idempotency replay across a restart (protocol says "same clientId within 10 min")
  * corrupt history.json recovery: .broken copy, empty history, seq reset hazard
  * log rotation (2 MiB, one .1 backup) and formatting

Optional `--restart-qa` restarts the real QA instance (18766, .tmp/qa-data) once and verifies its
persistence as well; it leaves that instance running with the same token valid.

WARNING: changes the Windows clipboard (text only). Does not read .tmp/clipboard-backup.txt.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tests"))
import qa_protocol as q  # noqa: E402

EXE = ROOT / "windows" / "bin" / "Debug" / "net10.0-windows" / "LanClip.exe"
SCRATCH = ROOT / ".tmp" / "qa-data-scratch"
QA_DATA = ROOT / ".tmp" / "qa-data"
PORT = 18768
BASE = f"http://127.0.0.1:{PORT}"

PASS = q.PASS
FAIL = q.FAIL
check = q.check
ok = q.ok
fail = q.fail
obs = q.obs


def sha(t: str) -> str:
    return hashlib.sha256(t.encode("utf-8")).hexdigest()


def start(data_dir: Path, port: int, minimized: bool = True):
    args = [str(EXE), "--data-dir", str(data_dir), "--port", str(port)]
    if minimized:
        args.append("--minimized")
    p = subprocess.Popen(args, cwd=str(ROOT), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    base = f"http://127.0.0.1:{port}"
    end = time.time() + 25
    while time.time() < end:
        if p.poll() is not None:
            raise RuntimeError(f"LanClip exited early with code {p.returncode}")
        try:
            with urllib.request.urlopen(base + "/api/ping", timeout=1.5) as r:
                if r.status == 200:
                    return p
        except Exception:
            time.sleep(0.25)
    try:
        p.kill()
    except Exception:
        pass
    raise RuntimeError("LanClip did not start listening in time")


def stop(p):
    try:
        p.kill()
        p.wait(timeout=10)
    except Exception as e:
        obs("stop process issue: " + str(e))
    time.sleep(0.4)


def pid_on_port(port: int):
    """Return (pid, commandline) of the process listening on `port` (Windows)."""
    cmd = (
        f"$c = Get-NetTCPConnection -State Listen -LocalPort {port} -ErrorAction SilentlyContinue | Select-Object -First 1; "
        "if ($c) { $pp = Get-CimInstance Win32_Process -Filter \"ProcessId=$($c.OwningProcess)\"; "
        "Write-Output ($pp.ProcessId.ToString() + '|' + $pp.CommandLine) }"
    )
    r = subprocess.run(["powershell.exe", "-NoProfile", "-Command", cmd], capture_output=True, timeout=20)
    out = r.stdout.decode("utf-8", "replace").strip()
    if not out:
        return None, ""
    pid, _, cl = out.partition("|")
    return int(pid), cl


def seed(data_dir: Path, token: str, server_name="QA-Scratch"):
    data_dir.mkdir(parents=True, exist_ok=True)
    (data_dir / "logs").mkdir(exist_ok=True)
    (data_dir / "media").mkdir(exist_ok=True)
    now = int(time.time() * 1000)
    devs = [{"id": "d_aaaaaaaaaaaaaaaa", "name": "QA Seed Phone", "platform": "android",
             "tokenHash": sha(token), "pairedAt": now, "lastSeenAt": now}]
    (data_dir / "devices.json").write_text(json.dumps(devs, indent=2), encoding="utf-8")
    settings = {"language": "zh", "port": PORT, "serverName": server_name, "autoStart": False,
                "selectedHost": "192.168.137.1"}
    (data_dir / "settings.json").write_text(json.dumps(settings, indent=2), encoding="utf-8")


def clip_count(c: q.Client) -> tuple[int, int]:
    """Return (count, latestSeq) by paging after=0&limit=100."""
    after = 0
    n = 0
    latest = 0
    for _ in range(10):
        s, _, _, b = c.call("GET", f"/api/clips?after={after}&limit=100")
        assert s == 200, (s, b)
        n += len(b["clips"])
        latest = b["latestSeq"]
        if not b["clips"]:
            break
        after = b["clips"][-1]["seq"]
        if after >= latest:
            break
    return n, latest


def scratch_suite():
    token = hashlib.sha256(b"qa-scratch-seed-token").hexdigest()  # server requires 64 hex chars
    assert len(token) == 64
    if SCRATCH.exists():
        shutil.rmtree(SCRATCH)
    seed(SCRATCH, token)
    proc = None
    try:
        # clipboard content that exists BEFORE launch must not be uploaded at startup
        pre = "QA-STARTUP-CLIPBOARD-DO-NOT-UPLOAD-" + "x" * 10
        q.set_clipboard_text(pre)
        proc = start(SCRATCH, PORT)
        c = q.Client(BASE, token)
        s, _, _, b = c.call("GET", "/api/ping", token=None)
        check("scratch: started with seeded devices/settings; serverName from settings.json",
              s == 200 and b.get("serverName") == "QA-Scratch", f"{s} {b}")
        s, _, _, b = c.call("GET", "/api/info")
        check("scratch: seeded token authenticates (devices.json sha256 hash only)",
              s == 200 and b.get("deviceId") == "d_aaaaaaaaaaaaaaaa" and b.get("latestSeq") == 0, f"{s} {b}")
        time.sleep(3.2)
        n, latest = clip_count(c)
        s, _, _, after = c.call("GET", "/api/clips?after=0&limit=100")
        has_pre = any(x.get("text") == pre for x in after["clips"])
        check("scratch: startup does not auto-upload the pre-existing clipboard", n == 0 and not has_pre and latest == 0,
              f"count={n} latest={latest} has_pre={has_pre}")
        # also verify the old clipboard text is not sitting in history.json
        try:
            raw_hist = (SCRATCH / "history.json").read_text(encoding="utf-8") if (SCRATCH / "history.json").exists() else ""
            check("scratch: pre-existing clipboard text not written to history.json at startup", pre not in raw_hist)
        except Exception as e:
            obs("scratch history read: " + str(e))

        # create 2 texts + 1 image + 1 clientId clip
        texts = []
        for i in range(2):
            t = f"QA-SCRATCH-TEXT-{i}-{'z' * 20}"
            s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": t})
            assert s == 201
            texts.append((t, b["clip"]))
            time.sleep(0.05)
        png = q.make_png(33, 21, (60, 90, 200), "S")
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "image", "mime": "image/png", "dataBase64": base64.b64encode(png).decode()})
        img = b["clip"] if s == 201 else None
        check("scratch: create image clip seq 3", s == 201 and img["seq"] == 3, f"{s} {b}")
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": "QA-SCRATCH-IDEM-TEXT", "clientId": "qa-persist-idem"})
        idem = b["clip"] if s == 201 else None
        check("scratch: create clientId clip seq 4", s == 201 and idem["seq"] == 4, f"{s} {b}")
        s, _, raw, _ = c.call("GET", f"/api/media/{img['id']}")
        check("scratch: media file downloadable before restart", s == 200 and raw == png, f"{s} {len(raw)}")

        # ---------------- restart: everything persists, no clipboard upload
        stop(proc)
        proc = None
        pre2 = "QA-PRE-RESTART-CLIPBOARD-" + "y" * 10
        q.set_clipboard_text(pre2)
        proc = start(SCRATCH, PORT)
        time.sleep(3.0)
        c = q.Client(BASE, token)
        s, _, _, info = c.call("GET", "/api/info")
        check("restart: same token still valid; latestSeq preserved (=4)", s == 200 and info.get("latestSeq") == 4 and info.get("deviceId") == "d_aaaaaaaaaaaaaaaa", f"{s} {info}")
        n, latest = clip_count(c)
        check("restart: all 4 clips survive in order", n == 4 and latest == 4, f"count={n} latest={latest}")
        s, _, _, b = c.call("GET", "/api/clips?after=0&limit=100")
        check("restart: persisted clip fields intact (text/image/idempotent)",
              [x["seq"] for x in b["clips"]] == [1, 2, 3, 4] and b["clips"][0]["text"] == texts[0][0]
              and b["clips"][2]["sha256"] == hashlib.sha256(png).hexdigest() and b["clips"][3]["id"] == idem["id"], str([(x["seq"], x["kind"]) for x in b["clips"]]))
        s, _, raw, _ = c.call("GET", f"/api/media/{img['id']}")
        check("restart: image media survives byte-identically", s == 200 and raw == png, f"{s} {len(raw)}")
        time.sleep(1.0)
        s, _, _, after = c.call("GET", "/api/clips?after=4&limit=100")
        check("restart: no clip produced from the pre-restart clipboard", after["clips"] == [], f"{[x.get('text') for x in after['clips']]}")
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": "QA-SCRATCH-AFTER-RESTART"})
        check("restart: seq continues at 5 (does not restart at 1)", s == 201 and b["clip"]["seq"] == 5, f"{s} {(b or {}).get('clip', {}).get('seq')}")

        # ---------------- idempotency across restart (protocol: same clientId within 10 minutes -> 200)
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": "QA-SCRATCH-IDEM-TEXT", "clientId": "qa-persist-idem"})
        if s == 200 and b.get("clip", {}).get("id") == idem["id"]:
            ok("restart: clientId replay within 10 min returns the original clip (200)")
        else:
            fail("restart: clientId replay within 10 min returns the original clip (200)",
                 f"got {s} seq={(b or {}).get('clip', {}).get('seq')} id={(b or {}).get('clip', {}).get('id')} != {idem['id']} (in-memory idempotency lost on restart)")
            if s == 201:
                # remove the extra clip so later cap counting is predictable? no: just account for it
                pass

        # ---------------- history cap 200
        n0, latest0 = clip_count(c)
        to_add = 201 - n0  # reach 201 clips so pruning kicks in
        added = 0
        firstseq = None
        for i in range(to_add):
            t = f"cap-{i}-{i*7919 % 100000:05d}" + "a" * 5
            s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": t})
            if s != 201:
                fail("cap: fill history", f"i={i} {s} {b}")
                break
            added += 1
        n, latest = clip_count(c)
        check("cap: history is capped at 200 clips", n == 200 and latest == latest0 + added and added == to_add, f"count={n} latest={latest} latest0={latest0} added={added} to_add={to_add}")
        s, _, _, b = c.call("GET", "/api/clips?after=0&limit=1")
        oldest = b["clips"][0]["seq"] if b["clips"] else None
        check("cap: oldest clip(s) were pruned; first remaining seq == latest-199", oldest == latest - 199, f"oldest={oldest} latest={latest}")
        check("cap: the original seeded clips were pruned from history", oldest is not None and oldest > 1, f"oldest={oldest}")
        try:
            h = json.loads((SCRATCH / "history.json").read_text(encoding="utf-8"))
            check("cap: history.json contains exactly 200 clips and nextSeq > latest", len(h["clips"]) == 200 and h["nextSeq"] == latest + 1, f"len={len(h['clips'])} nextSeq={h['nextSeq']}")
        except Exception as e:
            fail("cap: history.json inspectable", str(e))
        # restart with 200 clips; seq continues
        stop(proc)
        proc = None
        proc = start(SCRATCH, PORT)
        c = q.Client(BASE, token)
        time.sleep(0.8)
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": "QA-SCRATCH-AFTER-CAP-RESTART"})
        check("cap: after restart with 200 clips, new clip gets seq latest+1", s == 201 and b["clip"]["seq"] == latest + 1, f"{s} {(b or {}).get('clip', {}).get('seq')} expected {latest + 1}")
        n2, latest2 = clip_count(c)
        check("cap: still 200 clips after adding one more", n2 == 200 and latest2 == latest + 1, f"{n2} {latest2}")

        # ---------------- corrupt history.json
        stop(proc)
        proc = None
        bad = '{"nextSeq": ' + str(latest2 + 1) + ', "clips": [ {"id": "c_0000000000000000", "seq": 1, "kind": "text", '
        (SCRATCH / "history.json").write_text(bad, encoding="utf-8")
        proc = start(SCRATCH, PORT)
        c = q.Client(BASE, token)
        time.sleep(0.8)
        s, _, _, info = c.call("GET", "/api/info")
        check("corrupt: server still starts and accepts requests", s == 200, f"{s} {info}")
        check("corrupt: history unavailable -> latestSeq resets to 0", info.get("latestSeq") == 0, f"latestSeq={info.get('latestSeq')}")
        check("corrupt: history.json.broken backup is kept", (SCRATCH / "history.json.broken").exists() and (SCRATCH / "history.json.broken").read_text(encoding="utf-8") == bad)
        s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": "QA-SCRATCH-AFTER-CORRUPT"})
        check("corrupt: new clip restarts seq at 1 (monotonicity lost; see report)", s == 201 and b["clip"]["seq"] == 1, f"{s} {(b or {}).get('clip', {}).get('seq')} (old latest was {latest2})")
        try:
            applog = (SCRATCH / "logs" / "app.log").read_text(encoding="utf-8", errors="replace")
            check("corrupt: load failure is logged as ERROR", "history: load failed, starting empty" in applog)
        except Exception as e:
            obs("corrupt app.log: " + str(e))

        # ---------------- log rotation: prefill server.log just under the 2 MiB threshold
        stop(proc)
        proc = None
        logs = SCRATCH / "logs"
        fill = "2026-01-01 00:00:00.000 [INFO] rotation filler " + "x" * 80 + "\n"
        target = 2 * 1024 * 1024 - 800
        lines = target // len(fill)
        old = "".join(fill for _ in range(lines))
        (logs / "server.log").write_text(old, encoding="utf-8")
        old_size = (logs / "server.log").stat().st_size
        proc = start(SCRATCH, PORT)
        c = q.Client(BASE, token)
        s, _, _, b = c.call("GET", "/api/info")
        time.sleep(0.5)
        sizes = {p.name: p.stat().st_size for p in logs.glob("*.log*")}
        check("rotation: >2 MiB server.log rotated to server.log.1 and a fresh server.log started",
              (logs / "server.log.1").exists() and sizes.get("server.log.1") == old_size and sizes.get("server.log", 0) < 64 * 1024,
              f"old={old_size} sizes={sizes}")
        check("rotation: only one backup per log (no .2)", not (logs / "server.log.2").exists())
        txt = (logs / "server.log").read_text(encoding="utf-8", errors="replace")
        check("rotation: new server.log uses timestamp [LEVEL] format", bool(__import__("re").match(r"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3} \[(INFO|WARN|ERROR)\] ", txt.splitlines()[0] if txt else "")), txt[:120])
        try:
            for name in ("app.log", "clipboard.log", "server.log"):
                p = logs / name
                if p.exists():
                    first = p.read_text(encoding="utf-8", errors="replace").splitlines()[0]
                    check(f"logs: {name} has timestamp [LEVEL] lines", bool(__import__("re").match(r"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3} \[(INFO|WARN|ERROR)\] ", first)), first[:100])
        except Exception as e:
            obs("log format: " + str(e))
        # log hygiene for the scratch instance
        hits = []
        for p in logs.glob("*.log*"):
            d = p.read_text(encoding="utf-8", errors="replace")
            if token in d:
                hits.append(p.name + ": token")
            if "QA-SCRATCH-TEXT" in d or "QA-SCRATCH-IDEM-TEXT" in d or "QA-SCRATCH-AFTER" in d:
                hits.append(p.name + ": clipboard text")
        check("logs: scratch logs contain no token / clipboard text", not hits, str(hits))
    finally:
        if proc is not None:
            stop(proc)


def restart_qa_suite():
    """Restart ONLY the QA instance on 18766 (data dir .tmp/qa-data), preserving its files."""
    import re
    st = q.state_load()
    token = st.get("token")
    if not token:
        fail("qa-restart: token in tests/qa_state.json", "missing")
        return
    pid, cmdline = pid_on_port(18766)
    if pid is None:
        fail("qa-restart: QA instance listening on 18766", "not found")
        return
    check("qa-restart: target pid is the QA data-dir instance (not 18765)",
          "qa-data" in cmdline and "18766" in cmdline and "LanClip" in cmdline, f"pid={pid} cmd={cmdline[:160]}")
    c = q.Client("http://127.0.0.1:18766", token)
    s, _, _, before_info = c.call("GET", "/api/info")
    if s != 200:
        fail("qa-restart: token works before restart", f"{s}")
        return
    before_latest = before_info["latestSeq"]
    s, _, _, before = c.call("GET", "/api/clips?after=0&limit=100")
    # total count via paging
    total = len(before["clips"])
    after = before["clips"][-1]["seq"] if before["clips"] else 0
    while after < before_latest:
        s, _, _, page = c.call("GET", f"/api/clips?after={after}&limit=100")
        if not page["clips"]:
            break
        total += len(page["clips"])
        after = page["clips"][-1]["seq"]
    media_ids = [x["id"] for x in before["clips"] if x["kind"] == "image"][:2]
    devs_before = json.loads((QA_DATA / "devices.json").read_text(encoding="utf-8"))
    try:
        devs_before = json.loads((QA_DATA / "devices.json").read_text(encoding="utf-8"))
    except Exception:
        devs_before = []
    pre_clip = "QA-QA-RESTART-CLIPBOARD-" + "v" * 12

    subprocess.run(["taskkill", "/PID", str(pid), "/F"], capture_output=True)
    end = time.time() + 10
    while time.time() < end:
        p, _ = pid_on_port(18766)
        if p is None:
            break
        time.sleep(0.2)
    q.set_clipboard_text(pre_clip)
    proc = start(QA_DATA, 18766, minimized=False)
    time.sleep(3.2)
    c = q.Client("http://127.0.0.1:18766", token)
    s, _, _, info = c.call("GET", "/api/info")
    check("qa-restart: token survives restart; latestSeq preserved", s == 200 and info.get("latestSeq") == before_latest and info.get("latestSeq") > 0, f"{s} {info.get('latestSeq')} vs {before_latest}")
    check("qa-restart: deviceId/devices preserved", s == 200 and info.get("deviceId") == st.get("deviceId") and len(json.loads((QA_DATA / "devices.json").read_text(encoding="utf-8"))) == len(devs_before), f"devs {len(devs_before)}")
    # paging again
    total2, latest2 = clip_count(c)
    check("qa-restart: clip count preserved", total2 == total and latest2 == before_latest, f"count {total2} vs {total}, latest {latest2} vs {before_latest}")
    s, _, raw, _ = c.call("GET", f"/api/clips?after=0&limit=100")
    s, _, _, page = c.call("GET", f"/api/clips?after=0&limit=100")
    check("qa-restart: pre-restart clipboard was not uploaded at startup",
          q.wait_no_new(c, before_latest, 0.8) and not any(x.get("text") == pre_clip for x in page["clips"]))
    for mid in media_ids:
        s, _, raw, _ = c.call("GET", f"/api/media/{mid}")
        check(f"qa-restart: media {mid[:10]}… still downloadable", s == 200 and len(raw) > 0, f"{s}")
    s, _, _, b = c.call("POST", "/api/clips", {"kind": "text", "text": "QA-QA-RESTART-SEQ-CONTINUE"})
    check("qa-restart: new clip gets seq latest+1", s == 201 and b["clip"]["seq"] == before_latest + 1, f"{s} {(b or {}).get('clip', {}).get('seq')} expected {before_latest + 1}")
    try:
        applog = (QA_DATA / "logs" / "app.log").read_text(encoding="utf-8", errors="replace")
        check("qa-restart: startup logged with dataDir/pid", "LanClip 0.1.0 starting" in applog.split("2026-12-17 12:45:16")[-1] or applog.count("LanClip 0.1.0 starting") >= 2, "no new startup line")
    except Exception as e:
        obs("qa-restart app.log: " + str(e))
    obs(f"qa-restart: QA instance relaunched on 18766 pid={proc.pid} (window visible; minimize via CUA if needed)")


def main() -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass
    ap = argparse.ArgumentParser()
    ap.add_argument("--restart-qa", action="store_true", help="also restart the real QA instance on 18766")
    ap.add_argument("--only-qa", action="store_true")
    args = ap.parse_args()
    if not EXE.exists():
        print("LanClip.exe not found: " + str(EXE))
        return 2
    if not args.only_qa:
        scratch_suite()
    if args.restart_qa or args.only_qa:
        restart_qa_suite()
    print("\n" + "=" * 60)
    print(f"passed={len(PASS)} failed={len(FAIL)} notes={len(q.OBS)}")
    for n, d in FAIL:
        print("  FAIL -", n, "|", d)
    return 0 if not FAIL else 1


if __name__ == "__main__":
    sys.exit(main())
