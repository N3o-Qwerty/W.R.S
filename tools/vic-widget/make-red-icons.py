#!/usr/bin/env python3
"""Generate red W.R.S rabbit icons from existing vpn-ip-widget icons."""
import sys
from pathlib import Path
from PIL import Image

RED_RGB = (229, 57, 53)  # #e53935

src_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent.parent / "vpn-ip-widget" / "icons"
out_dir = Path(__file__).parent / "icons"
out_dir.mkdir(exist_ok=True)

sources = sorted(src_dir.glob("wrs-black-*.png"))
if not sources:
    sys.exit(f"No wrs-black-*.png icons found in {src_dir}")

for path in sources:
    size = path.stem.split("-")[-1]
    img = Image.open(path).convert("RGBA")
    alpha = img.getchannel("A")
    red_icon = Image.new("RGBA", img.size, (*RED_RGB, 0))
    red_icon.putalpha(alpha)
    red_icon.save(out_dir / f"wrs-red-{size}.png")
