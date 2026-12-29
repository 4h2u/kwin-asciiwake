#!/usr/bin/env python3
"""Edge glyphs for a static image.

Glyphomania (MIT, definitely-me/glyphomania) picks a glyph by how well its
shape covers the border between flat colours, not by brightness. This is that
idea for the wallpaper's square cells.

Each colour boundary is drawn once: the edge matrix is the set of label
changes, and the higher label owns that one pixel, so the two sides of a
border cannot both claim a stroke. Weak source steps (skin, sky bands) are
dropped. Thin strokes are marked before denoise and put back if quantize
missed them. Style 0 does not call this module. Style 2 calls convert_image
and then shade_grid, which fills cells without an edge from the brightness
ramp. Video is not converted here.
"""
from __future__ import annotations

import argparse
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

FONT = "/usr/share/fonts/TTF/DejaVuSansMono-Bold.ttf"
# Blank is index 0 and is never chosen by the matcher. Light box-drawing is
# listed before the heavy twin so an exact SAD tie stays on the thinner stroke.
# DejaVu Sans Mono draws every braille codepoint as the same blob, so partial
# strokes are the light and heavy stubs. Eighth-bars match a rim pixel exactly
# and then vanish at cell size, so the matcher sees a centred skeleton instead.
GLYPHS = (
    " ",
    "─", "│",
    "┌", "┐", "└", "┘",
    "├", "┤", "┬", "┴", "┼",
    "━", "┃",
    "┏", "┓", "┗", "┛",
    "┣", "┫", "┳", "┻", "╋",
    "╱", "╲", "╳",
    "╴", "╵", "╶", "╷",
    "╸", "╹", "╺", "╻",
)
CELL = 16
# Style 2 keeps the 16 px binary bitmaps for edge matching, but they throw away
# too many CJK strokes when used as the visible texture. Render its ramp fills
# separately at 64 px with the full alpha range. Edge cells are nearest-scaled
# copies of the original masks, so their shape and crispness do not change.
HYBRID_CELL = 64
# Same characters as the shaded wallpaper. Style 2 appends these to the edge
# atlas; the blank stays at index 0.
RAMP = " .:-=+*#%@"
DEFAULT_COLORS = 4
DEFAULT_THRESHOLD = 3
DEFAULT_INK_BIAS = 0
DEFAULT_DENOISE = 3
DEFAULT_LINE_ART_EFFECT = 0
DEFAULT_SOBEL_STRENGTH = 1.2
DEFAULT_SOBEL_THRESHOLD = 0.12
# Source RGB distance below this is a quantize band, not a drawn edge.
MIN_CONTRAST = 48
# Luma delta for a 1 px ridge, and for a 2 px ridge (anti-aliased strokes).
# High enough that rock grain is not a stroke; a drawn wire still clears it.
RIDGE_DELTA = 52
RIDGE_DELTA_WIDE = 70
_INK_CUTOFF = 28
_DEDUP_SAD = 8
_RASTER_CACHE: dict[tuple, tuple[tuple[str, ...], np.ndarray]] = {}
_GLYPH_DIST_CACHE: dict[tuple[tuple[str, ...], int], np.ndarray] = {}


@dataclass
class EdgeGrid:
    cols: int
    rows: int
    ids: np.ndarray
    glyphs: tuple[str, ...]
    atlas: np.ndarray
    filled: int
    render_atlas: np.ndarray | None = None
    render_fill_start: int = 0
    line_mask: np.ndarray | None = None


def _font_cell(px: int, font_path: str = FONT,
               full_width: bool = False) -> tuple[ImageFont.FreeTypeFont, int, int, int]:
    font = ImageFont.truetype(font_path, px)
    ascent, descent = font.getmetrics()
    advance = max(1, int(round(font.getlength("M"))))
    if full_width:
        advance = max(advance, px)
    return font, advance, ascent, ascent + descent


def rasterize(glyphs: tuple[str, ...] = GLYPHS, cell: int = CELL) -> tuple[tuple[str, ...], np.ndarray]:
    """Binary cell bitmaps. Empty glyphs other than space are dropped.

    A glyph whose ink matches one already kept (SAD <= 8) is dropped too, so
    the matcher does not spend time on a twin the 16 px cell cannot tell apart.
    """
    key = (glyphs, cell)
    cached = _RASTER_CACHE.get(key)
    if cached is not None:
        return cached
    font, advance, ascent, height = _font_cell(128)
    kept: list[str] = []
    bitmaps: list[np.ndarray] = []
    flats: list[np.ndarray] = []
    for ch in glyphs:
        img = Image.new("L", (advance, height), 0)
        if ch != " ":
            ImageDraw.Draw(img).text((0, ascent), ch, font=font, fill=255, anchor="ls")
        small = np.asarray(img.resize((cell, cell), Image.Resampling.BOX))
        ink = (small >= _INK_CUTOFF).astype(np.uint8)
        if ch != " " and int(ink.sum()) == 0:
            continue
        flat = ink.astype(np.int16).ravel()
        if ch != " " and any(int(np.abs(flat - old).sum()) <= _DEDUP_SAD for old in flats):
            continue
        kept.append(ch)
        bitmaps.append(ink)
        flats.append(flat)
    if not kept or kept[0] != " ":
        raise SystemExit("edge glyph set has no blank cell")
    result = (tuple(kept), np.stack(bitmaps))
    _RASTER_CACHE[key] = result
    return result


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
    centers = _seed_palette(pixels, k).astype(np.float32, copy=False)
    step = max(1, pixels.shape[0] // 80000)
    sample = pixels[::step].astype(np.float32)
    sample_t = np.ascontiguousarray(sample)
    for _ in range(iterations):
        # argmin_i ||p - c_i||^2 == argmin_i (||c_i||^2 - 2 p·c_i)
        c2 = np.sum(centers * centers, axis=1)
        lab = np.argmin(c2 - 2.0 * (sample_t @ centers.T), axis=1)
        counts_s = np.bincount(lab, minlength=k)
        for ch in range(3):
            sums = np.bincount(lab, weights=sample_t[:, ch], minlength=k)
            nz = counts_s > 0
            centers[nz, ch] = sums[nz] / counts_s[nz]
    flat = pixels.astype(np.float32, copy=False)
    centers32 = centers.astype(np.float32, copy=False)
    c2 = np.sum(centers32 * centers32, axis=1)
    labels = np.argmin(c2 - 2.0 * (flat @ centers32.T), axis=1).astype(np.uint8)
    counts = np.bincount(labels, minlength=k)
    order = np.argsort(-counts)
    remap = np.empty(k, dtype=np.uint8)
    remap[order] = np.arange(k, dtype=np.uint8)
    labels = remap[labels].reshape(rgb.shape[:2])
    palette = np.clip(centers[order], 0, 255).astype(np.uint8)
    return labels, palette


def _same_count(labels: np.ndarray) -> np.ndarray:
    """How many of the 8 neighbours share this pixel's label. Border uses a sentinel."""
    pad = np.pad(labels, 1, constant_values=np.uint8(255))
    h, w = labels.shape
    center = pad[1:-1, 1:-1]
    same = np.zeros((h, w), dtype=np.uint8)
    for dy in range(3):
        for dx in range(3):
            if dy == 1 and dx == 1:
                continue
            same += pad[dy:dy + h, dx:dx + w] == center
    return same


def _line_pixels(labels: np.ndarray) -> np.ndarray:
    """1 px strokes and their endpoints. Isolated specks and pairs are not lines."""
    same = _same_count(labels)
    body = same >= 2
    pad_l = np.pad(labels, 1, constant_values=np.uint8(255))
    pad_s = np.pad(same, 1, constant_values=np.uint8(0))
    h, w = labels.shape
    center = pad_l[1:-1, 1:-1]
    endpoint = np.zeros((h, w), dtype=bool)
    one = same == 1
    if one.any():
        for dy in range(3):
            for dx in range(3):
                if dy == 1 and dx == 1:
                    continue
                nb = pad_l[dy:dy + h, dx:dx + w]
                ns = pad_s[dy:dy + h, dx:dx + w]
                endpoint |= one & (nb == center) & (ns >= 2)
    return body | endpoint


def _fill_from_neighbors(labels: np.ndarray, kill: np.ndarray) -> np.ndarray:
    """Replace killed pixels with the most common neighbour label (0..7)."""
    if not kill.any():
        return labels
    pad = np.pad(labels, 1, constant_values=np.uint8(255))
    h, w = labels.shape
    best = np.zeros((h, w), dtype=np.uint8)
    mode = np.zeros((h, w), dtype=np.uint8)
    for lab in range(8):
        cnt = np.zeros((h, w), dtype=np.uint8)
        for dy in range(3):
            for dx in range(3):
                if dy == 1 and dx == 1:
                    continue
                cnt += (pad[dy:dy + h, dx:dx + w] == lab).astype(np.uint8)
        take = kill & (cnt > best)
        mode[take] = np.uint8(lab)
        best = np.maximum(best, cnt)
    out = labels.copy()
    out[kill] = mode[kill]
    return out


def denoise(labels: np.ndarray, palette: np.ndarray, radius: int,
            protect: np.ndarray | None = None) -> np.ndarray:
    """Drop isolated specks. A 1-2 px line has neighbours along itself and stays.

    `palette` is unused; it stays in the signature so older callers still work.
    `protect` forces those pixels back to the pre-denoise label.
    """
    del palette
    if radius <= 1:
        return labels
    original = labels
    out = labels.copy()
    passes = 1 if radius < 5 else 2
    for _ in range(passes):
        same = _same_count(out)
        kill = same == 0
        if radius >= 3:
            # Mutual pairs: each has one match, and that match is also a speck.
            pad_l = np.pad(out, 1, constant_values=np.uint8(255))
            pad_s = np.pad(same, 1, constant_values=np.uint8(0))
            h, w = out.shape
            center = pad_l[1:-1, 1:-1]
            pair = np.zeros((h, w), dtype=bool)
            one = same == 1
            if one.any():
                for dy in range(3):
                    for dx in range(3):
                        if dy == 1 and dx == 1:
                            continue
                        nb = pad_l[dy:dy + h, dx:dx + w]
                        ns = pad_s[dy:dy + h, dx:dx + w]
                        pair |= one & (nb == center) & (ns == 1)
            kill |= pair
        if protect is not None:
            kill &= ~protect
        if not kill.any():
            break
        out = _fill_from_neighbors(out, kill)
    if protect is not None and protect.any():
        out = out.copy()
        out[protect] = original[protect]
    return out


def mask_edges(mask: np.ndarray) -> np.ndarray:
    """Mask pixels that touch a different colour. The image border is not an edge."""
    edges = np.zeros(mask.shape, dtype=bool)
    edges[1:] |= mask[1:] & ~mask[:-1]
    edges[:-1] |= mask[:-1] & ~mask[1:]
    edges[:, 1:] |= mask[:, 1:] & ~mask[:, :-1]
    edges[:, :-1] |= mask[:, :-1] & ~mask[:, 1:]
    return edges


def _pair_strong(src: np.ndarray, ys: np.ndarray, xs: np.ndarray, axis: int,
                 limit: float, wide_limit: float) -> np.ndarray:
    """Squared source distance for the listed neighbour pairs only."""
    height, width = src.shape[:2]
    if axis == 1:
        dist2 = np.sum((src[ys, xs + 1].astype(np.int32) - src[ys, xs].astype(np.int32)) ** 2, axis=1)
        ok = dist2 >= limit
        miss = np.flatnonzero(~ok)
        if miss.size and width >= 3:
            x = xs[miss]
            left = x >= 1
            if left.any():
                i = miss[left]
                d = src[ys[i], xs[i] + 1].astype(np.int32) - src[ys[i], xs[i] - 1].astype(np.int32)
                ok[i] |= np.sum(d * d, axis=1) >= wide_limit
            right = x + 2 < width
            if right.any():
                i = miss[right]
                d = src[ys[i], xs[i] + 2].astype(np.int32) - src[ys[i], xs[i]].astype(np.int32)
                ok[i] |= np.sum(d * d, axis=1) >= wide_limit
        return ok
    dist2 = np.sum((src[ys + 1, xs].astype(np.int32) - src[ys, xs].astype(np.int32)) ** 2, axis=1)
    ok = dist2 >= limit
    miss = np.flatnonzero(~ok)
    if miss.size and height >= 3:
        y = ys[miss]
        up = y >= 1
        if up.any():
            i = miss[up]
            d = src[ys[i] + 1, xs[i]].astype(np.int32) - src[ys[i] - 1, xs[i]].astype(np.int32)
            ok[i] |= np.sum(d * d, axis=1) >= wide_limit
        down = y + 2 < height
        if down.any():
            i = miss[down]
            d = src[ys[i] + 2, xs[i]].astype(np.int32) - src[ys[i], xs[i]].astype(np.int32)
            ok[i] |= np.sum(d * d, axis=1) >= wide_limit
    return ok


def label_edges(labels: np.ndarray, rgb: np.ndarray, min_dist: float) -> np.ndarray:
    """One pixel per strong label boundary. The higher label owns the pixel.

    A thin stroke and a region border both become a single line. The image
    border is not an edge. Pairs whose source colours barely differ are
    quantize bands (skin, sky) and are left out. Distance is only computed
    where the labels already differ.
    """
    src = np.asarray(rgb)
    limit = float(min_dist) * float(min_dist)
    wide = limit / 0.5184
    edges = np.zeros(labels.shape, dtype=bool)
    ys, xs = np.nonzero(labels[:, :-1] != labels[:, 1:])
    if ys.size:
        ok = _pair_strong(src, ys, xs, 1, limit, wide)
        right_owns = labels[ys, xs + 1] > labels[ys, xs]
        take = ok & right_owns
        edges[ys[take], xs[take] + 1] = True
        take = ok & ~right_owns
        edges[ys[take], xs[take]] = True
    ys, xs = np.nonzero(labels[:-1, :] != labels[1:, :])
    if ys.size:
        ok = _pair_strong(src, ys, xs, 0, limit, wide)
        down_owns = labels[ys + 1, xs] > labels[ys, xs]
        take = ok & down_owns
        edges[ys[take] + 1, xs[take]] = True
        take = ok & ~down_owns
        edges[ys[take], xs[take]] = True
    return edges


def _luma(rgb: np.ndarray) -> np.ndarray:
    x = rgb.astype(np.float32)
    return x[..., 0] * 0.299 + x[..., 1] * 0.587 + x[..., 2] * 0.114


def _ridges_at(luma: np.ndarray, delta: float, wide: float) -> np.ndarray:
    """Local extrema thinner than 3 px. A ramp is not a ridge, so region borders stay out."""
    v = np.zeros(luma.shape, dtype=bool)
    h = np.zeros(luma.shape, dtype=bool)
    if luma.shape[1] >= 3:
        mid, left, right = luma[:, 1:-1], luma[:, :-2], luma[:, 2:]
        v[:, 1:-1] = (np.abs(mid - left) >= delta) & (np.abs(mid - right) >= delta) & ((mid - left) * (mid - right) > 0)
    if luma.shape[1] >= 4:
        a, b, c, d = luma[:, :-3], luma[:, 1:-2], luma[:, 2:-1], luma[:, 3:]
        pair = (np.abs(b - c) <= wide * 0.55) & (np.abs(b - a) >= wide) & (np.abs(c - d) >= wide)
        pair &= (b - a) * (c - d) > 0
        v[:, 1:-2] |= pair
        v[:, 2:-1] |= pair
    if luma.shape[0] >= 3:
        mid, up, down = luma[1:-1, :], luma[:-2, :], luma[2:, :]
        h[1:-1, :] = (np.abs(mid - up) >= delta) & (np.abs(mid - down) >= delta) & ((mid - up) * (mid - down) > 0)
    if luma.shape[0] >= 4:
        a, b, c, d = luma[:-3, :], luma[1:-2, :], luma[2:-1, :], luma[3:, :]
        pair = (np.abs(b - c) <= wide * 0.55) & (np.abs(b - a) >= wide) & (np.abs(c - d) >= wide)
        pair &= (b - a) * (c - d) > 0
        h[1:-2, :] |= pair
        h[2:-1, :] |= pair
    raw = v | h
    if not raw.any():
        return raw
    pad = np.pad(raw, 1)
    height, width = raw.shape
    neigh = np.zeros_like(raw)
    for dy in range(3):
        for dx in range(3):
            if dy == 1 and dx == 1:
                continue
            neigh |= pad[dy:dy + height, dx:dx + width]
    return raw & neigh


def thin_ridges(rgb: np.ndarray, delta: float = RIDGE_DELTA,
                wide: float = RIDGE_DELTA_WIDE) -> np.ndarray:
    """1-2 px strokes. If the mask is dense it is texture, so the bar rises."""
    luma = _luma(rgb)
    mask = _ridges_at(luma, delta, wide)
    if mask.mean() > 0.018:
        mask = _ridges_at(luma, delta + 22, wide + 18)
    return mask


def clamp_line_art_effect(value) -> int:
    """0 is adaptive DoG contour; 1 is Sobel Lines; 2 is AI Line-Art (vkpaint)."""
    try:
        n = int(value)
        return n if n in (0, 1, 2) else 0
    except (TypeError, ValueError, OverflowError):
        return DEFAULT_LINE_ART_EFFECT


def clamp_line_art_glyph_set(value) -> int:
    """0 keeps box drawing; 1..5 reuse the five existing glyph sets."""
    try:
        index = int(value)
    except (TypeError, ValueError, OverflowError):
        return 0
    return index if 0 <= index <= 5 else 0


def line_art_render_atlas(selection: int = 0,
                         glyphs: tuple[str, ...] | None = None) -> np.ndarray | None:
    """High-resolution display strip for selected glyph sets.

    Default box drawing stays on its historical 16 px bitmaps. Font sets are
    rendered like the static image styles (64 px, real font, font_scale) so
    Kanji/Kana strokes do not collapse into tiny binary blobs on the wallpaper.
    """
    selection = clamp_line_art_glyph_set(selection)
    if selection == 0 or not glyphs:
        return None
    from glyph_sets import get_glyph_set
    spec = get_glyph_set(selection - 1)
    images = [_draw_char_gray(ch, HYBRID_CELL, spec.font, spec.font_scale)
              for ch in glyphs]
    return np.concatenate(images, axis=1)


def line_art_rasterize(selection: int = 0) -> tuple[tuple[str, ...], np.ndarray]:
    """Box IDs for default line art, or the selected ramp's 16 px masks.

    The selected set is not mapped to the 34 box-drawing positions; each
    occupied cell later chooses a ramp glyph from its ink coverage. That keeps
    the selected alphabet visible instead of collapsing to a few box shapes.
    """
    selection = clamp_line_art_glyph_set(selection)
    if selection == 0:
        return rasterize()
    from glyph_sets import get_glyph_set
    spec = get_glyph_set(selection - 1)
    glyphs = tuple(spec.ramp)
    bitmaps = np.stack([
        _draw_char(ch, CELL, spec.font, spec.full_width, spec.font_scale)
        for ch in glyphs
    ])
    return glyphs, bitmaps


def _line_art_ramp_levels(spec, coverage: np.ndarray) -> np.ndarray:
    levels = max(1, len(spec.ramp) - 1)
    scaled = np.clip(np.asarray(coverage, dtype=np.float32) / 0.30, 0.0, 1.0)
    return (1 + np.floor(scaled * (levels - 1)).astype(np.int32)).clip(1, levels).astype(np.uint8)


def line_art_glyph_ids(mask: np.ndarray, cols: int, rows: int, cell: int = CELL,
                       selection: int = 0) -> np.ndarray:
    """Map each occupied line cell to a glyph from the selected ramp."""
    box_ids = line_art_ids(mask, cols, rows, cell)
    selection = clamp_line_art_glyph_set(selection)
    if selection == 0:
        return box_ids
    from glyph_sets import get_glyph_set
    spec = get_glyph_set(selection - 1)
    coverage = _cells(mask, cols, rows, cell).mean(axis=(2, 3))
    levels = _line_art_ramp_levels(spec, coverage)
    return np.where(box_ids > 0, levels, 0).astype(np.uint8)

def clamp_sobel_strength(value) -> float:
    try:
        strength = float(value)
    except (TypeError, ValueError, OverflowError):
        return DEFAULT_SOBEL_STRENGTH
    if not np.isfinite(strength):
        return DEFAULT_SOBEL_STRENGTH
    return max(0.0, min(4.0, strength))


def clamp_sobel_threshold(value) -> float:
    try:
        threshold = float(value)
    except (TypeError, ValueError, OverflowError):
        return DEFAULT_SOBEL_THRESHOLD
    if not np.isfinite(threshold):
        return DEFAULT_SOBEL_THRESHOLD
    return max(0.0, min(1.0, threshold))


def sobel_line_mask(rgb: np.ndarray, strength: float = DEFAULT_SOBEL_STRENGTH,
                    threshold: float = DEFAULT_SOBEL_THRESHOLD) -> np.ndarray:
    """Binary black-line mask from vkpaint's Sobel Lines effect.

    This runs directly on the source RGB pixels, before quantization or any
    ASCII/photo fill. Rec.601 luma, edge-repeat 3x3 Sobel, magnitude / 4,
    strength and the strict ``edge > threshold`` test match vkpaint. Only the
    surviving ink mask is used; vkpaint's paper/source-colour option does not
    affect ASCII Wake's separately configured line colours.
    """
    src = np.asarray(rgb, dtype=np.uint8)
    if src.ndim != 3 or src.shape[2] < 3 or src.shape[0] == 0 or src.shape[1] == 0:
        return np.zeros(src.shape[:2], dtype=bool)
    s = clamp_sobel_strength(strength)
    t = clamp_sobel_threshold(threshold)
    if s <= 0.0 or t >= 1.0:
        return np.zeros(src.shape[:2], dtype=bool)
    luma = _luma(src[..., :3]) * (1.0 / 255.0)
    padded = np.pad(luma, 1, mode="edge")
    gx = (-padded[:-2, :-2] + padded[:-2, 2:]
          - 2.0 * padded[1:-1, :-2] + 2.0 * padded[1:-1, 2:]
          - padded[2:, :-2] + padded[2:, 2:])
    gy = (-padded[:-2, :-2] - 2.0 * padded[:-2, 1:-1] - padded[:-2, 2:]
          + padded[2:, :-2] + 2.0 * padded[2:, 1:-1] + padded[2:, 2:])
    # min((mag / 4) * s, 1) > t  <==>  mag^2 > (4 * t / s)^2 for 0 <= t < 1, s > 0
    cutoff = (4.0 * t) / s
    return (gx * gx + gy * gy) > (cutoff * cutoff)


def transfer_mask(mask: np.ndarray, out_h: int, out_w: int) -> np.ndarray:
    """Max-pool a binary mask onto another grid. A thin line is not averaged away."""
    if mask.shape == (out_h, out_w):
        return mask
    out = np.zeros((out_h, out_w), dtype=bool)
    ys, xs = np.nonzero(mask)
    if ys.size == 0:
        return out
    oy = np.minimum(out_h - 1, (ys.astype(np.int64) * out_h // mask.shape[0]).astype(np.int32))
    ox = np.minimum(out_w - 1, (xs.astype(np.int64) * out_w // mask.shape[1]).astype(np.int32))
    out[oy, ox] = True
    return out


def _dilate(mask: np.ndarray) -> np.ndarray:
    pad = np.pad(mask, 1)
    h, w = mask.shape
    out = mask.copy()
    for dy in range(3):
        for dx in range(3):
            out |= pad[dy:dy + h, dx:dx + w]
    return out


def _erode(mask: np.ndarray) -> np.ndarray:
    pad = np.pad(mask, 1, constant_values=False)
    h, w = mask.shape
    out = mask.copy()
    for dy in range(3):
        for dx in range(3):
            out &= pad[dy:dy + h, dx:dx + w]
    return out


def collapse_parallel(mask: np.ndarray, gap: int = 5) -> np.ndarray:
    """One line when a stroke's two borders landed a few pixels apart."""
    if not mask.any():
        return mask
    out = mask.copy()
    hcont = np.zeros_like(out)
    hcont[:, 1:] |= out[:, 1:] & out[:, :-1]
    hcont[:, :-1] |= out[:, :-1] & out[:, 1:]
    vcont = np.zeros_like(out)
    vcont[1:] |= out[1:] & out[:-1]
    vcont[:-1] |= out[:-1] & out[1:]
    for d in range(1, gap + 1):
        both = out[:-d] & out[d:]
        kill = both & hcont[:-d] & hcont[d:] & ~vcont[d:]
        out[d:] &= ~kill
        both = out[:, :-d] & out[:, d:]
        kill = both & vcont[:, :-d] & vcont[:, d:] & ~hcont[:, d:]
        out[:, d:] &= ~kill
    return out


def thin_width(mask: np.ndarray) -> np.ndarray:
    """Collapse a 2 px stroke to one pixel. Length is kept; only the width goes."""
    if not mask.any():
        return mask
    vcont = np.zeros_like(mask)
    vcont[1:] |= mask[1:] & mask[:-1]
    vcont[:-1] |= mask[:-1] & mask[1:]
    hcont = np.zeros_like(mask)
    hcont[:, 1:] |= mask[:, 1:] & mask[:, :-1]
    hcont[:, :-1] |= mask[:, :-1] & mask[:, 1:]
    out = mask.copy()
    wide_v = mask[:, :-1] & mask[:, 1:] & vcont[:, :-1] & vcont[:, 1:]
    out[:, 1:] &= ~wide_v
    wide_h = out[:-1, :] & out[1:, :] & hcont[:-1, :] & hcont[1:, :]
    out[1:, :] &= ~wide_h
    return out


def merge_ridges(edges: np.ndarray, ridges: np.ndarray) -> np.ndarray:
    """A thin stroke is its centreline, not both borders.

    Label edges own region borders. A ridge replaces those edges within two
    pixels, so a 1-2 px line cannot land in two cells.
    """
    if ridges is None or not ridges.any():
        return edges
    if ridges.shape != edges.shape:
        ridges = transfer_mask(ridges, edges.shape[0], edges.shape[1])
    near = _dilate(_dilate(ridges))
    return (edges & ~near) | ridges


def _cells(mask: np.ndarray, cols: int, rows: int, cell: int) -> np.ndarray:
    return mask.reshape(rows, cell, cols, cell).swapaxes(1, 2)


def manhattan(ink: np.ndarray) -> np.ndarray:
    """City-block distance to the nearest ink pixel. ink is (N, H, W) bool."""
    _, height, width = ink.shape
    inf = np.int16(height + width)
    dist = np.where(ink, np.int16(0), inf)
    # Separable L1 distance transform: exact horizontal pass, then vertical pass.
    for x in range(1, width):
        np.minimum(dist[:, :, x], dist[:, :, x - 1] + 1, out=dist[:, :, x])
    for x in range(width - 2, -1, -1):
        np.minimum(dist[:, :, x], dist[:, :, x + 1] + 1, out=dist[:, :, x])
    for y in range(1, height):
        np.minimum(dist[:, y, :], dist[:, y - 1, :] + 1, out=dist[:, y, :])
    for y in range(height - 2, -1, -1):
        np.minimum(dist[:, y, :], dist[:, y + 1, :] + 1, out=dist[:, y, :])
    return dist


def _match(cells: np.ndarray, glyph_dist: np.ndarray, ink_bias: int,
           center: float = 0.0) -> np.ndarray:
    """cells (N, H, W) bool edge pixels. Returns glyph index into glyph_dist."""
    dist = manhattan(cells)
    if ink_bias:
        dist = np.clip(dist.astype(np.int16) + np.int16(ink_bias), 0, 255).astype(np.int16)
    flat = dist.reshape(dist.shape[0], -1).astype(np.int32)
    glyphs = glyph_dist.reshape(glyph_dist.shape[0], -1).astype(np.int32)
    weight = None
    if center:
        cell = dist.shape[1]
        yy, xx = np.ogrid[0:cell, 0:cell]
        cy = (cell - 1) / 2.0
        rad = np.maximum(np.abs(yy - cy), np.abs(xx - cy)) / max(cy, 1.0)
        weight = (1.0 + float(center) * (1.0 - rad)).astype(np.float32).ravel()
    best = np.empty(flat.shape[0], dtype=np.int32)
    for i in range(0, flat.shape[0], 280):
        part = flat[i:i + 280]
        sad = np.abs(part[:, None, :] - glyphs[None, :, :])
        if weight is not None:
            sad = sad * weight
        best[i:i + part.shape[0]] = sad.sum(axis=2).argmin(axis=1)
    return best


def _paint_span(out: np.ndarray, axis: str, a0: int, a1: int, thick: bool) -> None:
    """Paint a centred stroke. Light sits on pixels 7-8, heavy on 6-9."""
    cell = out.shape[0]
    c0, c1 = (6, 10) if thick else (7, 9)
    a0 = max(0, min(cell, a0))
    a1 = max(a0, min(cell, a1))
    if axis == "v":
        out[a0:a1, c0:c1] = True
    else:
        out[c0:c1, a0:a1] = True


def _extend(span: int, cell: int, lo: int, hi: int) -> tuple[int, int]:
    if hi - lo >= int(cell * 0.72):
        return 0, cell
    return lo, hi


def _corner_name(ys: np.ndarray, xs: np.ndarray) -> str | None:
    y0, y1 = int(ys.min()), int(ys.max())
    x0, x1 = int(xs.min()), int(xs.max())
    if y1 - y0 < 5 or x1 - x0 < 5:
        return None
    best_name, best = None, 0.0
    for name, vy, vx in (("tl", y0, x0), ("tr", y0, x1), ("bl", y1, x0), ("br", y1, x1)):
        on = (np.abs(ys - vy) <= 2) | (np.abs(xs - vx) <= 2)
        score = float(on.mean())
        if score > best:
            best, best_name = score, name
    return best_name if best >= 0.68 else None


def _junction_arms(ys: np.ndarray, xs: np.ndarray) -> str | None:
    cy, cx = float(np.median(ys)), float(np.median(xs))
    up = int((ys < cy - 2).sum()) >= 3
    down = int((ys > cy + 2).sum()) >= 3
    left = int((xs < cx - 2).sum()) >= 3
    right = int((xs > cx + 2).sum()) >= 3
    if (up + down + left + right) < 3:
        return None
    on = (np.abs(ys - cy) <= 2) | (np.abs(xs - cx) <= 2)
    if float(on.mean()) < 0.62:
        return None
    return ("u" if up else "") + ("d" if down else "") + ("l" if left else "") + ("r" if right else "")


def _paint_arms(out: np.ndarray, arms: str, thick: bool) -> None:
    # Arms run from the centre (pixels 7-8) to the named side, matching DejaVu.
    cell = out.shape[0]
    mid = 8
    if "d" in arms:
        _paint_span(out, "v", mid - (2 if thick else 1), cell, thick)
    if "u" in arms:
        _paint_span(out, "v", 0, mid + (2 if thick else 1), thick)
    if "r" in arms:
        _paint_span(out, "h", mid - (2 if thick else 1), cell, thick)
    if "l" in arms:
        _paint_span(out, "h", 0, mid + (2 if thick else 1), thick)


def _paint_diag(out: np.ndarray, positive: bool) -> None:
    cell = out.shape[0]
    for y in range(cell):
        x = y if positive else cell - 1 - y
        x0 = max(0, x - 1)
        out[y, x0:min(cell, x + 2)] = True


def idealize_cell(mask: np.ndarray) -> np.ndarray | None:
    """Pull a structured edge onto the box-drawing axes. Noise returns None."""
    ys, xs = np.nonzero(mask)
    n = int(ys.size)
    cell = mask.shape[0]
    if n < 4:
        return None
    y0, y1 = int(ys.min()), int(ys.max())
    x0, x1 = int(xs.min()), int(xs.max())
    hspan, wspan = y1 - y0 + 1, x1 - x0 + 1
    thick = min(hspan, wspan) >= 3 and n >= 26
    out = np.zeros_like(mask)
    if hspan >= 8 and wspan * 1.6 <= hspan:
        lo, hi = _extend(hspan, cell, y0, y1 + 1)
        _paint_span(out, "v", lo, hi, thick and wspan >= 3)
        return out
    if wspan >= 8 and hspan * 1.6 <= wspan:
        lo, hi = _extend(wspan, cell, x0, x1 + 1)
        _paint_span(out, "h", lo, hi, thick and hspan >= 3)
        return out
    if hspan >= 6 and wspan >= 6:
        corr = float(np.corrcoef(ys.astype(np.float32), xs.astype(np.float32))[0, 1])
        if abs(corr) >= 0.62:
            _paint_diag(out, corr > 0)
            return out
        corner = _corner_name(ys, xs)
        if corner == "tl":
            _paint_arms(out, "rd", thick)
            return out
        if corner == "tr":
            _paint_arms(out, "ld", thick)
            return out
        if corner == "bl":
            _paint_arms(out, "ru", thick)
            return out
        if corner == "br":
            _paint_arms(out, "lu", thick)
            return out
        arms = _junction_arms(ys, xs)
        if arms:
            _paint_arms(out, arms, thick)
            return out
    if max(hspan, wspan) >= 6 and min(hspan, wspan) <= 3:
        if hspan >= wspan:
            _paint_span(out, "v", y0, y1 + 1, False)
        else:
            _paint_span(out, "h", x0, x1 + 1, False)
        return out
    return None


def idealize_cells(cells: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """cells (N, H, W) -> (ideal, keep). keep is false for unstructured noise."""
    ideal = np.zeros_like(cells)
    keep = np.zeros(cells.shape[0], dtype=bool)
    for i in range(cells.shape[0]):
        painted = idealize_cell(cells[i])
        if painted is not None and painted.any():
            ideal[i] = painted
            keep[i] = True
    return ideal, keep


def drop_isolates(ids: np.ndarray) -> np.ndarray:
    """Clear a filled cell with no 8-neighbour. Diagonal strokes stay; specks go."""
    filled = ids > 0
    if not filled.any():
        return ids
    pad = np.pad(filled, 1, constant_values=False)
    h, w = filled.shape
    neigh = np.zeros_like(filled)
    for dy in range(3):
        for dx in range(3):
            if dy == 1 and dx == 1:
                continue
            neigh |= pad[dy:dy + h, dx:dx + w]
    out = ids.copy()
    out[filled & ~neigh] = 0
    return out


_AI_LINEART_RECIPE = {
    "version": 1,
    "effects": [
        {"ai": {"effect": "lineart"}},
        {"ink_sketch": {"strength": 1.0}},
        {"brightness_contrast": {"brightness": 0.0, "contrast": 1.0}},
    ],
}


def vpaint_ai_lineart_available() -> tuple[str | None, Path | None]:
    """Locate local vpaint binary and lineart-anime model without downloading."""
    vpaint = os.environ.get("AW_VPAINT_BIN")
    if vpaint and not (Path(vpaint).is_file() and os.access(vpaint, os.X_OK)):
        vpaint = None
    if not vpaint:
        candidate = Path.home() / ".local/bin/vpaint"
        if candidate.is_file() and os.access(candidate, os.X_OK):
            vpaint = str(candidate)
        else:
            vpaint = shutil.which("vpaint")
    ai_dir = Path(os.environ.get("VPAINT_AI_DIR", Path.home() / ".local/share/vpaint/ai"))
    model_dir = ai_dir / "models/lineart-anime"
    if not vpaint or not model_dir.is_dir():
        return None, None
    return vpaint, model_dir


def _ai_cache_dir() -> Path:
    override = os.environ.get("AW_AI_CACHE_DIR")
    if override:
        return Path(override)
    base = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache"))
    return base / "asciiwake/ai-lineart"


def ai_line_mask(rgb: np.ndarray) -> np.ndarray:
    """Run full vpaint headless AI lineart -> ink_sketch -> contrast max with content cache.

    Never falls back silently to Sobel: raises RuntimeError when vpaint or the
    lineart-anime model is missing or fails.
    """
    vpaint, _ = vpaint_ai_lineart_available()
    if not vpaint:
        raise RuntimeError(
            "AI Line-Art unavailable: vpaint binary or lineart-anime model not installed")
    h, w = rgb.shape[:2]
    digest = hashlib.sha256(b"ai-lineart-v1:").copy()
    digest.update(f"{w}x{h}:".encode())
    digest.update(np.ascontiguousarray(rgb).tobytes())
    cache_dir = _ai_cache_dir()
    cache_file = cache_dir / f"{digest.hexdigest()[:24]}.png"
    if cache_file.is_file():
        try:
            cached = Image.open(cache_file).convert("L")
            if cached.size == (w, h):
                mask = np.asarray(cached, dtype=np.uint8) < 128
                mask[:2] = False; mask[-2:] = False; mask[:, :2] = False; mask[:, -2:] = False
                return mask
        except OSError:
            pass
    with tempfile.TemporaryDirectory(prefix="aw-ai-lineart-") as td:
        td_path = Path(td)
        inp = td_path / "in.png"
        out = td_path / "out.png"
        recipe = td_path / "recipe.json"
        Image.fromarray(rgb, "RGB").save(inp)
        recipe.write_text(json.dumps(_AI_LINEART_RECIPE), encoding="utf-8")
        done = subprocess.run(
            [vpaint, "--headless", "--input", str(inp), "--output", str(out),
             "--recipe", str(recipe), "--overwrite"],
            capture_output=True, text=True, timeout=60, check=False)
        if done.returncode != 0 or not out.is_file():
            raise RuntimeError(f"AI Line-Art failed: {done.stderr.strip() or f'exit {done.returncode}'}")
        gray = Image.open(out).convert("L")
        if gray.size != (w, h):
            gray = gray.resize((w, h), Image.Resampling.BILINEAR)
        try:
            cache_dir.mkdir(parents=True, exist_ok=True)
            gray.save(cache_file)
        except OSError:
            pass
        mask = np.asarray(gray, dtype=np.uint8) < 128
        mask[:2] = False; mask[-2:] = False; mask[:, :2] = False; mask[:, -2:] = False
        return mask


def stabilize_ai_masks(masks: list[np.ndarray]) -> list[np.ndarray]:
    """Light 3-frame temporal majority filter on full per-frame AI masks to suppress 1-frame flicker."""
    n = len(masks)
    if n < 3:
        return masks
    out = [masks[0]]
    for i in range(1, n - 1):
        votes = (masks[i - 1].astype(np.uint8)
                 + masks[i].astype(np.uint8)
                 + masks[i + 1].astype(np.uint8))
        out.append(votes >= 2)
    out.append(masks[-1])
    return out


def line_art_mask(rgb: np.ndarray, threshold: int,
                  line_art_effect: int = DEFAULT_LINE_ART_EFFECT,
                  sobel_strength: float = DEFAULT_SOBEL_STRENGTH,
                  sobel_threshold: float = DEFAULT_SOBEL_THRESHOLD) -> np.ndarray:
    """Selected source-image line mask; the default DoG path is unchanged."""
    effect = clamp_line_art_effect(line_art_effect)
    if effect == 2:
        return ai_line_mask(rgb)
    if effect == 1:
        return sobel_line_mask(rgb, sobel_strength, sobel_threshold)
    # Image-relative DoG contours plus outlines of large, dark flat regions.
    gray = Image.fromarray(rgb, "RGB").convert("L")
    luma = np.asarray(gray, dtype=np.float32) / 255.0
    fine = np.asarray(gray.filter(ImageFilter.GaussianBlur(0.8)), dtype=np.float32) / 255.0
    coarse = np.asarray(gray.filter(ImageFilter.GaussianBlur(2.4)), dtype=np.float32) / 255.0
    difference = np.abs(fine - coarse)
    strong_level = max(0.035, float(np.quantile(difference, 0.96 + (threshold - 3) * 0.003)))
    weak_level = max(0.012, float(np.quantile(difference, 0.88 + (threshold - 3) * 0.002)))
    strong = difference >= strong_level
    weak = difference >= weak_level
    contours = strong.copy()
    for _ in range(2):
        contours |= _dilate(contours) & weak

    mean = np.asarray(gray.filter(ImageFilter.GaussianBlur(8)), dtype=np.float32) / 255.0
    square = Image.fromarray(np.clip(luma * luma * 255, 0, 255).astype(np.uint8), "L")
    mean_square = np.asarray(square.filter(ImageFilter.GaussianBlur(8)), dtype=np.float32) / 255.0
    variance = np.maximum(0, mean_square - mean * mean)
    fills = (luma < mean - 0.16) & (luma < 0.48) & (variance < 0.018)
    fill_boundary = fills & ~_erode(fills)
    contours &= ~_erode(fills)
    result = contours | fill_boundary
    # Do not turn JPEG/paper edge pixels into a frame around every photograph.
    result[:4] = False
    result[-4:] = False
    result[:, :4] = False
    result[:, -4:] = False
    return result


def line_art_ids(mask: np.ndarray, cols: int, rows: int, cell: int = CELL) -> np.ndarray:
    """Map cell-border crossings to connected existing box-drawing glyphs."""
    cells = _cells(mask, cols, rows, cell)
    glyphs, _ = rasterize()
    north = cells[:, :, :2, 2:-2].any(axis=(2, 3))
    south = cells[:, :, -2:, 2:-2].any(axis=(2, 3))
    west = cells[:, :, 2:-2, :2].any(axis=(2, 3))
    east = cells[:, :, 2:-2, -2:].any(axis=(2, 3))
    ports = (north.astype(np.uint8)
             | (south.astype(np.uint8) << 1)
             | (west.astype(np.uint8) << 2)
             | (east.astype(np.uint8) << 3))
    lookup = np.zeros(16, dtype=np.uint8)
    names = {
        1: "╵", 2: "╷", 4: "╴", 8: "╶",
        3: "│", 12: "─",
        9: "└", 5: "┘", 10: "┌", 6: "┐",
        11: "├", 7: "┤", 13: "┴", 14: "┬", 15: "┼",
    }
    for port, ch in names.items():
        lookup[port] = glyphs.index(ch)
    ids = lookup[ports]
    occupied = cells.any(axis=(2, 3))
    interior_rows, interior_cols = np.nonzero(occupied & (ports == 0))
    if interior_rows.size:
        idx_cross = glyphs.index("┼")
        idx_h = glyphs.index("─")
        idx_v = glyphs.index("│")
        idx_bslash = glyphs.index("╲")
        idx_slash = glyphs.index("╱")
        for row, col in zip(interior_rows.tolist(), interior_cols.tolist()):
            current = cells[row, col]
            ys, xs = np.nonzero(current)
            if ys.size <= 2:
                continue
            dx = int(xs.max()) - int(xs.min())
            dy = int(ys.max()) - int(ys.min())
            if max(dx, dy) < 2:
                ids[row, col] = idx_cross
            elif dx > dy * 1.8:
                ids[row, col] = idx_h
            elif dy > dx * 1.8:
                ids[row, col] = idx_v
            else:
                corr = float(np.corrcoef(xs.astype(np.float32), ys.astype(np.float32))[0, 1])
                ids[row, col] = idx_bslash if corr >= 0 else idx_slash
    return ids


def line_art_ids_2x(mask: np.ndarray, cols: int, rows: int,
                    gx: np.ndarray | None = None,
                    gy: np.ndarray | None = None) -> np.ndarray:
    """Vectorized equivalent of the static port map for a 2x video mask."""
    cells = mask.reshape(rows, 2, cols, 2)
    north = cells[:, 0, :, :].any(axis=2)
    south = cells[:, 1, :, :].any(axis=2)
    west = cells[:, :, :, 0].any(axis=1)
    east = cells[:, :, :, 1].any(axis=1)
    ports = north.astype(np.uint8) | (south.astype(np.uint8) << 1)
    ports |= (west.astype(np.uint8) << 2) | (east.astype(np.uint8) << 3)
    glyphs, _ = rasterize()
    lookup = np.zeros(16, dtype=np.uint8)
    names = {
        1: "╵", 2: "╷", 4: "╴", 8: "╶", 3: "│", 12: "─",
        9: "└", 5: "┘", 10: "┌", 6: "┐",
        11: "├", 7: "┤", 13: "┴", 14: "┬", 15: "┼",
    }
    for port, glyph in names.items():
        lookup[port] = glyphs.index(glyph)
    ids = lookup[ports]
    occupied = cells.any(axis=(1, 3))
    ids[(ports == 0) & (cells.sum(axis=(1, 3)) <= 2)] = 0
    diagonal = (ports == 0) & occupied & (ids == 0)
    three = (north.astype(np.uint8) + south + west + east) == 3
    if gx is not None and gy is not None and (diagonal.any() or three.any()):
        sx = (gx * np.abs(gx)).reshape(rows, 2, cols, 2).sum(axis=(1, 3))
        sy = (gy * np.abs(gy)).reshape(rows, 2, cols, 2).sum(axis=(1, 3))
        ids[diagonal & (sx * sy > 0)] = glyphs.index("╱")
        ids[diagonal & (sx * sy < 0)] = glyphs.index("╲")
        ids[diagonal & (ids == 0)] = glyphs.index("─")
        ids[three & (np.abs(sy) > np.abs(sx) * 2)] = glyphs.index("─")
        ids[three & (np.abs(sx) > np.abs(sy) * 2)] = glyphs.index("│")
    # DoG can produce two adjacent parallel port rows/columns. Collapse only
    # the second cell of each pair; corners and junctions stay untouched.
    horizontal = ids == glyphs.index("─")
    vertical = ids == glyphs.index("│")
    parallel_h = horizontal & np.roll(horizontal, 1, axis=0)
    parallel_v = vertical & np.roll(vertical, 1, axis=1)
    parallel_h[0, :] = False
    parallel_v[:, 0] = False
    ids[parallel_h] = 0
    ids[parallel_v] = 0
    return ids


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
    line_art: bool = False,
    line_art_effect: int = DEFAULT_LINE_ART_EFFECT,
    sobel_strength: float = DEFAULT_SOBEL_STRENGTH,
    sobel_threshold: float = DEFAULT_SOBEL_THRESHOLD,
    line_art_glyph_set: int = 0,
) -> EdgeGrid:
    if glyphs is None or bitmaps is None:
        glyphs, bitmaps = (line_art_rasterize(line_art_glyph_set)
                           if line_art else rasterize())
    cell = int(bitmaps.shape[1])
    src = rgb if rgb.dtype == np.uint8 else np.asarray(rgb, dtype=np.uint8)
    work = np.asarray(
        Image.fromarray(src, "RGB").resize((cols * cell, rows * cell), Image.Resampling.BOX),
        dtype=np.uint8,
    )
    k = max(2, min(8, int(colors)))
    # Full grid, not half resolution: a 1-2 px stroke has to survive quantize.
    # Denoise is a speckle pass, not a mode filter, so it does not eat that stroke.
    if line_art:
        edges = line_art_mask(work, threshold, line_art_effect,
                              sobel_strength, sobel_threshold)
        ids = line_art_glyph_ids(edges, cols, rows, cell, line_art_glyph_set)
        return EdgeGrid(
            cols=cols, rows=rows, ids=ids, glyphs=glyphs,
            atlas=atlas_image(bitmaps), filled=int((ids > 0).sum()),
            render_atlas=line_art_render_atlas(line_art_glyph_set, glyphs),
            line_mask=edges)
    labels, _palette = quantize(work, k)
    ridges = transfer_mask(thin_ridges(src), work.shape[0], work.shape[1])
    protect = _line_pixels(labels) | ridges
    labels = denoise(labels, _palette, denoise_radius, protect=protect)
    edges = label_edges(labels, work, MIN_CONTRAST)
    edges = merge_ridges(edges, thin_width(ridges))
    edges = collapse_parallel(thin_width(edges))
    # Glyph maps exclude the blank. A claimed cell stores that index plus one.
    dist_key = (glyphs, cell)
    glyph_dist = _GLYPH_DIST_CACHE.get(dist_key)
    if glyph_dist is None:
        glyph_dist = manhattan(bitmaps[1:].astype(bool))
        _GLYPH_DIST_CACHE[dist_key] = glyph_dist
    cells = _cells(edges, cols, rows, cell)
    counts = cells.sum(axis=(2, 3))
    need = counts >= max(1, int(threshold))
    ids = np.zeros((rows, cols), dtype=np.uint8)
    if need.any():
        # Raw rim pixels match an eighth-bar and disappear. A centred skeleton
        # matches the box-drawing stroke that actually tiles. Unstructured
        # cells (photo grain) are left blank instead of becoming a cross.
        ideal, keep = idealize_cells(cells[need])
        if keep.any():
            chosen = _match(ideal[keep], glyph_dist, ink_bias)
            flat = np.zeros(int(need.sum()), dtype=np.uint8)
            flat[keep] = chosen.astype(np.uint8) + 1
            ids[need] = flat
    ids = drop_isolates(ids)
    return EdgeGrid(
        cols=cols,
        rows=rows,
        ids=ids,
        glyphs=glyphs,
        atlas=atlas_image(bitmaps),
        filled=int((ids > 0).sum()),
    )


def suggestive_valleys(rgb: np.ndarray, contrast_scale: float = 1.0) -> np.ndarray:
    """2D image-space dark-valley lines inspired by DeCarlo et al. (2003).

    A circular window approximates the paper's diffuse-shading valley test.
    This is not object-space radial curvature: the centre must be near the
    local minimum, at most 20% of neighbours may be darker, and the
    local maximum must exceed it by a radius-scaled contrast threshold.
    """
    gray = Image.fromarray(rgb, "RGB").convert("L").filter(ImageFilter.GaussianBlur(1.2))
    luma = np.asarray(gray, dtype=np.float32) / 255.0
    radius = 4
    size = radius * 2 + 1
    padded = np.pad(luma, radius, mode="edge")
    maximum = np.zeros_like(luma)
    minimum = np.ones_like(luma)
    darker = np.zeros(luma.shape, dtype=np.uint8)
    samples = 0
    for dy in range(size):
        for dx in range(size):
            if (dx == radius and dy == radius) or ((dx - radius) ** 2 + (dy - radius) ** 2 > radius ** 2):
                continue
            samples += 1
            neighbor = padded[dy:dy + luma.shape[0], dx:dx + luma.shape[1]]
            maximum = np.maximum(maximum, neighbor)
            minimum = np.minimum(minimum, neighbor)
            darker += neighbor < luma - 0.01
    contrast = 0.25 * (radius / 4.0) * contrast_scale
    valleys = ((darker <= int(samples * 0.2))
               & (maximum - luma >= contrast)
               & (luma <= minimum + 0.025))
    filtered = Image.fromarray(valleys.astype(np.uint8) * 255, "L").filter(
        ImageFilter.MedianFilter(3))
    valleys = np.asarray(filtered) >= 128
    # Keep thin valley cores, not whole dark regions adjacent to a bright rim.
    ridges = thin_ridges(255 - rgb)
    return thin_width(valleys & ridges)


def convert_image(path: str | Path, cols: int, rows: int, **kwargs) -> EdgeGrid:
    from bridge_guard import open_rgb
    img = open_rgb(path, Image)
    return convert_array(np.asarray(img, dtype=np.uint8), cols, rows, **kwargs)


def fast_line_ids_from_mask(rgb: np.ndarray, mask: np.ndarray, cols: int, rows: int,
                            line_art_glyph_set: int = 0) -> np.ndarray:
    """Convert an already-computed 4x or 2x line mask to monochrome glyph IDs."""
    clamp_line_art_glyph_set(line_art_glyph_set)
    work = np.asarray(Image.fromarray(rgb, "RGB").resize(
        (cols * 2, rows * 2), Image.Resampling.BOX))
    if mask.shape != (rows * 2, cols * 2):
        mask = mask.reshape(rows * 2, 2, cols * 2, 2).max(axis=(1, 3))
    gray = Image.fromarray(work, "RGB").convert("L")
    work_luma = np.asarray(gray, dtype=np.float32) / 255.0
    padded = np.pad(work_luma, 1, mode="edge")
    gx = (padded[1:-1, 2:] - padded[1:-1, :-2])
    gy = (padded[2:, 1:-1] - padded[:-2, 1:-1])
    ids = line_art_ids_2x(mask, cols, rows, gx, gy)
    selection = clamp_line_art_glyph_set(line_art_glyph_set)
    if selection:
        from glyph_sets import get_glyph_set
        spec = get_glyph_set(selection - 1)
        coverage = mask.reshape(rows, 2, cols, 2).mean(axis=(1, 3))
        levels = _line_art_ramp_levels(spec, coverage)
        ids = np.where(ids > 0, levels, 0).astype(np.uint8)
    return ids


def fast_line_ids(rgb: np.ndarray, cols: int, rows: int,
                  threshold: int = 3,
                  line_art_effect: int = DEFAULT_LINE_ART_EFFECT,
                  sobel_strength: float = DEFAULT_SOBEL_STRENGTH,
                  sobel_threshold: float = DEFAULT_SOBEL_THRESHOLD,
                  line_art_glyph_set: int = 0) -> np.ndarray:
    """Selected 4x mask and shared topology IDs for every line-art atlas."""
    mask = line_art_mask(rgb, threshold, line_art_effect,
                         sobel_strength, sobel_threshold)
    return fast_line_ids_from_mask(rgb, mask, cols, rows, line_art_glyph_set)


def edge_overrides(threshold: int | None = None, colors: int | None = None,
                   line_art_effect: int | None = None,
                   sobel_strength: float | None = None,
                   sobel_threshold: float | None = None,
                   line_art_glyph_set: int | None = None) -> dict:
    """Keyword args for convert_image. None keeps that converter default."""
    kw: dict = {}
    if threshold is not None:
        kw["threshold"] = max(1, min(12, int(threshold)))
    if colors is not None:
        kw["colors"] = max(2, min(8, int(colors)))
    if line_art_effect is not None:
        kw["line_art_effect"] = clamp_line_art_effect(line_art_effect)
    if sobel_strength is not None:
        kw["sobel_strength"] = clamp_sobel_strength(sobel_strength)
    if sobel_threshold is not None:
        kw["sobel_threshold"] = clamp_sobel_threshold(sobel_threshold)
    if line_art_glyph_set is not None:
        kw["line_art_glyph_set"] = clamp_line_art_glyph_set(line_art_glyph_set)
    return kw


def index_stamp(style: int, glyph_count: int,
                 threshold: int | None = None, colors: int | None = None,
                 glyph_set: int = 0, random_glyphs: bool = False,
                 line_background: str = "#ffffff", line_edge: str = "#000000",
                 line_art_effect: int = DEFAULT_LINE_ART_EFFECT,
                 sobel_strength: float = DEFAULT_SOBEL_STRENGTH,
                 sobel_threshold: float = DEFAULT_SOBEL_THRESHOLD,
                 line_art_glyphs: bool = True,
                 line_art_glyph_set: int = 0) -> str:
    """Style 1 with no overrides keeps the old one-line count.

    A cached index from before this branch still pairs with the edge atlas.
    Any other style, or an explicit threshold/colours, names both so a hybrid
    index is not reused as edges-only.
    """
    if style == 1 and threshold is None and colors is None and not glyph_set:
        return f"{glyph_count}\n"
    th = "-" if threshold is None else str(max(1, min(12, int(threshold))))
    co = "-" if colors is None else str(max(2, min(8, int(colors))))
    suffix = f":gs:{glyph_set}" if glyph_set else ""
    if random_glyphs:
        suffix += ":random:1"
    if style == 3:
        suffix += f":line:{line_background}:{line_edge}"
        if clamp_line_art_effect(line_art_effect) == 1:
            suffix += (f":sobel:{clamp_sobel_strength(sobel_strength):.6g}"
                       f":{clamp_sobel_threshold(sobel_threshold):.6g}")
        elif clamp_line_art_effect(line_art_effect) == 2:
            suffix += ":ai-lineart:v1"
        if not line_art_glyphs:
            suffix += ":direct"
        elif clamp_line_art_glyph_set(line_art_glyph_set):
            suffix += f":lgs:{clamp_line_art_glyph_set(line_art_glyph_set)}"
    return f"{style}:{glyph_count}:{th}:{co}{suffix}\n"


def _draw_char_gray(ch: str, cell: int, font_path: str,
                    font_scale: float) -> np.ndarray:
    """Centre the real ink on a square cell without thresholding its alpha."""
    font = ImageFont.truetype(font_path, max(4, round(cell * font_scale)))
    img = Image.new("L", (cell, cell), 0)
    if ch != " ":
        box = font.getbbox(ch, anchor="lm")
        x = cell / 2.0 - (box[0] + box[2]) / 2.0
        y = cell / 2.0 - (box[1] + box[3]) / 2.0
        ImageDraw.Draw(img).text((x, y), ch, font=font, fill=255, anchor="lm")
    return np.asarray(img)


def _draw_char(ch: str, cell: int = CELL, font_path: str = FONT,
               full_width: bool = False,
               font_scale: float | None = None) -> np.ndarray:
    if font_scale is None:
        font, advance, ascent, height = _font_cell(128, font_path, full_width)
        img = Image.new("L", (advance, height), 0)
        if ch != " ":
            ImageDraw.Draw(img).text((0, ascent), ch, font=font, fill=255, anchor="ls")
        small = np.asarray(img.resize((cell, cell), Image.Resampling.BOX))
        return (small >= _INK_CUTOFF).astype(np.uint8)
    # CJK and block glyphs have a square em box. The old non-square
    # advance x line-height canvas squashed them into the 16 px cell. Render
    # on a square canvas at the same font scale glyph_png.py uses and keep the
    # ink bbox centred, so the atlas matches the Shaded rendering.
    hi = max(64, cell * 10)
    gray = _draw_char_gray(ch, hi, font_path, font_scale)
    img = Image.fromarray(gray, "L")
    small = np.asarray(img.resize((cell, cell), Image.Resampling.BOX))
    return (small >= _INK_CUTOFF).astype(np.uint8)


def extend_atlas(
    glyphs: tuple[str, ...],
    bitmaps: np.ndarray,
    extra: str = RAMP,
    font_path: str = FONT,
    full_width: bool = False,
    font_scale: float | None = None,
    dedup: bool = True,
) -> tuple[tuple[str, ...], np.ndarray, dict[str, int]]:
    """Append glyphs that are not already in the strip.

    Index 0 stays the blank. A blank, or a character whose bitmap matches one
    already kept (SAD <= 8), reuses that index. Edge indices do not move:
    new glyphs are only appended.
    """
    if not glyphs or glyphs[0] != " ":
        raise SystemExit("edge glyph set has no blank cell")
    kept = list(glyphs)
    bms = [bitmaps[i] for i in range(len(kept))]
    flats = [bm.astype(np.int16).ravel() for bm in bms]
    index = {ch: i for i, ch in enumerate(kept)}
    cell = int(bitmaps.shape[1])
    for ch in extra:
        if ch in index:
            continue
        ink = _draw_char(ch, cell, font_path, full_width, font_scale)
        if int(ink.sum()) == 0:
            index[ch] = 0
            continue
        flat = ink.astype(np.int16).ravel()
        dup = None
        if dedup:
            for i, old in enumerate(flats):
                if int(np.abs(flat - old).sum()) <= _DEDUP_SAD:
                    dup = i
                    break
        if dup is not None:
            index[ch] = dup
            continue
        index[ch] = len(kept)
        kept.append(ch)
        bms.append(ink)
        flats.append(flat)
    return tuple(kept), np.stack(bms), index


def shade_grid(grid: EdgeGrid, chars: list[str], ramp: str = RAMP,
               font_path: str = FONT, full_width: bool = False,
               font_scale: float | None = None,
               dedup: bool = True) -> EdgeGrid:
    """Keep an edge glyph where one was chosen. Fill the rest from `chars`.

    `chars` is the style 0 assignment (one character per cell). Cells
    that already have an edge id are not touched, so the contour stays the
    distance-map match.
    """
    edge_glyphs, bitmaps = rasterize()
    edge_count = len(edge_glyphs)
    glyphs = edge_glyphs
    if glyphs != grid.glyphs:
        cell = int(grid.atlas.shape[0])
        bitmaps = np.stack([
            (grid.atlas[:, i * cell:(i + 1) * cell] >= 128).astype(np.uint8)
            for i in range(len(grid.glyphs))
        ])
        glyphs = grid.glyphs
    combined, bitmaps, index = extend_atlas(
        glyphs, bitmaps, ramp, font_path=font_path, full_width=full_width,
        font_scale=font_scale, dedup=dedup)
    ids = np.array(grid.ids, copy=True)
    flat = ids.reshape(-1)
    empty = np.flatnonzero(flat == 0)
    if empty.size:
        repl = np.fromiter(
            (index.get(chars[int(i)] if int(i) < len(chars) else " ", 0) for i in empty),
            dtype=np.uint8,
            count=int(empty.size),
        )
        flat[empty] = repl
    # Only Style 2 reaches this function. Its display atlas may be large, but
    # `atlas` and `ids` stay at the original 16 px matching resolution.
    scale = 1.2 if font_scale is None else font_scale
    rendered = []
    for i, ch in enumerate(combined):
        if i < edge_count:
            cell = Image.fromarray(bitmaps[i] * 255, "L").resize(
                (HYBRID_CELL, HYBRID_CELL), Image.Resampling.NEAREST)
            rendered.append(np.asarray(cell))
        else:
            rendered.append(_draw_char_gray(ch, HYBRID_CELL, font_path, scale))
    render_atlas = np.concatenate(rendered, axis=1)
    return EdgeGrid(
        cols=grid.cols,
        rows=grid.rows,
        ids=ids,
        glyphs=combined,
        atlas=atlas_image(bitmaps),
        filled=int((ids > 0).sum()),
        render_atlas=render_atlas,
        render_fill_start=edge_count,
    )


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


def render_line_mask(grid: EdgeGrid, png_w: int, png_h: int,
                     background: tuple[int, int, int] = (255, 255, 255),
                     ink: tuple[int, int, int] = (0, 0, 0)) -> Image.Image:
    """Render the selected source mask directly, without any glyph atlas."""
    if grid.line_mask is None:
        raise ValueError("direct line-art rendering needs a source line mask")
    pixels = np.empty((*grid.line_mask.shape, 3), dtype=np.uint8)
    pixels[:] = background
    pixels[grid.line_mask] = ink
    return Image.fromarray(pixels, "RGB").resize(
        (max(1, png_w), max(1, png_h)), Image.Resampling.NEAREST)


def render_png(
    grid: EdgeGrid,
    colors: list[tuple[int, int, int]],
    png_w: int,
    png_h: int,
    background: tuple[int, int, int] = (0, 0, 0),
    ink_override: tuple[int, int, int] | None = None,
    monochrome: bool = False,
) -> Image.Image:
    """Black plate, each chosen bitmap tinted with that cell's ink colour.

    Same placement as a per-cell paste: scale 2, resize into the rounded cell
    box, then nearest back to the PNG. Edge masks stay nearest; high-resolution
    ramp fills use Lanczos. Glyph sizes repeat, so each bitmap is resized once
    per box size instead of once per cell.
    """
    rows, cols = grid.ids.shape
    atlas = grid.render_atlas if grid.render_atlas is not None else grid.atlas
    cell = int(atlas.shape[0])
    scale = 2
    cw = png_w / cols
    ch = png_h / rows
    x0 = [round(c * cw * scale) for c in range(cols)]
    x1 = [round((c + 1) * cw * scale) for c in range(cols)]
    y0 = [round(r * ch * scale) for r in range(rows)]
    y1 = [round((r + 1) * ch * scale) for r in range(rows)]
    cache: dict[tuple[int, int, int], np.ndarray] = {}
    big = np.empty((png_h * scale, png_w * scale, 3), dtype=np.uint8)
    big[:] = background
    bg = np.asarray(background, dtype=np.float32)
    override_delta = (np.asarray(ink_override, dtype=np.float32) - bg
                      if ink_override is not None else None)
    ink_delta = (np.asarray(colors, dtype=np.float32) - bg
                 if ink_override is None else None)
    ids = grid.ids
    for r in range(rows):
        ya, yb = y0[r], y1[r]
        if yb <= ya:
            continue
        height = yb - ya
        row_ids = ids[r]
        row_base = r * cols
        for c in range(cols):
            gid = int(row_ids[c])
            if gid <= 0:
                continue
            xa, xb = x0[c], x1[c]
            if xb <= xa:
                continue
            width = xb - xa
            key = (gid, width, height)
            tint = cache.get(key)
            if tint is None:
                bm = atlas[:, gid * cell:(gid + 1) * cell]
                resample = (Image.Resampling.LANCZOS
                            if grid.render_atlas is not None
                            and gid >= grid.render_fill_start
                            else Image.Resampling.NEAREST)
                glyph = np.asarray(
                    Image.fromarray(bm, "L").resize((width, height), resample)
                )
                tint = (glyph.astype(np.float32) * (1.0 / 255.0))[..., None]
                cache[key] = tint
            delta = override_delta if override_delta is not None else ink_delta[row_base + c]
            big[ya:yb, xa:xb] = (bg + tint * delta).astype(np.uint8)
    img = Image.fromarray(big, "RGB")
    if scale > 1:
        # Native-size output stays sharp without the blocky final nearest
        # downsample. Edge masks were already nearest-resized above; Lanczos
        # only removes the second aliasing step and smooths ramp fills.
        img = img.resize((png_w, png_h),
                         Image.Resampling.NEAREST if monochrome else Image.Resampling.LANCZOS)
    return img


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
