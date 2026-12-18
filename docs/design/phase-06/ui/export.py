# -*- coding: utf-8 -*-
"""Export the Phase 06-R mockups as PNG with headless Edge (CLI screenshots only).

Safety / process hygiene (after the 06-R leak review):
  * ONE blocking Edge CLI process per screenshot (`subprocess.run` waits for exit);
  * a fresh `--user-data-dir` in %TEMP% for every run, removed in a finally block;
  * NO remote-debugging / CDP / long-lived headless instances are started here;
  * at most 3 attempts per image, then a hard error (no unbounded retry);
  * never touches the user's Edge profile and never kills browser processes by name.

Board heights are fixed layout constants (Windows 2×4 grid → 4519 px; Android 4×2 grid
→ 2371 px). If the board markup/CSS changes, re-check the exported PNG size and update
BOARDS (verify.py asserts the expected sizes). Frame sizes are fixed by the design.

Writes only inside docs/design/phase-06/ui/.
Usage:  python export.py            # all 16 frames + 2 boards
        python export.py frames     # individual frames only
        python export.py boards     # boards only
        python export.py w7 a8      # selected frames
"""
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
    ("w7", "windows-states/w7-sender-pending.png", 1360, 860),
    ("w8", "windows-states/w8-transfer-disabled.png", 1360, 860),
]
AND = [
    ("a1", "android-states/a1-connected-clipboard.png", 393, 852),
    ("a2", "android-states/a2-disconnected.png", 393, 852),
    ("a3", "android-states/a3-select-device.png", 393, 852),
    ("a4", "android-states/a4-receive-invite.png", 393, 852),
    ("a5", "android-states/a5-transferring.png", 393, 852),
    ("a6", "android-states/a6-partial-failure.png", 393, 852),
    ("a7", "android-states/a7-sender-pending.png", 393, 852),
    ("a8", "android-states/a8-transfer-disabled.png", 393, 852),
]
BOARDS = [
    ("win", "windows-board.png", 2880, 4519),
    ("android", "android-board.png", 1840, 2371),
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
    """Run one blocking headless-Edge screenshot; always clean our own temp profile."""
    profile = tempfile.mkdtemp(prefix="lanclip-ui-edge-")
    args = [EDGE] + BASE_FLAGS + [f"--user-data-dir={profile}"] + extra
    try:
        proc = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
        return proc.returncode, proc.stdout.decode("utf-8", "replace"), proc.stderr.decode("utf-8", "replace")
    finally:
        for _ in range(8):
            try:
                shutil.rmtree(profile)
                break
            except OSError:
                time.sleep(0.35)


def shot(url: str, out_rel: str, w: int, h: int, budget=2600):
    out = (ROOT / out_rel).resolve()
    out.parent.mkdir(parents=True, exist_ok=True)
    last = None
    # Large board captures occasionally fail to produce a file on the first headless
    # run; retry at most 3 times, each with a fresh (cleaned) profile.
    for attempt in range(1, 4):
        if out.exists():
            out.unlink()
        code, so, se = run_edge([
            f"--window-size={w},{h}",
            f"--virtual-time-budget={budget}",
            f"--screenshot={out}",
            url,
        ])
        for _ in range(80):
            if out.exists() and out.stat().st_size > 500:
                break
            time.sleep(0.25)
        if out.exists() and out.stat().st_size > 500:
            return out
        last = (attempt, code, se[-400:])
        print(f"  retry {attempt} for {out_rel} (no file written)", flush=True)
        time.sleep(1.2)
    raise RuntimeError(f"screenshot failed after 3 attempts: {out_rel} {last!r}")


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

    for kind, rel, w, h in BOARDS:
        if do_boards or kind in wanted or f"board-{kind}" in wanted:
            shot(file_url(f"capture.html?board={kind}"), rel, w, h, budget=3200)
            sz = size_of(rel)
            print("board", kind, "shot", sz, rel, flush=True)
            if sz and (sz[0] != w or sz[1] != h):
                print(f"  WARNING: screenshot size {sz} differs from expected {(w, h)}; update BOARDS after checking layout.", flush=True)


if __name__ == "__main__":
    main()
