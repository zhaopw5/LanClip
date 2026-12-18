# -*- coding: utf-8 -*-
"""Verification helper for Phase 06 UI deliverables (dev helper, design scope only).

Checks:
  1. all 12 frame PNGs + 2 boards exist with the expected pixel sizes;
  2. every local href/src in ui-prototype.html and overview.html resolves to a file;
  3. the review pages reference no external http(s) resource;
  4. headless-Edge smoke test of the interactive prototype (tabs, state list, zoom,
     hash routing, keyboard arrows, PNG download link);
  5. mock data hygiene: no pairing URI / no 'secret=' / no real credential patterns.
Run: python verify.py
"""
import re
import sys
import time
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent
REPO = ROOT.parents[3]
sys.stdout.reconfigure(encoding="utf-8")
ok = True


def check(cond, msg):
    global ok
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond:
        ok = False


expected = {
    "windows-states/w1-connected-clipboard.png": (1360, 860),
    "windows-states/w2-disconnected-devices.png": (1360, 860),
    "windows-states/w3-select-device.png": (1360, 860),
    "windows-states/w4-receive-invite.png": (1360, 860),
    "windows-states/w5-transferring.png": (1360, 860),
    "windows-states/w6-partial-failure.png": (1360, 860),
    "android-states/a1-connected-clipboard.png": (393, 852),
    "android-states/a2-disconnected.png": (393, 852),
    "android-states/a3-select-device.png": (393, 852),
    "android-states/a4-receive-invite.png": (393, 852),
    "android-states/a5-transferring.png": (393, 852),
    "android-states/a6-partial-failure.png": (393, 852),
    "windows-board.png": (2880, 3466),
    "android-board.png": (1480, 2348),
}
for rel, wh in expected.items():
    p = ROOT / rel
    if not p.exists():
        check(False, f"missing {rel}")
        continue
    with Image.open(p) as im:
        check(im.size == wh, f"{rel} {im.size} == {wh} ({p.stat().st_size // 1024} KB)")

# link check
for page in ["ui-prototype.html", "overview.html", "capture.html"]:
    html = (ROOT / page).read_text(encoding="utf-8")
    refs = set(re.findall(r'(?:href|src)="([^"]+)"', html))
    missing = []
    for r in sorted(refs):
        if r.startswith("#") or r.startswith("http") or r.startswith("mailto:") or r.startswith("data:"):
            continue
        target = (ROOT / r.split("#")[0]).resolve()
        if not target.exists():
            missing.append(r)
    check(not missing, f"{page}: all local links resolve ({len(refs)} refs)" + (f" missing={missing}" if missing else ""))

# no external resources in the standalone pages
for page in ["ui-prototype.html", "overview.html", "capture.html"]:
    html = (ROOT / page).read_text(encoding="utf-8")
    ext = re.findall(r'(?:src|href)="(https?://[^"]+)"', html)
    ext_css = re.findall(r"@import\s|url\(\s*['\"]?https?://", html)
    check(not ext and not ext_css, f"{page}: no external http(s) resources / web fonts")

# mock data hygiene
all_html = "".join((ROOT / p).read_text(encoding="utf-8") for p in ["ui-prototype.html", "overview.html"])
check("lanclip://" not in all_html, "no pairing URI in prototype pages")
check("secret=" not in all_html, "no 'secret=' placeholder in prototype pages")
check("000 000" in all_html and "演示占位" in all_html, "pairing code is a marked placeholder")

# deliverable doc
doc = REPO / "docs/roadmap/06-ui-prototypes.md"
check(doc.exists(), f"design doc exists: {doc.relative_to(REPO)}")

# interactive smoke test
try:
    from cdp import EdgePage, page_url
    p = EdgePage(page_url("ui-prototype.html"), width=1600, height=1000, budget=1800)
    try:
        check(p.eval("document.getElementById('vwName').textContent") == "已连接 · 剪贴板", "viewer opens on W1")
        check(p.eval("document.getElementById('vwNo').textContent") == "W1", "viewer shows W1 number")
        p.eval("document.querySelectorAll('.vw-item')[1].click()")
        time.sleep(0.5)
        check(p.eval("document.getElementById('vwNo').textContent") == "W2", "state list click → W2")
        p.eval("document.querySelector('[data-plat=android]').click()")
        time.sleep(0.5)
        check(p.eval("document.getElementById('vwNo').textContent") == "A1" and p.eval("!!document.querySelector('.and-frame')"), "platform tab → A1 (Android)")
        p.eval("document.getElementById('vwNative').click()")
        time.sleep(0.3)
        tf = p.eval("document.getElementById('vwFrame').style.transform")
        check(tf in ("scale(1)", "matrix(1, 0, 0, 1, 0, 0)"), f"1:1 button → scale 1 ({tf})")
        p.eval("document.getElementById('vwFit').click()")
        time.sleep(0.3)
        p.eval("document.getElementById('vwNative').click()")
        time.sleep(0.2)
        p.eval("document.getElementById('vwFit').click()")
        time.sleep(0.2)
        p.eval("location.hash='#w4'")
        time.sleep(0.5)
        p.eval("window.dispatchEvent(new HashChangeEvent('hashchange'))")
        time.sleep(0.6)
        check(p.eval("document.getElementById('vwNo').textContent") == "W4", "hash #w4 → W4")
        p.eval("document.body.focus(); document.dispatchEvent(new KeyboardEvent('keydown', {key:'ArrowRight', bubbles:true}))")
        time.sleep(0.5)
        check(p.eval("document.getElementById('vwNo').textContent") == "W5", "ArrowRight → W5")
        p.eval("document.dispatchEvent(new KeyboardEvent('keydown', {key:'ArrowRight', bubbles:true}))")
        time.sleep(0.5)
        dl = p.eval("(() => { const a=document.getElementById('vwPng'); return a.getAttribute('href') + '|' + a.getAttribute('download'); })()")
        check(dl == "windows-states/w6-partial-failure.png|w6-partial-failure.png", f"download link follows state ({dl})")
    finally:
        p.close()
except Exception as exc:  # noqa: BLE001
    check(False, f"viewer smoke test crashed: {exc!r}")

print("\nRESULT:", "ALL PASS" if ok else "SOME CHECKS FAILED")
sys.exit(0 if ok else 1)
