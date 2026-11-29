#!/usr/bin/env python3
"""ASCII-Glyphenraster als PNG rendern (Pillow), fuer den Wallpaper-Hintergrund.

  vendor/ascii-venv/bin/python tools/glyph_png.py bild.jpg \
      --cols 300 --rows 101 --lift 0.35 --width 1920 --height 1080 \
      --out .../contents/ui/base.png

Damit muss QML die 30k Zeichen nicht bei jedem Repaint neu zeichnen.
"""
from __future__ import annotations

import argparse
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

RAMP = " .:-=+*#%@"
FONT = "/usr/share/fonts/TTF/DejaVuSansMono.ttf"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("image")
    ap.add_argument("--cols", type=int, default=300)
    ap.add_argument("--rows", type=int, default=101)
    ap.add_argument("--width", type=int, default=1920)
    ap.add_argument("--height", type=int, default=1080)
    ap.add_argument("--lift", type=float, default=0.35)
    ap.add_argument("--ramp", default=RAMP)
    ap.add_argument("--scale", type=int, default=2,
                    help="Renderfaktor (2 = 2x rendern, dann downsample)")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    raw = subprocess.run(
        ["convert", str(args.image), "-colorspace", "sRGB",
         "-resize", f"{args.cols}x{args.rows}^", "-gravity", "center",
         "-extent", f"{args.cols}x{args.rows}", "-depth", "8", "rgb:-"],
        check=True, capture_output=True).stdout

    ramp = args.ramp
    count = args.cols * args.rows
    lums = []
    rgbs = []
    lift = max(0.0, min(1.0, args.lift))
    for i in range(0, len(raw), 3):
        r, g, b = raw[i], raw[i + 1], raw[i + 2]
        lums.append(0.299 * r + 0.587 * g + 0.114 * b)
        rgbs.append((int(r * (1 - lift) + 255 * lift),
                     int(g * (1 - lift) + 255 * lift),
                     int(b * (1 - lift) + 255 * lift)))

    chars = [" "] * count
    order = sorted(range(count), key=lums.__getitem__)
    for rank, i in enumerate(order):
        chars[i] = ramp[round(rank / (count - 1) * (len(ramp) - 1))]

    scale = max(1, args.scale)
    cw = args.width / args.cols
    ch = args.height / args.rows
    font = ImageFont.truetype(FONT, max(4, round(ch * scale)))
    img = Image.new("RGB", (args.width * scale, args.height * scale), (0, 0, 0))
    draw = ImageDraw.Draw(img)
    for r in range(args.rows):
        for c in range(args.cols):
            i = r * args.cols + c
            if chars[i] == " ":
                continue
            draw.text((c * cw * scale, (r * ch + ch * 0.55) * scale), chars[i],
                      font=font, fill=rgbs[i], anchor="lm")

    if scale > 1:
        img = img.resize((args.width, args.height), Image.LANCZOS)
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    img.save(out, optimize=True)
    print(f"{out}: {args.cols}x{args.rows} @ {args.width}x{args.height}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
