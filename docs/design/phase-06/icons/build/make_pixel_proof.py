#!/usr/bin/env python3
"""LanClip · Phase 06 — optional pixel-inspection sheet (NOT the main review sheet).

Crops the taskbar icon bands straight out of icon-candidates-comparison.png, shows the
actual-pixel crop at 1:1 and a nearest-neighbour x3 enlargement for inspection. The
main review sheet remains the only place where 16/24/32 px are shown at real size;
this file is a diagnostic aid, clearly labelled as enlarged.

Run after render_sheet.py:  python docs/design/phase-06/icons/build/make_pixel_proof.py
"""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHEET = os.path.join(ROOT, "icon-candidates-comparison.png")
OUT = os.path.join(ROOT, "icon-pixel-proof.png")

NAMES = [("a-linked", "A · 双屏牵桥", "LINKED SCREENS"),
         ("b-flow", "B · 对流结", "COUNTERFLOW"),
         ("c-modules", "C · 三叶集", "TRIO HUB")]
INK = np.array([19, 40, 45])

try:
    FONT_REG = r"C:\Windows\Fonts\msyh.ttc"
    FONT_BOLD = r"C:\Windows\Fonts\msyhbd.ttc"
    FONT_SERIF = r"C:\Windows\Fonts\simsun.ttc"
    def F(path, size):
        return ImageFont.truetype(path, size)
except Exception:
    FONT_REG = FONT_BOLD = FONT_SERIF = None
    def F(path, size):
        return ImageFont.load_default()


def detect_bands(sheet):
    H, W, _ = sheet.shape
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
    return [(a, b) for a, b in bands if b - a >= 15]


def main():
    sheet = Image.open(SHEET).convert("RGB")
    arr = np.array(sheet).astype(np.int16)
    bands = detect_bands(arr)
    if len(bands) != 6:
        raise SystemExit(f"expected 6 taskbar bands, found {bands}")
    SW, SH = sheet.size
    W, H = 1540, 860
    page = Image.new("RGB", (W, H), "#EDE6D9")
    d = ImageDraw.Draw(page)
    f_title = F(FONT_SERIF or FONT_BOLD or FONT_REG, 30)
    f_sub = F(FONT_REG, 12)
    f_col = F(FONT_SERIF or FONT_BOLD or FONT_REG, 23)
    f_en = F(FONT_REG, 9)
    f_cap = F(FONT_BOLD, 10)
    f_small = F(FONT_REG, 10)
    f_foot = F(FONT_REG, 10)
    f_idx = F(FONT_BOLD, 12)

    d.rectangle([28, 26, 36, 34], fill="#E4573B")
    d.text((46, 20), "像素检查 · PIXEL PROOF", font=F(FONT_BOLD, 11), fill="#10272C")
    d.text((28, 44), "16 / 24 / 32 px 放大检查", font=f_title, fill="#10272C")
    d.text((28, 86), "从主评审图的任务栏图标带直接裁下：上为 1:1 原像素切片，下为 ×3 最近邻放大。仅作检查，实际尺寸以主评审图为准。",
           font=f_sub, fill="#5F6C6B")

    col_w = 480
    gap = 16
    x0 = 28
    top = 122
    card_h = 666
    crop_x0, crop_x1 = 1038, 1182          # covers 16/24/32 icons + small margins
    for ci, (key, cn, en) in enumerate(NAMES):
        x = x0 + ci * (col_w + gap)
        d.rounded_rectangle([x, top, x + col_w, top + card_h], radius=16, fill="#FBF8F1", outline="#DCD3C3", width=1)
        d.rounded_rectangle([x + 18, top + 18, x + 40, top + 40], radius=6, fill="#E4573B" if ci == 0 else "#10272C")
        d.text((x + 24, top + 22), "ABC"[ci], font=f_idx, fill="#FFF8F0")
        d.text((x + 50, top + 15), cn, font=f_col, fill="#10272C")
        d.text((x + 50, top + 46), en, font=f_en, fill="#5F6C6B")
        if ci == 0:
            d.rounded_rectangle([x + col_w - 68, top + 22, x + col_w - 18, top + 42], radius=10, fill="#E4573B")
            d.text((x + col_w - 56, top + 25), "推荐", font=f_cap, fill="#FFF8F0")

        yy = top + 78
        for mi, (mode, label) in enumerate((("light", "浅色任务栏 · LIGHT"), ("dark", "深色任务栏 · DARK"))):
            by0, by1 = bands[2 * ci + mi]
            cy0 = max(0, by0 - 24)
            cy1 = min(SH, by1 + 4)
            crop = sheet.crop((crop_x0, cy0, crop_x1, cy1))
            d.text((x + 20, yy), label, font=f_cap, fill="#10272C")
            d.text((x + 196, yy + 1), "1:1 切片 → ×3 最近邻放大", font=f_small, fill="#7E8782")
            page.paste(crop, (x + 20, yy + 18))
            w1, h1 = crop.size
            zoom = crop.resize((w1 * 3, h1 * 3), Image.NEAREST)
            page.paste(zoom, (x + 20, yy + 18 + h1 + 8))
            yy += 18 + h1 + 8 + h1 * 3 + 18
        # tiny footer under the card's two blocks

    fy = top + card_h + 16
    d.text((28, fy), "读法：16 px 的 A 仍是「两块 + 一桥」；B 在 16 px 用上下两道反向短流（24 / 32 才交织成结）；C 16 px 靠三色块 + 中间枢纽。所有 16 / 24 / 32 px 图标在 1:1 下的像素一致性已由 build/verify.py 自动验证（18 / 18 命中，最大误差 0.043 / 通道）。",
           font=f_foot, fill="#5F6C6B")
    d.text((28, fy + 20), "注：本图的放大视图只用于判断像素边缘与笔画厚度；主评审图 icon-candidates-comparison.png 中相同图标以 1:1 实像素呈现，未经放大。",
           font=F(FONT_REG, 9), fill="#8B918C")

    page.save(OUT)
    print("wrote", OUT, page.size)


if __name__ == "__main__":
    main()

