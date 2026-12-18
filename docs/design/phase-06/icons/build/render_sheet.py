#!/usr/bin/env python3
"""LanClip · Phase 06-R — render the review sheets HTML → PNG with Edge headless (1:1, device scale 1).

Default output (the deliverables of the 06-R revision):
  icon-candidates-comparison-6.html  → icon-candidates-comparison-6.png   1800×2180  (A–F, six candidates)
  icon-in-context.html               → icon-in-context.png                1800×840   (A–F in Windows + Android contexts)

Optional:
  --with-old   also re-render the initial A–C sheet (icon-candidates-comparison.html → .png, 1800×1440).
               The initial sheet PNG is retained as-is by default and is never required to change.

The 16 / 24 / 32 px taskbar icons inside the sheets are the real PNG exports from png/, placed at
1:1 CSS pixels (verified by build/verify.py). Edge uses a throw-away profile in %TEMP%.

Usage:  python docs/design/phase-06/icons/build/render_sheet.py [--with-old]
"""
from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tempfile
import time
import uuid

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"

JOBS = [
    ("icon-candidates-comparison-6.html", "icon-candidates-comparison-6.png", 1800, 2180),
    ("icon-in-context.html", "icon-in-context.png", 1800, 840),
]
OLD_JOB = ("icon-candidates-comparison.html", "icon-candidates-comparison.png", 1800, 1440)


def render(html_name: str, png_name: str, w: int, h: int) -> None:
    html_path = os.path.join(ROOT, html_name)
    png_path = os.path.join(ROOT, png_name)
    if not os.path.isfile(EDGE):
        raise SystemExit(f"Microsoft Edge not found at: {EDGE}")
    if not os.path.isfile(html_path):
        raise SystemExit(f"sheet HTML missing: {html_path}")
    prof = os.path.join(tempfile.gettempdir(), "lanclip-icon-sheet-" + uuid.uuid4().hex)
    args = [
        EDGE, "--headless=new", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
        "--no-first-run", "--disable-extensions", "--allow-file-access-from-files",
        f"--user-data-dir={prof}", f"--screenshot={png_path}",
        f"--window-size={w},{h}", "--force-device-scale-factor=1",
        "file:///" + html_path.replace("\\", "/"),
    ]
    t0 = time.time()
    r = None
    for _ in range(2):
        if os.path.exists(png_path):
            os.remove(png_path)  # never accept a stale sheet from an earlier run
        r = subprocess.run(args, capture_output=True, text=True, timeout=120)
        for _ in range(50):
            if os.path.exists(png_path) and os.path.getsize(png_path) > 0:
                break
            time.sleep(0.12)
        if os.path.exists(png_path) and os.path.getsize(png_path) > 0:
            break
    shutil.rmtree(prof, ignore_errors=True)
    if not (os.path.exists(png_path) and os.path.getsize(png_path) > 0):
        raise SystemExit(f"Edge failed to render {html_name}\n{(r.stderr if r else '')[-800:]}")
    from PIL import Image
    im = Image.open(png_path)
    if im.size != (w, h):
        raise SystemExit(f"{png_name}: unexpected size {im.size}, wanted {(w, h)}")
    print(f"rendered {png_name}  {w}x{h}  {os.path.getsize(png_path)} bytes  ({time.time()-t0:.1f}s)")


def main() -> None:
    for job in JOBS:
        render(*job)
    if "--with-old" in sys.argv[1:]:
        render(*OLD_JOB)


if __name__ == "__main__":
    main()
