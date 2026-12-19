#!/usr/bin/env python3
"""Static R8 source-occupancy texture regression test."""
from __future__ import annotations

import tempfile
from pathlib import Path

from PIL import Image

from glyph_cells import tile_useful, write_still_textures


def main() -> int:
    assert tile_useful(bytearray([0, 0, 1, 0])) is True
    assert tile_useful(bytearray([1] * 19 + [0])) is False
    assert tile_useful(bytearray()) is False
    with tempfile.TemporaryDirectory() as tmp:
        target = Path(tmp) / "glyphcells.js"
        write_still_textures(
            target, 2, 2,
            [(0, 0, 0), (1, 0, 0), (0, 255, 0), (0, 0, 0)],
            [0.0, 1.0, 200.0, 0.0])
        occupancy = Image.open(target.with_name("cell-occupancy.png"))
        assert occupancy.mode == "L" and occupancy.size == (2, 2)
        assert list(occupancy.getdata()) == [0, 255, 255, 0]
        colors = Image.open(target.with_name("cell-color.png"))
        assert colors.mode == "RGBA" and colors.size == (2, 2)
        assert colors.getpixel((0, 0)) == (0, 0, 0, 0)
        assert colors.getpixel((1, 0)) == (1, 0, 0, 255)
        assert colors.getpixel((0, 1)) == (0, 255, 0, 255)
        assert colors.getpixel((1, 1)) == (0, 0, 0, 0)
        legacy = Image.new("RGB", (1, 1), (0, 0, 0)).convert("RGBA")
        assert legacy.getpixel((0, 0))[3] == 255, "old RGB must fail open"
        tiles = Image.open(target.with_name("cell-tiles.png"))
        assert tiles.mode == "L" and tiles.size == (1, 1)
        packed = Image.open(target.with_name("cell-tile-reach.png"))
        assert packed.mode == "RGBA" and packed.size == (1, 1)
        assert packed.getpixel((0, 0)) == (255, 255, 255, 255)

        write_still_textures(target, 5, 5,
                             [(0, 0, 0)] * 24 + [(0, 0, 4)], [0.0] * 25)
        tiles = Image.open(target.with_name("cell-tiles.png"))
        assert tiles.size == (2, 2)
        assert list(tiles.getdata()) == [0, 0, 0, 255]
        packed = Image.open(target.with_name("cell-tile-reach.png"))
        assert packed.getpixel((0, 0)) == (0, 255, 255, 255)
        assert packed.getpixel((1, 1)) == (255, 255, 255, 255)
    print("RGBA occupancy/color parity, legacy RGB fail-open and tile generation OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
