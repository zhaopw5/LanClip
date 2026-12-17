"""Generate the LanClip app icon (Windows .ico + PNG preview) with Pillow."""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SIZE = 512


def rounded_mask(size: int, radius: int) -> Image.Image:
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
    return mask


def gradient() -> Image.Image:
    img = Image.new("RGBA", (SIZE, SIZE))
    px = img.load()
    start = (18, 31, 66)      # #121F42
    end = (37, 99, 235)        # #2563EB
    for y in range(SIZE):
        for x in range(SIZE):
            t = min(1.0, max(0.0, (x * 0.55 + y * 0.75) / (SIZE * 1.3)))
            px[x, y] = tuple(round(start[i] + (end[i] - start[i]) * t) for i in range(3)) + (255,)
    return img


def make() -> Image.Image:
    img = gradient()
    d = ImageDraw.Draw(img, "RGBA")

    # soft glow + subtle ring
    d.ellipse((286, -120, 650, 244), fill=(45, 212, 191, 42))
    d.ellipse((40, 350, 300, 610), fill=(96, 165, 250, 30))
    d.rounded_rectangle((22, 22, SIZE - 22, SIZE - 22), radius=108, outline=(255, 255, 255, 34), width=5)

    # back clipboard card
    d.rounded_rectangle((186, 104, 426, 388), radius=38, fill=(255, 255, 255, 70))
    # front clipboard card (slight shadow first)
    shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((116, 152, 370, 436), radius=42, fill=(5, 14, 35, 95))
    shadow = shadow.filter(ImageFilter.GaussianBlur(18))
    img.alpha_composite(shadow)
    d = ImageDraw.Draw(img, "RGBA")
    d.rounded_rectangle((112, 132, 366, 424), radius=42, fill=(255, 255, 255, 255))

    # clipboard clip
    d.rounded_rectangle((184, 96, 294, 148), radius=22, fill=(13, 148, 136, 255))
    d.ellipse((218, 112, 260, 154), fill=(255, 255, 255, 255))

    # text lines
    d.rounded_rectangle((158, 208, 318, 232), radius=12, fill=(20, 33, 61, 255))
    d.rounded_rectangle((158, 262, 292, 286), radius=12, fill=(100, 116, 139, 255))
    d.rounded_rectangle((158, 316, 258, 340), radius=12, fill=(100, 116, 139, 255))

    # sync dot accent
    d.ellipse((306, 342, 360, 396), fill=(13, 148, 136, 255))
    d.ellipse((321, 357, 345, 381), fill=(255, 255, 255, 255))

    return img


def main() -> None:
    img = make().convert("RGBA")
    img.putalpha(rounded_mask(SIZE, 108))
    win = ROOT / "windows" / "Resources"
    win.mkdir(parents=True, exist_ok=True)
    img.save(win / "app.ico", format="ICO", sizes=[(16, 16), (20, 20), (24, 24), (32, 32), (40, 40), (48, 48), (64, 64), (128, 128), (256, 256)])
    preview = ROOT / "docs" / "lanclip-logo.png"
    preview.parent.mkdir(parents=True, exist_ok=True)
    img.resize((256, 256), Image.Resampling.LANCZOS).save(preview)
    print("wrote", win / "app.ico")
    print("wrote", preview)


if __name__ == "__main__":
    main()
