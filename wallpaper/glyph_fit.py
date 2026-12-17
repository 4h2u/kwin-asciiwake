#!/usr/bin/env python3
"""Cell grid and PNG size that follow the photo. No crop."""
from __future__ import annotations

import subprocess
from pathlib import Path


def source_size(path: Path) -> tuple[int, int]:
    out = subprocess.run(
        ["identify", "-format", "%w %h", str(path)],
        check=True, capture_output=True, text=True,
    ).stdout.split()
    return int(out[0]), int(out[1])


def fit_grid(
    src_w: int,
    src_h: int,
    long_cells: int = 300,
    long_px: int = 1920,
    rows_override: int = 0,
    target_height: int = 0,
) -> tuple[int, int, int, int]:
    """The long side gets long_cells. The short side follows the photo.

    The PNG has the same ratio as the cell grid, so one cell stays square
    in the PNG. The error is at most half a cell.
    """
    src_w = max(1, int(src_w))
    src_h = max(1, int(src_h))
    long_cells = max(8, int(long_cells))
    long_px = max(64, int(long_px))
    target_height = max(0, int(target_height))
    if rows_override > 0:
        # Rows anchor: the row count is fixed, the columns follow the photo,
        # so cells stay square and the picture keeps its aspect.
        rows = max(4, int(rows_override))
        cols = max(8, round(rows * src_w / src_h))
        if target_height:
            # Native content pixels from QML. This avoids rendering at 1920
            # pixels high and then bilinearly shrinking the partial PNG.
            png_w = long_px
            png_h = target_height
        else:
            # CLI/backward-compatible fallback: long_px is the long side.
            png_h = long_px
            png_w = max(1, round(png_h * cols / rows))
        return cols, rows, png_w, png_h
    if src_w >= src_h:
        cols = long_cells
        rows = max(4, round(long_cells * src_h / src_w))
        if target_height:
            # QML supplies the letterboxed content rectangle, whose aspect
            # follows this same grid. Use it exactly in either orientation.
            png_w, png_h = long_px, target_height
        else:
            png_w = long_px
            png_h = max(1, round(long_px * rows / cols))
    else:
        rows = long_cells
        cols = max(8, round(long_cells * src_w / src_h))
        if target_height:
            png_w, png_h = long_px, target_height
        else:
            png_h = long_px
            png_w = max(1, round(long_px * cols / rows))
    return cols, rows, png_w, png_h

def _snap(c: float) -> float:
    """Only the real highlights reach white. Midtones keep their color."""
    x = max(0.0, min(1.0, c / 255.0))
    x = (x - 0.5) * 1.25 + 0.5
    if x >= 0.9:
        u = (min(1.0, x) - 0.9) / 0.1
        x = 0.9 + (u ** 0.55) * 0.1
    elif x <= 0.12:
        u = max(0.0, x) / 0.12
        x = (u ** 1.4) * 0.12
    return max(0.0, min(255.0, x * 255.0))


def ink_and_fill(r: int, g: int, b: int) -> tuple[tuple[int, int, int], tuple[int, int, int]]:
    """Aggressive curve, then chroma. Near-white stays on the way to white."""
    rf, gf, bf = _snap(float(r)), _snap(float(g)), _snap(float(b))
    lum = 0.299 * rf + 0.587 * gf + 0.114 * bf
    if lum < 210:
        sat = 1.65
        rf = lum + (rf - lum) * sat
        gf = lum + (gf - lum) * sat
        bf = lum + (bf - lum) * sat
    peak = max(rf, gf, bf, 1.0)
    if peak > 255.0 and lum < 210:
        scale = 255.0 / peak
        rf *= scale
        gf *= scale
        bf *= scale
    ink = tuple(max(0, min(255, int(round(c)))) for c in (rf, gf, bf))
    return ink, ink
