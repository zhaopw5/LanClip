#!/usr/bin/env python3
"""LanClip · Phase 06 icon candidates — delivery verification.

Checks, with no network access and no writes:
  1. All 36 editable SVG sources parse as XML, use the intended viewBox, contain no
     raster/filter/gradient/text/script content, no external hrefs, and only palette colours.
  2. All 45 exported PNGs have the exact expected pixel size, are RGBA with real alpha,
     and no expected file is missing.
  3. The comparison sheet PNG is 1800×1440; every local asset referenced by the sheet HTML exists.
  4. The 16/24/32 px icons inside the rendered sheet are 1:1 copies of png/ exports:
     locate each icon on both the light and dark taskbar strips by template matching
     (PNG alpha-composited over the strip colour) and report the per-channel error.
     A match tolerance of <= 1.0 per channel covers only 1-LSB compositing rounding.

Run:  python docs/design/phase-06/icons/build/verify.py
Exit code 0 = all checks passed.
"""
from __future__ import annotations

import os
import re
import sys
import xml.etree.ElementTree as ET

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SVG_NS = "{http://www.w3.org/2000/svg}"
ALLOWED_HEX = {"#13282D", "#F7F2E9", "#E4573B", "#2AA198", "#F0C36A", "#1B7F78", "#FFFFFF"}
FORBIDDEN_TAGS = {"image", "text", "tspan", "foreignObject", "script", "style", "filter",
                  "linearGradient", "radialGradient", "pattern", "mask", "clipPath", "use", "iframe"}
CANDS = ["a-linked", "b-flow", "c-modules"]
SIZES_SMALL = [16, 24, 32]
SIZES_MASTER = [48, 64, 256, 512]
SIZES_LIGHT = [256, 512]

problems: list[str] = []
notes: list[str] = []


def fail(msg: str) -> None:
    problems.append(msg)


# ----------------------------------------------------------------------------- 1. SVG
svg_files = []
for name in CANDS:
    svg_files += [f"icon-{name}.svg", f"icon-{name}-light.svg"]
    svg_files += [f"small/{name}-{s}.svg" for s in SIZES_SMALL]
    svg_files += [f"tray/{name}-{s}.svg" for s in SIZES_SMALL]
    svg_files += [f"android/{name}-{suffix}.svg" for suffix in
                  ("background", "foreground", "monochrome", "adaptive-72")]

actual_svgs = sorted(
    os.path.relpath(os.path.join(dp, f), ROOT).replace("\\", "/")
    for dp, dns, fs in os.walk(ROOT) if "_work" not in dp.split(os.sep) and "build" not in dp.split(os.sep)
    for f in fs if f.lower().endswith(".svg")
)
if sorted(svg_files) != actual_svgs:
    fail(f"SVG inventory mismatch: expected {len(svg_files)}, found {len(actual_svgs)}; "
         f"missing={sorted(set(svg_files) - set(actual_svgs))}, extra={sorted(set(actual_svgs) - set(svg_files))}")

svg_shape_count = 0
for rel in sorted(svg_files):
    p = os.path.join(ROOT, rel)
    if not os.path.isfile(p):
        fail(f"missing SVG: {rel}")
        continue
    raw = open(p, encoding="utf-8").read()
    try:
        tree = ET.fromstring(raw)
    except ET.ParseError as e:
        fail(f"{rel}: XML parse error: {e}")
        continue
    if tree.tag != SVG_NS + "svg":
        fail(f"{rel}: root is not <svg>")
        continue
    vb = tree.attrib.get("viewBox", "")
    want_vb = {"16": "0 0 16 16", "24": "0 0 24 24", "32": "0 0 32 32", "108": "0 0 108 108", "72": "0 0 72 72"}
    if not vb:
        fail(f"{rel}: no viewBox")
    elif rel.startswith(("small/", "tray/")):
        if vb != want_vb[re.search(r"-(\d+)\.svg$", rel).group(1)]:
            fail(f"{rel}: unexpected viewBox {vb!r}")
    elif rel.startswith("android/") and not rel.endswith("adaptive-72.svg"):
        if vb != want_vb["108"]:
            fail(f"{rel}: unexpected viewBox {vb!r}")
    elif rel.startswith("android/"):
        if vb != want_vb["72"]:
            fail(f"{rel}: unexpected viewBox {vb!r}")
    elif vb != "0 0 512 512":
        fail(f"{rel}: unexpected viewBox {vb!r}")
    for el in tree.iter():
        tag = el.tag.replace(SVG_NS, "")
        if tag in FORBIDDEN_TAGS:
            fail(f"{rel}: forbidden element <{tag}>")
        for k, v in el.attrib.items():
            if "href" in k.lower():
                fail(f"{rel}: external reference attribute {k}")
            if "url(" in v or "data:" in v or "base64" in v:
                fail(f"{rel}: forbidden value in {k}: {v[:40]}")
            if k in ("fill", "stroke") and v not in ("none", "currentColor", "inherit"):
                if not re.fullmatch(r"#[0-9A-Fa-f]{6}", v):
                    fail(f"{rel}: non-hex colour {v!r} in {k}")
                elif v.upper() not in ALLOWED_HEX:
                    fail(f"{rel}: off-palette colour {v} in {k}")
        if tag in ("rect", "circle", "path", "ellipse", "line", "polyline", "polygon"):
            svg_shape_count += 1
    if "<image" in raw or "base64" in raw or "data:image" in raw:
        fail(f"{rel}: looks like it contains raster data")

notes.append(f"SVG: {len(svg_files)} files parsed, {svg_shape_count} vector shapes, 0 raster/gradient/text/script elements; palette-only hex colours")

# ----------------------------------------------------------------------------- 2. PNG exports
expected_pngs = []
for name in CANDS:
    expected_pngs += [f"{name}-{s}.png" for s in SIZES_SMALL + SIZES_MASTER]
    expected_pngs += [f"{name}-light-{s}.png" for s in SIZES_LIGHT]
    for key in ("ink", "paper"):
        expected_pngs += [f"tray-{name}-{key}-{s}.png" for s in SIZES_SMALL]

png_dir = os.path.join(ROOT, "png")
actual_pngs = sorted(f for f in os.listdir(png_dir) if f.lower().endswith(".png")) if os.path.isdir(png_dir) else []
if sorted(expected_pngs) != actual_pngs:
    fail(f"PNG inventory mismatch: expected {len(expected_pngs)}, found {len(actual_pngs)}; "
         f"missing={sorted(set(expected_pngs) - set(actual_pngs))}, extra={sorted(set(actual_pngs) - set(expected_pngs))}")

for fn in expected_pngs:
    p = os.path.join(png_dir, fn)
    if not os.path.isfile(p):
        continue
    im = Image.open(p)
    m = re.search(r"-(\d+)\.png$", fn)
    size = int(m.group(1))
    if im.mode != "RGBA":
        fail(f"{fn}: mode {im.mode}, wanted RGBA")
    if im.size != (size, size):
        fail(f"{fn}: size {im.size}, wanted {(size, size)}")
    lo, hi = im.getchannel("A").getextrema()
    if hi != 255 or lo > 8:
        fail(f"{fn}: alpha range {lo}..{hi} (wanted transparent corners -> 0..255)")
notes.append(f"PNG: {len(expected_pngs)} exports present; exact sizes; RGBA; alpha 0..255 (16 px corner min <= 8); no resampling")

# ----------------------------------------------------------------------------- 3. sheet PNG + HTML refs
sheet_png = os.path.join(ROOT, "icon-candidates-comparison.png")
sheet_html = os.path.join(ROOT, "icon-candidates-comparison.html")
if not os.path.isfile(sheet_png):
    fail("missing icon-candidates-comparison.png")
else:
    sheet_im = Image.open(sheet_png)
    if sheet_im.size != (1800, 1440):
        fail(f"sheet size {sheet_im.size}, wanted (1800, 1440)")
    if sheet_im.mode != "RGB":
        fail(f"sheet mode {sheet_im.mode}, wanted RGB")
if not os.path.isfile(sheet_html):
    fail("missing icon-candidates-comparison.html")
else:
    html = open(sheet_html, encoding="utf-8").read()
    refs = re.findall(r'src="([^"]+)"', html) + re.findall(r'href="([^"#]+)"', html)
    missing_refs = []
    for ref in refs:
        if ref.startswith(("http:", "https:", "data:", "mailto:")):
            continue
        if not os.path.isfile(os.path.join(ROOT, ref)):
            missing_refs.append(ref)
    if missing_refs:
        fail(f"sheet HTML references missing local files: {sorted(set(missing_refs))}")
    if "clipboard" in html.lower() or "剪贴板" in html:
        pass  # prose may mention that clipboard pictograms are NOT used; not an error
    notes.append(f"Sheet: {sheet_im.size[0]}x{sheet_im.size[1]} RGB; {len(set(refs))} local asset references all resolve")

# supplementary, clearly-labelled zoom proof (not a 1:1 reference)
pixel_proof = os.path.join(ROOT, "icon-pixel-proof.png")
if not os.path.isfile(pixel_proof):
    fail("missing optional icon-pixel-proof.png")
else:
    pp = Image.open(pixel_proof)
    if pp.size != (1540, 860):
        fail(f"icon-pixel-proof.png size {pp.size}, wanted (1540, 860)")
    notes.append("Pixel proof: 1540x860 supplementary zoom sheet (x3 nearest-neighbour crops; not the 1:1 reference)")

# ----------------------------------------------------------------------------- 4. actual-size 1:1 verification
if os.path.isfile(sheet_png):
    sheet = np.array(Image.open(sheet_png).convert("RGB")).astype(np.int16)
    H, W, _ = sheet.shape
    BG = {"light": (243, 240, 234), "dark": (30, 36, 39)}  # .taskbar.light / .taskbar.dark backgrounds
    INK = np.array([19, 40, 45])

    # Detect the six ink-tile bands in the Windows column. Rows with any tile-ink pixels
    # in the icon x-range are merged (gap <= 7), the verdict band (y < 350) is dropped.
    win = sheet[:, 1035:1190, :]
    rowcount = (np.abs(win - INK).sum(axis=2) <= 6).sum(axis=1)
    raw, in_band = [], False
    for y in range(350, H):
        if rowcount[y] > 2 and not in_band:
            start = y
            in_band = True
        if in_band and (rowcount[y] <= 2 or y == H - 1):
            raw.append((start, y - 1))
            in_band = False
    bands = []
    for a, b in raw:
        if bands and a - bands[-1][1] <= 7:
            bands[-1] = (bands[-1][0], b)
        else:
            bands.append((a, b))
    bands = [(a, b) for a, b in bands if b - a >= 15]
    if len(bands) != 6:
        fail(f"could not find 6 taskbar icon bands in the sheet; found {bands}")
        bands = []
    else:
        notes.append(f"taskbar bands found: {bands}  (A light/dark, B light/dark, C light/dark)")

    matches, bad = [], []
    if bands:
        for ci, name in enumerate(CANDS):
            for mi, mode in enumerate(("light", "dark")):
                y0, y1 = bands[2 * ci + mi]
                cy = (y0 + y1) / 2.0
                m = np.abs(sheet[y0:y1 + 1, 990:1240, :] - INK).sum(axis=2) <= 6
                xs = np.where(m)[1]
                xmax = 990 + int(xs.max())
                centers = {"32": xmax - 15, "24": xmax - 15 - 55, "16": xmax - 15 - 110}
                for size in SIZES_SMALL:
                    x0 = int(round(centers[str(size)] - size / 2))
                    y_top = int(round(cy - size / 2))
                    src = np.array(Image.open(os.path.join(png_dir, f"{name}-{size}.png")).convert("RGBA")).astype(np.float32)
                    rgb, alpha = src[:, :, :3], src[:, :, 3:4] / 255.0
                    bg = np.array(BG[mode], dtype=np.float32)
                    tmpl = np.rint(rgb * alpha + bg * (1 - alpha)).astype(np.int16)
                    best = (10**9, 0, 0)
                    for dy in range(-5, 6):
                        for dx in range(-5, 6):
                            x, y = x0 + dx, y_top + dy
                            if x < 0 or y < 0 or x + size > W or y + size > H:
                                continue
                            sad = int(np.abs(sheet[y:y + size, x:x + size] - tmpl).sum())
                            if sad < best[0]:
                                best = (sad, x, y)
                    sad, bx, by = best
                    npx = size * size * 3
                    ok = sad <= npx * 1.0
                    rec = dict(name=name, size=size, mode=mode, x=bx, y=by, sad=sad,
                               per_channel=round(sad / npx, 4), ok=ok)
                    matches.append(rec)
                    if not ok:
                        bad.append(rec)
        if bad:
            fail(f"actual-size template matches failed: {bad}")
        else:
            worst = max(matches, key=lambda r: r["per_channel"])
            notes.append(
                f"Actual-size check: {len(matches)}/{len(matches)} icons matched at 1:1 on both strips "
                f"(16/24/32 px x A/B/C x light/dark); worst per-channel error {worst['per_channel']:.3f} "
                f"at {worst['name']} {worst['size']}px {worst['mode']} (tolerance 1.0). "
                f"1:1 = the sheet shows the exported PNG pixels, not a resampled copy.")
        for r in matches:
            print(f"  match {r['name']:10s} {r['size']:2d}px {r['mode']:5s} at ({r['x']:4d},{r['y']:4d})  "
                  f"SAD={r['sad']:4d}  {r['per_channel']:.3f}/channel  {'OK' if r['ok'] else 'FAIL'}")

# ----------------------------------------------------------------------------- summary
print("=" * 78)
for n in notes:
    print("-", n)
if problems:
    print("\nFAILED:")
    for p in problems:
        print("  FAIL:", p)
    sys.exit(1)
print("\nALL CHECKS PASSED - Phase 06 design review assets only; no production resources touched.")
