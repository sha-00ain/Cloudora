#!/usr/bin/env python3
"""Draws the original Cloudora icon (a white cloud on a teal rounded square)
and writes the launcher sizes. Requires Pillow. Output is committed in assets/icon/;
re-run only to change the design:  python3 scripts/design/make_icons.py"""
from pathlib import Path
from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parents[2] / "assets" / "icon"
TEAL = (11, 122, 117, 255)
WHITE = (255, 255, 255, 255)
S = 4  # supersampling


def master(size: int = 1024) -> Image.Image:
    n = size * S
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, n - 1, n - 1), radius=int(n * 0.22), fill=TEAL)

    def u(v):  # unit (0..1) -> pixels
        return v * n

    # cloud: two humps and a flat base
    d.ellipse((u(0.20), u(0.42), u(0.48), u(0.70)), fill=WHITE)
    d.ellipse((u(0.32), u(0.28), u(0.66), u(0.62)), fill=WHITE)
    d.ellipse((u(0.52), u(0.38), u(0.80), u(0.70)), fill=WHITE)
    d.rounded_rectangle((u(0.20), u(0.52), u(0.80), u(0.72)), radius=u(0.10), fill=WHITE)
    # small arrow cut into the cloud (up = upload / cloud drive)
    d.polygon([(u(0.50), u(0.45)), (u(0.40), u(0.57)), (u(0.47), u(0.57)),
               (u(0.47), u(0.66)), (u(0.53), u(0.66)), (u(0.53), u(0.57)),
               (u(0.60), u(0.57))], fill=TEAL)
    return img.resize((size, size), Image.LANCZOS)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    m = master()
    m.save(OUT / "cloudora_1024.png")
    for name, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        m.resize((px, px), Image.LANCZOS).save(OUT / f"android_{name}.png")
    m.save(OUT / "app_icon.ico", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])


if __name__ == "__main__":
    main()
