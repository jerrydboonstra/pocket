#!/usr/bin/env python3
"""Cuts the flat chroma-green ground out of <round>-raw/<name>.png into phone/<name>.png (RGBA, cropped to a square).

Usage: cutout.py <name>...   Prints one line per mark: the four corner alphas and whether they are all 0.
"""
import os, sys
from PIL import Image, ImageChops, ImageFilter

ROOT = os.path.dirname(os.path.abspath(__file__))
LOW, HIGH = 40, 120  # green excess (g - max(r, b)): below LOW is mark, above HIGH is ground, between is the soft edge
MARGIN = 0.03

failed = False
for name in sys.argv[1:]:
    im = Image.open(os.path.join(ROOT, name.split("-")[0] + "-raw", name + ".png")).convert("RGB")
    r, g, b = im.split()
    top = ImageChops.lighter(r, b)
    excess = ImageChops.subtract(g, top)
    alpha = excess.point(lambda v: 255 if v <= LOW else 0 if v >= HIGH else round(255 * (HIGH - v) / (HIGH - LOW)))
    g = ImageChops.darker(g, top)  # despill: no pixel stays greener than its other channels
    # edge band: within 3 px of anything not fully opaque; there green is capped at the mean of red and blue, and the alpha is pulled in 1 px
    edge = alpha.point(lambda v: 255 if v < 250 else 0).filter(ImageFilter.MaxFilter(7))
    capped = ImageChops.darker(g, ImageChops.add(r, b, scale=2.0))
    g = Image.composite(capped, g, edge)
    alpha = alpha.filter(ImageFilter.MinFilter(3)).point(lambda v: 0 if v < 12 else v)
    out = Image.merge("RGBA", (r, g, b, alpha))
    box = alpha.point(lambda v: 255 if v > 16 else 0).getbbox()
    if box:
        out = out.crop(box)
    side = round(max(out.size) * (1 + 2 * MARGIN))
    square = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    square.paste(out, ((side - out.width) // 2, (side - out.height) // 2))
    square = square.resize((1024, 1024), Image.LANCZOS)
    square.save(os.path.join(ROOT, "phone", name + ".png"))
    a = square.getchannel("A")
    corners = [a.getpixel(p) for p in ((0, 0), (1023, 0), (0, 1023), (1023, 1023))]
    clear = sum(a.histogram()[:8]) / (1024 * 1024)
    ring = max(max(a.crop(e).getextrema()) for e in ((0, 0, 1024, 3), (0, 1021, 1024, 1024), (0, 0, 3, 1024), (1021, 0, 1024, 1024)))
    ok = corners == [0, 0, 0, 0] and ring == 0
    failed |= not ok
    green = sum(1 for R, G, B, A in square.getdata() if 40 < A < 255 and G >= R and G > (R + B) / 2 + 4)
    print(f"{name}: greenish semi-opaque pixels {green}")
    print(f"{name}: corners {corners} ring max {ring} {'ok' if ok else 'FAIL'}, clear {clear:.0%}")
sys.exit(1 if failed else 0)
