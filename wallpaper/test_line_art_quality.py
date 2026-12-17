#!/usr/bin/env python3
"""Static line-art topology and filled-region regression tests."""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from glyph_edges import line_art_ids, line_art_ids_2x, line_art_mask, rasterize


def test_crossings() -> None:
    glyphs, _ = rasterize()
    horizontal = np.zeros((16, 32), dtype=bool)
    horizontal[8, :] = True
    ids = line_art_ids(horizontal, 2, 1)
    assert np.all(ids == glyphs.index("─"))

    vertical = np.zeros((32, 16), dtype=bool)
    vertical[:, 8] = True
    ids = line_art_ids(vertical, 1, 2)
    assert np.all(ids == glyphs.index("│"))

    corner = np.zeros((16, 16), dtype=bool)
    corner[8, 8:] = True
    corner[8:, 8] = True
    assert line_art_ids(corner, 1, 1)[0, 0] == glyphs.index("┌")
    assert line_art_ids(np.zeros((16, 16), dtype=bool), 1, 1)[0, 0] == 0


def test_filled_region_is_outline_only() -> None:
    image = np.full((128, 128, 3), 255, dtype=np.uint8)
    image[30:90, 30:90] = 0
    mask = line_art_mask(image, 3)
    assert mask.any()
    assert not mask[64, 64]
    assert mask[27:34, 27:34].any()
    ids = line_art_ids(mask, 8, 8)
    assert ids[3, 3] == 0
    assert (ids > 0).any()


def test_video_ports() -> None:
    glyphs, _ = rasterize()
    horizontal = np.zeros((2, 8), dtype=bool)
    horizontal[0, :] = True
    gx = np.zeros(horizontal.shape)
    gy = np.ones(horizontal.shape)
    ids = line_art_ids_2x(horizontal, 4, 1, gx, gy)
    assert ids.shape == (1, 4)
    assert np.all(ids == glyphs.index("─"))
    vertical = np.zeros((8, 2), dtype=bool)
    vertical[:, 0] = True
    ids = line_art_ids_2x(vertical, 1, 4, np.ones(vertical.shape), gy=gx)
    assert np.all(ids == glyphs.index("│"))
    parallel = np.zeros((4, 4), dtype=bool)
    parallel[0, :] = True
    parallel[2, :] = True
    doubled = line_art_ids_2x(parallel, 2, 2, np.zeros(parallel.shape), np.ones(parallel.shape))
    assert doubled[0, 0] == glyphs.index("─") and doubled[1, 0] == 0


if __name__ == "__main__":
    test_crossings()
    test_video_ports()
    test_filled_region_is_outline_only()
    print("line-art crossings and filled-region outlines OK")
