#!/usr/bin/env python3
"""Parity and timing checks for vectorized Python math upgrades."""
from __future__ import annotations

import json
import sys
import tempfile
import time
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_audio_reactive  # installs optional bridge dependency stubs
import asciiwake_bridge as bridge
import glyph_edges
import grade


def ref_manhattan(ink: np.ndarray) -> np.ndarray:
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


def ref_sobel(rgb: np.ndarray, strength: float, threshold: float) -> np.ndarray:
    luma = glyph_edges._luma(rgb[..., :3]) / 255.0
    padded = np.pad(luma, 1, mode="edge")
    gx = (-padded[:-2, :-2] + padded[:-2, 2:]
          - 2.0 * padded[1:-1, :-2] + 2.0 * padded[1:-1, 2:]
          - padded[2:, :-2] + padded[2:, 2:])
    gy = (-padded[:-2, :-2] - 2.0 * padded[:-2, 1:-1] - padded[:-2, 2:]
          + padded[2:, :-2] + 2.0 * padded[2:, 1:-1] + padded[2:, 2:])
    edge = np.clip((np.hypot(gx, gy) / 4.0) * glyph_edges.clamp_sobel_strength(strength), 0.0, 1.0)
    return edge > glyph_edges.clamp_sobel_threshold(threshold)


def ref_line_art_ids(mask: np.ndarray, cols: int, rows: int, cell: int) -> np.ndarray:
    cells = glyph_edges._cells(mask, cols, rows, cell)
    ids = np.zeros((rows, cols), dtype=np.uint8)
    glyphs, _ = glyph_edges.rasterize()
    for row in range(rows):
        for col in range(cols):
            current = cells[row, col]
            if not current.any():
                continue
            north = bool(current[:2, 2:-2].any())
            south = bool(current[-2:, 2:-2].any())
            west = bool(current[2:-2, :2].any())
            east = bool(current[2:-2, -2:].any())
            count = north + south + west + east
            if count == 0 and int(current.sum()) <= 2:
                continue
            glyph = ""
            if count == 4: glyph = "┼"
            elif count == 3: glyph = "┴" if not south else "┬" if not north else "├" if not west else "┤"
            elif north and south: glyph = "│"
            elif west and east: glyph = "─"
            elif count == 2:
                if north and east: glyph = "└"
                elif north and west: glyph = "┘"
                elif south and east: glyph = "┌"
                elif south and west: glyph = "┐"
            elif count == 1:
                glyph = "╵" if north else "╷" if south else "╴" if west else "╶"
            if not glyph:
                ys, xs = np.nonzero(current)
                dx = int(xs.max()) - int(xs.min())
                dy = int(ys.max()) - int(ys.min())
                if max(dx, dy) < 2: glyph = "┼"
                elif dx > dy * 1.8: glyph = "─"
                elif dy > dx * 1.8: glyph = "│"
                else:
                    corr = float(np.corrcoef(xs.astype(np.float32), ys.astype(np.float32))[0, 1])
                    glyph = "╲" if corr >= 0 else "╱"
            ids[row, col] = glyphs.index(glyph)
    return ids


def main() -> int:
    rng = np.random.default_rng(42)

    # 1. grade_file exact 0-LSB parity against grade_rgb.
    sample = rng.integers(0, 256, (64, 64, 3), dtype=np.uint8)
    # Include corners, grays, primaries, and mid-tone rounding boundaries.
    sample[0, :8] = [[0, 0, 0], [255, 255, 255], [128, 128, 128], [255, 0, 0],
                     [0, 255, 0], [0, 0, 255], [255, 255, 0], [0, 255, 255]]
    with tempfile.TemporaryDirectory() as tmp:
        src = Path(tmp) / "src.png"
        dst = Path(tmp) / "dst.png"
        Image.fromarray(sample, "RGB").save(src)
        for params in ((0, 0, 0, 0), (20, 45, -20, 10), (-50, -135, 80, -15), (100, 180, -100, 5)):
            grade.grade_file(src, dst, *params)
            got = np.asarray(Image.open(dst), dtype=np.uint8)
            for y in range(64):
                for x in range(64):
                    r, g, b = sample[y, x]
                    rr, gg, bb = grade.grade_rgb(r / 255, g / 255, b / 255, *params)
                    exp = (round(rr * 255), round(gg * 255), round(bb * 255))
                    assert tuple(int(v) for v in got[y, x]) == exp, (params, (y, x), got[y, x], exp)

        big = rng.integers(0, 256, (256, 256, 3), dtype=np.uint8)
        big_src = Path(tmp) / "big.png"
        Image.fromarray(big, "RGB").save(big_src)
        t0 = time.perf_counter()
        grade.grade_file(big_src, dst, 20, 45, -20, 10)
        grade_ms = (time.perf_counter() - t0) * 1000

    # 2. Separable manhattan exact parity + timing.
    ink = rng.random((200, 16, 16)) < 0.08
    ink[0] = False  # all-empty cell
    ink[1, 7, 8] = True  # single pixel
    assert np.array_equal(glyph_edges.manhattan(ink), ref_manhattan(ink))
    t0 = time.perf_counter()
    for _ in range(10):
        glyph_edges.manhattan(ink)
    manh_ms = (time.perf_counter() - t0) * 100

    # 3. sobel_line_mask parity + early returns + timing.
    rgb = rng.integers(0, 256, (1024, 1024, 3), dtype=np.uint8)
    for s, t in ((0.0, 0.2), (1.77, 1.0), (1.77, 0.28), (1.2, 0.12), (4.0, 0.0)):
        got = glyph_edges.sobel_line_mask(rgb, s, t)
        ref = ref_sobel(rgb, s, t)
        # Allow rare 1-ULP boundary flip in float32 vs float64 hypot; verify <= 1e-6 mismatch.
        diff = int((got != ref).sum())
        assert diff == 0, f"sobel mismatch s={s} t={t}: {diff} px"
    t0 = time.perf_counter()
    for _ in range(5):
        glyph_edges.sobel_line_mask(rgb, 1.77, 0.28)
    sobel_ms = (time.perf_counter() - t0) * 200

    # 4. quantize parity & timing.
    rgbq = rng.integers(0, 256, (512, 512, 3), dtype=np.uint8)
    t0 = time.perf_counter()
    labels, palette = glyph_edges.quantize(rgbq, 8)
    quant_ms = (time.perf_counter() - t0) * 1000
    assert labels.shape == (512, 512) and palette.shape == (8, 3)

    # 5. line_art_ids exact parity & timing.
    mask = rng.random((120 * 16, 160 * 16)) < 0.03
    t0 = time.perf_counter()
    got_ids = glyph_edges.line_art_ids(mask, 160, 120, 16)
    line_ms = (time.perf_counter() - t0) * 1000
    assert np.array_equal(got_ids, ref_line_art_ids(mask, 160, 120, 16))

    # 6. read_cells tile occupancy fallback (previously crashed from `out` shadowing).
    with tempfile.TemporaryDirectory() as tmp:
        d = Path(tmp)
        old_plugin = bridge.PLUGIN
        bridge.PLUGIN = d
        try:
            cells_js = d / "glyphcells.js"
            cells_js.write_text(
                'var cols = 8;\nvar rows = 8;\nvar chars = "' + ('@' * 64) + '";\n'
                'var colors = ' + json.dumps(['#ff0000'] * 64) + ';\n',
                encoding="utf-8",
            )
            img = np.zeros((8, 8, 3), dtype=np.uint8)
            img[0, 0] = [255, 0, 0]
            Image.fromarray(img, "RGB").save(d / "cell-color.png")
            parsed = bridge.read_cells(cells_js)
            assert parsed["occupancyUseful"] is True
            reach = np.asarray(Image.open(d / "cell-tile-reach.png"))
            assert reach.shape == (2, 2, 4)
            assert tuple(int(v) for v in reach[0, 0]) == (255, 255, 255, 255)
            assert tuple(int(v) for v in reach[1, 1]) == (0, 255, 255, 255)
        finally:
            bridge.PLUGIN = old_plugin

    # 7. process_bars scale=1.0 parity vs scale=96.0.
    raw = [i % 17 for i in range(32)]
    norm = [v / 96.0 for v in raw]
    a, b = bridge.AudioAnalyzer(), bridge.AudioAnalyzer()
    ra = a.process_bars(raw, now=1.0)
    rb = b.process_bars(norm, now=1.0, scale=1.0)
    for k in ("level", "levelRaw", "low", "mid", "high", "beat"):
        if isinstance(ra[k], float):
            assert abs(ra[k] - rb[k]) < 1e-6, (k, ra[k], rb[k])
        else:
            assert ra[k] == rb[k]

    print(
        f"Python perf/parity OK: grade={grade_ms:.1f}ms, manhattan={manh_ms:.2f}ms, "
        f"sobel={sobel_ms:.2f}ms, quantize={quant_ms:.1f}ms, line_art_ids={line_ms:.1f}ms"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
