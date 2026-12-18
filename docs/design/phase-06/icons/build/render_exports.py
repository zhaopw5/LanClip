#!/usr/bin/env python3
"""LanClip · Phase 06 icon candidates — PNG export builder.

Renders the hand-authored SVG sources to exact-pixel PNGs with Edge headless
(no raster source, no Pillow resampling). Each export is captured 1:1 at its
target pixel size:

  small/{name}-{16,24,32}.svg   -> png/{name}-{16,24,32}.png   (optical-size masters)
  icon-{name}.svg               -> png/{name}-{48,64,256,512}.png
  icon-{name}-light.svg         -> png/{name}-light-{256,512}.png
  tray/{name}-{size}.svg        -> png/tray-{name}-{ink|paper}-{size}.png

Usage (from anywhere):
  python docs/design/phase-06/icons/build/render_exports.py

Requires: Windows + Microsoft Edge installed at the default path
(C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe).
Nothing outside docs/design/phase-06/icons/ is written. Edge runs with a unique
throw-away profile in %TEMP% and never touches the user's browser profile.
"""
from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import uuid
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
WORK = os.path.join(tempfile.gettempdir(), "lanclip-icon-build")
PNG_DIR = os.path.join(ROOT, "png")

CANDIDATES = {
    "a-linked": "A · 双屏牵桥 / Linked Screens",
    "b-flow": "B · 对流结 / Counterflow",
    "c-modules": "C · 三叶集 / Trio Hub",
    "d-pair": "D · 搭档 / Screen Pair",
    "e-cutflow": "E · 切流 / Cutflow",
    "f-screenlink": "F · 双屏一线 / Screen Link",
}
SIZES_MASTER = [48, 64, 256, 512]
SIZES_SMALL = [16, 24, 32]
SIZES_LIGHT = [256, 512]
INK = "#13282D"
PAPER = "#F7F2E9"


def read_svg(path: str) -> str:
    s = open(path, encoding="utf-8").read()
    s = re.sub(r"<\?xml[^>]*\?>", "", s)
    return s.strip()


def edge_screenshot(page: str, out: str, width: int, height: int, transparent: bool = True) -> None:
    """Screenshot one local HTML page at an exact, 1:1 window size."""
    if not os.path.isfile(EDGE):
        raise SystemExit(f"Microsoft Edge not found at: {EDGE}")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    prof = os.path.join(tempfile.gettempdir(), "lanclip-icon-edge-" + uuid.uuid4().hex)
    url = "file:///" + os.path.abspath(page).replace("\\", "/")
    args = [
        EDGE, "--headless=new", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
        "--no-first-run", "--disable-extensions", "--allow-file-access-from-files",
        f"--user-data-dir={prof}", f"--screenshot={os.path.abspath(out)}",
        f"--window-size={width},{height}", "--force-device-scale-factor=1",
    ]
    if transparent:
        args.append("--default-background-color=00000000")
    args.append(url)
    for attempt in range(2):
        if os.path.exists(out):
            os.remove(out)
        r = subprocess.run(args, capture_output=True, text=True, timeout=120)
        for _ in range(50):
            if os.path.exists(out) and os.path.getsize(out) > 0:
                break
            time.sleep(0.12)
        if os.path.exists(out) and os.path.getsize(out) > 0:
            break
    shutil.rmtree(prof, ignore_errors=True)
    if not (os.path.exists(out) and os.path.getsize(out) > 0):
        raise RuntimeError(f"Edge failed to render {page} -> {out}\n{(r.stderr or '')[-800:]}")


def build_sprite_page(items, width: int, height: int, page_path: str):
    """items: list of dicts {svg_path, x, y, size, color?} rendered inline at integer positions."""
    parts = [
        "<!doctype html><html><head><meta charset=\"utf-8\"><style>",
        "html,body{margin:0;padding:0;background:transparent;overflow:hidden}",
        "svg{position:absolute;display:block}",
        "</style></head><body>",
    ]
    for it in items:
        svg = read_svg(it["svg_path"])
        style = f"left:{it['x']}px;top:{it['y']}px;width:{it['size']}px;height:{it['size']}px;"
        if it.get("color"):
            style += f"color:{it['color']};"
        svg = svg.replace("<svg ", f'<svg style="{style}" ', 1)
        parts.append(svg)
    parts.append("</body></html>")
    with open(page_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(parts))


def crop_items(sprite_png: str, items):
    from PIL import Image
    im = Image.open(sprite_png).convert("RGBA")
    for it in items:
        s = it["size"]
        box = (it["x"], it["y"], it["x"] + s, it["y"] + s)
        tile = im.crop(box)
        tile.save(it["out"])
        assert tile.size == (s, s), (it["out"], tile.size)


def render_batch(items, width: int, height: int, tag: str):
    """Render many exactly-positioned SVGs in one transparent screenshot, then crop."""
    os.makedirs(WORK, exist_ok=True)
    os.makedirs(PNG_DIR, exist_ok=True)
    page = os.path.join(WORK, f"sprite-{tag}.html")
    shot = os.path.join(WORK, f"sprite-{tag}.png")
    build_sprite_page(items, width, height, page)
    edge_screenshot(page, shot, width, height, transparent=True)
    crop_items(shot, items)


def main():
    t0 = time.time()
    gap = 16
    n = len(CANDIDATES)
    sprite_w = lambda size: n * size + (n - 1) * gap

    # ---- 1. app tiles, default ink field: 16/24/32 optical masters, 48/64/256/512 from the 512 master
    for size in SIZES_SMALL:
        items = []
        for i, name in enumerate(CANDIDATES):
            items.append(dict(svg_path=os.path.join(ROOT, "small", f"{name}-{size}.svg"),
                              x=i * (size + gap), y=0, size=size,
                              out=os.path.join(PNG_DIR, f"{name}-{size}.png")))
        render_batch(items, sprite_w(size), size, f"app-{size}")

    for size in SIZES_MASTER:
        items = []
        for i, name in enumerate(CANDIDATES):
            items.append(dict(svg_path=os.path.join(ROOT, f"icon-{name}.svg"),
                              x=i * (size + gap), y=0, size=size,
                              out=os.path.join(PNG_DIR, f"{name}-{size}.png")))
        render_batch(items, sprite_w(size), size, f"app-{size}")

    # ---- 2. paper-field inverse tiles
    for size in SIZES_LIGHT:
        items = []
        for i, name in enumerate(CANDIDATES):
            items.append(dict(svg_path=os.path.join(ROOT, f"icon-{name}-light.svg"),
                              x=i * (size + gap), y=0, size=size,
                              out=os.path.join(PNG_DIR, f"{name}-light-{size}.png")))
        render_batch(items, sprite_w(size), size, f"light-{size}")

    # ---- 3. monochrome tray glyphs (ink on light surfaces, paper on dark surfaces)
    for color_key, color in (("ink", INK), ("paper", PAPER)):
        size = 32
        items = []
        x = 0
        for name in CANDIDATES:
            for s in SIZES_SMALL:
                items.append(dict(svg_path=os.path.join(ROOT, "tray", f"{name}-{s}.svg"),
                                  x=x, y=(size - s) // 2, size=s, color=color,
                                  out=os.path.join(PNG_DIR, f"tray-{name}-{color_key}-{s}.png")))
                x += s + 12
            x += 20
        render_batch(items, x - 20 + 2, size, f"tray-{color_key}")

    # ---- 4. sanity: every expected PNG exists with the right size & alpha
    from PIL import Image
    expected = []
    for name in CANDIDATES:
        for s in SIZES_SMALL + SIZES_MASTER:
            expected.append(f"{name}-{s}.png")
        for s in SIZES_LIGHT:
            expected.append(f"{name}-light-{s}.png")
        for key in ("ink", "paper"):
            for s in SIZES_SMALL:
                expected.append(f"tray-{name}-{key}-{s}.png")
    problems = []
    for fn in expected:
        p = os.path.join(PNG_DIR, fn)
        if not os.path.isfile(p):
            problems.append(f"missing {fn}")
            continue
        im = Image.open(p)
        if im.mode != "RGBA":
            problems.append(f"{fn}: mode {im.mode}")
        w, h = im.size
        a = im.getchannel("A")
        lo, hi = a.getextrema()
        if (w, h) != ((int(re.search(r"-(\d+)\.png$", fn).group(1)),) * 2):
            problems.append(f"{fn}: size {im.size}")
        if hi != 255:
            problems.append(f"{fn}: no opaque pixels (alpha max {hi})")
        # 16 px rounded corners are smaller than one pixel, so the extreme corner
        # pixels can carry alpha 1–2/255 instead of exactly 0. Anything <= 8 is fine.
        if lo > 8:
            problems.append(f"{fn}: no transparency (alpha min {lo})")
    print(f"exported {len(expected)} PNGs into {PNG_DIR}")
    if problems:
        print("PROBLEMS:")
        for p in problems:
            print("  -", p)
        raise SystemExit(1)
    print(f"all {len(expected)} PNGs verified (RGBA, exact size, alpha 0..255) in {time.time()-t0:.1f}s")


if __name__ == "__main__":
    main()
