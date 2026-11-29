#!/usr/bin/env python3
"""ASCII-Glyphenraster als PNG. Das Foto wird nicht beschnitten.

  python3 glyph_png.py bild.jpg --cols 300 --width 1920 --out base.png

--cols ist die Zellzahl der längeren Seite, nicht eine feste Breite.
--rows und --height werden ignoriert.
"""
from __future__ import annotations

import argparse
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

from glyph_fit import fit_grid, source_size

RAMP = " .:-=+*#%@"
FONT = "/usr/share/fonts/TTF/DejaVuSansMono.ttf"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("image")
    ap.add_argument("--cols", type=int, default=300,
                    help="Zellzahl der längeren Seite")
    ap.add_argument("--rows", type=int, default=0,
                    help="ignoriert, das Verhältnis kommt vom Foto")
    ap.add_argument("--width", type=int, default=1920,
                    help="Pixellänge der längeren Seite")
    ap.add_argument("--height", type=int, default=0,
                    help="ignoriert, das Verhältnis kommt vom Foto")
    ap.add_argument("--lift", type=float, default=0.35)
    ap.add_argument("--ramp", default=RAMP)
    ap.add_argument("--scale", type=int, default=2,
                    help="Renderfaktor (2 = 2x rendern, dann downsample)")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    src_w, src_h = source_size(Path(args.image))
    cols, rows, png_w, png_h = fit_grid(
        src_w, src_h, max(8, args.cols), max(64, args.width))
    raw = subprocess.run(
        ["convert", str(args.image), "-colorspace", "sRGB",
         "-resize", f"{cols}x{rows}!", "-depth", "8", "rgb:-"],
        check=True, capture_output=True).stdout
    if len(raw) != cols * rows * 3:
        raise SystemExit(f"rgb size {len(raw)} != {cols * rows * 3}")

    ramp = args.ramp
    count = cols * rows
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
    cw = png_w / cols
    ch = png_h / rows
    font = ImageFont.truetype(FONT, max(4, round(ch * scale)))
    img = Image.new("RGB", (png_w * scale, png_h * scale), (0, 0, 0))
    draw = ImageDraw.Draw(img)
    for r in range(rows):
        for c in range(cols):
            i = r * cols + c
            if chars[i] == " ":
                continue
            draw.text((c * cw * scale, (r * ch + ch * 0.55) * scale), chars[i],
                      font=font, fill=rgbs[i], anchor="lm")

    if scale > 1:
        img = img.resize((png_w, png_h), Image.LANCZOS)
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    img.save(out, optimize=True)
    print(f"{out}: {cols}x{rows} @ {png_w}x{png_h} from {src_w}x{src_h}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
