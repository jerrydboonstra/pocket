#!/usr/bin/env python3
"""comp-raw/comp-1.png: r4-d1-1's flat pocket with tw-1's smaller phone, composited from the two raw green-ground images (no model)."""
import os
from PIL import Image, ImageChops, ImageFilter

ROOT = os.path.dirname(os.path.abspath(__file__))
base = Image.open(os.path.join(ROOT, "r4-raw", "r4-d1-1.png")).convert("RGB")
small = Image.open(os.path.join(ROOT, "tw-raw", "tw-1.png")).convert("RGB")
W = base.width
GREEN = base.getpixel((5, 5))

# 1. the pocket alone: everything above its rim goes back to ground, and the cream shelf beside the old phone runs all the way across
pocket = base.copy()
pocket.paste(GREEN, (0, 0, W, 540))
pocket.paste(base.crop((0, 540, 305, 585)), (0, 540))
pocket.paste(base.crop((948, 540, W, 585)), (948, 540))
shelf = base.crop((305, 540, 306, 585))
pocket.paste(shelf.resize((948 - 305, 45), Image.NEAREST), (305, 540))
pocket.paste(base.crop((0, 585, W, base.height)), (0, 585))

# 2. the small phone, at its own size, its straight sides carried down to the pocket's blue edge
TOP, CUT, BLUE_SMALL = 136, 524, 552
dx, dy = 2, 569 - BLUE_SMALL
phone = Image.new("RGB", base.size, GREEN)
phone.paste(small.crop((360, TOP - 6, 890, CUT)), (360 + dx, TOP - 6 + dy))
row = small.crop((360, CUT - 1, 890, CUT))
phone.paste(row.resize((530, 590 - (CUT + dy)), Image.NEAREST), (360 + dx, CUT + dy))


def greenness(im):
    r, g, b = im.split()
    return ImageChops.subtract(g, ImageChops.lighter(r, b))


mask = greenness(phone).point(lambda v: 255 if v < 60 else 0)
# where the phone's edge lies over the cream shelf, only its solid pixels go on, so no green seam shows
on_shelf = greenness(pocket).point(lambda v: 255 if v < 20 else 0)
solid = greenness(phone).point(lambda v: 255 if v < 8 else 0)
mask = Image.composite(solid, mask, on_shelf)
# the pocket's blue stays in front: the phone runs down to the first blue pixel of each column, with no cream line between
r, g, b = pocket.split()
blue = ImageChops.subtract(b, r).point(lambda v: 255 if v > 90 else 0)
blue.paste(0, (0, 0, W, 560))
mask.paste(0, (0, 0), blue)
mask.paste(0, (0, 590, W, base.height))
out = Image.composite(phone, pocket, mask)
os.makedirs(os.path.join(ROOT, "comp-raw"), exist_ok=True)
out.save(os.path.join(ROOT, "comp-raw", "comp-1.png"))
print("wrote comp-raw/comp-1.png")
