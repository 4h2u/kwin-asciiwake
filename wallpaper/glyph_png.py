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
PARTIAL_STYLES = 10


def random_mosaic_boxes(w: int, h: int, target: int, real_prob: float,
                        rnd) -> list[tuple[int, int, int, int]]:
    """The original splitter; keep its random-call order stable for style 0."""
    rects = [(0, 0, w, h)]
    while len(rects) < target:
        idx = max(range(len(rects)),
                  key=lambda k: (rects[k][2] - rects[k][0]) *
                                (rects[k][3] - rects[k][1]))
        x0, y0, x1, y1 = rects.pop(idx)
        rw, rh = x1 - x0, y1 - y0
        if (rw < 80 and rh < 80) or rw < 40 or rh < 40:
            rects.append((x0, y0, x1, y1))
            break
        if rw >= rh:
            cut = x0 + int(rw * rnd.uniform(0.32, 0.68))
            if cut <= x0 or cut >= x1:
                rects.append((x0, y0, x1, y1))
                break
            rects.extend([(x0, y0, cut, y1), (cut, y0, x1, y1)])
        else:
            cut = y0 + int(rh * rnd.uniform(0.32, 0.68))
            if cut <= y0 or cut >= y1:
                rects.append((x0, y0, x1, y1))
                break
            rects.extend([(x0, y0, x1, cut), (x0, cut, x1, y1)])
    return [box for box in rects if rnd.random() >= real_prob]


def scattered_boxes(w: int, h: int, target: int, real_prob: float,
                    rnd) -> list[tuple[int, int, int, int]]:
    """Dense noise of many small, independently placed boxes.

    The old 2x/120-box version covered only about a tenth of the picture and
    looked like a few glitch patches. This covers most of the image with
    overlapping blocks and thin strips so the ASCII/photo mix reads as noise.
    """
    count = max(32, min(450, target * 9))
    boxes = []
    min_w = max(2, min(w, w // 64))
    max_w = max(min_w, min(w, w // 9))
    min_h = max(2, min(h, h // 64))
    max_h = max(min_h, min(h, h // 9))
    for _ in range(count):
        bw = rnd.randint(min_w, max_w)
        bh = rnd.randint(min_h, max_h)
        if rnd.random() < 0.45:
            if rnd.random() < 0.5:
                bh = max(1, bh // rnd.randint(2, 4))
            else:
                bw = max(1, bw // rnd.randint(2, 4))
        x0 = rnd.randint(0, w - bw)
        y0 = rnd.randint(0, h - bh)
        boxes.append((x0, y0, x0 + bw, y0 + bh))
    order = list(range(count))
    rnd.shuffle(order)
    ascii_count = int(count * (1.0 - real_prob) + 0.5)
    selected = set(order[:ascii_count])
    return [box for i, box in enumerate(boxes) if i in selected]


def band_boxes(w: int, h: int, target: int, real_prob: float,
               vertical: bool) -> list[tuple[int, int, int, int]]:
    """Evenly distribute the requested ASCII share over deterministic bands."""
    count = max(2, min(60, target))
    ascii_count = int(count * (1.0 - real_prob) + 0.5)
    selected = {(i * count) // ascii_count for i in range(ascii_count)}
    boxes = []
    for i in sorted(selected):
        a0 = round(i * (w if vertical else h) / count)
        a1 = round((i + 1) * (w if vertical else h) / count)
        box = (a0, 0, a1, h) if vertical else (0, a0, w, a1)
        if box[2] > box[0] and box[3] > box[1]:
            boxes.append(box)
    return boxes


def diagonal_boxes(w: int, h: int) -> list[tuple[int, int, int, int]]:
    """A top-left ASCII triangle, conservatively approximated by scanlines."""
    boxes = []
    steps = 48
    for i in range(steps):
        y0, y1 = round(i * h / steps), round((i + 1) * h / steps)
        x1 = round(w * (1.0 - (i + 1) / steps))
        if x1 > 0 and y1 > y0:
            boxes.append((0, y0, x1, y1))
    return boxes


def spotlight_boxes(w: int, h: int) -> list[tuple[int, int, int, int]]:
    """An ASCII circle in the centre, approximated by horizontal rectangles."""
    import math

    cx, cy = w / 2.0, h / 2.0
    radius = max(1.0, min(w, h) * 0.35)
    top, bottom = max(0, int(cy - radius)), min(h, int(cy + radius + 1))
    steps = 48
    boxes = []
    for i in range(steps):
        y0 = top + round(i * (bottom - top) / steps)
        y1 = top + round((i + 1) * (bottom - top) / steps)
        if y1 <= y0:
            continue
        distance = max(abs(y0 - cy), abs(y1 - cy))
        half = math.sqrt(max(0.0, radius * radius - distance * distance))
        x0, x1 = max(0, int(cx - half)), min(w, int(cx + half + 1))
        if x1 > x0:
            boxes.append((x0, y0, x1, y1))
    return boxes


def checker_boxes(w: int, h: int, target: int) -> list[tuple[int, int, int, int]]:
    """A fixed 50/50 checkerboard; target controls its approximate tile count."""
    import math

    cols = max(2, round(math.sqrt(target * w / h)))
    rows = max(2, math.ceil(target / cols))
    boxes = []
    for row in range(rows):
        y0, y1 = round(row * h / rows), round((row + 1) * h / rows)
        for col in range(cols):
            if (row + col) % 2:
                continue
            x0, x1 = round(col * w / cols), round((col + 1) * w / cols)
            if x1 > x0 and y1 > y0:
                boxes.append((x0, y0, x1, y1))
    return boxes


def partial_boxes(style: int, w: int, h: int, target: int, real_prob: float,
                  rnd) -> list[tuple[int, int, int, int]]:
    if style == 0:
        return random_mosaic_boxes(w, h, target, real_prob, rnd)
    if style == 1:
        return scattered_boxes(w, h, target, real_prob, rnd)
    if style == 2:
        return [(0, 0, w // 2, h)]
    if style == 3:
        return [(0, 0, w, h // 2)]
    if style == 4:
        return diagonal_boxes(w, h)
    if style == 5:
        return spotlight_boxes(w, h)
    if style == 6:
        return band_boxes(w, h, target, real_prob, vertical=False)
    if style == 7:
        return band_boxes(w, h, target, real_prob, vertical=True)
    if style == 8:
        return checker_boxes(w, h, target)
    if style == 9:
        border = max(1, round(min(w, h) * 0.12))
        if border * 2 >= w or border * 2 >= h:
            return [(0, 0, w, h)]
        return [(0, 0, w, border), (0, h - border, w, h),
                (0, border, border, h - border),
                (w - border, border, w, h - border)]
    raise ValueError(f"unknown partial style {style}")


def paste_partial(orig: Image.Image, img: Image.Image,
                  boxes: list[tuple[int, int, int, int]]) -> list[list[float]]:
    """Paste and serialise the very same boxes so the pointer mask cannot drift."""
    w, h = orig.size
    normalized = []
    for box in boxes:
        x0, y0, x1, y1 = box
        x0, y0 = max(0, x0), max(0, y0)
        x1, y1 = min(w, x1), min(h, y1)
        if x1 <= x0 or y1 <= y0:
            continue
        box = (x0, y0, x1, y1)
        orig.paste(img.crop(box), box)
        normalized.append([x0 / w, y0 / h, x1 / w, y1 / h])
    return normalized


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
                    help="optional: mixed real-photo and ASCII image")
    ap.add_argument("--partial-rects", type=int, default=18,
                    help="layout density: mosaic splits, scattered boxes, bands or tiles")
    ap.add_argument("--partial-real-prob", type=float, default=0.5,
                    help="real-photo share (0..1); style 0 samples it per rectangle")
    ap.add_argument("--partial-seed", type=int, default=-1,
                    help="seed for the random layout; -1 = new random layout each run")
    ap.add_argument("--partial-style", type=int, default=0,
                    choices=tuple(range(PARTIAL_STYLES)),
                    help="0 random mosaic, 1 scattered, 2 two face, 3 top/bottom, "
                         "4 diagonal, 5 spotlight, 6/7 bands, 8 checkerboard, 9 frame")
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
        target = max(2, args.partial_rects)
        boxes = partial_boxes(args.partial_style, png_w, png_h, target,
                              args.partial_real_prob, rnd)
        ascii_boxes = paste_partial(orig, img, boxes)
        orig.save(args.partial_out, optimize=True)
        mask_path = Path(args.partial_out).with_suffix(".json")
        mask_path.write_text(json.dumps({
            "w": png_w, "h": png_h, "seed": seed,
            "style": args.partial_style, "rects": ascii_boxes,
        }), encoding="utf-8")
        print(f"{args.partial_out}: partial style {args.partial_style}, "
              f"{len(ascii_boxes)} ASCII boxes, real p={args.partial_real_prob}")

    print(f"{out}: {cols}x{rows} @ {png_w}x{png_h} from {src_w}x{src_h}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
