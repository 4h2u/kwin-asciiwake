#!/usr/bin/env python3
"""ASCII glyph grid as a PNG. The photo is not cropped.

  python3 glyph_png.py image.jpg --cols 300 --width 1920 --out base.png

--cols is the cell count of the long side, not a fixed width.
--rows and --height are ignored.
"""
from __future__ import annotations

import argparse
import json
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
                    help="row count anchor (0 = follow the photo aspect)")
    ap.add_argument("--width", type=int, default=1920,
                    help="pixel length of the long side")
    ap.add_argument("--height", type=int, default=0,
                    help="ignored; the ratio comes from the photo")
    ap.add_argument("--lift", type=float, default=0.35)
    ap.add_argument("--ramp", default=RAMP)
    ap.add_argument("--scale", type=int, default=2,
                    help="render factor (2 = render at 2x, then downsample)")
    ap.add_argument("--partial-out", default="",
                    help="optional: mixed image with one real quadrant, ASCII elsewhere")
    ap.add_argument("--partial-rects", type=int, default=18,
                    help="number of random rectangles in the mixed image")
    ap.add_argument("--partial-real-prob", type=float, default=0.5,
                    help="probability that a rectangle stays the real photo")
    ap.add_argument("--partial-seed", type=int, default=-1,
                    help="seed for the random layout; -1 = new random layout each run")
    ap.add_argument("--style", type=int, default=0, choices=(0, 1, 2),
                    help="0 shaded ramp (default), 1 edge glyphs, 2 edges plus shading")
    ap.add_argument("--edge-threshold", type=int, default=None,
                    help="edge pixels a cell needs (1-12); omitted keeps the converter default")
    ap.add_argument("--edge-colors", type=int, default=None,
                    help="k-means colours (2-8); omitted keeps the converter default")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    src_w, src_h = source_size(Path(args.image))
    cols, rows, png_w, png_h = fit_grid(
        src_w, src_h, max(8, args.cols), max(64, args.width), max(0, args.rows))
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
    if args.style in (1, 2):
        from glyph_edges import (
            convert_image, edge_overrides, index_stamp, render_png, shade_grid,
            write_atlas, write_index,
        )

        kw = edge_overrides(args.edge_threshold, args.edge_colors)
        grid = convert_image(args.image, cols, rows, **kw)
        if args.style == 2:
            # chars is the style 0 ramp. Empty edge cells take that glyph;
            # a cell that already matched an edge glyph keeps it.
            grid = shade_grid(grid, chars, args.ramp)
        # Hand the analysis to glyph_cells.py, which runs right after this
        # and would otherwise repeat the same 6-10 s of work.
        write_index(Path(args.out).with_name("glyph-index.png"), grid.ids)
        write_atlas(Path(args.out).with_name("edge-atlas.png"), grid.atlas)
        # glyph_cells.py reuses the index. The stamp stops an older 17-glyph
        # index being paired with this atlas. Style 1 with no overrides keeps
        # the old one-line count.
        Path(args.out).with_name("edge-glyph-count.txt").write_text(
            index_stamp(args.style, len(grid.glyphs),
                        args.edge_threshold, args.edge_colors),
            encoding="utf-8")
        img = render_png(grid, [ink for ink, _fill in rgbs], png_w, png_h)
    else:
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

    if args.partial_out:
        import random
        orig = Image.open(args.image).convert("RGB").resize(
            (png_w, png_h), Image.Resampling.LANCZOS)
        seed = args.partial_seed
        if seed < 0:
            seed = random.SystemRandom().randrange(1 << 30)
        rnd = random.Random(seed)
        rects = [(0, 0, png_w, png_h)]
        target = max(2, args.partial_rects)
        while len(rects) < target:
            idx = max(range(len(rects)),
                      key=lambda k: (rects[k][2] - rects[k][0]) *
                                    (rects[k][3] - rects[k][1]))
            x0, y0, x1, y1 = rects.pop(idx)
            w, h = x1 - x0, y1 - y0
            if (w < 80 and h < 80) or w < 40 or h < 40:
                rects.append((x0, y0, x1, y1))
                break
            if w >= h:
                cut = x0 + int(w * rnd.uniform(0.32, 0.68))
                if cut <= x0 or cut >= x1:
                    rects.append((x0, y0, x1, y1))
                    break
                rects.extend([(x0, y0, cut, y1), (cut, y0, x1, y1)])
            else:
                cut = y0 + int(h * rnd.uniform(0.32, 0.68))
                if cut <= y0 or cut >= y1:
                    rects.append((x0, y0, x1, y1))
                    break
                rects.extend([(x0, y0, x1, cut), (x0, cut, x1, y1)])
        ascii_boxes = []
        for box in rects:
            if rnd.random() < args.partial_real_prob:
                continue
            orig.paste(img.crop(box), box)
            x0, y0, x1, y1 = box
            ascii_boxes.append([x0 / png_w, y0 / png_h,
                                x1 / png_w, y1 / png_h])
        orig.save(args.partial_out, optimize=True)
        mask_path = Path(args.partial_out).with_suffix(".json")
        mask_path.write_text(json.dumps({
            "w": png_w, "h": png_h, "seed": seed, "rects": ascii_boxes,
        }), encoding="utf-8")
        print(f"{args.partial_out}: {len(rects)} random rectangles, "
              f"{len(ascii_boxes)} ASCII, real p={args.partial_real_prob}")

    print(f"{out}: {cols}x{rows} @ {png_w}x{png_h} from {src_w}x{src_h}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
