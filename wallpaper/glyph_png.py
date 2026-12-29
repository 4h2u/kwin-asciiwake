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
from glyph_random import (
    fitted_font_scale, get_random_pool, randomize_chars, selection_seed,
)
from glyph_sets import GlyphSetError, get_glyph_set, normalize_color

RAMP = " .:-=+*#%@"
FONT = "/usr/share/fonts/TTF/DejaVuSansMono-Bold.ttf"
PARTIAL_STYLES = 18
# Image-driven styles are accents, not alternate full-image converters. The
# slider scales these per-style maxima linearly: Real=100 selects no tiles and
# Real=0 reaches the cap. Keeping the caps here also makes the UI documentation
# and coverage tests unambiguous.
IMAGE_ASCII_CAPS = {
    10: 0.25,  # Contour ink
    11: 0.35,  # Texture mosaic
    12: 0.15,  # Heavy strokes
    13: 0.30,  # Shadow cut
    14: 0.30,  # Highlight cut
    15: 0.25,  # Subject spotlight
    16: 0.25,  # Directional hatch
    17: 0.25,  # Chroma pop
}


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


def _mask_boxes(mask, w: int, h: int) -> list[tuple[int, int, int, int]]:
    """Serialise a tile mask as merged rectangles, coarsening only if needed.

    Horizontal runs are merged first, then equal runs on adjacent rows. The
    fallback keeps pathological hatch masks below the 400-box pointer budget
    without max-pooling a sparse accent back over most of the photo.
    """
    import numpy as np

    coverage = float(mask.mean())
    while True:
        rows, cols = mask.shape
        boxes = []
        previous = {}
        for row in range(rows):
            y0, y1 = round(row * h / rows), round((row + 1) * h / rows)
            current = {}
            col = 0
            while col < cols:
                if not mask[row, col]:
                    col += 1
                    continue
                end = col + 1
                while end < cols and mask[row, end]:
                    end += 1
                x0, x1 = round(col * w / cols), round(end * w / cols)
                key = (x0, x1)
                if key in previous:
                    old = previous[key]
                    current[key] = (old[0], old[1], old[2], y1)
                elif x1 > x0 and y1 > y0:
                    current[key] = (x0, y0, x1, y1)
                col = end
            boxes.extend(box for key, box in previous.items() if key not in current)
            previous = current
        boxes.extend(previous.values())
        if len(boxes) <= 400 or mask.size == 1:
            return sorted(boxes)

        # Pool dense stroke cores first while retaining the original coverage
        # budget. Stable row-major ties make the fallback deterministic too.
        rows, cols = mask.shape
        pad_rows, pad_cols = rows % 2, cols % 2
        if pad_rows or pad_cols:
            mask = np.pad(mask, ((0, pad_rows), (0, pad_cols)), mode="edge")
        density = mask.reshape(mask.shape[0] // 2, 2,
                               mask.shape[1] // 2, 2).sum(axis=(1, 3))
        mask = _rank_mask(density, coverage)


def _rank_mask(values, ascii_share: float, largest: bool = True, eligible=None):
    """Select a deterministic, optionally gated coverage quantile.

    Coverage is relative to the whole tile grid, not to the eligible subset.
    Equal feature values keep their stable row-major order.
    """
    import numpy as np

    flat = values.ravel()
    count = max(0, min(flat.size, int(flat.size * ascii_share + 0.5)))
    chosen = np.zeros(flat.size, dtype=bool)
    candidates = (np.arange(flat.size) if eligible is None
                  else np.flatnonzero(eligible.ravel()))
    count = min(count, candidates.size)
    if count == candidates.size and candidates.size:
        chosen[candidates] = True
    elif count:
        order = candidates[np.argsort(flat[candidates], kind="stable")]
        chosen[order[-count:] if largest else order[:count]] = True
    return chosen.reshape(values.shape)


def image_partial_boxes(style: int, orig: Image.Image, target: int,
                        real_prob: float) -> list[tuple[int, int, int, int]]:
    """Content-aware ASCII masks for styles 10..17.

    Analysis uses four samples per tile. PartialRects sets the tile-grid row
    count (6..60). PartialReal scales a small per-style ASCII accent budget:
    100% real selects no tiles and 0% real reaches a 15..35% coverage cap.
    Feature gates keep flat or unsuitable tiles out even when budget remains.
    No random calls are made: equal feature values use stable row-major order,
    so the nonce is irrelevant here.
    """
    import numpy as np

    w, h = orig.size
    rows = max(6, min(60, round(target * 1.5)))
    cols = max(4, min(96, round(rows * w / h)))
    sample = 4
    rgb = np.asarray(orig.resize((cols * sample, rows * sample),
                                 Image.Resampling.BOX), dtype=np.float32) / 255.0
    luma = rgb[..., 0] * 0.299 + rgb[..., 1] * 0.587 + rgb[..., 2] * 0.114
    pad = np.pad(luma, 1, mode="edge")
    gx = (pad[:-2, 2:] + 2 * pad[1:-1, 2:] + pad[2:, 2:]
          - pad[:-2, :-2] - 2 * pad[1:-1, :-2] - pad[2:, :-2]) / 8.0
    gy = (pad[2:, :-2] + 2 * pad[2:, 1:-1] + pad[2:, 2:]
          - pad[:-2, :-2] - 2 * pad[:-2, 1:-1] - pad[:-2, 2:]) / 8.0
    magnitude = np.hypot(gx, gy)

    def pool(values, maximum: bool = False):
        cells = values.reshape(rows, sample, cols, sample).swapaxes(1, 2)
        return cells.max(axis=(2, 3)) if maximum else cells.mean(axis=(2, 3))

    edge = pool(magnitude)
    mean_luma = pool(luma)
    deviation = np.abs(luma - (sum(pad[dy:dy + luma.shape[0], dx:dx + luma.shape[1]]
                                   for dy in range(3) for dx in range(3)) / 9.0))
    texture = pool(deviation) + np.sqrt(np.maximum(
        pool(luma * luma) - mean_luma * mean_luma, 0.0)) * 0.35
    real_prob = max(0.0, min(1.0, real_prob))
    if style not in IMAGE_ASCII_CAPS:
        raise ValueError(f"unknown image partial style {style}")
    ascii_share = IMAGE_ASCII_CAPS[style] * (1.0 - real_prob)

    def smooth3(values):
        p = np.pad(values, 1, mode="edge")
        return sum(p[dy:dy + rows, dx:dx + cols]
                   for dy in range(3) for dx in range(3)) / 9.0

    edge_scale = float(np.quantile(edge, 0.95)) + 1e-6

    if style == 10:  # Contour ink
        score = edge
        eligible = edge >= max(0.02, float(np.quantile(edge, 0.55)))
    elif style == 11:  # Texture mosaic
        # A little neighbourhood smoothing forms coherent detailed patches;
        # the unsmoothed texture still dominates the ranking.
        score = texture * 0.75 + smooth3(texture) * 0.25
        eligible = texture >= max(0.008, float(np.quantile(texture, 0.55)))
    elif style == 12:  # Heavy strokes
        # A locally contrasting stroke is eroded up to five times. Its core
        # records how many neighbours survive: a cheap line-width estimate.
        wide = np.pad(luma, 2, mode="edge")
        local = sum(wide[dy:dy + luma.shape[0], dx:dx + luma.shape[1]]
                    for dy in range(5) for dx in range(5)) / 25.0
        contrast = np.abs(luma - local)
        threshold = max(0.025, float(np.quantile(contrast, 0.65)))
        eroded = contrast > threshold
        width = np.zeros(luma.shape, dtype=np.float32)
        for level in range(1, 6):
            p = np.pad(eroded, 1, constant_values=False)
            eroded = np.ones_like(eroded)
            for dy in range(3):
                for dx in range(3):
                    eroded &= p[dy:dy + eroded.shape[0], dx:dx + eroded.shape[1]]
            width[eroded] = level + 1
            if not eroded.any():
                break
        cores = pool(width, maximum=True)
        score = cores + pool(contrast) * 0.08
        # Contrast alone is only a tie-break inside genuinely thick cores;
        # thin lines must never consume the stroke budget.
        eligible = cores >= 2.0
    elif style == 13:  # Shadow cut
        # Limit the cut to the darker 85% before applying the smaller accent
        # budget. Empty near-black background is excluded: it would otherwise
        # win every luminance tie while producing invisible ASCII. What remains
        # are coherent, genuinely dark subject/shadow regions with some detail.
        texture_scale = float(np.quantile(texture, 0.95)) + 1e-6
        score = (smooth3(mean_luma)
                 - np.minimum(texture / texture_scale, 2.0) * 0.02)
        eligible = ((mean_luma > 0.015)
                    & (mean_luma <= float(np.quantile(mean_luma, 0.85)))
                    & (texture > 0.002))
        return _mask_boxes(_rank_mask(score, ascii_share, largest=False,
                                      eligible=eligible), w, h)
    elif style == 14:  # Highlight cut
        score = smooth3(mean_luma) + np.minimum(edge / edge_scale, 2.0) * 0.04
        eligible = mean_luma >= float(np.quantile(mean_luma, 0.55))
    elif style == 15:  # Subject spotlight
        # A saliency-weighted covariance ellipse follows detailed/high-contrast
        # subject matter. There is no centre prior or fixed screen geometry.
        weight = edge / edge_scale + texture / (float(np.quantile(texture, 0.95)) + 1e-6)
        total = float(weight.sum())
        if total <= 1e-8:
            return _mask_boxes(_rank_mask(mean_luma, ascii_share, largest=False), w, h)
        yy, xx = np.mgrid[0:rows, 0:cols]
        cx, cy = float((weight * xx).sum() / total), float((weight * yy).sum() / total)
        dx, dy = xx - cx, yy - cy
        covariance = np.array([
            [(weight * dx * dx).sum() / total, (weight * dx * dy).sum() / total],
            [(weight * dx * dy).sum() / total, (weight * dy * dy).sum() / total],
        ])
        eigenvalues, eigenvectors = np.linalg.eigh(covariance)
        floor = max(0.35, float(eigenvalues.mean()) * 0.18)
        local = np.stack((dx, dy), axis=-1)
        projected = local @ eigenvectors
        distance = np.sum((projected / np.sqrt(np.maximum(eigenvalues, floor))) ** 2, axis=-1)
        return _mask_boxes(_rank_mask(distance, ascii_share, largest=False), w, h)
    elif style == 16:  # Directional hatch
        # Rotate stripe phase into each tile's dominant tangent. Edge strength
        # gates where hatching appears; orientation decides its direction.
        px, py = pool(gx * magnitude), pool(gy * magnitude)
        theta = np.arctan2(py, px) + np.pi / 2.0
        yy, xx = np.mgrid[0:rows, 0:cols]
        phase = np.mod(xx * np.cos(theta) + yy * np.sin(theta), 6.0)
        stripe = phase < 2.0
        score = edge
        eligible = stripe & (edge >= max(0.001, float(np.quantile(edge, 0.35))))
    elif style == 17:  # Chroma pop
        score = pool(rgb.max(axis=-1) - rgb.min(axis=-1))
        eligible = score >= max(0.08, float(np.quantile(score, 0.55)))
    else:
        raise ValueError(f"unknown image partial style {style}")
    return _mask_boxes(_rank_mask(score, ascii_share, eligible=eligible), w, h)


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
                    help="native content height; 0 keeps the legacy long-side sizing")
    ap.add_argument("--lift", type=float, default=0.35)
    ap.add_argument("--glyph-set", type=int, default=0,
                    help="0 ASCII, 1 Kanji, 2 Katakana, 3 Hiragana, 4 Blocks")
    ap.add_argument("--ramp", default=None,
                    help="custom brightness ramp (overrides the selected set)")
    ap.add_argument("--random-glyphs", action="store_true",
                    help="vary glyphs deterministically within ten coverage bands")
    ap.add_argument("--scale", type=int, default=2,
                    help="render factor (2 = render at 2x, then downsample)")
    ap.add_argument("--partial-out", default="",
                    help="optional: mixed real-photo and ASCII image")
    ap.add_argument("--partial-rects", type=int, default=18,
                    help="layout density or image-analysis grid resolution")
    ap.add_argument("--partial-real-prob", type=float, default=0.5,
                    help="real-photo share (0..1); image styles scale capped ASCII accents")
    ap.add_argument("--partial-seed", type=int, default=-1,
                    help="seed for the random layout; -1 = new random layout each run")
    ap.add_argument("--partial-style", type=int, default=0,
                    choices=tuple(range(PARTIAL_STYLES)),
                    help="0 random mosaic, 1 scattered, 2 two face, 3 top/bottom, "
                         "4 diagonal, 5 spotlight, 6/7 bands, 8 checkerboard, 9 frame, "
                         "10 contours, 11 texture, 12 heavy strokes, 13 shadows, "
                         "14 highlights, 15 subject, 16 directional hatch, 17 chroma")
    ap.add_argument("--style", type=int, default=0, choices=(0, 1, 2, 3),
                    help="0 shaded, 1 edges, 2 hybrid, 3 monochrome line art")
    ap.add_argument("--line-background", default="#ffffff")
    ap.add_argument("--line-edge", default="#000000")
    ap.add_argument("--line-art-effect", type=int, choices=(0, 1, 2), default=0,
                    help="line art: 0 Contour (DoG), 1 Sobel Lines, 2 Scharr Color (Di Zenzo)")
    ap.add_argument("--sobel-strength", type=float, default=1.2)
    ap.add_argument("--sobel-threshold", type=float, default=0.12)
    ap.add_argument("--line-art-glyphs", action=argparse.BooleanOptionalAction,
                    default=True, help="draw line art with glyphs; --no-line-art-glyphs uses the direct mask")
    ap.add_argument("--line-art-glyph-set", type=int, choices=tuple(range(6)), default=0,
                    help="0 box drawing, 1 ASCII, 2 Kanji, 3 Katakana, 4 Hiragana, 5 Blocks")
    ap.add_argument("--edge-threshold", type=int, default=None,
                    help="edge pixels a cell needs (1-12); omitted keeps the converter default")
    ap.add_argument("--edge-colors", type=int, default=None,
                    help="k-means colours (2-8); omitted keeps the converter default")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    try:
        glyph_set = get_glyph_set(args.glyph_set)
    except GlyphSetError as exc:
        ap.error(str(exc))
    ramp = glyph_set.ramp if args.ramp is None else args.ramp
    if not ramp:
        ap.error("glyph ramp must not be empty")

    src_w, src_h = source_size(Path(args.image))
    cols, rows, png_w, png_h = fit_grid(
        src_w, src_h, max(8, args.cols), max(64, args.width), max(0, args.rows),
        max(0, args.height))
    raw = subprocess.run(
        ["convert", str(args.image), "-colorspace", "sRGB",
         "-resize", f"{cols}x{rows}!", "-depth", "8", "rgb:-"],
        check=True, capture_output=True).stdout
    if len(raw) != cols * rows * 3:
        raise SystemExit(f"rgb size {len(raw)} != {cols * rows * 3}")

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
    random_glyphs = args.random_glyphs and args.style in (0, 2)
    pool = get_random_pool(glyph_set) if random_glyphs else ""
    font_scale = fitted_font_scale(glyph_set, pool) if random_glyphs else glyph_set.font_scale
    if random_glyphs:
        chars = randomize_chars(
            chars, ramp, pool, selection_seed(raw, glyph_set, cols, rows, args.style, pool))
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
    if args.style in (1, 2, 3):
        from glyph_edges import (
            convert_image, edge_overrides, index_stamp, render_png, shade_grid,
            render_line_mask, write_atlas, write_index,
        )

        kw = edge_overrides(args.edge_threshold, args.edge_colors,
                            args.line_art_effect, args.sobel_strength, args.sobel_threshold,
                            args.line_art_glyph_set)
        grid = convert_image(args.image, cols, rows, line_art=args.style == 3, **kw)
        if args.style == 2:
            # chars is the style 0 assignment. Empty edge cells take that glyph;
            # a cell that already matched an edge glyph keeps it.
            grid = shade_grid(
                grid, chars, pool if random_glyphs else ramp,
                font_path=glyph_set.font,
                full_width=glyph_set.full_width,
                font_scale=font_scale, dedup=not random_glyphs)
        # Hand the analysis to glyph_cells.py, which runs right after this
        # and would otherwise repeat the same 6-10 s of work.
        write_index(Path(args.out).with_name("glyph-index.png"), grid.ids)
        atlas = grid.render_atlas if grid.render_atlas is not None else grid.atlas
        write_atlas(Path(args.out).with_name("edge-atlas.png"), atlas)
        # glyph_cells.py reuses the index. The stamp stops an older 17-glyph
        # index being paired with this atlas. Style 1 with no overrides keeps
        # the old one-line count.
        Path(args.out).with_name("edge-glyph-count.txt").write_text(
            index_stamp(args.style, len(grid.glyphs),
                        args.edge_threshold, args.edge_colors, glyph_set.index,
                        random_glyphs, normalize_color(args.line_background, "#ffffff"),
                        normalize_color(args.line_edge, "#000000"),
                        args.line_art_effect, args.sobel_strength, args.sobel_threshold,
                        args.line_art_glyphs, args.line_art_glyph_set),
            encoding="utf-8")
        if args.style == 3:
            bg = normalize_color(args.line_background, "#ffffff")
            edge = normalize_color(args.line_edge, "#000000")
            rgb = lambda value: tuple(int(value[i:i + 2], 16) for i in (1, 3, 5))
            if args.line_art_glyphs:
                img = render_png(grid, [ink for ink, _fill in rgbs], png_w, png_h,
                                 background=rgb(bg), ink_override=rgb(edge), monochrome=True)
            else:
                img = render_line_mask(grid, png_w, png_h, rgb(bg), rgb(edge))
        else:
            img = render_png(grid, [ink for ink, _fill in rgbs], png_w, png_h)
    else:
        font_px = max(4, round(ch * scale * font_scale))
        font = ImageFont.truetype(glyph_set.font, font_px)
        fit_chars = pool if random_glyphs else ramp
        if glyph_set.index or random_glyphs:
            cell_w = max(1, int(cw * scale))
            cell_h = max(1, int(ch * scale))
            # Rounding a small CJK cell up can otherwise add one pixel too
            # many. Fit the worst real glyph box, keeping one shared font.
            while font_px > 4:
                boxes = [font.getbbox(ch, anchor="lm") for ch in fit_chars if ch != " "]
                margin = 2 if random_glyphs else 0
                if all(box[2] - box[0] <= cell_w - margin
                       and box[3] - box[1] <= cell_h - margin for box in boxes):
                    break
                font_px -= 1
                font = ImageFont.truetype(glyph_set.font, font_px)
        img = Image.new("RGB", (png_w * scale, png_h * scale), (0, 0, 0))
        draw = ImageDraw.Draw(img)
        for r in range(rows):
            for c in range(cols):
                i = r * cols + c
                if chars[i] == " ":
                    continue
                ink, _fill = rgbs[i]
                x = c * cw * scale
                y = (r * ch + ch * 0.55) * scale
                if glyph_set.index or random_glyphs:
                    # Centre the actual ink, not the font's ascender box. CJK,
                    # blocks and random ASCII otherwise cross a rounded cell edge.
                    box = font.getbbox(chars[i], anchor="lm")
                    x = (c + 0.5) * cw * scale - (box[0] + box[2]) / 2
                    y = (r + 0.5) * ch * scale - (box[1] + box[3]) / 2
                draw.text((x, y), chars[i], font=font, fill=ink, anchor="lm")

        if scale > 1:
            img = img.resize((png_w, png_h), Image.Resampling.LANCZOS)
    if random_glyphs and args.style == 0:
        import numpy as np
        from glyph_edges import write_index

        index = {ch: i for i, ch in enumerate(pool)}
        ids = np.asarray([index[ch] for ch in chars], dtype=np.uint8).reshape(rows, cols)
        write_index(Path(args.out).with_name("glyph-index.png"), ids)
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    img.save(out, optimize=True)
    if args.style == 3 and not args.line_art_glyphs:
        # A separate name prevents an old glyph base.png being shown while a
        # newly selected direct conversion is still running.
        img.save(out.with_name("line-direct.png"), optimize=True)

    if args.partial_out and args.style == 3:
        img.save(args.partial_out, optimize=True)
        Path(args.partial_out).with_suffix(".json").write_text(json.dumps({
            "w": png_w, "h": png_h, "seed": args.partial_seed,
            "style": args.partial_style, "rects": [],
        }), encoding="utf-8")
    elif args.partial_out:
        import random
        from bridge_guard import open_rgb
        orig = open_rgb(args.image, Image).resize(
            (png_w, png_h), Image.Resampling.LANCZOS)
        seed = args.partial_seed
        if seed < 0:
            seed = random.SystemRandom().randrange(1 << 30)
        rnd = random.Random(seed)
        target = max(2, args.partial_rects)
        if args.partial_style < 10:
            boxes = partial_boxes(args.partial_style, png_w, png_h, target,
                                  args.partial_real_prob, rnd)
        else:
            boxes = image_partial_boxes(args.partial_style, orig, target,
                                        args.partial_real_prob)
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
