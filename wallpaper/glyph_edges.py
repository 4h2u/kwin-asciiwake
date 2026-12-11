#!/usr/bin/env python3
"""Edge glyphs for a static image.

Glyphomania (MIT, definitely-me/glyphomania) picks a glyph by how well its
shape covers the border between flat colours, not by brightness. This is that
idea for the wallpaper's square cells: quantize, keep each colour's outline,
build a distance map per cell, and take the DejaVu Sans Mono bitmap with the
smallest sum of absolute differences.

Style 0 does not call this module. Video is not converted here.
"""
from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

FONT = "/usr/share/fonts/TTF/DejaVuSansMono-Bold.ttf"
# Blank is index 0 and is never chosen by the matcher. The rest are lines,
# corners, junctions, crossings and diagonals. Rasterized from the font cell
# so a stroke that spans the em box reaches the cell edge and tiles.
GLYPHS = (
    " ",
    "─", "│",
    "┌", "┐", "└", "┘",
    "├", "┤", "┬", "┴", "┼",
    "╱", "╲", "╳",
    "━", "┃",
)
CELL = 16
DEFAULT_COLORS = 4
DEFAULT_THRESHOLD = 4
DEFAULT_INK_BIAS = 0
DEFAULT_DENOISE = 3
_INK_CUTOFF = 28


@dataclass
class EdgeGrid:
    cols: int
    rows: int
    ids: np.ndarray
    glyphs: tuple[str, ...]
    atlas: np.ndarray
    filled: int


def _font_cell(px: int) -> tuple[ImageFont.FreeTypeFont, int, int, int]:
    font = ImageFont.truetype(FONT, px)
    ascent, descent = font.getmetrics()
    advance = max(1, int(round(font.getlength("M"))))
    return font, advance, ascent, ascent + descent


def rasterize(glyphs: tuple[str, ...] = GLYPHS, cell: int = CELL) -> tuple[tuple[str, ...], np.ndarray]:
    """Binary cell bitmaps. Empty glyphs other than space are dropped."""
    font, advance, ascent, height = _font_cell(128)
    kept: list[str] = []
    bitmaps: list[np.ndarray] = []
    for ch in glyphs:
        img = Image.new("L", (advance, height), 0)
        if ch != " ":
            ImageDraw.Draw(img).text((0, ascent), ch, font=font, fill=255, anchor="ls")
        small = np.asarray(img.resize((cell, cell), Image.Resampling.BOX))
        ink = (small >= _INK_CUTOFF).astype(np.uint8)
        if ch != " " and int(ink.sum()) == 0:
            continue
        kept.append(ch)
        bitmaps.append(ink)
    if not kept or kept[0] != " ":
        raise SystemExit("edge glyph set has no blank cell")
    return tuple(kept), np.stack(bitmaps)


def atlas_image(bitmaps: np.ndarray) -> np.ndarray:
    """Gray strip, one cell per glyph, index 0 at the left."""
    count, cell, _ = bitmaps.shape
    atlas = np.zeros((cell, count * cell), dtype=np.uint8)
    for i in range(count):
        atlas[:, i * cell:(i + 1) * cell] = bitmaps[i] * 255
    return atlas


def _seed_palette(pixels: np.ndarray, k: int, variations: int = 4) -> np.ndarray:
    """Darkest, lightest, then the bin farthest from the colours already chosen."""
    step = 256 // variations
    q = np.clip(pixels.astype(np.int32) // step, 0, variations - 1)
    idx = q[:, 0] * variations * variations + q[:, 1] * variations + q[:, 2]
    present = np.flatnonzero(np.bincount(idx, minlength=variations ** 3) > 0)
    if present.size == 0:
        return np.zeros((k, 3), dtype=np.float32)

    def bin_color(i: int) -> np.ndarray:
        qb = i % variations
        qg = (i // variations) % variations
        qr = i // (variations * variations)
        mid = step / 2
        return np.array([qr * step + mid, qg * step + mid, qb * step + mid], dtype=np.float32)

    colors = np.stack([bin_color(int(i)) for i in present])
    power = np.sum(colors * colors, axis=1)
    chosen_i = [int(power.argmin()), int(power.argmax())]
    while len(chosen_i) < min(k, len(colors)):
        sel = colors[chosen_i]
        dist = np.sum((colors[:, None, :] - sel[None, :, :]) ** 2, axis=2).min(axis=1)
        dist[chosen_i] = -1
        nxt = int(dist.argmax())
        if dist[nxt] <= 0:
            break
        chosen_i.append(nxt)
    centers = colors[chosen_i]
    if len(centers) < k:
        pad = np.repeat(centers[-1:], k - len(centers), axis=0)
        centers = np.concatenate([centers, pad], axis=0)
    return centers[:k]


def quantize(rgb: np.ndarray, k: int, iterations: int = 8) -> tuple[np.ndarray, np.ndarray]:
    """Label image and palette, most common colour first."""
    pixels = rgb.reshape(-1, 3)
    centers = _seed_palette(pixels, k)
    step = max(1, pixels.shape[0] // 80000)
    sample = pixels[::step].astype(np.float32)
    for _ in range(iterations):
        dist = np.sum((sample[:, None, :] - centers[None, :, :]) ** 2, axis=2)
        lab = dist.argmin(axis=1)
        for i in range(k):
            sel = sample[lab == i]
            if sel.shape[0]:
                centers[i] = sel.mean(axis=0)
    labels = np.empty(pixels.shape[0], dtype=np.uint8)
    flat = pixels.astype(np.float32)
    for i in range(0, flat.shape[0], 250000):
        part = flat[i:i + 250000]
        dist = np.sum((part[:, None, :] - centers[None, :, :]) ** 2, axis=2)
        labels[i:i + 250000] = dist.argmin(axis=1).astype(np.uint8)
    counts = np.bincount(labels, minlength=k)
    order = np.argsort(-counts)
    remap = np.empty(k, dtype=np.uint8)
    remap[order] = np.arange(k, dtype=np.uint8)
    labels = remap[labels].reshape(rgb.shape[:2])
    palette = np.clip(centers[order], 0, 255).astype(np.uint8)
    return labels, palette


def denoise(labels: np.ndarray, palette: np.ndarray, radius: int) -> np.ndarray:
    if radius <= 1:
        return labels
    side = radius if radius % 2 else radius + 1
    rgb = palette[labels]
    filtered = np.asarray(Image.fromarray(rgb, "RGB").filter(ImageFilter.ModeFilter(side)))
    flat = filtered.reshape(-1, 3).astype(np.int16)
    pal = palette.astype(np.int16)
    dist = np.sum((flat[:, None, :] - pal[None, :, :]) ** 2, axis=2)
    return dist.argmin(axis=1).astype(np.uint8).reshape(labels.shape)


def mask_edges(mask: np.ndarray) -> np.ndarray:
    """Mask pixels that touch a different colour. The image border is not an edge."""
    edges = np.zeros(mask.shape, dtype=bool)
    edges[1:] |= mask[1:] & ~mask[:-1]
    edges[:-1] |= mask[:-1] & ~mask[1:]
    edges[:, 1:] |= mask[:, 1:] & ~mask[:, :-1]
    edges[:, :-1] |= mask[:, :-1] & ~mask[:, 1:]
    return edges


def _cells(mask: np.ndarray, cols: int, rows: int, cell: int) -> np.ndarray:
    return mask.reshape(rows, cell, cols, cell).swapaxes(1, 2)


def manhattan(ink: np.ndarray) -> np.ndarray:
    """City-block distance to the nearest ink pixel. ink is (N, H, W) bool."""
    _, height, width = ink.shape
    inf = np.int16(height + width)
    dist = np.where(ink, np.int16(0), inf)
    for y in range(height):
        row = dist[:, y, :]
        for x in range(1, width):
            row[:, x] = np.minimum(row[:, x], row[:, x - 1] + 1)
        if y:
            dist[:, y, :] = np.minimum(row, dist[:, y - 1, :] + 1)
    for y in range(height - 1, -1, -1):
        row = dist[:, y, :]
        for x in range(width - 2, -1, -1):
            row[:, x] = np.minimum(row[:, x], row[:, x + 1] + 1)
        if y + 1 < height:
            dist[:, y, :] = np.minimum(row, dist[:, y + 1, :] + 1)
    return dist


def _match(cells: np.ndarray, glyph_dist: np.ndarray, ink_bias: int) -> np.ndarray:
    """cells (N, H, W) bool edge pixels. Returns glyph index into glyph_dist."""
    dist = manhattan(cells)
    if ink_bias:
        dist = np.clip(dist.astype(np.int16) + np.int16(ink_bias), 0, 255).astype(np.int16)
    flat = dist.reshape(dist.shape[0], -1).astype(np.int32)
    glyphs = glyph_dist.reshape(glyph_dist.shape[0], -1).astype(np.int32)
    best = np.empty(flat.shape[0], dtype=np.int32)
    for i in range(0, flat.shape[0], 400):
        part = flat[i:i + 400]
        sad = np.abs(part[:, None, :] - glyphs[None, :, :]).sum(axis=2)
        best[i:i + part.shape[0]] = sad.argmin(axis=1)
    return best


def convert_array(
    rgb: np.ndarray,
    cols: int,
    rows: int,
    *,
    colors: int = DEFAULT_COLORS,
    threshold: int = DEFAULT_THRESHOLD,
    ink_bias: int = DEFAULT_INK_BIAS,
    denoise_radius: int = DEFAULT_DENOISE,
    bitmaps: np.ndarray | None = None,
    glyphs: tuple[str, ...] | None = None,
) -> EdgeGrid:
    if glyphs is None or bitmaps is None:
        glyphs, bitmaps = rasterize()
    cell = int(bitmaps.shape[1])
    work = np.asarray(
        Image.fromarray(rgb, "RGB").resize((cols * cell, rows * cell), Image.Resampling.BOX),
        dtype=np.uint8,
    )
    k = max(2, min(8, int(colors)))
    # Denoise is the expensive step (PIL mode filter over the full 8x16 grid).
    # Run it on half resolution and expand the labels again; edges land within
    # one 2 px block, which an 8x16 glyph cell does not notice.
    small = np.asarray(Image.fromarray(work, "RGB").resize(
        (max(1, work.shape[1] // 2), max(1, work.shape[0] // 2)), Image.Resampling.BOX), dtype=np.uint8)
    small_labels, palette = quantize(small, k)
    small_labels = denoise(small_labels, palette, denoise_radius)
    labels = np.repeat(np.repeat(small_labels, 2, axis=0), 2, axis=1)
    labels = labels[:work.shape[0], :work.shape[1]]
    # Glyph maps exclude the blank. A claimed cell stores that index plus one.
    glyph_dist = manhattan(bitmaps[1:].astype(bool))
    ids = np.zeros((rows, cols), dtype=np.uint8)
    claimed = np.zeros((rows, cols), dtype=bool)
    counts = np.bincount(labels.ravel(), minlength=k)
    for color in np.argsort(-counts):
        if counts[color] == 0:
            continue
        edges = _cells(mask_edges(labels == color), cols, rows, cell)
        need = (~claimed) & (edges.sum(axis=(2, 3)) >= threshold)
        if not need.any():
            continue
        chosen = _match(edges[need], glyph_dist, ink_bias)
        ids[need] = chosen.astype(np.uint8) + 1
        claimed[need] = True
    return EdgeGrid(
        cols=cols,
        rows=rows,
        ids=ids,
        glyphs=glyphs,
        atlas=atlas_image(bitmaps),
        filled=int(claimed.sum()),
    )


def convert_image(path: str | Path, cols: int, rows: int, **kwargs) -> EdgeGrid:
    img = Image.open(path).convert("RGB")
    return convert_array(np.asarray(img, dtype=np.uint8), cols, rows, **kwargs)


def as_text(grid: EdgeGrid) -> str:
    return "\n".join("".join(grid.glyphs[int(i)] for i in row) for row in grid.ids)


def write_index(path: Path, ids: np.ndarray) -> None:
    """RGB image, one pixel per cell. R is the glyph id (also in G and B)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    rgb = np.repeat(ids[:, :, None], 3, axis=2)
    Image.fromarray(rgb, "RGB").save(path)


def write_atlas(path: Path, atlas: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(atlas, "L").convert("RGB").save(path)


def render_png(
    grid: EdgeGrid,
    colors: list[tuple[int, int, int]],
    png_w: int,
    png_h: int,
) -> Image.Image:
    """Black plate, each chosen bitmap tinted with that cell's ink colour."""
    rows, cols = grid.ids.shape
    cell = grid.atlas.shape[0]
    scale = 2
    big = Image.new("RGB", (png_w * scale, png_h * scale), (0, 0, 0))
    cw = png_w / cols
    ch = png_h / rows
    for r in range(rows):
        for c in range(cols):
            gid = int(grid.ids[r, c])
            if gid <= 0:
                continue
            x0 = int(round(c * cw * scale))
            y0 = int(round(r * ch * scale))
            x1 = int(round((c + 1) * cw * scale))
            y1 = int(round((r + 1) * ch * scale))
            if x1 <= x0 or y1 <= y0:
                continue
            bm = grid.atlas[:, gid * cell:(gid + 1) * cell]
            glyph = Image.fromarray(bm, "L").resize((x1 - x0, y1 - y0), Image.Resampling.NEAREST)
            tint = (np.asarray(glyph).astype(np.float32) / 255.0)[..., None]
            rgb = (tint * np.asarray(colors[r * cols + c], dtype=np.float32)).astype(np.uint8)
            big.paste(Image.fromarray(rgb, "RGB"), (x0, y0))
    if scale > 1:
        big = big.resize((png_w, png_h), Image.Resampling.NEAREST)
    return big


def main() -> int:
    ap = argparse.ArgumentParser(description="Edge-glyph still, for checks outside the wallpaper.")
    ap.add_argument("image")
    ap.add_argument("--cols", type=int, default=80)
    ap.add_argument("--rows", type=int, default=0)
    ap.add_argument("--colors", type=int, default=DEFAULT_COLORS)
    ap.add_argument("--threshold", type=int, default=DEFAULT_THRESHOLD)
    ap.add_argument("--ink-bias", type=int, default=DEFAULT_INK_BIAS)
    ap.add_argument("--out-png", required=True)
    ap.add_argument("--out-text", default="")
    ap.add_argument("--out-index", default="")
    ap.add_argument("--out-atlas", default="")
    args = ap.parse_args()
    from glyph_fit import fit_grid, source_size

    src_w, src_h = source_size(Path(args.image))
    cols, rows, png_w, png_h = fit_grid(src_w, src_h, max(8, args.cols))
    if args.rows:
        rows = max(4, args.rows)
    grid = convert_image(
        args.image, cols, rows,
        colors=args.colors, threshold=args.threshold, ink_bias=args.ink_bias,
    )
    colors = [(220, 220, 220)] * (cols * rows)
    out = Path(args.out_png)
    out.parent.mkdir(parents=True, exist_ok=True)
    render_png(grid, colors, png_w, png_h).save(out)
    if args.out_text:
        Path(args.out_text).write_text(as_text(grid) + "\n", encoding="utf-8")
    if args.out_index:
        write_index(Path(args.out_index), grid.ids)
    if args.out_atlas:
        write_atlas(Path(args.out_atlas), grid.atlas)
    used = sorted({grid.glyphs[int(i)] for i in grid.ids.ravel() if i})
    print(
        f"{out}: {cols}x{rows} filled={grid.filled} glyphs={len(grid.glyphs)} "
        f"used={''.join(used)}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
