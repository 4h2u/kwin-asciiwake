#!/usr/bin/env python3
"""Static line-art topology and filled-region regression tests."""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from glyph_edges import line_art_ids, line_art_mask, rasterize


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
    image = np.full((64, 64, 3), 255, dtype=np.uint8)
    image[16:48, 16:48] = 0
    mask = line_art_mask(image, 3)
    assert mask.any()
    assert not mask[32, 32]
    assert mask[12:22, 12:22].any()
    ids = line_art_ids(mask, 4, 4)
    assert ids[2, 2] == 0
    assert (ids > 0).any()


if __name__ == "__main__":
    test_crossings()
    test_filled_region_is_outline_only()
    print("line-art crossings and filled-region outlines OK")
