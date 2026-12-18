# -*- coding: utf-8 -*-
"""Export the Phase 06 mockups as PNG with headless Edge.

- Uses a unique temp user-data-dir per Edge run (cleaned up afterwards, only our own).
- Never touches the user's Edge profile or processes.
- Screenshot pages: capture.html?board=win|android  and  capture.html?id=w1..a6
- Board height is measured from the page (<title>H=.. W=..</title>) so captures are not cropped.
- Writes only inside docs/design/phase-06/ui/.

Usage:  python export.py            # all frames + boards
        python export.py frames     # individual frames only
        python export.py boards     # boards only
        python export.py w1 w3 a1   # selected
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"

WIN = [
    ("w1", "windows-states/w1-connected-clipboard.png", 1360, 860),
    ("w2", "windows-states/w2-disconnected-devices.png", 1360, 860),
    ("w3", "windows-states/w3-select-device.png", 1360, 860),
    ("w4", "windows-states/w4-receive-invite.png", 1360, 860),
    ("w5", "windows-states/w5-transferring.png", 1360, 860),
    ("w6", "windows-states/w6-partial-failure.png", 1360, 860),
]
AND = [
    ("a1", "android-states/a1-connected-clipboard.png", 393, 852),
    ("a2", "android-states/a2-disconnected.png", 393, 852),
    ("a3", "android-states/a3-select-device.png", 393, 852),
    ("a4", "android-states/a4-receive-invite.png", 393, 852),
    ("a5", "android-states/a5-transferring.png", 393, 852),
    ("a6", "android-states/a6-partial-failure.png", 393, 852),
]
BOARDS = [
    ("win", "windows-board.png", 2880, None),
    ("android", "android-board.png", 1480, None),
]

BASE_FLAGS = [
    "--headless=new",
    "--no-sandbox",
    "--disable-gpu",
    "--hide-scrollbars",
    "--no-first-run",
    "--disable-extensions",
    "--force-device-scale-factor=1",
    "--disable-features=msEdgeFirstRunExperience,msEdgeSidebarV2",
    "--allow-file-access-from-files",
    "--disable-background-networking",
    "--disable-sync",
]


def file_url(rel: str) -> str:
    p = (ROOT / rel).resolve().as_posix()
    return "file:///" + p.lstrip("/")


def run_edge(extra, timeout=180):
    profile = tempfile.mkdtemp(prefix="lanclip-ui-edge-")
    args = [EDGE] + BASE_FLAGS + [f"--user-data-dir={profile}"] + extra
    try:
        proc = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
        return proc.returncode, proc.stdout.decode("utf-8", "replace"), proc.stderr.decode("utf-8", "replace")
    finally:
        # best effort: only remove the unique profile dir we just created
        for _ in range(6):
            try:
                shutil.rmtree(profile)
                break
            except OSError:
                time.sleep(0.35)


def measure(url: str):
    # Edge on Windows does not print --dump-dom to stdout; use our own headless
    # instance over CDP (cdp.py) to read the rendered dimensions instead.
    from cdp import EdgePage
    page = EdgePage(url, width=1600, height=1000, budget=3000)
    try:
        data = page.eval(
            "(() => { const b = document.querySelector('.board') || document.querySelector('.win-frame,.and-frame') || document.body;"
            " const r = b.getBoundingClientRect();"
            " return JSON.stringify({ w: Math.ceil(r.width), h: Math.ceil(r.height), sh: document.documentElement.scrollHeight, sw: document.documentElement.scrollWidth }); })()"
        )
    finally:
        page.close()
    import json
    d = json.loads(data)
    return max(d["h"], d["sh"]), max(d["w"], d["sw"])


def shot(url: str, out_rel: str, w: int, h: int, budget=2600):
    out = (ROOT / out_rel).resolve()
    out.parent.mkdir(parents=True, exist_ok=True)
    last = None
    # Large board captures occasionally fail to produce a file on the first
    # headless run (Edge exits 0 without writing); retry with a fresh profile.
    for attempt in range(1, 4):
        if out.exists():
            out.unlink()
        code, so, se = run_edge([
            f"--window-size={w},{h}",
            f"--virtual-time-budget={budget}",
            f"--screenshot={out}",
            url,
        ])
        # wait for the file to settle (Edge writes it on exit, but be forgiving)
        for _ in range(80):
            if out.exists() and out.stat().st_size > 500:
                break
            time.sleep(0.25)
        if out.exists() and out.stat().st_size > 500:
            return out
        last = (attempt, code, se[-400:])
        print(f"  retry {attempt} for {out_rel} (no file written)", flush=True)
        time.sleep(1.2)
    raise RuntimeError(f"screenshot failed: {out_rel} attempts={last!r}")


def size_of(rel: str):
    try:
        from PIL import Image
        with Image.open(ROOT / rel) as im:
            return im.size
    except Exception:
        return None


def main() -> None:
    which = [a.lower() for a in sys.argv[1:]]
    do_all = not which
    do_frames = do_all or "frames" in which
    do_boards = do_all or "boards" in which
    wanted = set(which) - {"frames", "boards"}

    for sid, rel, w, h in WIN + AND:
        if do_frames or sid in wanted:
            shot(file_url(f"capture.html?id={sid}"), rel, w, h)
            print("frame", sid, size_of(rel), rel, flush=True)

    for kind, rel, w, _ in BOARDS:
        if do_boards or kind in wanted or f"board-{kind}" in wanted:
            url = file_url(f"capture.html?board={kind}")
            mh, mw = measure(url)
            h = mh + 2
            shot(url, rel, w, h, budget=3200)
            sz = size_of(rel)
            print("board", kind, "measured", (mw, mh), "shot", sz, rel, flush=True)
            if sz and (sz[0] != w or abs(sz[1] - h) > 1):
                print(f"  WARNING: screenshot size {sz} differs from target {(w, h)}", flush=True)


if __name__ == "__main__":
    main()
