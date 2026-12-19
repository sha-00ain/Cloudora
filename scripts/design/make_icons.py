#!/usr/bin/env python3
"""Draws the original Cloudora icons and writes the launcher sizes: Drive edition = white cloud
with an upload arrow on teal; full edition = the same cloud on deep blue with a chat bubble. Requires Pillow. Output is committed in assets/icon/;
re-run only to change the design:  python3 scripts/design/make_icons.py"""
from pathlib import Path
from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parents[2] / "assets" / "icon"
TEAL = (11, 122, 117, 255)
BLUE = (38, 70, 160, 255)
WHITE = (255, 255, 255, 255)
S = 4  # supersampling


# Alternative launcher icons (chosen in Appearance). name -> (top colour, bottom colour, cloud colour, star badge)
VARIANTS = {
    "aurora": ((16, 185, 129, 255), (99, 102, 241, 255), WHITE, False),
    "midnight": ((17, 24, 39, 255), (30, 41, 59, 255), (125, 211, 252, 255), False),
    "sunset": ((251, 146, 60, 255), (236, 72, 153, 255), WHITE, False),
    "mono": ((245, 245, 245, 255), (226, 232, 240, 255), (30, 41, 59, 255), False),
    "neon": ((3, 7, 18, 255), (8, 47, 73, 255), (34, 211, 238, 255), False),
    "gold": ((120, 53, 15, 255), (202, 138, 4, 255), (254, 243, 199, 255), True),
    "plus": ((124, 58, 237, 255), (219, 39, 119, 255), WHITE, True),
    "forest": ((20, 83, 45, 255), (22, 101, 52, 255), (220, 252, 231, 255), False),
}


def _gradient(n: int, top, bottom) -> Image.Image:
    g = Image.new("RGBA", (n, n))
    px = g.load()
    for y in range(n):
        t = y / (n - 1)
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(4))
        for x in range(n):
            px[x, y] = c
    return g


def master(size: int = 1024, full: bool = False, variant: str | None = None) -> Image.Image:
    bg = BLUE if full else TEAL
    fg = WHITE
    star = False
    n = size * S
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if variant:
        top, bottom, fg, star = VARIANTS[variant]
        bg = bottom
        mask = Image.new("L", (n, n), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, n - 1, n - 1), radius=int(n * 0.22), fill=255)
        img.paste(_gradient(n, top, bottom), (0, 0), mask)
        d = ImageDraw.Draw(img)
    else:
        d.rounded_rectangle((0, 0, n - 1, n - 1), radius=int(n * 0.22), fill=bg)
    WHITE_ = fg

    def u(v):  # unit (0..1) -> pixels
        return v * n

    # cloud: two humps and a flat base
    d.ellipse((u(0.20), u(0.42), u(0.48), u(0.70)), fill=WHITE_)
    d.ellipse((u(0.32), u(0.28), u(0.66), u(0.62)), fill=WHITE_)
    d.ellipse((u(0.52), u(0.38), u(0.80), u(0.70)), fill=WHITE_)
    d.rounded_rectangle((u(0.20), u(0.52), u(0.80), u(0.72)), radius=u(0.10), fill=WHITE_)
    if full:
        # speech bubble with a tail cut into the cloud (chat)
        d.rounded_rectangle((u(0.38), u(0.42), u(0.62), u(0.62)), radius=u(0.05), fill=bg)
        d.polygon([(u(0.44), u(0.60)), (u(0.44), u(0.68)), (u(0.52), u(0.60))], fill=bg)
        for cx in (0.45, 0.50, 0.55):
            d.ellipse((u(cx - 0.02), u(0.515 - 0.02), u(cx + 0.02), u(0.515 + 0.02)), fill=WHITE_)
    else:
      d.polygon([(u(0.50), u(0.45)), (u(0.40), u(0.57)), (u(0.47), u(0.57)),
               (u(0.47), u(0.66)), (u(0.53), u(0.66)), (u(0.53), u(0.57)),
               (u(0.60), u(0.57))], fill=bg)
    if variant and star:
        _star(d, u(0.78), u(0.24), u(0.11), fg)
    return img.resize((size, size), Image.LANCZOS)


def _star(d, cx, cy, r, color):
    import math
    pts = []
    for i in range(10):
        a = -math.pi / 2 + i * math.pi / 5
        rr = r if i % 2 == 0 else r * 0.45
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    d.polygon(pts, fill=color)


def main() -> None:
    for edition, full in (("drive", False), ("full", True)):
        out = OUT / edition
        out.mkdir(parents=True, exist_ok=True)
        m = master(full=full)
        m.save(out / "cloudora_1024.png")
        for name, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
            m.resize((px, px), Image.LANCZOS).save(out / f"android_{name}.png")
        for v in VARIANTS:
            vd = out / "variants" / v
            vd.mkdir(parents=True, exist_ok=True)
            vm = master(full=full, variant=v)
            for name, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
                vm.resize((px, px), Image.LANCZOS).save(vd / f"android_{name}.png")
        m.save(out / "app_icon.ico", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])


if __name__ == "__main__":
    main()
