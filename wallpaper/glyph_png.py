#!/usr/bin/env python3
"""ASCII glyph grid as a PNG. The photo is not cropped.

  python3 glyph_png.py image.jpg --cols 300 --width 1920 --out base.png

--cols is the cell count of the long side, not a fixed width.
--rows and --height are ignored.
"""
from __future__ import annotations

import argparse
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

from glyph_fit import fit_grid, ink_and_fill, source_size

RAMP = " .:-=+*#%@"
FONT = "/usr/share/fonts/TTF/DejaVuSansMono-Bold.ttf"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("image")
    ap.add_argument("--cols", type=int, default=300,
                    help="cell count of the long side")
    ap.add_argument("--rows", type=int, default=0,
                    help="ignored; the ratio comes from the photo")
    ap.add_argument("--width", type=int, default=1920,
                    help="pixel length of the long side")
    ap.add_argument("--height", type=int, default=0,
                    help="ignored; the ratio comes from the photo")
    ap.add_argument("--lift", type=float, default=0.35)
    ap.add_argument("--ramp", default=RAMP)
    ap.add_argument("--scale", type=int, default=2,
                    help="render factor (2 = render at 2x, then downsample)")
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
    for i in range(0, len(raw), 3):
        r, g, b = raw[i], raw[i + 1], raw[i + 2]
        lums.append(0.299 * r + 0.587 * g + 0.114 * b)
        ink, fill = ink_and_fill(r, g, b)
        rgbs.append((ink, fill))

    chars = [" "] * count
    order = sorted(range(count), key=lums.__getitem__)
    for rank, i in enumerate(order):
        chars[i] = ramp[round(rank / (count - 1) * (len(ramp) - 1))]
    if count > 8:
        cutoff = sorted(lums)[int(count * 0.88)]
        for i, lum in enumerate(lums):
            if lum < max(cutoff, 175):
                continue
            _ink, fill = rgbs[i]
            rgbs[i] = ((255, 255, 255), fill)

    scale = max(1, args.scale)
    cw = png_w / cols
    ch = png_h / rows
    font = ImageFont.truetype(FONT, max(4, round(ch * scale * 1.2)))
    img = Image.new("RGB", (png_w * scale, png_h * scale), (0, 0, 0))
    draw = ImageDraw.Draw(img)
    for r in range(rows):
        for c in range(cols):
            i = r * cols + c
            if chars[i] == " ":
                continue
            ink, _fill = rgbs[i]
            draw.text((c * cw * scale, (r * ch + ch * 0.55) * scale), chars[i],
                      font=font, fill=ink, anchor="lm")

    if scale > 1:
        img = img.resize((png_w, png_h), Image.Resampling.NEAREST)
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    img.save(out, optimize=True)
    print(f"{out}: {cols}x{rows} @ {png_w}x{png_h} from {src_w}x{src_h}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
