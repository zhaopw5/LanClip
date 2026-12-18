#!/usr/bin/env python3
"""LanClip · Phase 06-R icon candidates — delivery verification (six candidates A–F + A–C originals).

Read-only checks of the committed/exported assets, plus throw-away Edge renders in %TEMP%:

  1. All 72 editable SVG sources parse, use the intended viewBox, contain no raster / filter /
     gradient / text / script / external hrefs, and only palette colours. E (and D's mono layer)
     use SVG <mask> for true negative space / halo cuts; every url(#id) must resolve locally.
  2. All 90 exported PNGs have exact pixel size, RGBA, real alpha; inventory matches.
  3. Review sheets & in-context board: exact dimensions; every local asset reference resolves;
     each candidate's Android circle + squircle preview uses its adaptive-72.svg and the mono
     circle uses its monochrome.svg.
  4. Actual-size 1:1 proof for BOTH sheets: locate the taskbar icon bands, composite each
     16/24/32 PNG over the strip colour, template-match; expect 18/18 for A–C (old sheet) and
     36/36 for A–F (new six-way sheet).
  5. Android geometry proof: render the six foreground layers at 2x and the six 72 dp adaptive
     previews at 2x in Edge headless, compute each mark's minimum enclosing circle from alpha /
     non-background pixels and assert it is centred and inside the 33 dp safe zone (foreground)
     / 36 dp visible mask (preview).

Run:  python docs/design/phase-06/icons/build/verify.py      exit 0 = all green
"""
from __future__ import annotations

import html as html_mod
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import uuid
import xml.etree.ElementTree as ET

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
SVG_NS = "{http://www.w3.org/2000/svg}"
ALLOWED_HEX = {"#13282D", "#F7F2E9", "#E4573B", "#2AA198", "#F0C36A", "#1B7F78", "#FFFFFF", "#000000"}
FORBIDDEN_TAGS = {"image", "text", "tspan", "foreignObject", "script", "style", "filter",
                  "linearGradient", "radialGradient", "pattern", "clipPath", "use", "iframe"}
CANDS = ["a-linked", "b-flow", "c-modules", "d-pair", "e-cutflow", "f-screenlink"]
OLD_CANDS = CANDS[:3]
SIZES_SMALL = [16, 24, 32]
SIZES_MASTER = [48, 64, 256, 512]
SIZES_LIGHT = [256, 512]
INK = np.array([19, 40, 45])

problems: list[str] = []
notes: list[str] = []


def fail(msg: str) -> None:
    problems.append(msg)


# ============================================================================ helpers
def convex_hull(points):
    pts = sorted(set(points))
    if len(pts) <= 1:
        return pts

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower = []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    upper = []
    for p in reversed(pts):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def _enc(c, r, pts):
    return all(math.hypot(p[0] - c[0], p[1] - c[1]) <= r + 1e-6 for p in pts)


def min_enclosing_circle(points):
    """Brute-force MEC on a convex hull (hull sizes here are < 120)."""
    pts = convex_hull(points)
    n = len(pts)
    best = (None, float("inf"))
    for i in range(n):
        for j in range(i + 1, n):
            c = ((pts[i][0] + pts[j][0]) / 2, (pts[i][1] + pts[j][1]) / 2)
            r = math.hypot(pts[i][0] - pts[j][0], pts[i][1] - pts[j][1]) / 2
            if r < best[1] and _enc(c, r, pts):
                best = (c, r)
    for i in range(n):
        ax, ay = pts[i]
        for j in range(i + 1, n):
            bx, by = pts[j]
            for k in range(j + 1, n):
                cx, cy = pts[k]
                d = 2 * (ax * (by - cy) + bx * (cy - ay) + cx * (ay - by))
                if abs(d) < 1e-9:
                    continue
                ux = ((ax * ax + ay * ay) * (by - cy) + (bx * bx + by * by) * (cy - ay) + (cx * cx + cy * cy) * (ay - by)) / d
                uy = ((ax * ax + ay * ay) * (cx - bx) + (bx * bx + by * by) * (ax - cx) + (cx * cx + cy * cy) * (bx - ax)) / d
                r = math.hypot(ux - ax, uy - ay)
                if r < best[1] and _enc((ux, uy), r, pts):
                    best = ((ux, uy), r)
    return best


def edge_screenshot(page: str, out: str, width: int, height: int, transparent: bool = True) -> None:
    if not os.path.isfile(EDGE):
        raise RuntimeError(f"Edge not found at {EDGE}")
    prof = os.path.join(tempfile.gettempdir(), "lanclip-icon-verify-" + uuid.uuid4().hex)
    url = "file:///" + os.path.abspath(page).replace("\\", "/")
    args = [EDGE, "--headless=new", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
            "--no-first-run", "--disable-extensions", "--allow-file-access-from-files",
            f"--user-data-dir={prof}", f"--screenshot={os.path.abspath(out)}",
            f"--window-size={width},{height}", "--force-device-scale-factor=1"]
    if transparent:
        args.append("--default-background-color=00000000")
    args.append(url)
    for _ in range(2):
        if os.path.exists(out):
            os.remove(out)
        r = subprocess.run(args, capture_output=True, text=True, timeout=120)
        for _ in range(50):
            if os.path.exists(out) and os.path.getsize(out) > 0:
                break
            time.sleep(0.1)
        if os.path.exists(out) and os.path.getsize(out) > 0:
            break
    shutil.rmtree(prof, ignore_errors=True)
    if not (os.path.exists(out) and os.path.getsize(out) > 0):
        raise RuntimeError(f"Edge failed to render {page}: {(r.stderr or '')[-500:]}")


# ============================================================================ 1. SVG
svg_files = []
for name in CANDS:
    svg_files += [f"icon-{name}.svg", f"icon-{name}-light.svg"]
    svg_files += [f"small/{name}-{s}.svg" for s in SIZES_SMALL]
    svg_files += [f"tray/{name}-{s}.svg" for s in SIZES_SMALL]
    svg_files += [f"android/{name}-{suffix}.svg" for suffix in ("background", "foreground", "monochrome", "adaptive-72")]

actual_svgs = sorted(
    os.path.relpath(os.path.join(dp, f), ROOT).replace("\\", "/")
    for dp, dns, fs in os.walk(ROOT) if "_work" not in dp.split(os.sep) and "build" not in dp.split(os.sep)
    for f in fs if f.lower().endswith(".svg")
)
if sorted(svg_files) != actual_svgs:
    fail(f"SVG inventory mismatch: expected {len(svg_files)}, found {len(actual_svgs)}; "
         f"missing={sorted(set(svg_files) - set(actual_svgs))[:5]}, extra={sorted(set(actual_svgs) - set(svg_files))[:5]}")

svg_shape_count = 0
mask_use = []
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
    want = {"16": "0 0 16 16", "24": "0 0 24 24", "32": "0 0 32 32", "72": "0 0 72 72", "108": "0 0 108 108"}
    if not vb:
        fail(f"{rel}: no viewBox")
    elif rel.startswith(("small/", "tray/")):
        if vb != want[re.search(r"-(\d+)\.svg$", rel).group(1)]:
            fail(f"{rel}: unexpected viewBox {vb!r}")
    elif rel.startswith("android/") and not rel.endswith("adaptive-72.svg"):
        if vb != want["108"]:
            fail(f"{rel}: unexpected viewBox {vb!r}")
    elif rel.startswith("android/"):
        if vb != want["72"]:
            fail(f"{rel}: unexpected viewBox {vb!r}")
    elif vb != "0 0 512 512":
        fail(f"{rel}: unexpected viewBox {vb!r}")

    ids = set()
    for el in tree.iter():
        tag = el.tag.replace(SVG_NS, "")
        if tag in FORBIDDEN_TAGS:
            fail(f"{rel}: forbidden element <{tag}>")
        if tag == "mask":
            mask_use.append(rel)
        if "id" in el.attrib:
            ids.add(el.attrib["id"])
    for el in tree.iter():
        tag = el.tag.replace(SVG_NS, "")
        for k, v in el.attrib.items():
            if "href" in k.lower():
                fail(f"{rel}: external reference attribute {k}")
            if "url(" in v:
                m = re.fullmatch(r"url\(#([A-Za-z0-9_-]+)\)", v.strip())
                if not m:
                    fail(f"{rel}: non-local url() in {k}: {v[:40]}")
                elif m.group(1) not in ids:
                    fail(f"{rel}: unresolved url(#{m.group(1)}) in {k}")
            if "data:" in v or "base64" in v or "gradient" in v.lower():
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

# masks are expected only for E (negative-space cuts) and D (tray/mono halos); none in masters of A/B/C/F
for rel in mask_use:
    if not (rel.startswith(("icon-e-", "small/e-cutflow", "tray/e-cutflow", "android/e-cutflow", "tray/d-pair", "icon-d-pair", "android/d-pair"))):
        fail(f"unexpected <mask> in {rel}")
notes.append(f"SVG: {len(svg_files)} files parsed, {svg_shape_count} vector shapes; masks only for E cut-outs and D mono halos; "
             f"no raster/gradient/filter/text/script; local url(#id) refs all resolve")

# ============================================================================ 2. PNG exports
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
         f"missing={sorted(set(expected_pngs) - set(actual_pngs))[:5]}, extra={sorted(set(actual_pngs) - set(expected_pngs))[:5]}")

for fn in expected_pngs:
    p = os.path.join(png_dir, fn)
    if not os.path.isfile(p):
        continue
    im = Image.open(p)
    size = int(re.search(r"-(\d+)\.png$", fn).group(1))
    if im.mode != "RGBA":
        fail(f"{fn}: mode {im.mode}, wanted RGBA")
    if im.size != (size, size):
        fail(f"{fn}: size {im.size}, wanted {(size, size)}")
    lo, hi = im.getchannel("A").getextrema()
    if hi != 255 or lo > 8:
        fail(f"{fn}: alpha range {lo}..{hi} (wanted transparent corners -> 0..255)")
notes.append(f"PNG: {len(expected_pngs)} exports present; exact sizes; RGBA; alpha 0..255 (16 px corner min <= 8); no resampling")

# ============================================================================ 3. sheets, HTML refs
SHEETS = [
    dict(png="icon-candidates-comparison.png", html="icon-candidates-comparison.html", w=1800, h=1440,
         cands=OLD_CANDS, band_x=(1035, 1190), icon_x=(990, 1240), spacing=55, ymin=350, label="A-C initial"),
    dict(png="icon-candidates-comparison-6.png", html="icon-candidates-comparison-6.html", w=1800, h=2180,
         cands=CANDS, band_x=(1035, 1250), icon_x=(985, 1260), spacing=53, ymin=300, label="A-F six-way"),
]
for sh in SHEETS:
    p = os.path.join(ROOT, sh["png"])
    if not os.path.isfile(p):
        fail(f"missing {sh['png']}")
        continue
    im = Image.open(p)
    if im.size != (sh["w"], sh["h"]):
        fail(f"{sh['png']}: size {im.size}, wanted {(sh['w'], sh['h'])}")
    if im.mode != "RGB":
        fail(f"{sh['png']}: mode {im.mode}, wanted RGB")
    hp = os.path.join(ROOT, sh["html"])
    if not os.path.isfile(hp):
        fail(f"missing {sh['html']}")
        continue
    h = open(hp, encoding="utf-8").read()
    refs = re.findall(r'src="([^"]+)"', h) + re.findall(r'href="([^"#]+)"', h)
    miss = [r for r in refs if not r.startswith(("http:", "https:", "data:", "mailto:")) and not os.path.isfile(os.path.join(ROOT, r))]
    if miss:
        fail(f"{sh['html']}: missing local refs: {sorted(set(miss))[:8]}")
    for name in sh["cands"]:
        if h.count(f"android/{name}-adaptive-72.svg") < 2:
            fail(f"{sh['html']}: {name} adaptive-72.svg should be used for circle + squircle (>=2)")
        if f"android/{name}-monochrome.svg" not in h:
            fail(f"{sh['html']}: {name} monochrome preview missing")
    notes.append(f"{sh['label']} sheet: {sh['w']}x{sh['h']} RGB; {len(set(refs))} local refs resolve; adaptive-72 x2 + mono x1 per candidate")

# in-context board
CTX_PNG, CTX_HTML, CTX_W, CTX_H = "icon-in-context.png", "icon-in-context.html", 1800, 840
p = os.path.join(ROOT, CTX_PNG)
if not os.path.isfile(p):
    fail("missing icon-in-context.png")
else:
    im = Image.open(p)
    if im.size != (CTX_W, CTX_H) or im.mode != "RGB":
        fail(f"icon-in-context.png: {im.size} {im.mode}, wanted {(CTX_W, CTX_H)} RGB")
hp = os.path.join(ROOT, CTX_HTML)
if os.path.isfile(hp):
    h = open(hp, encoding="utf-8").read()
    refs = re.findall(r'src="([^"]+)"', h)
    miss = [r for r in refs if not r.startswith(("http:", "https:", "data:")) and not os.path.isfile(os.path.join(ROOT, r))]
    if miss:
        fail(f"{CTX_HTML}: missing local refs: {sorted(set(miss))[:8]}")
    for name in CANDS:
        if h.count(f"android/{name}-adaptive-72.svg") < 2:
            fail(f"{CTX_HTML}: {name} adaptive-72.svg should appear for circle + squircle")
    notes.append(f"icon-in-context.png: {CTX_W}x{CTX_H} RGB; {len(set(refs))} local refs resolve; all six candidates placed in Windows + Android contexts")
else:
    fail("missing icon-in-context.html")

# optional supplementary zoom proof (initial A–C only, retained)
pixel_proof = os.path.join(ROOT, "icon-pixel-proof.png")
if os.path.isfile(pixel_proof):
    pp = Image.open(pixel_proof)
    if pp.size != (1540, 860):
        fail(f"icon-pixel-proof.png size {pp.size}, wanted (1540, 860)")
    notes.append("Supplementary zoom proof (initial A-C sheet only): icon-pixel-proof.png 1540x860 (enlarged x3; NOT a 1:1 reference)")

# ============================================================================ 4. 1:1 taskbar matching
BG = {"light": (243, 240, 234), "dark": (30, 36, 39)}  # #F3F0EA / #1E2427
for sh in SHEETS:
    p = os.path.join(ROOT, sh["png"])
    if not os.path.isfile(p):
        continue
    sheet = np.array(Image.open(p).convert("RGB")).astype(np.int16)
    H, W, _ = sheet.shape
    bx0, bx1 = sh["band_x"]
    win = sheet[:, bx0:bx1, :]
    rowcount = (np.abs(win - INK).sum(axis=2) <= 6).sum(axis=1)
    raw, inb = [], False
    for y in range(sh["ymin"], H):
        if rowcount[y] > 2 and not inb:
            s = y
            inb = True
        if inb and (rowcount[y] <= 2 or y == H - 1):
            raw.append((s, y - 1))
            inb = False
    bands = []
    for a, b in raw:
        if bands and a - bands[-1][1] <= 7:
            bands[-1] = (bands[-1][0], b)
        else:
            bands.append((a, b))
    bands = [(a, b) for a, b in bands if b - a >= 15]
    want_n = 2 * len(sh["cands"])
    if len(bands) != want_n:
        fail(f"{sh['png']}: expected {want_n} taskbar icon bands, found {len(bands)}: {bands}")
        continue
    matches = []
    for ci, name in enumerate(sh["cands"]):
        for mi, mode in enumerate(("light", "dark")):
            y0, y1 = bands[2 * ci + mi]
            cy = (y0 + y1) / 2.0
            m = np.abs(sheet[y0:y1 + 1, sh["icon_x"][0]:sh["icon_x"][1], :] - INK).sum(axis=2) <= 6
            xs = np.where(m)[1]
            if len(xs) == 0:
                fail(f"{sh['png']}: no ink pixels in band {name} {mode}")
                continue
            xmax = sh["icon_x"][0] + int(xs.max())
            c32 = xmax - 15
            centers = {"32": c32, "24": c32 - sh["spacing"], "16": c32 - 2 * sh["spacing"]}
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
                matches.append(dict(name=name, size=size, mode=mode, x=bx, y=by, sad=sad,
                                    per_channel=round(sad / npx, 4), ok=ok))
                if not ok:
                    fail(f"{sh['png']}: 1:1 match failed for {name} {size}px {mode}: SAD={sad} at ({bx},{by})")
    ok_n = sum(1 for r in matches if r["ok"])
    worst = max(matches, key=lambda r: r["per_channel"]) if matches else dict(per_channel=0, name="-", size=0, mode="-")
    if ok_n == want_n * 3:
        notes.append(f"1:1 taskbar match [{sh['label']}]: {ok_n}/{want_n*3} icons matched at native size on both strips "
                     f"(16/24/32 x {len(sh['cands'])} candidates x light/dark); worst error {worst['per_channel']:.3f}/channel "
                     f"at {worst['name']} {worst['size']}px {worst['mode']} (tolerance 1.0)")
    for r in matches:
        if not r["ok"]:
            print(f"  FAIL match {r['name']:10s} {r['size']:2d}px {r['mode']:5s} at ({r['x']:4d},{r['y']:4d}) SAD={r['sad']}")
    print(f"  [{sh['label']}] bands: {bands}")

# ============================================================================ 5. Android geometry proof (Edge render at 2x)
try:
    os.makedirs(os.path.join(tempfile.gettempdir(), "lanclip-icon-verify"), exist_ok=True)
    tmpdir = os.path.join(tempfile.gettempdir(), "lanclip-icon-verify")

    def inline_svg(path):
        s = open(path, encoding="utf-8").read()
        s = re.sub(r"<\?xml[^>]*\?>", "", s)
        return s.strip()

    # --- foreground layers at 216x216 (2x of 108 dp), transparent bg
    items, x = [], 0
    for name in CANDS:
        items.append((name, x))
        x += 216 + 20
    parts = ['<!doctype html><html><head><meta charset="utf-8"><style>html,body{margin:0;padding:0;background:transparent;overflow:hidden}svg{position:absolute;display:block}</style></head><body>']
    for name, xx in items:
        svg = inline_svg(os.path.join(ROOT, "android", f"{name}-foreground.svg"))
        svg = svg.replace("<svg ", f'<svg style="left:{xx}px;top:0;width:216px;height:216px" ', 1)
        parts.append(svg)
    parts.append("</body></html>")
    page = os.path.join(tmpdir, "fg.html")
    open(page, "w", encoding="utf-8", newline="\n").write("\n".join(parts))
    shot = os.path.join(tmpdir, "fg.png")
    edge_screenshot(page, shot, x - 20, 216, transparent=True)
    fg_img = Image.open(shot).convert("RGBA")
    for name, xx in items:
        cell = np.array(fg_img.crop((xx, 0, xx + 216, 216)))
        alpha = cell[:, :, 3]
        ys, xs = np.where(alpha > 128)
        if len(xs) == 0:
            fail(f"android/{name}-foreground.svg rendered empty")
            continue
        edge_pts = [(int(xx_) + 0.5, int(yy_) + 0.5) for yy_, xx_ in zip(ys, xs)
                    if xx_ == 0 or yy_ == 0 or xx_ == 215 or yy_ == 215 or alpha[yy_, xx_ - 1] <= 128 or alpha[yy_, xx_ + 1] <= 128 or alpha[yy_ - 1, xx_] <= 128 or alpha[yy_ + 1, xx_] <= 128]
        (c, r) = min_enclosing_circle(edge_pts)
        cd = math.hypot(c[0] - 108, c[1] - 108) / 2.0  # dp
        rd = r / 2.0
        ok = cd <= 1.5 and rd <= 33.3 and rd >= 30.0
        if not ok:
            fail(f"android/{name}-foreground.svg: MEC centre off by {cd:.2f} dp, radius {rd:.2f} dp (target 32 dp, safe <= 33 dp)")
        print(f"  android fg {name:10s} MEC centre offset {cd:.2f} dp, radius {rd:.2f} dp  {'OK' if ok else 'FAIL'}")
    notes.append("Android foreground: 6/6 rendered at 2x; marks MEC-centred (offset <= 1.5 dp) with radius ~32 dp inside the 33 dp safe zone")

    # --- 72 dp previews at 144x144 (2x), opaque ink bg
    items, x = [], 0
    for name in CANDS:
        items.append((name, x))
        x += 144 + 20
    parts = ['<!doctype html><html><head><meta charset="utf-8"><style>html,body{margin:0;padding:0;background:transparent;overflow:hidden}svg{position:absolute;display:block}</style></head><body>']
    for name, xx in items:
        svg = inline_svg(os.path.join(ROOT, "android", f"{name}-adaptive-72.svg"))
        svg = svg.replace("<svg ", f'<svg style="left:{xx}px;top:0;width:144px;height:144px" ', 1)
        parts.append(svg)
    parts.append("</body></html>")
    page = os.path.join(tmpdir, "pv.html")
    open(page, "w", encoding="utf-8", newline="\n").write("\n".join(parts))
    shot = os.path.join(tmpdir, "pv.png")
    edge_screenshot(page, shot, x - 20, 144, transparent=False)
    pv_img = Image.open(shot).convert("RGB")
    for name, xx in items:
        cell = np.array(pv_img.crop((xx, 0, xx + 144, 144))).astype(np.int16)
        if int(np.abs(cell[2, 2] - INK).sum()) > 6:
            fail(f"android/{name}-adaptive-72.svg: background corner is not ink")
        mask = np.abs(cell - INK).sum(axis=2) > 12
        ys, xs = np.where(mask)
        if len(xs) == 0:
            fail(f"android/{name}-adaptive-72.svg: preview content missing")
            continue
        edge_pts = [(int(xx_) + 0.5, int(yy_) + 0.5) for yy_, xx_ in zip(ys, xs)
                    if xx_ == 0 or yy_ == 0 or xx_ == 143 or yy_ == 143 or not mask[yy_, xx_ - 1] or not mask[yy_, xx_ + 1] or not mask[yy_ - 1, xx_] or not mask[yy_ + 1, xx_]]
        (c, r) = min_enclosing_circle(edge_pts)
        cd = math.hypot(c[0] - 72, c[1] - 72) / 2.0
        rd = r / 2.0
        ok = cd <= 1.5 and rd <= 35.5 and rd >= 28.0
        if not ok:
            fail(f"android/{name}-adaptive-72.svg: preview content MEC off by {cd:.2f} dp, radius {rd:.2f} dp (mask radius 36 dp)")
        print(f"  android 72 {name:10s} content MEC offset {cd:.2f} dp, radius {rd:.2f} dp  {'OK' if ok else 'FAIL'}")
    notes.append("Android 72 dp previews: 6/6 ink background + MEC-centred content (radius ~32 dp < 36 dp mask): circle & squircle reveal no clipping")
except Exception as e:  # pragma: no cover
    fail(f"Android geometry proof could not run: {type(e).__name__}: {e}")

# ============================================================================ summary
print("=" * 86)
for n in notes:
    print("-", n)
if problems:
    print("\nFAILED:")
    for p in problems:
        print("  FAIL:", p)
    sys.exit(1)
print("\nALL CHECKS PASSED - Phase 06-R design review assets only (A-F); no production resources touched.")
