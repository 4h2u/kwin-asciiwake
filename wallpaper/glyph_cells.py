#!/usr/bin/env python3
"""Image to an ASCII cell grid. The photo is not cropped.

  python3 glyph_cells.py image.jpg --cols 300 --out glyphcells.js

--cols is the cell count of the long side. --rows is ignored.
"""
from __future__ import annotations

import argparse
import subprocess
from pathlib import Path

from glyph_fit import fit_grid, ink_and_fill, source_size
from glyph_random import (
    fitted_font_scale, get_random_pool, randomize_chars, seed_number, selection_seed,
)
from glyph_sets import GlyphSetError, get_glyph_set, normalize_color

RAMP = " .:-=+*#%@"


def tile_useful(tiles: bytes | bytearray) -> bool:
    """Use conservative tile culling only when at least 15% of tiles are empty."""
    return bool(tiles) and tiles.count(0) * 100 >= len(tiles) * 15


def write_still_textures(js_path: Path, cols: int, rows: int,
                          rgbs: list[tuple[int, int, int]], lums: list[float]) -> None:
    """Cell colours and a rank LUT so the static image can use the video shader."""
    import struct
    import zlib

    def chunk(tag: bytes, data: bytes) -> bytes:
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    def png(path: Path, w: int, h: int, rgb: bytes) -> None:
        raw = b"".join(b"\x00" + rgb[y * w * 3:(y + 1) * w * 3] for y in range(h))
        path.write_bytes(
            b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9))
            + chunk(b"IEND", b""))

    def gray_png(path: Path, w: int, h: int, gray: bytes) -> None:
        raw = b"".join(b"\x00" + gray[y * w:(y + 1) * w] for y in range(h))
        path.write_bytes(
            b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 0, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9))
            + chunk(b"IEND", b""))

    def rgba_png(path: Path, w: int, h: int, rgba: bytes) -> None:
        raw = b"".join(b"\x00" + rgba[y * w * 4:(y + 1) * w * 4] for y in range(h))
        path.write_bytes(
            b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9))
            + chunk(b"IEND", b""))

    rgba = bytearray()
    occupancy = bytearray()
    for r, g, b in rgbs:
        occupied = 255 if r or g or b else 0
        rgba += bytes((r, g, b, occupied))
        occupancy.append(occupied)
    # Occupancy shares the static color fetch in the shader. Legacy RGB files
    # sample as alpha=255 and therefore fail open as occupied.
    rgba_png(js_path.with_name("cell-color.png"), cols, rows, bytes(rgba))
    # Static-only source occupancy. Video deliberately keeps its source-color
    # fallback instead of adding a second animated decoder/mask upload.
    gray_png(js_path.with_name("cell-occupancy.png"), cols, rows, bytes(occupancy))
    tile_cols = (cols + 3) // 4
    tile_rows = (rows + 3) // 4
    tiles = bytearray(tile_cols * tile_rows)
    for i, (r, g, b) in enumerate(rgbs):
        if r or g or b:
            tiles[(i // cols // 4) * tile_cols + (i % cols) // 4] = 255
    gray_png(js_path.with_name("cell-tiles.png"), tile_cols, tile_rows, bytes(tiles))
    # R is the exact current tile; G conservatively dilates one tile in every
    # direction. Radii 1..3 cells all fit inside that neighborhood, so the
    # shader needs one packed tap instead of looping over neighboring tiles.
    packed = bytearray(tile_cols * tile_rows * 4)
    for ty in range(tile_rows):
        for tx in range(tile_cols):
            near = 0
            for yy in range(max(0, ty - 1), min(tile_rows, ty + 2)):
                for xx in range(max(0, tx - 1), min(tile_cols, tx + 2)):
                    near |= tiles[yy * tile_cols + xx]
            out = (ty * tile_cols + tx) * 4
            packed[out] = tiles[ty * tile_cols + tx]
            packed[out + 1] = near
            packed[out + 2] = near
            packed[out + 3] = 255
    rgba_png(js_path.with_name("cell-tile-reach.png"), tile_cols, tile_rows, bytes(packed))
    hist = [0] * 256
    for lum in lums:
        hist[min(255, int(lum))] += 1
    total = max(1, len(lums))
    acc = 0
    lut = bytearray()
    for count in hist:
        acc += count
        rank = 0 if total < 2 else (acc - 1) / (total - 1)
        v = max(0, min(255, round(rank * 255)))
        lut += bytes((v, v, v))
    png(js_path.with_name("static-lut.png"), 256, 1, bytes(lut))
    return tile_useful(tiles)

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("image")
    ap.add_argument("--cols", type=int, default=300,
                    help="cell count of the long side")
    ap.add_argument("--rows", type=int, default=0,
                    help="ignored; the ratio comes from the photo")
    ap.add_argument("--glyph-set", type=int, default=0,
                    help="0 ASCII, 1 Kanji, 2 Katakana, 3 Hiragana, 4 Blocks")
    ap.add_argument("--ramp", default=None,
                    help="custom brightness ramp (overrides the selected set)")
    ap.add_argument("--random-glyphs", action="store_true",
                    help="vary glyphs deterministically within ten coverage bands")
    ap.add_argument("--gamma", type=float, default=1.0)
    ap.add_argument("--lift", type=float, default=0.35,
                    help="0..1, lift colors toward white (readability)")
    ap.add_argument("--no-quantile", action="store_true",
                    help="linear brightness instead of quantiles (less glyph variety)")
    ap.add_argument("--style", type=int, default=0, choices=(0, 1, 2, 3))
    ap.add_argument("--line-background", default="#ffffff")
    ap.add_argument("--line-edge", default="#000000")
    ap.add_argument("--line-art-effect", type=int, choices=(0, 1, 2), default=0,
                    help="line art: 0 Contour (DoG), 1 Sobel Lines, 2 Scharr Color (Di Zenzo)")
    ap.add_argument("--sobel-strength", type=float, default=1.2)
    ap.add_argument("--sobel-threshold", type=float, default=0.12)
    ap.add_argument("--line-art-glyphs", action=argparse.BooleanOptionalAction,
                    default=True, help="glyph line art; --no-line-art-glyphs selects the direct mask")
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

    src = Path(args.image)
    src_w, src_h = source_size(src)
    cols, rows, _, _ = fit_grid(src_w, src_h, max(8, args.cols), 1920, max(0, args.rows))
    cmd = ["convert", str(src), "-colorspace", "sRGB",
           "-resize", f"{cols}x{rows}!"]
    if args.gamma != 1.0:
        cmd += ["-gamma", str(args.gamma)]
    cmd += ["-depth", "8", "rgb:-"]
    raw = subprocess.run(cmd, check=True, capture_output=True).stdout
    if len(raw) != cols * rows * 3:
        raise SystemExit(f"rgb size {len(raw)} != {cols*rows*3}")

    ramp = glyph_set.ramp if args.ramp is None else args.ramp
    if not ramp:
        raise SystemExit("glyph ramp must not be empty")
    lums: list[float] = []
    rgbs: list[tuple[int, int, int]] = []
    for i in range(0, len(raw), 3):
        r, g, b = raw[i], raw[i + 1], raw[i + 2]
        lums.append(0.299 * r + 0.587 * g + 0.114 * b)
        ink, _fill = ink_and_fill(r, g, b)
        rgbs.append(ink)

    chars = [" "] * len(lums)
    if args.no_quantile or len(lums) < 2:
        for i, lum in enumerate(lums):
            idx = min(len(ramp) - 1, max(0, int(lum / 256 * len(ramp))))
            chars[i] = ramp[idx]
    else:
        # Quantile: sort by brightness and spread the ramp evenly.
        # Otherwise an almost white source becomes all '@'.
        order = sorted(range(len(lums)), key=lums.__getitem__)
        for rank, i in enumerate(order):
            idx = round(rank / (len(order) - 1) * (len(ramp) - 1))
            chars[i] = ramp[idx]

    random_glyphs = args.random_glyphs and args.style in (0, 2)
    pool = get_random_pool(glyph_set) if random_glyphs else ""
    font_scale = fitted_font_scale(glyph_set, pool) if random_glyphs else glyph_set.font_scale
    seed = b""
    if random_glyphs:
        seed = selection_seed(raw, glyph_set, cols, rows, args.style, pool)
        chars = randomize_chars(chars, ramp, pool, seed)

    line_edge = normalize_color(args.line_edge, "#000000")
    line_background = normalize_color(args.line_background, "#ffffff")
    colors = ([line_edge] * len(rgbs) if args.style == 3 else
              [f"#{r:02x}{g:02x}{b:02x}" for r, g, b in rgbs])
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    style_js = ""
    if args.style in (1, 2, 3):
        from glyph_edges import (
            EdgeGrid, as_text, atlas_image, convert_image, edge_overrides,
            extend_atlas, index_stamp, line_art_rasterize, line_art_render_atlas,
            rasterize, shade_grid, write_atlas, write_index,
        )

        # glyph_png.py already ran the same analysis moments ago and wrote the
        # ids next to its base image. Reuse them instead of recomputing.
        kw = edge_overrides(args.edge_threshold, args.edge_colors,
                            args.line_art_effect, args.sobel_strength, args.sobel_threshold,
                            args.line_art_glyph_set)
        cached = out.with_name("glyph-index.png")
        stamp = out.with_name("edge-glyph-count.txt")
        glyphs, bitmaps = (line_art_rasterize(args.line_art_glyph_set)
                           if args.style == 3 else rasterize())
        if args.style == 2:
            glyphs, bitmaps, _ramp_index = extend_atlas(
                glyphs, bitmaps, pool if random_glyphs else ramp,
                font_path=glyph_set.font,
                full_width=glyph_set.full_width,
                font_scale=font_scale, dedup=not random_glyphs)
        expected = index_stamp(
            args.style, len(glyphs), args.edge_threshold, args.edge_colors,
            glyph_set.index, random_glyphs, line_background, line_edge,
            args.line_art_effect, args.sobel_strength, args.sobel_threshold,
            args.line_art_glyphs, args.line_art_glyph_set).strip()
        stamp_ok = stamp.is_file() and stamp.read_text(encoding="utf-8").strip() == expected
        grid = None
        if cached.is_file() and stamp_ok and cached.stat().st_mtime >= src.stat().st_mtime:
            from PIL import Image as _Image
            import numpy as _np
            ids = _np.asarray(_Image.open(cached).convert("L"), dtype=_np.uint8)
            if ids.shape == (rows, cols) and int(ids.max()) < len(glyphs):
                grid = EdgeGrid(cols, rows, ids, glyphs, atlas_image(bitmaps),
                                int((ids > 0).sum()),
                                render_atlas=line_art_render_atlas(args.line_art_glyph_set, glyphs)
                                if args.style == 3 else None)
        if grid is None:
            grid = convert_image(src, cols, rows, line_art=args.style == 3, **kw)
        if args.style == 2:
            # Also rebuild the high-resolution display atlas on the cached
            # index path. The 16 px matching bitmap alone is not enough.
            grid = shade_grid(
                grid, chars, pool if random_glyphs else ramp,
                font_path=glyph_set.font,
                full_width=glyph_set.full_width,
                font_scale=font_scale, dedup=not random_glyphs)
        chars = [grid.glyphs[int(i)] for i in grid.ids.reshape(-1)]
        write_index(out.with_name("glyph-index.png"), grid.ids)
        atlas = grid.render_atlas if grid.render_atlas is not None else grid.atlas
        write_atlas(out.with_name("edge-atlas.png"), atlas)
        out.with_name("edge-glyph-count.txt").write_text(
            index_stamp(args.style, len(grid.glyphs),
                        args.edge_threshold, args.edge_colors, glyph_set.index,
                        random_glyphs, line_background, line_edge,
                        args.line_art_effect, args.sobel_strength, args.sobel_threshold,
                        args.line_art_glyphs, args.line_art_glyph_set),
            encoding="utf-8")
        text_path = out.with_name("edge-glyphs.txt")
        text_path.write_text(as_text(grid) + "\n", encoding="utf-8")
        style_js = f"var style = {args.style};\nvar glyphCount = {len(grid.glyphs)};\n"
        used = sorted({grid.glyphs[int(i)] for i in grid.ids.ravel() if i})
        print(f"edges: filled={grid.filled} atlas={len(grid.glyphs)} used={''.join(used)}")

    if random_glyphs and args.style == 0:
        import numpy as np
        from glyph_edges import write_index

        index = {ch: i for i, ch in enumerate(pool)}
        ids = np.asarray([index[ch] for ch in chars], dtype=np.uint8).reshape(rows, cols)
        write_index(out.with_name("glyph-index.png"), ids)

    display_ramp = pool if random_glyphs else ramp
    tile_useful_flag = write_still_textures(out, cols, rows, rgbs, lums)
    metadata_js = ""
    if tile_useful_flag:
        metadata_js += "var tileUseful = true;\n"
    if glyph_set.index or ramp != glyph_set.ramp or random_glyphs:
        # ASCII keeps its historical generated file byte-identical. QML and
        # read_cells supply these same defaults when the metadata is absent.
        metadata_js = (
            f"var glyphSet = {glyph_set.index};\n"
            f"var fontFamily = {glyph_set.family!r};\n"
            f"var fontWeight = {glyph_set.weight!r};\n"
            f"var fontScale = {font_scale};\n"
            f"var levels = {len(display_ramp)};\n"
            f"var ramp = {display_ramp!r};\n"
        )
        if random_glyphs:
            metadata_js += (
                "var randomGlyphs = true;\n"
                f"var randomSeed = {seed_number(seed)};\n"
            )
    if any(not any(rgb) for rgb in rgbs):
        metadata_js += "var occupancyUseful = true;\n"
    if args.style == 3:
        metadata_js += (f"var lineBackground = {line_background!r};\n"
                        f"var lineEdge = {line_edge!r};\n")
        if args.line_art_glyphs and args.line_art_glyph_set:
            # Moved/overlay glyphs use the same family as the selected atlas.
            line_spec = get_glyph_set(args.line_art_glyph_set - 1)
            metadata_js += (
                f"var fontFamily = {line_spec.family!r};\n"
                f"var fontWeight = {line_spec.weight!r};\n"
                f"var fontScale = {line_spec.font_scale};\n"
            )
    out.write_text(
        "// generated by tools/glyph_cells.py\n"
        f"var cols = {cols};\nvar rows = {rows};\n"
        "var chars = " + repr("".join(chars)) + ";\n"
        "var colors = [" + ",".join(f'"{c}"' for c in colors) + "];\n"
        + style_js + metadata_js,
        encoding="utf-8",
    )
    print(f"{out}: {cols}x{rows} = {cols*rows} glyphs from {src_w}x{src_h}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
