"""Draws the phone app's icon, icon.png (1024 by 1024): the tile and the orb of scripts/icon.swift, but the tile
fills the picture to its corners, with no shadow and nothing transparent, because a phone cuts the shape itself.
Run it again after changing the orb. Needs Pillow.

    python3 mobile/icon.py mobile/icon.png
"""
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

SIZE, FINE = 1024, 4
# The Mac's tile is 824 of its 1024.
GROWN = 1024 / 824


def disc(x, y, r):
    """How much of each pixel a disc covers, from 0 to 255, by drawing it four times as large."""
    m = Image.new("L", (SIZE * FINE, SIZE * FINE))
    ImageDraw.Draw(m).ellipse([(x - r) * FINE, (y - r) * FINE, (x + r) * FINE, (y + r) * FINE], fill=255)
    return m.resize((SIZE, SIZE), Image.BOX)


top, bottom = (52, 50, 48), (26, 25, 24)
tile = Image.new("RGB", (1, SIZE))
for y in range(SIZE):
    t = (y + 0.5) / SIZE
    tile.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
img = tile.resize((SIZE, SIZE))

r = 236 * GROWN
orb = disc(512, 512, r)
# Core Graphics' blur is two standard deviations wide.
glow = ImageChops.multiply(orb.filter(ImageFilter.GaussianBlur(60 * GROWN / 2)), Image.new("L", (SIZE, SIZE), round(255 * 0.45)))
img.paste((200, 104, 74), mask=glow)
img.paste((200, 104, 74), mask=orb)
light = ImageChops.multiply(disc(512 - 0.18 * r, 512 - 0.32 * r, 0.42 * r), Image.new("L", (SIZE, SIZE), round(255 * 0.3)))
img.paste((255, 255, 255), mask=light)
img.save(sys.argv[1], optimize=True)
