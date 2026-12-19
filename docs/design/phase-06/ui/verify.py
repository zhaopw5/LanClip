# -*- coding: utf-8 -*-
"""Static verification for the Phase 06-R2 UI deliverables (design scope only).

PURE READ-ONLY: this script does NOT start Edge, a browser, or any subprocess; it only
reads files (PNG pixels/dimensions via Pillow, HTML/JS/Markdown text). Interactive-browser
smoke checks were run separately during design QA (see docs/roadmap/06-ui-prototypes.md §12);
they are intentionally not part of this verifier after the 06-R headless-process review.

Checks:
  1. 16 frame PNGs + 2 eight-screen boards exist with the expected pixel sizes, and no
     stale/unknown frame PNGs remain;
  2. every local href/src in ui-prototype.html, overview.html and capture.html resolves;
     no external http(s) resource / web font is referenced;
  3. icons: F is the recommended candidate in use (icon-f-screenlink*.svg, fallback=false);
     candidates are still exactly A–F (no new candidate, no icon-g-*), in-context and
     comparison-6 deliverables exist, overview embeds in-context and states
     "不新增候选 / 暂不替换正式应用图标";
  4. all 16 screen ids / PNG paths / overview cards / board cells are present;
  5. Android R2 layout: fixed footer (bottom nav / action bar) outside an independent
     scroll region with safe-area padding; A2–A7 vertically centred; pixel checks on all
     eight Android PNGs: footer border at y=772/776, last dark content row at 828, no
     text/buttons in the bottom 9px gesture strip, footer background at the very bottom;
  6. 06-R/R2 copy conventions: TTL from invitation creation (10 min), PC→phone offline
     wait, phone→PC no send/no queue/no offline wait (A7 must not say offline wait),
     A4 reserved-space numbers (77 MB etc.), placeholder wording, three sending states,
     source-changed wording, file-credential 401 note; old overruled copy is gone;
  7. badge audit: exactly W1/W4/A1 carry badge 1 (incoming pending invitations); every
     other state function has no badge; doc states the incoming-pending rule;
  8. three-state runtime rule: "三态并排仅为设计对照 / 运行时只显示当前状态" in frame
     subtitles, comments, overview and doc; W7=PC→phone, A7=phone→PC;
  9. source-file mutation rule (§8.5): preflight whole-batch 0-byte failure / old invite
     invalid / no old retry, mid-transfer non-retroactive already-verified bytes, retry
     re-validates source fingerprint; exact sender/receiver wording in frames notes + doc;
 10. A4/W4 reserve formula numbers recomputed and matched against frames + doc;
 11. design doc covers the required R2 sections / numbers / icon application / copy stats;
 12. mock-data hygiene: no pairing URI / no 'secret=' / pairing code marked placeholder;
 13. tooling: export/build/verify contain no CDP / remote-debugging / subprocess in verify;
     cdp.py / probe.py / copycount.py removed.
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
    "windows-board.png": (2880, 4517),
    "android-board.png": (1840, 2369),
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
      "overview states: no new candidate / formal app icon not replaced yet (R2)")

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
check(overview_html.count('class="ov-card"') == 16, f"overview has 16 screen cards (found {overview_html.count('class=\"ov-card\"')})")
for rel in expected:
    if rel.endswith(".png"):
        check(rel in overview_html, f"overview links {rel}")

# state function bodies (comments stripped for copy checks; raw region for comments)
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


# ---------------------------------------------------------------- 5) Android fixed layout (CSS + JS + pixels)
css = (ROOT / "assets/frames.css").read_text(encoding="utf-8")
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

# pixel audit of the eight Android PNGs: fixed footer at the very bottom, no large blank below it
for rel in [k for k in expected if k.startswith("android-states/")]:
    p = ROOT / rel
    with Image.open(p) as im:
        rgb = im.convert("RGB")
        w, h = rgb.size
        px = rgb.load()

        def dark_count(y):
            return sum(1 for x in range(w) if sum(px[x, y]) < 430)

        last = max(y for y in range(h) if dark_count(y) >= 2)
        dark_rows = [y for y in range(h) if dark_count(y) >= 2]
        border_rows = [y for y in range(740, 800) if sum(px[4, y]) < 700]
        name = Path(rel).stem.split("-")[0]
        check(820 <= last <= 842, f"{name}: last dark content row y={last} sits in bottom nav/action bar band (820–842)")
        check(any(dark_count(y) > 0 for y in range(800, 840)), f"{name}: nav labels / action buttons present at y 800–839 (footer pinned at bottom)")
        check(not any(dark_count(y) > 0 for y in range(843, h)), f"{name}: no text/buttons in bottom 9px (gesture strip / safe area, y 843–851)")
        check(border_rows and border_rows[0] in (772, 776), f"{name}: footer top border at y={border_rows[0] if border_rows else None} (772 step / 776 tab)")
        check(all(c >= 235 for c in px[4, 850]), f"{name}: footer background reaches the bottom edge (pixel y=850 is cream)")
        check(not any(dark_count(y) > 0 for y in range(780, 800)) or last <= 842, f"{name}: no content below the footer")

# ---------------------------------------------------------------- 6) copy: TTL / directions / reserve / placeholder / 401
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

# TTL / direction audit per state (comments stripped)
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
a7_raw = raw_region("andA7")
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

# ---------------------------------------------------------------- 7) badge audit (incoming pending invitations only)
badge_expect = {"winW1": 1, "winW2": None, "winW3": None, "winW4": 1, "winW5": None, "winW6": None, "winW7": None, "winW8": None,
                "andA1": 1, "andA2": None, "andA3": None, "andA4": None, "andA5": None, "andA6": None, "andA7": None, "andA8": None}
for fn, exp in badge_expect.items():
    m = re.search(r"badge:\s*(\d+)", body(fn))
    got = int(m.group(1)) if m else None
    check(got == exp, f"badge audit {fn}: badge={got} expected={exp}")
check('条待确认邀请' in frames_js and "条待处理邀请" not in frames_js, "badge aria-label says 条待确认邀请 (not 待处理邀请)")
for phrase in ["待确认邀请", "pending invitations", "incoming pending invitations", "本机作为接收方的待确认邀请"]:
    check(phrase in all_html, f"overview/R2 strip states badge rule: {phrase}")
check("incoming pending invitations" in (REPO / "docs/roadmap/06-ui-prototypes.md").read_text(encoding="utf-8"),
      "design doc states incoming pending invitations rule")

# ---------------------------------------------------------------- 8) three-state runtime rule
check(all_html.count("三态并排仅为设计对照") >= 2, "overview + pages state 三态并排仅为设计对照")
check("运行时只显示当前" in all_html, "overview/pages state 运行时只显示当前状态/当前一态")
check("设计对照：三态同屏；运行时只显示当前状态。" in w7, "W7 subtitle carries design-vs-runtime note")
check("设计对照：三态同屏，运行时只显示当前态" in a7_no_comments, "A7 subtitle carries design-vs-runtime note")
check("设计对照：运行时只显示当前一态" in frames_js, "W7/A7 note under cards says 运行时只显示当前一态")
check(all_html.count("设计对照") >= 8, "design-comparison wording present across overview/pages")

# ---------------------------------------------------------------- 9) source-file mutation (R2 §8.5)
for phrase in ["源文件已变更或不存在，请重新选择文件并发送新邀请", "源文件已变更或不存在，未保存", "请发送方重新选择文件并发送新邀请", "重新选择文件并发送新邀请"]:
    check(phrase in frames_js, f"source-changed wording in states notes: {phrase}")
check(frames_js.count("源文件变更变体") >= 2, "W6 and A6 states notes both carry the source-changed variant (no new screen)")
# copy should not reintroduce the removed explainer blocks
for gone in ["CROSS-ENTRY", "BEFORE YOU ACCEPT", "SENDER VIEW", "发出邀请之后", "接受之后会发生什么", "RULE · 设计规则", "WHY IT WORKS", "HOW IT WORKS", "TRANSMISSION RULES"]:
    check(gone not in all_html, f"removed explainer block absent: {gone}")

# ---------------------------------------------------------------- 10) A4/W4 reserve arithmetic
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
check(frames_js.count("预计需预留约 77 MB") >= 2, "A4 displays 预计需预留约 77 MB (A4 + doc/overview copy)")
check("77.308864" in (REPO / "docs/roadmap/06-ui-prototypes.md").read_text(encoding="utf-8") and "71.308864" in (REPO / "docs/roadmap/06-ui-prototypes.md").read_text(encoding="utf-8")
      and "89.720864" in (REPO / "docs/roadmap/06-ui-prototypes.md").read_text(encoding="utf-8"), "design doc shows the arithmetic (77.308864 / 71.308864 / 89.720864)")

# ---------------------------------------------------------------- 11) design doc
doc = REPO / "docs/roadmap/06-ui-prototypes.md"
d = ""
if doc.exists():
    d = doc.read_text(encoding="utf-8")
    check(True, f"design doc exists: {doc.relative_to(REPO)} ({len(d)} chars)")
    required = [
        "06-R2", "06-R", "16", "W7", "W8", "A7", "A8", "发送等待", "文件传输未启用", "占位",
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
    ]
    missing = [x for x in required if x not in d]
    check(not missing, "design doc covers 06-R2 screens / TTL / directions / badge / reserve / source rule / layout / icon freeze / copy stats" + (f" missing={missing}" if missing else ""))
    for section in ["## 5. 接收文件如何从剪贴板页看见", "### 5.3 角标审计", "### 8.1 三种进行中状态", "### 8.5 源文件", "### 12.1 Android 固定底栏", "### 12.2 A4 / W4 预计需预留磁盘空间", "## 13. 候选图标在界面中的应用", "## 16. 评审问题", "## 17. R2 改动文件与屏幕清单"]:
        check(section in d, f"design doc section present: {section}")
else:
    check(False, "docs/roadmap/06-ui-prototypes.md missing")

# ---------------------------------------------------------------- 12) tooling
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
check("trim_board" in et and "Pillow" in et, "export.py: board height is content-driven via Pillow bottom trim (no in-page measure)")

print("\nRESULT:", "ALL PASS" if ok else "SOME CHECKS FAILED")
sys.exit(0 if ok else 1)
