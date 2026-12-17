#!/usr/bin/env python3
"""Focused offline checks for the optional random-glyph path."""
from __future__ import annotations

import tempfile
import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import numpy as np
from PIL import Image

from glyph_edges import (
    EdgeGrid, atlas_image, rasterize, shade_grid, write_index,
)
from glyph_random import (
    MAX_POOL_SIZE, band_bounds, fitted_font_scale, get_random_pool, measured_pool,
    randomize_chars, selection_seed,
)
from glyph_sets import get_glyph_set


class RandomGlyphTests(unittest.TestCase):
    def test_pools_are_unique_renderable_and_coverage_sorted(self):
        expected = (95, 80, 86, 86, 61)
        for index, size in enumerate(expected):
            with self.subTest(glyph_set=index):
                pool, coverage = measured_pool(get_glyph_set(index))
                self.assertEqual(len(pool), size)
                self.assertLessEqual(len(pool), MAX_POOL_SIZE)
                self.assertEqual(len(pool), len(set(pool)))
                self.assertEqual(pool[0], " ")
                self.assertEqual(list(coverage), sorted(coverage))

    def test_selection_is_deterministic_varied_and_band_limited(self):
        spec = get_glyph_set(1)
        pool = get_random_pool(spec)
        chars = [spec.ramp[5]] * 128
        seed = selection_seed(b"image pixels", spec, 16, 8, 0, pool)
        first = randomize_chars(chars, spec.ramp, pool, seed)
        second = randomize_chars(chars, spec.ramp, pool, seed)
        other = randomize_chars(chars, spec.ramp, pool, b"different seed")
        self.assertEqual(first, second)
        self.assertNotEqual(first, other)
        self.assertGreater(len(set(first)), 4)
        start, end = band_bounds(5, len(pool))
        self.assertTrue(all(ch in pool[start:end] for ch in first))

    def test_hybrid_ids_and_atlases_cover_the_whole_pool(self):
        for glyph_set in range(5):
            with self.subTest(glyph_set=glyph_set):
                spec = get_glyph_set(glyph_set)
                pool = get_random_pool(spec)
                seed = selection_seed(b"image pixels", spec, 32, 1, 2, pool)
                chars = randomize_chars(list(spec.ramp) * 4, spec.ramp, pool, seed)
                edge_glyphs, bitmaps = rasterize()
                ids = np.zeros((1, len(chars)), dtype=np.uint8)
                grid = EdgeGrid(len(chars), 1, ids, edge_glyphs,
                                atlas_image(bitmaps), 0)
                shaded = shade_grid(
                    grid, chars, pool, font_path=spec.font,
                    full_width=spec.full_width,
                    font_scale=fitted_font_scale(spec, pool),
                    dedup=False,
                )
                levels = len(edge_glyphs) + len(pool) - 1
                self.assertEqual(len(shaded.glyphs), levels)
                self.assertLessEqual(levels, 255)
                self.assertEqual(shaded.atlas.shape, (16, 16 * levels))
                self.assertEqual(shaded.render_atlas.shape, (64, 64 * levels))
                self.assertLessEqual(int(shaded.ids.max()), levels - 1)
                fill = shaded.render_atlas[:, len(edge_glyphs) * 64:]
                self.assertGreater(len(np.unique(fill)), 16)
                if glyph_set != 4:
                    for i in range(len(edge_glyphs), levels):
                        cell = shaded.render_atlas[:, i * 64:(i + 1) * 64]
                        self.assertFalse(cell[0].any() or cell[-1].any()
                                         or cell[:, 0].any() or cell[:, -1].any(),
                                         f"clipped {shaded.glyphs[i]!r}")
                actual = [shaded.glyphs[int(i)] for i in shaded.ids.ravel()]
                self.assertEqual(actual, chars)
                with tempfile.TemporaryDirectory() as tmp:
                    path = Path(tmp) / "glyph-index.png"
                    write_index(path, shaded.ids)
                    saved = np.asarray(Image.open(path).convert("L"))
                    self.assertTrue(np.array_equal(saved, shaded.ids))


if __name__ == "__main__":
    unittest.main()
