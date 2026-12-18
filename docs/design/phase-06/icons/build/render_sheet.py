#!/usr/bin/env python3
"""LanClip · Phase 06 icon candidates — render the comparison sheet HTML to PNG.

Renders icon-candidates-comparison.html at device scale 1 with Edge headless and a
exact 1800×1440 viewport. The 16 / 24 / 32 px taskbar icons inside the sheet are the
real PNG exports from png/, placed at 1:1 CSS pixels (verified by build/verify.py).

Usage:
  python docs/design/phase-06/icons/build/render_sheet.py

Nothing outside docs/design/phase-06/icons/ is written (Edge profile goes to %TEMP%).
"""
from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import time
import uuid

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
SHEET_HTML = os.path.join(ROOT, "icon-candidates-comparison.html")
SHEET_PNG = os.path.join(ROOT, "icon-candidates-comparison.png")
WIDTH, HEIGHT = 1800, 1440


def main() -> None:
    if not os.path.isfile(EDGE):
        raise SystemExit(f"Microsoft Edge not found at: {EDGE}")
    if not os.path.isfile(SHEET_HTML):
        raise SystemExit(f"sheet HTML missing: {SHEET_HTML}")
    prof = os.path.join(tempfile.gettempdir(), "lanclip-icon-sheet-" + uuid.uuid4().hex)
    url = "file:///" + SHEET_HTML.replace("\\", "/")
    args = [
        EDGE, "--headless=new", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
        "--no-first-run", "--disable-extensions", "--allow-file-access-from-files",
        f"--user-data-dir={prof}", f"--screenshot={SHEET_PNG}",
        f"--window-size={WIDTH},{HEIGHT}", "--force-device-scale-factor=1", url,
    ]
    t0 = time.time()
    r = None
    for _ in range(2):
        if os.path.exists(SHEET_PNG):
            os.remove(SHEET_PNG)  # never accept a stale sheet from an earlier run
        r = subprocess.run(args, capture_output=True, text=True, timeout=120)
        for _ in range(50):
            if os.path.exists(SHEET_PNG) and os.path.getsize(SHEET_PNG) > 0:
                break
            time.sleep(0.12)
        if os.path.exists(SHEET_PNG) and os.path.getsize(SHEET_PNG) > 0:
            break
    shutil.rmtree(prof, ignore_errors=True)
    if not (os.path.exists(SHEET_PNG) and os.path.getsize(SHEET_PNG) > 0):
        raise SystemExit(f"Edge failed to render the sheet\n{(r.stderr if r else '')[-800:]}")
    from PIL import Image
    im = Image.open(SHEET_PNG)
    if im.size != (WIDTH, HEIGHT):
        raise SystemExit(f"unexpected sheet size {im.size}, wanted {(WIDTH, HEIGHT)}")
    print(f"rendered {SHEET_PNG}  {WIDTH}x{HEIGHT}  {os.path.getsize(SHEET_PNG)} bytes  ({time.time()-t0:.1f}s)")


if __name__ == "__main__":
    main()
