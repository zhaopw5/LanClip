# -*- coding: utf-8 -*-
"""Static verification for the Phase 06-R UI deliverables (design scope only).

PURE READ-ONLY: this script does NOT start Edge, a browser, or any subprocess; it only
reads files (PNG dimensions via Pillow, HTML/JS/Markdown text). Interactive-browser smoke
checks were run separately during design QA (see docs/roadmap/06-ui-prototypes.md §12);
they are intentionally not part of this verifier after the 06-R headless-process review.

Checks:
  1. 16 frame PNGs + 2 eight-screen boards exist with the expected pixel sizes, and no
     stale/unknown frame PNGs remain;
  2. every local href/src in ui-prototype.html, overview.html and capture.html resolves;
     no external http(s) resource / web font is referenced;
  3. the product icon in the pages is the recommended candidate F (icon-f-screenlink*.svg,
     fallback=false); icon-in-context.png exists (1800×840) and is embedded in overview;
  4. all 16 screen ids / PNG paths / overview cards / board cells are present;
  5. 06-R copy conventions are present and overruled old copy is gone (TTL 10 min,
     offline send PC→phone, no-queue phone→PC, single computer, offline history boundary,
     sending three states, placeholder wording, file-credential 401 note);
  6. the design doc contains the required 06-R sections and the copy-reduction numbers;
  7. mock data hygiene: no pairing URI / no 'secret=' / pairing code marked as placeholder.
Run: python verify.py
"""
import re
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[3]
ICONS = ROOT.parent / "icons"
sys.stdout.reconfigure(encoding="utf-8")
ok = True


def check(cond, msg):
    global ok
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond:
        ok = False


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
    "windows-board.png": (2880, 4519),
    "android-board.png": (1840, 2371),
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

# ---------------------------------------------------------------- 3) icon F + in-context
brand_js = (ROOT / "assets/brand-icon.js").read_text(encoding="utf-8")
check('"id": "F"' in brand_js and '"file": "icon-f-screenlink.svg"' in brand_js and '"fallback": false' in brand_js,
      "brand icon = recommended candidate F (icon-f-screenlink.svg, fallback=false)")
check('"lightFile": "icon-f-screenlink-light.svg"' in brand_js and "viewBox" in brand_js and "0 0 512 512" in brand_js,
      "brand icon carries F light variant + 512 viewBox inline SVG")
for icon_rel in ["icon-f-screenlink.svg", "icon-f-screenlink-light.svg", "small/f-screenlink-16.svg",
                 "tray/f-screenlink-16.svg", "android/f-screenlink-adaptive-72.svg"]:
    check((ICONS / icon_rel).exists(), f"icon deliverable exists: icons/{icon_rel}")
context_png = ICONS / "icon-in-context.png"
if context_png.exists():
    with Image.open(context_png) as im:
        check(im.size == (1800, 840), f"icon-in-context.png {im.size} == (1800, 840) ({context_png.stat().st_size // 1024} KB)")
else:
    check(False, "icon-in-context.png missing from docs/design/phase-06/icons/")
overview_html = (ROOT / "overview.html").read_text(encoding="utf-8")
check("../icons/icon-in-context.png" in overview_html, "overview embeds ../icons/icon-in-context.png (A–F in real UI contexts)")
check('id="icons"' in overview_html and "候选图标在界面中的应用" in overview_html and "F「双屏一线" in overview_html,
      "overview has the 候选图标在界面中的应用 section with F as current recommendation")
check(overview_html.count('class="ov-card"') == 16, f"overview has 16 screen cards (found {overview_html.count('class=\"ov-card\"')})")
for rel in expected:
    if rel.endswith(".png"):
        check(rel in overview_html, f"overview links {rel}")

# ---------------------------------------------------------------- 4) 16 states in source
frames_js = (ROOT / "assets/frames.js").read_text(encoding="utf-8")
for sid in ["w1", "w2", "w3", "w4", "w5", "w6", "w7", "w8", "a1", "a2", "a3", "a4", "a5", "a6", "a7", "a8"]:
    check(re.search(r"id: '" + sid + r"'", frames_js) is not None, f"frames.js defines state {sid.upper()}")
png_refs = re.findall(r"png: '([^']+\.png)'", frames_js)
state_pngs = {k for k in expected if k.startswith(("windows-states/", "android-states/"))}
check(len(png_refs) == 16 and set(png_refs) == state_pngs,
      f"frames.js maps 16 states to the 16 frame PNG paths ({len(png_refs)})")
all_html = "".join((ROOT / p).read_text(encoding="utf-8") for p in ["ui-prototype.html", "overview.html"])
check(all_html.count("icon-f-screenlink") >= 1, "pages reference icon-f-screenlink (F)")

# ---------------------------------------------------------------- 5) copy conventions
check("lanclip://" not in all_html, "no pairing URI in prototype pages")
check("secret=" not in all_html, "no 'secret=' placeholder in prototype pages")
check("000 000" in all_html and "演示占位" in all_html, "pairing code is a marked placeholder")
check("示例图案 · 不可扫码" in all_html, "QR is explicitly a non-scannable placeholder")
for bad in ["24 小时", "24 h", "ZPW-Laptop", "本地历史 8 条", "离线也能用本地历史", "只选在线目标", "离线，暂时不能发送"]:
    check(bad not in all_html, f"overruled old copy absent: {bad}")
for phrase in [
    "10 分钟内有效", "还剩 9 分 42 秒",
    "离线也可发送", "上线后 10 分钟内可接受",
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
# copy should not reintroduce the removed explainer blocks
for gone in ["CROSS-ENTRY", "BEFORE YOU ACCEPT", "SENDER VIEW", "发出邀请之后", "接受之后会发生什么", "RULE · 设计规则", "WHY IT WORKS", "HOW IT WORKS", "TRANSMISSION RULES"]:
    check(gone not in all_html, f"removed explainer block absent: {gone}")

# ---------------------------------------------------------------- 6) design doc
doc = REPO / "docs/roadmap/06-ui-prototypes.md"
if doc.exists():
    d = doc.read_text(encoding="utf-8")
    check(True, f"design doc exists: {doc.relative_to(REPO)} ({len(d)} chars)")
    for phrase in [
        "06-R", "16", "W7", "W8", "A7", "A8", "发送等待", "文件传输未启用", "占位",
        "10 分钟", "离线也可发送", "不能发送", "一台电脑", "离线缓存", "401", "文件凭据",
        "候选图标在界面中的应用", "icon-in-context.png", "icon-f-screenlink.svg", "双屏一线",
        "接收文件如何从剪贴板页看见", "评审问题", "文案", "辅助",
        "6202", "3143", "2159", "5117",
    ]:
        if phrase not in d:
            check(False, f"design doc missing phrase: {phrase}")
    check(all(x in d for x in ["06-R", "W7", "W8", "A7", "A8", "401", "icon-in-context.png", "6202", "3143", "2159", "5117"]),
          "design doc covers 06-R screens / rules / icon application / copy-reduction numbers")
else:
    check(False, "docs/roadmap/06-ui-prototypes.md missing")

# ---------------------------------------------------------------- 7) no Edge/CDP left in tooling
for f in ["export.py", "build.py"]:
    t = (ROOT / f).read_text(encoding="utf-8")
    check("EdgePage" not in t and "--remote-debugging-port" not in t and "import cdp" not in t, f"{f}: no CDP / long-lived headless usage")
vt = (ROOT / "verify.py").read_text(encoding="utf-8")
check(not re.search(r"^\s*(?:import|from)\s+(?:subprocess|socket|urllib|http|cdp)\b", vt, re.M) and ("Po" + "pen") not in vt,
      "verify.py: pure static (no subprocess / socket / browser imports)")
check(not (ROOT / "cdp.py").exists() and not (ROOT / "probe.py").exists() and not (ROOT / "copycount.py").exists(),
      "debug helpers that launched long-lived headless Edge are removed (cdp.py / probe.py / copycount.py)")

print("\nRESULT:", "ALL PASS" if ok else "SOME CHECKS FAILED")
sys.exit(0 if ok else 1)
