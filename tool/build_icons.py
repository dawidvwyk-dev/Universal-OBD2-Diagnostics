"""Draws the app icon and writes the Android and Windows icon files.

Run from the repository root: python3 tool/build_icons.py
Needs Pillow. The design is original: a gauge arc with a needle on the
app's charcoal background, in the app's electric blue.
"""
import math
import os

from PIL import Image, ImageDraw

BG = (11, 13, 16, 255)
RING = (30, 36, 44, 255)
BLUE = (30, 155, 255, 255)
WHITE = (232, 236, 241, 255)
RED = (255, 77, 79, 255)
S = 1024


def glyph(size, scale):
    """The gauge, drawn on a transparent square. scale is the share of the
    square the gauge's outer circle takes up."""
    im = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c = size / 2
    r = size * scale / 2
    w = max(2, round(r * 0.16))
    box = [c - r, c - r, c + r, c + r]
    # Track, then the lit part of the arc (gauge sweeps 225 degrees).
    d.arc(box, 157.5, 382.5, fill=RING, width=w)
    d.arc(box, 157.5, 330, fill=BLUE, width=w)
    d.arc(box, 345, 382.5, fill=RED, width=w)
    # Ticks.
    for i in range(10):
        a = math.radians(157.5 + i * 25)
        r1, r2 = r * 0.62, r * 0.74
        d.line([c + r1 * math.cos(a), c + r1 * math.sin(a), c + r2 * math.cos(a), c + r2 * math.sin(a)], fill=WHITE, width=max(1, round(r * 0.045)))
    # Needle and hub.
    a = math.radians(300)
    tip = (c + r * 0.70 * math.cos(a), c + r * 0.70 * math.sin(a))
    n = r * 0.07
    perp = a + math.pi / 2
    base1 = (c + n * math.cos(perp), c + n * math.sin(perp))
    base2 = (c - n * math.cos(perp), c - n * math.sin(perp))
    d.polygon([tip, base1, base2], fill=WHITE)
    hub = r * 0.13
    d.ellipse([c - hub, c - hub, c + hub, c + hub], fill=BLUE)
    # Base bar under the gauge: reads as a connector/plug.
    bw, bh = r * 0.9, r * 0.16
    y = c + r * 0.55
    d.rounded_rectangle([c - bw / 2, y, c + bw / 2, y + bh], radius=bh / 2, fill=BLUE)
    return im


def legacy(size):
    """Pre-Android-8 icon and Windows icon: rounded square background."""
    big = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(big).rounded_rectangle([40, 40, S - 40, S - 40], radius=220, fill=BG)
    big.alpha_composite(glyph(S, 0.74))
    return big.resize((size, size), Image.LANCZOS)


def main():
    res = 'app/android/app/src/main/res'
    dens = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
    fg = glyph(S, 0.62)  # inside the adaptive icon's 66 % safe zone
    for name, k in dens.items():
        os.makedirs(f'{res}/mipmap-{name}', exist_ok=True)
        legacy(round(48 * k)).save(f'{res}/mipmap-{name}/ic_launcher.png')
        fg.resize((round(108 * k),) * 2, Image.LANCZOS).save(f'{res}/mipmap-{name}/ic_launcher_foreground.png')
        os.makedirs(f'{res}/drawable-{name}', exist_ok=True)
        glyph(S, 0.8).resize((round(96 * k),) * 2, Image.LANCZOS).save(f'{res}/drawable-{name}/launch_mark.png')
    ico = legacy(256)
    ico.save('app/windows/runner/resources/app_icon.ico', sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    legacy(512).save('app/assets/icon/app_icon.png')


if __name__ == '__main__':
    main()
