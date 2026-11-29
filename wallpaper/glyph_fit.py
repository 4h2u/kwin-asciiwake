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
) -> tuple[int, int, int, int]:
    """The long side gets long_cells. The short side follows the photo.

    The PNG has the same ratio as the cell grid, so one cell stays square
    in the PNG. The error is at most half a cell.
    """
    src_w = max(1, int(src_w))
    src_h = max(1, int(src_h))
    long_cells = max(8, int(long_cells))
    long_px = max(64, int(long_px))
    if src_w >= src_h:
        cols = long_cells
        rows = max(4, round(long_cells * src_h / src_w))
        png_w = long_px
        png_h = max(1, round(long_px * rows / cols))
    else:
        rows = long_cells
        cols = max(8, round(long_cells * src_w / src_h))
        png_h = long_px
        png_w = max(1, round(long_px * cols / rows))
    return cols, rows, png_w, png_h
