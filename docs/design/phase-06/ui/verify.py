# -*- coding: utf-8 -*-
"""Static verification for the Phase 06-R3 UI deliverables (design scope only).

PURE READ-ONLY: this script does NOT start Edge, a browser, or any subprocess; it only
reads files (PNG pixels/dimensions via Pillow + numpy, HTML/JS/Markdown text).
Interactive-browser smoke checks were run separately during design QA (see
docs/roadmap/06-ui-prototypes.md §12.3); they are intentionally not part of this verifier
after the 06-R headless-process review.

Modes:
  python verify.py                     # normal: fixed deliverables must all pass
  python verify.py --negative-control  # run the SAME board-layout checks on the saved
                                       # display:block buggy boards in negative-control/;
                                       # known layout defects MUST be detected -> exit 0

Checks (normal mode):
 1. 16 frame PNGs + 2 eight-screen boards exist with the expected pixel sizes, no stale
    frame PNGs; fixture files exist with their recorded SHA-256 and differ from the
    delivered boards; fixture README present;
 2. local links resolve; no external resources; mock-data hygiene;
 3. icons: exactly A–F candidates (no new candidate), F in use (fallback=false),
    in-context / comparison deliverables + embedding, "不新增候选 / 暂不替换正式应用图标";
 4. 16 states / frame PNG mapping / overview cards / board cells;
 5. R3 SOURCE FIX same-source: frames.css and the three built HTML files contain the
    verbatim frames.css; the `.b-frame-wrap>.win-frame,.b-frame-wrap>.and-frame` rule is
    `display:flex;border-radius:0` (not display:block) in CSS + all three HTML;
 6. R3 REAL BOARD LAYOUT (pixels, not just strings):
      - locate + crop all 8 frames on each board (Windows: titlebar dark-band detection;
        Android: per-cell appbar-band template search, row1 then row2);
      - Windows: sidebar dark band at the bottom of EVERY frame (fixes display:block bug);
      - Android: footer border at y≈772/776, last dark content y≈828, nav/action labels
        inside the bottom band, nothing in the gesture strip, footer cream reaching the
        bottom edge;
      - EVERY board cell is compared 1:1 against its single-frame PNG with an
        anti-alias-tolerant 16×16 block-mean comparison (board frames sit at fractional
        y; no CSS scaling) — thresholds: Windows mean≤1.00, max≤70, blocks>8≤110;
        Android mean≤1.60, max≤130, blocks>8≤120; the buggy fixtures exceed these by a
        wide margin (Windows mean≥2.9, blocks>8≥184; Android mean≥2.1, blocks>8≥176);
      - grid order / cell bounds / board footer present (gap 38/34 px, not clipped);
 7. Android fixed footer/scroll CSS + pixel audit of the 8 single-frame PNGs; R2 copy
    conventions: TTL from creation, offline directions (A7 no offline wait), reserve
    numbers 77/71/90 MB, badge audit (W1/W4/A1 only, incoming pending), three-state
    runtime rule, source-changed wording in frames notes;
 8. R3 source semantics: doc states attribute+identity best-effort (not content hash; no
    pre-read / snapshot; cannot guarantee all content changes; in-place overwrite may be
    missed / not promised / not a failure), integrity = length+SHA-256 only (not source
    version, no fallback), whole-batch 0-byte only for pre-transfer preflight, per-file
    revalidate before read, later-file change keeps saved files / stops that file and
    remaining / partial failure or failed-with-no-file / not "whole-batch 0 bytes",
    integrity vs source-version vs read failure are different causes; old conflating
    wording ("hash 不符", "以最终读取字节的 SHA-256 校验为准", ...) is gone from doc,
    frames notes/comments and HTML; multi-file later-source-change test item present;
 9. design doc sections / numbers / icon application / copy stats / R3 change list;
10. tooling: no CDP / remote-debugging; verify itself imports no subprocess/socket;
    cdp.py / probe.py / copycount.py removed; export.py finally-cleanup + ≤3 attempts.
"""
import hashlib
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[3]
ICONS = ROOT.parent / "icons"
sys.stdout.reconfigure(encoding="utf-8")
NEG = "--negative-control" in sys.argv[1:]

WIN_IDS = ["w1", "w2", "w3", "w4", "w5", "w6", "w7", "w8"]
AND_IDS = ["a1", "a2", "a3", "a4", "a5", "a6", "a7", "a8"]
WIN_FILES = {
    "w1": "w1-connected-clipboard", "w2": "w2-disconnected-devices", "w3": "w3-select-device", "w4": "w4-receive-invite",
    "w5": "w5-transferring", "w6": "w6-partial-failure", "w7": "w7-sender-pending", "w8": "w8-transfer-disabled",
}
AND_FILES = {
    "a1": "a1-connected-clipboard", "a2": "a2-disconnected", "a3": "a3-select-device", "a4": "a4-receive-invite",
    "a5": "a5-transferring", "a6": "a6-partial-failure", "a7": "a7-sender-pending", "a8": "a8-transfer-disabled",
}

# negative-control fixtures: the display:block buggy boards committed at d1db9cb (06-R2)
FIXTURE_SHA = {
    "negative-control/windows-board-display-block.png": "ff3f54ad6c8cb6ce67704d6fcc982db0d60c72bbae6976fa44daa0932954cf6d",
    "negative-control/android-board-display-block.png": "1381b25f8380d92f2bd88c5c80ee507c90529be96f6b2238be2e9ba3e11a3747",
}

# board layout geometry (1:1 CSS px, no scaling; see 06-ui-prototypes.md §12.3)
WIN_COLS = [60, 1504]          # board padding-left 60 + 1360 + column-gap 84
WIN_PITCH = 1038               # label 58 + frame 860 + caption 84 + row-gap 36
AND_COLS = [52, 500, 947, 1395]  # 393px frames in the 4-column Android grid
AND_PITCH = 1036               # label 42 + frame 852 + caption 112 + row-gap 30
WIN_TOL = dict(mean=1.00, max=70, gt8=110)
AND_TOL = dict(mean=1.60, max=130, gt8=120)


def rgb(p):
    return np.asarray(Image.open(p).convert("RGB"), dtype=np.float32)


def gray(p):
    return np.asarray(Image.open(p).convert("L"), dtype=np.float32)


def blur16(a):
    h, w = a.shape[:2]
    h2, w2 = h // 16 * 16, w // 16 * 16
    return a[:h2, :w2].reshape(h2 // 16, 16, w2 // 16, 16, 3).mean(axis=(1, 3))


def b16_metrics(crop, single):
    bc, bs = blur16(crop), blur16(single)
    bd = np.abs(bc - bs).max(axis=2)
    return dict(mean=float(np.abs(bc - bs).mean()), max=float(bd.max()), gt8=int((bd > 8).sum()))


def win_origins(board_rgb):
    """Locate the 8 Windows frames: titlebar = rows with >1000 dark pixels; x = dark columns."""
    dark = board_rgb.sum(axis=2) < 130
    rows = np.where(dark.sum(axis=1) > 1000)[0]
    groups = []
    for y in rows:
        if groups and y == groups[-1][-1] + 1:
            groups[-1].append(int(y))
        else:
            groups.append([int(y)])
    groups = [g for g in groups if len(g) >= 30]
    origins = []
    for g in groups:
        colfrac = dark[g[0]:g[-1] + 1].mean(axis=0)
        cols = np.where(colfrac > 0.5)[0]
        runs = []
        for x in cols:
            if runs and x <= runs[-1][1] + 8:
                runs[-1][1] = int(x)
            else:
                runs.append([int(x), int(x)])
        runs = [r for r in runs if r[1] - r[0] > 500]
        for r in runs:
            origins.append((r[0], g[0]))
    return origins


def _find_band(board_g, single_g, col_x, y_lo, y_hi):
    """Match the status+appbar band (rows 34..78 of the single frame) around a column."""
    t = single_g[34:78, 10:383]
    best = (1e9, (col_x, y_lo))
    for y in range(y_lo, y_hi + 1):
        for dx in (-2, -1, 0, 1, 2):
            reg = board_g[y + 34:y + 78, col_x + dx + 10:col_x + dx + 383]
            if reg.shape != t.shape:
                continue
            d = float(np.abs(reg - t).mean())
            if d < best[0]:
                best = (d, (col_x + dx, y))
    return best[1]


def and_origins(board_g):
    """Locate the 8 Android frames via the appbar band (identical in fixed & display:block)."""
    origins = []
    for ci in range(4):
        single = gray(ROOT / "android-states" / (AND_FILES[AND_IDS[ci]] + ".png"))
        origins.append(_find_band(board_g, single, AND_COLS[ci], 150, 430))
    for ci in range(4):
        single = gray(ROOT / "android-states" / (AND_FILES[AND_IDS[4 + ci]] + ".png"))
        y1 = origins[ci][1]
        origins.append(_find_band(board_g, single, AND_COLS[ci], y1 + 1016, y1 + 1056))
    return origins


def board_checks(kind, rel):
    """Real pixel/layout checks for one 8-screen board. Returns list of result dicts."""
    res = []
    p = ROOT / rel
    b = rgb(p)
    H, W = b.shape[:2]
    if kind == "win":
        origins = win_origins(b)
        fw, fh = 1360, 860
        ids, files, tol = WIN_IDS, WIN_FILES, WIN_TOL
        cols = WIN_COLS
        pitch = WIN_PITCH
        row1 = origins[0][1] if origins else 0
        expected = [(cols[i % 2], row1 + pitch * (i // 2)) for i in range(8)]
    else:
        origins = and_origins(gray(p))
        fw, fh = 393, 852
        ids, files, tol = AND_IDS, AND_FILES, AND_TOL
        cols = AND_COLS
        pitch = AND_PITCH
        row1 = origins[0][1] if origins else 0
        expected = [(cols[i % 4], row1 + pitch * (i // 4)) for i in range(8)]

    res.append(dict(ok=len(origins) == 8, code="cells-located", cell="-",
                    msg=f"{kind}: located {len(origins)}/8 frames on the board by pixel anchors (no CSS scaling; 1:1)"))

    for i, sid in enumerate(ids):
        if i >= len(origins):
            res.append(dict(ok=False, code="cell-vs-single", cell=sid, msg=f"{sid}: frame not located on board"))
            continue
        x, y = origins[i]
        single = rgb(ROOT / ("windows-states" if kind == "win" else "android-states") / (files[sid] + ".png"))
        in_bounds = (x >= 0 and y >= 0 and x + fw <= W and y + fh <= H)
        res.append(dict(ok=in_bounds, code="frame-in-bounds", cell=sid,
                        msg=f"{sid}: frame at ({x},{y}) {fw}×{fh} inside board {W}×{H} (no clipping)"))
        expx, expy = expected[i]
        res.append(dict(ok=(abs(x - expx) <= 2 and abs(y - expy) <= 2), code="grid-order", cell=sid,
                        msg=f"{sid}: grid/order pos ({x},{y}) ≈ expected ({expx},{expy}) (reading order)"))
        if not in_bounds:
            continue
        crop = b[y:y + fh, x:x + fw]
        m = b16_metrics(crop, single)
        ok = m["mean"] <= tol["mean"] and m["max"] <= tol["max"] and m["gt8"] <= tol["gt8"]
        res.append(dict(ok=ok, code="cell-vs-single", cell=sid,
                        msg=f"{sid}: board cell vs single 1:1 (16×16 blocks) mean={m['mean']:.2f} max={m['max']:.0f} gt8={m['gt8']} "
                            f"(tol mean≤{tol['mean']}, max≤{tol['max']}, gt8≤{tol['gt8']})"))
        if kind == "win":
            band = crop[820:854, 10:210]
            frac = float((band.sum(axis=2) < 210).mean())
            res.append(dict(ok=frac >= 0.80, code="win-sidebar-bottom", cell=sid,
                            msg=f"{sid}: Windows sidebar dark fraction at frame bottom (y 820–853, x 10–209) = {frac:.3f} ≥ 0.80 (sidebar reaches bottom)"))
        else:
            dark_rows = np.where((crop.sum(axis=2) < 430).sum(axis=1) >= 2)[0]
            last = int(dark_rows[-1]) if len(dark_rows) else -1
            res.append(dict(ok=(825 <= last <= 840), code="footer-at-bottom", cell=sid,
                            msg=f"{sid}: Android last dark content row = y{last} (expect 825–840; footer pinned at bottom)"))
            border = [yy for yy in range(740, 800) if int(crop[yy, 4].sum()) < 700]
            b0 = border[0] if border else None
            res.append(dict(ok=(b0 is not None and 771 <= b0 <= 778), code="footer-border", cell=sid,
                            msg=f"{sid}: Android footer top border at y={b0} (expect 771–778: tab 776, step 772; board subpixel 777)"))
            d800 = int(((crop.sum(axis=2) < 430).sum(axis=1) >= 2)[800:840].sum())
            res.append(dict(ok=(d800 >= 10), code="nav-action-in-footer", cell=sid,
                            msg=f"{sid}: Android nav labels / action buttons rows in y 800–839 = {d800} (expect ≥10)"))
            dpos = int(((crop.sum(axis=2) < 430).sum(axis=1) >= 2)[843:].sum())
            res.append(dict(ok=(dpos == 0), code="gesture-strip-clear", cell=sid,
                            msg=f"{sid}: Android gesture strip y 843–851 dark rows = {dpos} (expect 0; nothing below footer)"))
            bottom = crop[848, 30]
            res.append(dict(ok=(float(bottom.min()) >= 245), code="footer-bg-at-bottom", cell=sid,
                            msg=f"{sid}: Android footer background at bottom edge (x30,y848) = {tuple(int(v) for v in bottom)} (cream ≥245; paper would be 234)"))

    # board footer visible / not clipped: last dark row is the footer text, gap = design bottom padding
    dark_rows = np.where((b.sum(axis=2) < 430).sum(axis=1) >= 2)[0]
    last_dark = int(dark_rows[-1]) if len(dark_rows) else -1
    gap = H - 1 - last_dark
    res.append(dict(ok=(30 <= gap <= 45 and int(((b.sum(axis=2) < 430).sum(axis=1) >= 2)[H - 100:].sum()) >= 5),
                    code="board-footer", cell="-",
                    msg=f"{kind}: board footer present / not clipped (last dark row y={last_dark}, gap to bottom={gap}px; expect 30–45)"))
    return res


# ============================================================ negative-control mode
if NEG:
    print("MODE: --negative-control  (saved display:block buggy boards; defects MUST be detected)")
    print("Fixtures are kept only as negative controls; they are NOT deliverables.")
    all_ok = True
    for kind, rel in [("win", "negative-control/windows-board-display-block.png"),
                      ("android", "negative-control/android-board-display-block.png")]:
        if not (ROOT / rel).exists():
            print("NEGATIVE CONTROL: FAIL — missing fixture " + rel)
            all_ok = False
            continue
        res = board_checks(kind, rel)
        fails = [r for r in res if not r["ok"]]
        for r in res:
            tag = "NEG-DETECTED (expected FAIL)" if not r["ok"] else "NEG-PASS (not a defect indicator)"
            print(tag + " " + r["msg"])
        codes = {r["code"] for r in fails}
        need = {"win": {"cell-vs-single", "win-sidebar-bottom"},
                "android": {"cell-vs-single", "footer-at-bottom", "footer-border", "nav-action-in-footer", "footer-bg-at-bottom"}}[kind]
        valid = need <= codes
        print(f"NEGATIVE-CHECK {kind}: {len(fails)}/{len(res)} checks FAILED; defect indicators {sorted(need)} detected={need <= codes} -> {'OK' if valid else 'NOT EFFECTIVE'}")
        all_ok = all_ok and valid
    print("\nNEGATIVE CONTROL:", "PASS — display:block buggy boards are detected by the same layout checks; normal mode must pass on fixed boards." if all_ok
          else "FAIL — negative control did not detect the known defects.")
    sys.exit(0 if all_ok else 1)

# ============================================================ normal mode
ok = True


def check(cond, msg):
    global ok
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond:
        ok = False


def sha256(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


# ---------------------------------------------------------------- 1) PNGs
expected = {
    "windows-states/w1-connected-clipboard.png": (1360, 860),
    "windows-states/w2-disconnected-devices.png": (1360, 860),
    "windows-states/w3-select-device.png": (1360, 860),
    "windows-states/w4-receive-invite.png": (1360, 860),
    "windows-states/w5-transferring.png": (1360, 860),
    "windows-states/w6-partial-failure.png": (1360, 860),
    "windows-states/w7-sender-pending.png": (1360, 860),
    "windows-states/w8-transfer-disabled.png": (1360, 860),
    "android-states/a1-connected-clipboard.png": (393, 852),
    "android-states/a2-disconnected.png": (393, 852),
    "android-states/a3-select-device.png": (393, 852),
    "android-states/a4-receive-invite.png": (393, 852),
    "android-states/a5-transferring.png": (393, 852),
    "android-states/a6-partial-failure.png": (393, 852),
    "android-states/a7-sender-pending.png": (393, 852),
    "android-states/a8-transfer-disabled.png": (393, 852),
    "windows-board.png": (2880, 4539),
    "android-board.png": (1840, 2389),
}
for rel, wh in expected.items():
    p = ROOT / rel
    if not p.exists():
        check(False, f"missing {rel}")
        continue
    with Image.open(p) as im:
        check(im.size == wh, f"{rel} {im.size} == {wh} ({p.stat().st_size // 1024} KB)")

frame_names = {Path(k).name for k in expected if k.startswith(("windows-states/", "android-states/"))}
extra = [p.name for p in (ROOT / "windows-states").glob("*.png") if p.name not in frame_names]
extra += [p.name for p in (ROOT / "android-states").glob("*.png") if p.name not in frame_names]
check(not extra, "no unexpected frame PNGs in windows-states/ or android-states/" + (f" extra={extra}" if extra else ""))

# ---------------------------------------------------------------- 1b) negative-control fixtures
for rel, want in FIXTURE_SHA.items():
    p = ROOT / rel
    if not p.exists():
        check(False, f"negative-control fixture missing: {rel}")
        continue
    got = sha256(p)
    check(got == want, f"negative-control fixture SHA-256 matches d1db9cb buggy board: {Path(rel).name} ({got[:12]}…)")
    check(p.name in ("windows-board-display-block.png", "android-board-display-block.png") and "negative-control/" in rel,
          f"fixture is under negative-control/ (not a deliverable): {rel}")
cur_win, cur_and = sha256(ROOT / "windows-board.png"), sha256(ROOT / "android-board.png")
check(cur_win != FIXTURE_SHA["negative-control/windows-board-display-block.png"] and cur_and != FIXTURE_SHA["negative-control/android-board-display-block.png"],
      "delivered boards differ from the buggy fixtures (fixed output is not the control)")
neg_readme = ROOT / "negative-control" / "README.md"
check(neg_readme.exists(), "negative-control/README.md exists")
if neg_readme.exists():
    rt = neg_readme.read_text(encoding="utf-8")
    for phrase in ["display:block", "display:flex", "负向", "--negative-control", "d1db9cb", "不是交付"]:
        check(phrase in rt, f"negative-control/README.md documents: {phrase}")

# ---------------------------------------------------------------- 2) links / external
pages = ["ui-prototype.html", "overview.html", "capture.html"]
for page in pages:
    html = (ROOT / page).read_text(encoding="utf-8")
    refs = set(re.findall(r'(?:href|src)="([^"]+)"', html))
    missing = []
    for r in sorted(refs):
        if r.startswith("#") or r.startswith("http") or r.startswith("mailto:") or r.startswith("data:"):
            continue
        if not (ROOT / r.split("#")[0]).resolve().exists():
            missing.append(r)
    check(not missing, f"{page}: all local links resolve ({len(refs)} refs)" + (f" missing={missing}" if missing else ""))
    ext = re.findall(r'(?:src|href)="(https?://[^"]+)"', html)
    ext_css = re.findall(r"@import\s|url\(\s*['\"]?https?://", html)
    check(not ext and not ext_css, f"{page}: no external http(s) resources / web fonts")

# ---------------------------------------------------------------- 3) icons: F in use; A–F only; no new candidate; no production replacement
brand_js = (ROOT / "assets/brand-icon.js").read_text(encoding="utf-8")
check('"id": "F"' in brand_js and '"file": "icon-f-screenlink.svg"' in brand_js and '"fallback": false' in brand_js,
      "brand icon = recommended candidate F (icon-f-screenlink.svg, fallback=false)")
check('"lightFile": "icon-f-screenlink-light.svg"' in brand_js and "viewBox" in brand_js and "0 0 512 512" in brand_js,
      "brand icon carries F light variant + 512 viewBox inline SVG")
for icon_rel in ["icon-f-screenlink.svg", "icon-f-screenlink-light.svg", "small/f-screenlink-16.svg",
                 "tray/f-screenlink-16.svg", "android/f-screenlink-adaptive-72.svg"]:
    check((ICONS / icon_rel).exists(), f"icon deliverable exists: icons/{icon_rel}")
masters = sorted(p.name for p in ICONS.glob("icon-*.svg") if p.is_file() and not p.name.endswith("-light.svg"))
check(masters == ["icon-a-linked.svg", "icon-b-flow.svg", "icon-c-modules.svg", "icon-d-pair.svg", "icon-e-cutflow.svg", "icon-f-screenlink.svg"],
      f"icon candidates are exactly A–F (6 masters, no new candidate): {masters}")
check(not list(ICONS.rglob("icon-g*")), "no icon-g* candidate added under docs/design/phase-06/icons/")
context_png = ICONS / "icon-in-context.png"
if context_png.exists():
    with Image.open(context_png) as im:
        check(im.size == (1800, 840), f"icon-in-context.png {im.size} == (1800, 840) ({context_png.stat().st_size // 1024} KB)")
else:
    check(False, "icon-in-context.png missing from docs/design/phase-06/icons/")
comparison_png = ICONS / "icon-candidates-comparison-6.png"
if comparison_png.exists():
    with Image.open(comparison_png) as im:
        check(im.size == (1800, 2180), f"icon-candidates-comparison-6.png {im.size} == (1800, 2180)")
else:
    check(False, "icon-candidates-comparison-6.png missing")
overview_html = (ROOT / "overview.html").read_text(encoding="utf-8")
check("../icons/icon-in-context.png" in overview_html, "overview embeds ../icons/icon-in-context.png (A–F in real UI contexts)")
check('id="icons"' in overview_html and "候选图标在界面中的应用" in overview_html and "F「双屏一线" in overview_html,
      "overview has the 候选图标在界面中的应用 section with F as current recommendation")
check("不新增" in overview_html and "暂不替换正式应用图标" in overview_html,
      "overview states: no new candidate / formal app icon not replaced yet (R2/R3)")
check(overview_html.count('class="ov-card"') == 16, f"overview has 16 screen cards (found {overview_html.count('class=\"ov-card\"')})")
for rel in expected:
    if rel.endswith(".png"):
        check(rel in overview_html, f"overview links {rel}")

# ---------------------------------------------------------------- 4) 16 states / frames
frames_js = (ROOT / "assets/frames.js").read_text(encoding="utf-8")
for sid in ["w1", "w2", "w3", "w4", "w5", "w6", "w7", "w8", "a1", "a2", "a3", "a4", "a5", "a6", "a7", "a8"]:
    check(re.search(r"id: '" + sid + r"'", frames_js) is not None, f"frames.js defines state {sid.upper()}")
png_refs = re.findall(r"png: '([^']+\.png)'", frames_js)
state_pngs = {k for k in expected if k.startswith(("windows-states/", "android-states/"))}
check(len(png_refs) == 16 and set(png_refs) == state_pngs,
      f"frames.js maps 16 states to the 16 frame PNG paths ({len(png_refs)})")
all_html = "".join((ROOT / p).read_text(encoding="utf-8") for p in ["ui-prototype.html", "overview.html"])
check(all_html.count("icon-f-screenlink") >= 1, "pages reference icon-f-screenlink (F)")

ORDER = ["winW1", "winW2", "winW3", "winW4", "winW5", "winW6", "winW7", "winW8",
         "andA1", "andA2", "andA3", "andA4", "andA5", "andA6", "andA7", "andA8"]


def raw_region(name):
    i = frames_js.index("function " + name + "()")
    k = ORDER.index(name)
    if k + 1 < len(ORDER):
        j = frames_js.index("function " + ORDER[k + 1] + "()", i + 1)
    else:
        j = frames_js.index("/* ============================ state metadata", i)
    return frames_js[i:j]


def body(name):
    return re.sub(r"/\*.*?\*/", "", raw_region(name), flags=re.S)


# ---------------------------------------------------------------- 5) R3 CSS fix same-source
css = (ROOT / "assets/frames.css").read_text(encoding="utf-8")
FLEX_RULE = ".b-frame-wrap>.win-frame,.b-frame-wrap>.and-frame{display:flex;border-radius:0}"
BLOCK_RULE = ".b-frame-wrap>.win-frame,.b-frame-wrap>.and-frame{display:block;border-radius:0}"
check(css.count(FLEX_RULE) == 1, "frames.css: board frame rule is display:flex;border-radius:0 (1 occurrence)")
check(BLOCK_RULE not in css, "frames.css: buggy display:block;border-radius:0 override is gone")
for page in pages:
    html = (ROOT / page).read_text(encoding="utf-8")
    check(css.strip() in html, f"{page}: embeds frames.css verbatim (single source of truth)")
    check(html.count(FLEX_RULE) == 1 and BLOCK_RULE not in html, f"{page}: inline CSS has the flex rule and no display:block override")
check(".b-frame-android>.and-frame{border-radius:26px}" in css, "frames.css: Android board frame rounding kept (style unchanged)")
check("display:block" in css and FLEX_RULE in css, "frames.css: display:block only remains for unrelated elements (e.g. .board), not the frame rule")
check(FLEX_RULE in css and css.index(FLEX_RULE) > css.index(".b-frame-win{"), "CSS order: frame rule appears after .b-frame-win/.b-frame-android sizing")

# ---------------------------------------------------------------- 6) R3 real board layout checks (pixels)
print("  [board] locating frames + comparing 8+8 cells with single-frame PNGs (1:1, 16×16 block tolerance)…")
for kind, rel in [("win", "windows-board.png"), ("android", "android-board.png")]:
    res = board_checks(kind, rel)
    for r in res:
        check(r["ok"], r["msg"])
    # concise summary with located origins (shows the grid actually used)
    b = rgb(ROOT / rel)
    origins = win_origins(b) if kind == "win" else and_origins(gray(ROOT / rel))
    print(f"  [board] {kind}: origins={origins}")

# ---------------------------------------------------------------- 6b) Android fixed layout CSS + single-frame pixel audit
for marker, label in [
    (".and-scroll{", "CSS .and-scroll (independent scroll region)"),
    ("overflow-y:auto", "CSS scroll region overflow-y:auto"),
    (".and-scroll-inner{", "CSS .and-scroll-inner (flex column, padding)"),
    (".and-footer{", "CSS .and-footer (fixed footer block)"),
    (".and-footer .and-nav{", "CSS bottom nav inside .and-footer"),
    (".and-footer .and-actionbar{", "CSS action bar inside .and-footer"),
    (".and-footer .and-gesture{", "CSS gesture strip inside .and-footer"),
    ("env(safe-area-inset-bottom", "CSS safe-area env(safe-area-inset-bottom, 0px)"),
    (".and-scroll-inner.a-vcenter{", "CSS .a-vcenter (short content vertically centred)"),
    ("flex:1 1 auto;min-height:0", "CSS scroll region flex:1 + min-height:0"),
]:
    check(marker in css, label)
check(frames_js.count("'<div class=\"and-scroll\"><div class=\"and-scroll-inner'") == 2,
      "both Android frame builders render .and-scroll > .and-scroll-inner")
check("'<div class=\"and-footer\">' + andNav(o.active, o.badge)" in frames_js,
      "tab frames put the bottom nav inside .and-footer (outside scroll region)")
check("'<div class=\"and-footer\">' + o.bar" in frames_js,
      "step frames put the action bar inside .and-footer (outside scroll region)")
check("'<div class=\"and-content\">'" not in frames_js, "old .and-content wrapper no longer used by frame builders")
check(frames_js.index("'<div class=\"and-scroll\">") < frames_js.index("'<div class=\"and-footer\">"),
      "frame builders emit .and-scroll before .and-footer (footer after content)")
check(frames_js.count("scrollClass: ' a-vcenter'") == 6, "A2–A7 use .a-vcenter (6 scrollClass declarations)")
check("scrollClass" not in body("andA1") and "scrollClass" not in body("andA8"),
      "A1 top-filled and A8 self-centred do not use .a-vcenter")
check(".a-ph-wrap" in css and "flex:1 1 auto" in css, "A8 placeholder wrapper grows to centre inside the scroll region")

for rel in [k for k in expected if k.startswith("android-states/")]:
    p = ROOT / rel
    with Image.open(p) as im:
        rgbim = im.convert("RGB")
        w, h = rgbim.size
        px = rgbim.load()

        def dark_count(y):
            return sum(1 for x in range(w) if sum(px[x, y]) < 430)

        last = max(y for y in range(h) if dark_count(y) >= 2)
        border_rows = [y for y in range(740, 800) if sum(px[4, y]) < 700]
        name = Path(rel).stem.split("-")[0]
        check(820 <= last <= 842, f"{name}: last dark content row y={last} sits in bottom nav/action bar band (820–842)")
        check(any(dark_count(y) > 0 for y in range(800, 840)), f"{name}: nav labels / action buttons present at y 800–839 (footer pinned at bottom)")
        check(not any(dark_count(y) > 0 for y in range(843, h)), f"{name}: no text/buttons in bottom 9px (gesture strip / safe area, y 843–851)")
        check(border_rows and border_rows[0] in (772, 776), f"{name}: footer top border at y={border_rows[0] if border_rows else None} (772 step / 776 tab)")
        check(all(c >= 235 for c in px[4, 850]), f"{name}: footer background reaches the bottom edge (pixel y=850 is cream)")

# ---------------------------------------------------------------- 7) copy: TTL / directions / reserve / badge / three-state
check("lanclip://" not in all_html, "no pairing URI in prototype pages")
check("secret=" not in all_html, "no 'secret=' placeholder in prototype pages")
check("000 000" in all_html and "演示占位" in all_html, "pairing code is a marked placeholder")
check("示例图案 · 不可扫码" in all_html, "QR is explicitly a non-scannable placeholder")
for bad in ["24 小时", "24 h", "ZPW-Laptop", "本地历史 8 条", "离线也能用本地历史", "只选在线目标", "离线，暂时不能发送", "上线后", "待处理邀请", "12 个状态"]:
    check(bad not in all_html, f"overruled old copy absent: {bad}")
check("自创建起 10 分钟" in all_html and "自创建起 10 分钟内有效" in all_html, "TTL copy: 自创建起 10 分钟内有效 (from invitation creation)")
check("上线后 10 分钟内可接受" not in all_html and "上线后" not in all_html, "old '上线后 10 分钟内可接受' wording is gone")
for phrase in [
    "10 分钟内有效", "还剩 9 分 42 秒",
    "离线也可发送", "有效期内上线即可接受",
    "电脑离线时不能发送，也不会排队",
    "一次只连接一台",
    "离线期间不保存历史",
    "文件传输将在后续版本启用",
    "仅剪贴板",
    "已发送 ≠ 已保存",
    "等待对方接受", "正在发送", "等待对方保存",
    "文件凭据 401",
    "打开所在位置", "校验通过并写入后",
]:
    check(phrase in all_html, f"copy convention present: {phrase}")

w3, w4, w5, w7 = body("winW3"), body("winW4"), body("winW5"), body("winW7")
a2, a3, a4, a5, a7 = body("andA2"), body("andA3"), body("andA4"), body("andA5"), body("andA7")
check("自创建起 10 分钟内有效" in w3 and "离线也可发送" in w3 and "有效期内上线即可接受" in w3, "W3: TTL from creation + offline phone selectable (有效期内上线即可接受)")
check("上线后" not in w3 and "离线也可等待" not in w3, "W3: no 上线后 / no offline-wait phrase (only '离线也可发送')")
check("自创建起 10 分钟内有效" in w4 and "预计需预留约" in w4 and "90 MB" in w4 and "64 MiB" in w4, "W4: TTL from creation + 预计需预留约 90 MB（含 64 MiB 余量）")
check("需预留约 90 MB" in w5, "W5: 需预留约 90 MB hint present")
check("自创建起 10 分钟内有效" in w7 and "手机A 离线也可等待" in w7 and "有效期内上线即可接受" in w7, "W7 (PC→phone): TTL from creation + 手机A 离线也可等待；有效期内上线即可接受")
check("上线后" not in w7, "W7: no 上线后 wording")
check("设计对照" in w7 and "运行时只显示当前状态" in w7 and "三态同屏" in w7, "W7 subtitle: 设计对照 + 运行时只显示当前状态")
check("自创建起 10 分钟内有效" in a4 and "预计需预留约 77 MB" in a4 and "暂存与最终文件短暂并存，另含 64 MiB 余量" in a4 and "可用 38.2 GB" in a4,
      "A4: TTL from creation + 预计需预留约 77 MB + 暂存与最终文件短暂并存，另含 64 MiB 余量 + 可用 38.2 GB")
check("预留约 77 MB" in a5, "A5: 预留约 77 MB hint present")
check("自创建起 10 分钟内有效" in a3 and "电脑离线时不能发送，也不会排队" in a3 and "只连接这一台电脑" in a3,
      "A3 (phone→PC): TTL from creation + 电脑离线时不能发送，也不会排队 + 只连接这一台电脑")
check("离线也可等待" not in a3 and "离线也可发送" not in a3 and "上线即可接受" not in a3, "A3: no offline-wait / offline-send wording (phone→PC cannot send offline)")
check("电脑离线时不能发送文件，也不会排队" in a2 and "离线也可等待" not in a2 and "离线也可发送" not in a2,
      "A2: offline empty state explicitly says 电脑离线时不能发送文件，也不会排队; no offline wait")
a7_no_comments = body("andA7")
check("电脑离线后无法接受" in a7_no_comments and "重连后再发送" in a7_no_comments, "A7 (phone→PC): 电脑离线后无法接受；可取消，重连后再发送")
check(all(x not in a7_no_comments for x in ["离线也可等待", "离线也可发送", "上线即可接受", "上线后", "离线等待"]),
      "A7 body contains NO offline-wait / offline-send / 上线 wording (phone→PC direction)")
check("自创建起 10 分钟内有效" in a7_no_comments and "设计对照" in a7_no_comments and "运行时只显示当前" in a7_no_comments,
      "A7: TTL from creation + 设计对照 + 运行时只显示当前态")
check("A7 = 手机 → 电脑方向。三态并排仅为设计对照（评审稿）；真实运行时只显示当前状态。" in frames_js and "不要把 W7 的「离线也可等待」用到这里" in frames_js,
      "A7 HTML comment: phone→PC direction + 三态并排仅为设计对照 + do not use offline-wait here")
check("W7 = 电脑 → 手机方向。三态并排仅为设计对照（评审稿）；真实运行时只显示当前状态。" in frames_js,
      "W7 HTML comment: PC→phone direction + 三态并排仅为设计对照")

# badge audit
badge_expect = {"winW1": 1, "winW2": None, "winW3": None, "winW4": 1, "winW5": None, "winW6": None, "winW7": None, "winW8": None,
                "andA1": 1, "andA2": None, "andA3": None, "andA4": None, "andA5": None, "andA6": None, "andA7": None, "andA8": None}
for fn, exp in badge_expect.items():
    m = re.search(r"badge:\s*(\d+)", body(fn))
    got = int(m.group(1)) if m else None
    check(got == exp, f"badge audit {fn}: badge={got} expected={exp}")
check('条待确认邀请' in frames_js and "条待处理邀请" not in frames_js, "badge aria-label says 条待确认邀请 (not 待处理邀请)")
for phrase in ["待确认邀请", "pending invitations", "incoming pending invitations", "本机作为接收方的待确认邀请"]:
    check(phrase in all_html, f"overview/R2/R3 strip states badge rule: {phrase}")

# three-state runtime rule
check(all_html.count("三态并排仅为设计对照") >= 2, "overview + pages state 三态并排仅为设计对照")
check("运行时只显示当前" in all_html, "overview/pages state 运行时只显示当前状态/当前一态")
check("设计对照：三态同屏；运行时只显示当前状态。" in w7, "W7 subtitle carries design-vs-runtime note")
check("设计对照：三态同屏，运行时只显示当前态" in a7_no_comments, "A7 subtitle carries design-vs-runtime note")
check("设计对照：运行时只显示当前一态" in frames_js, "W7/A7 note under cards says 运行时只显示当前一态")
check(all_html.count("设计对照") >= 8, "design-comparison wording present across overview/pages")

# R2 source-changed wording still present in frames notes (R3 note includes the same exact sentences)
for phrase in ["源文件已变更或不存在，请重新选择文件并发送新邀请", "源文件已变更或不存在，未保存", "请发送方重新选择文件并发送新邀请", "重新选择文件并发送新邀请"]:
    check(phrase in frames_js, f"source-changed wording in states notes: {phrase}")
check(frames_js.count("源文件变更变体") >= 2, "W6 and A6 states notes both carry the source-changed variant (no new screen)")
for gone in ["CROSS-ENTRY", "BEFORE YOU ACCEPT", "SENDER VIEW", "发出邀请之后", "接受之后会发生什么", "RULE · 设计规则", "WHY IT WORKS", "HOW IT WORKS", "TRANSMISSION RULES"]:
    check(gone not in all_html, f"removed explainer block absent: {gone}")

# ---------------------------------------------------------------- 7b) R3 source semantics: frames notes/comments + absence of conflating wording
for phrase in ["不能保证识别所有内容变化", "原地覆盖", "不证明字节是邀请创建时的版本", "完整性失败是另一失败原因", "整批 0 字节", "已 saved 保留", "不追溯", "不回滚", "不重传", "每个文件开始读取前再次 revalidate"]:
    check(phrase in frames_js, f"R3 source-semantics phrase in frames.js notes/comments: {phrase}")
for bad in ["hash 不符", "以最终读取字节的 SHA-256 校验为准", "读错误 / hash 不符", "传输中检测到变更 / 读错误"]:
    check(bad not in frames_js, f"old conflating source/hash wording absent from frames.js: {bad}")
check("SHA-256" in frames_js and "传输完整性" in frames_js and "不是内容哈希" in frames_js, "frames.js comment: attributes+identity vs SHA-256 integrity distinction")

# ---------------------------------------------------------------- 8) A4/W4 reserve arithmetic
SIGMA_A4 = 4.2 + 1.8
SMAX_A4 = 4.2
MIB64 = 64 * 1.048576
target_a4 = SIGMA_A4 + SMAX_A4 + MIB64
private_a4 = SMAX_A4 + MIB64
sigma_w4 = 18.4 + 4.2 + 0.012
target_w4 = sigma_w4 + MIB64
print(f"  [calc] A4 ΣS={SIGMA_A4:.3f} Smax={SMAX_A4} 64MiB={MIB64:.6f} → target={target_a4:.6f} MB ≈ {round(target_a4)} MB; private={private_a4:.6f} MB ≈ {private_a4:.1f} MB")
print(f"  [calc] W4 ΣS={sigma_w4:.3f} + 64MiB = {target_w4:.6f} MB ≈ {round(target_w4)} MB")
check(round(target_a4) == 77 and abs(target_a4 - 77.308864) < 1e-6, "A4 target-volume formula: 6.0 + 4.2 + 67.108864 = 77.308864 → 77 MB")
check(abs(private_a4 - 71.308864) < 1e-6 and round(private_a4) == 71, "A4 app-private volume: 4.2 + 67.108864 = 71.308864 ≈ 71 MB")
check(round(target_w4) == 90 and abs(target_w4 - 89.720864) < 1e-6, "W4 target dir: 22.612 + 67.108864 = 89.720864 → 90 MB")
check(frames_js.count("预计需预留约 77 MB") >= 2, "A4 displays 预计需预留约 77 MB")

# ---------------------------------------------------------------- 9) design doc
doc = REPO / "docs/roadmap/06-ui-prototypes.md"
d = ""
if doc.exists():
    d = doc.read_text(encoding="utf-8")
    check(True, f"design doc exists: {doc.relative_to(REPO)} ({len(d)} chars)")
    required = [
        "06-R3", "06-R2", "06-R", "16", "W7", "W8", "A7", "A8", "发送等待", "文件传输未启用", "占位",
        "10 分钟", "自创建起", "自邀请创建时间起算 10 分钟", "自创建起 10 分钟内有效",
        "离线也可发送", "不能发送", "无队列", "一台电脑", "离线缓存", "401", "文件凭据",
        "候选图标在界面中的应用", "icon-in-context.png", "icon-f-screenlink.svg", "双屏一线",
        "接收文件如何从剪贴板页看见", "评审问题", "文案", "辅助",
        "6202", "3143", "2159", "5117",
        # R2
        "incoming pending invitations", "只统计本机作为接收方的待确认邀请", "pending invitations",
        "A7 不", "电脑→手机", "手机→电脑", "离线等待",
        "预计需预留约 77 MB", "预计需预留约 90 MB", "预留约 77 MB", "需预留约 90 MB", "64 MiB", "ΣS", "Smax",
        "77.308864", "71.308864", "89.720864", "71.3", "77 MB", "90 MB",
        "源文件已变更或不存在，请重新选择文件并发送新邀请", "源文件已变更或不存在，未保存",
        "请发送方重新选择文件并发送新邀请", "重新选择文件并发送新邀请",
        "整批", "0 字节", "旧邀请立即失效", "不自动重发", "不自动新建邀请", "不发任何字节",
        "重新校验源指纹", "不追溯", "不回滚", "已保存不回滚", "预检失败", "部分失败",
        "三态并排仅为设计对照", "运行时只显示当前", "设计对照 vs 运行时", "三态同屏",
        "固定底栏", "固定操作栏", "安全区", "env(safe-area-inset-bottom)", ".and-footer", ".and-scroll", "垂直居中", "滚动区",
        "不新增任何候选", "不新增候选", "暂不替换正式应用图标", "不替换正式应用图标",
        # R3 A: board fix / negative control / real board verification
        "display:block", "display:flex", "negative-control", "负向对照", "负向控制",
        "windows-board-display-block.png", "android-board-display-block.png", "d1db9cb",
        "--negative-control", "2880×4539", "1840×2389", "16×16", "块均值", "容差", "1:1",
        "侧栏到底", "底栏贴底", "逐像素", "NEG-DETECTED", "NEGATIVE CONTROL",
        # R3 B: source version vs integrity
        "源文件版本检查", "传输完整性检查", "文件属性+身份", "属性+身份", "不是内容哈希",
        "不预读全文", "不做内容快照", "best-effort", "不能保证识别所有内容变化", "原地覆盖",
        "不能证明", "不做源指纹兜底", "不同失败原因",
        "正式传输前", "整批 0 字节失败只适用于", "每个文件实际开始读取前再次 revalidate", "per-file revalidate before read",
        "读取前或读取中", "停止发送该文件与剩余未发送文件", "已 saved 保留", "不重传", "失败且无文件",
        "不得称为「整批 0 字节」", "读取失败", "多文件传输期间后续源文件变化", "文件 1 已 saved 保留",
        "旧重试不可用", "不承诺检测", "不作为验收失败", "内容快照", "文件系统 watch",
    ]
    missing = [x for x in required if x not in d]
    check(not missing, "design doc covers 06-R3 board fix / negative control / source-version vs integrity / R2 retained / copy stats" + (f" missing={missing}" if missing else ""))
    for section in ["## 5. 接收文件如何从剪贴板页看见", "### 5.3 角标审计", "### 8.1 三种进行中状态", "### 8.5 源文件", "### 12.1 Android 固定底栏", "### 12.2 A4 / W4 预计需预留磁盘空间", "### 12.3 总览板、导出与验证", "## 13. 候选图标在界面中的应用", "## 16. 评审问题", "## 17. R3 改动文件与屏幕清单"]:
        check(section in d, f"design doc section present: {section}")
    # old conflating wording must be gone from the doc
    for bad in ["hash 不符", "以最终读取字节的 SHA-256 校验为准", "校验失败（哈希不一致）", "读取字节的 SHA-256 校验为准", "传输中检测到变更 / 读错误"]:
        check(bad not in d, f"old conflating source/integrity wording absent from doc: {bad}")
    check(d.count("不能保证识别所有内容变化") >= 2 and d.count("不是内容哈希") >= 1, "doc repeats: best-effort cannot guarantee all content changes / not a content hash")
else:
    check(False, "docs/roadmap/06-ui-prototypes.md missing")

# ---------------------------------------------------------------- 10) tooling
for f in ["export.py", "build.py"]:
    t = (ROOT / f).read_text(encoding="utf-8")
    check("EdgePage" not in t and "--remote-debugging-port" not in t and "import cdp" not in t, f"{f}: no CDP / long-lived headless usage")
vt = (ROOT / "verify.py").read_text(encoding="utf-8")
check(not re.search(r"^\s*(?:import|from)\s+(?:subprocess|socket|urllib|http|cdp)\b", vt, re.M) and ("Po" + "pen") not in vt,
      "verify.py: pure static (no subprocess / socket / browser imports)")
check(not (ROOT / "cdp.py").exists() and not (ROOT / "probe.py").exists() and not (ROOT / "copycount.py").exists(),
      "debug helpers that launched long-lived headless Edge are removed (cdp.py / probe.py / copycount.py)")
et = (ROOT / "export.py").read_text(encoding="utf-8")
check("finally:" in et and "shutil.rmtree(profile)" in et and "for attempt in range(1, 4)" in et, "export.py: finally-cleanup + max 3 attempts")
check("trim_board" in et and "Pillow" in et, "export.py: board height content-driven via Pillow bottom trim (no in-page measure)")

print("\nRESULT:", "ALL PASS" if ok else "SOME CHECKS FAILED")
sys.exit(0 if ok else 1)
