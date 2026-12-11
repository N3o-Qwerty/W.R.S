#!/usr/bin/env python3
"""Regenerate the panel icons (rabbit-head silhouette, white + black) from the full W.R.S logo PNG."""
import sys
from pathlib import Path

if len(sys.argv) != 2:
    sys.exit(
        f"usage: {sys.argv[0]} /path/to/logo.png\n"
        "Rebuild icons/ from the full 2308x3374 W.R.S logo PNG (needs Pillow)."
    )

from PIL import Image, ImageChops, ImageDraw, ImageFilter

SIZES = (16, 20, 24, 28, 32, 40, 48, 64)
logo = Image.open(sys.argv[1]).convert("RGBA")
if logo.size != (2308, 3374):
    sys.exit("coordinates below are tuned for the 2308x3374 logo export")
ink = logo.getchannel("A").point(lambda v: 255 if v > 127 else 0)

# The head's dark interior, flood-filled from the forehead (line gaps closed first so it can't leak).
closed = ink.filter(ImageFilter.MaxFilter(9))
ImageDraw.floodfill(closed, (1155, 1265), 128)
head = closed.point(lambda v: 255 if v == 128 else 0).filter(ImageFilter.MaxFilter(9))

# Everything not reachable from the corner is the solid silhouette (ears, nose, whiskers filled in).
outside = head.copy()
ImageDraw.floodfill(outside, (0, 0), 128)
solid = outside.point(lambda v: 0 if v == 128 else 255)

# Cut the two eyes back out so it still reads as a face.
holes = ImageChops.subtract(solid, head)
eyes = Image.new("L", solid.size, 0)
for box in ((700, 1450, 980, 1780), (1340, 1450, 1620, 1780)):
    eyes.paste(holes.crop(box), box)
shape = ImageChops.subtract(solid, eyes.filter(ImageFilter.MaxFilter(15)))

shape = shape.crop(shape.getbbox())
w, h = shape.size
side = max(w, h)
square = Image.new("L", (side, side), 0)
square.paste(shape, ((side - w) // 2, (side - h) // 2))

out = Path(__file__).parent / "icons"
out.mkdir(exist_ok=True)
for size in SIZES:
    mask = square.resize((size, size), Image.LANCZOS)
    for name, c in (("white", 255), ("black", 0)):
        icon = Image.new("RGBA", (size, size), (c, c, c, 0))
        icon.putalpha(mask)
        icon.save(out / f"wrs-{name}-{size}.png")
