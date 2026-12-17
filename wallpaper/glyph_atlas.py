#!/usr/bin/env python3
"""Brightness-ramp atlas for the still and video shaders.

Same characters as the static wallpaper (` .:-=+*#%@`), drawn at cell size
so a 16 px cell reads as a letter instead of a dilated blob.

  python3 glyph_atlas.py --out density-atlas.png
"""
from __future__ import annotations

import argparse
import ctypes
import subprocess
import sys
from pathlib import Path

from glyph_sets import GlyphSetError, get_glyph_set

RAMP = " .:-=+*#%@"
LEVELS = len(RAMP)
CELL = 32
FONT = "/usr/share/fonts/TTF/DejaVuSansMono-Bold.ttf"
LEGACY_PNG_DATE = "2026-12-02T13:31:37+00:00"


class Bitmap(ctypes.Structure):
    _fields_ = [
        ("rows", ctypes.c_uint),
        ("width", ctypes.c_uint),
        ("pitch", ctypes.c_int),
        ("buffer", ctypes.POINTER(ctypes.c_ubyte)),
        ("num_grays", ctypes.c_ushort),
        ("pixel_mode", ctypes.c_ubyte),
        ("palette_mode", ctypes.c_ubyte),
        ("palette", ctypes.c_void_p),
    ]


class GlyphMetrics(ctypes.Structure):
    _fields_ = [
        ("width", ctypes.c_long),
        ("height", ctypes.c_long),
        ("horiBearingX", ctypes.c_long),
        ("horiBearingY", ctypes.c_long),
        ("horiAdvance", ctypes.c_long),
        ("vertBearingX", ctypes.c_long),
        ("vertBearingY", ctypes.c_long),
        ("vertAdvance", ctypes.c_long),
    ]


class GlyphSlot(ctypes.Structure):
    _fields_ = [
        ("library", ctypes.c_void_p),
        ("face", ctypes.c_void_p),
        ("next", ctypes.c_void_p),
        ("glyph_index", ctypes.c_uint),
        ("generic_data", ctypes.c_void_p),
        ("generic_finalizer", ctypes.c_void_p),
        ("metrics", GlyphMetrics),
        ("linearHoriAdvance", ctypes.c_long),
        ("linearVertAdvance", ctypes.c_long),
        ("advance_x", ctypes.c_long),
        ("advance_y", ctypes.c_long),
        ("format", ctypes.c_int),
        ("bitmap", Bitmap),
        ("bitmap_left", ctypes.c_int),
        ("bitmap_top", ctypes.c_int),
    ]


class Face(ctypes.Structure):
    _fields_ = [
        ("num_faces", ctypes.c_long),
        ("face_index", ctypes.c_long),
        ("face_flags", ctypes.c_long),
        ("style_flags", ctypes.c_long),
        ("num_glyphs", ctypes.c_long),
        ("family_name", ctypes.c_char_p),
        ("style_name", ctypes.c_char_p),
        ("num_fixed_sizes", ctypes.c_int),
        ("available_sizes", ctypes.c_void_p),
        ("num_charmaps", ctypes.c_int),
        ("charmaps", ctypes.c_void_p),
        ("generic_data", ctypes.c_void_p),
        ("generic_finalizer", ctypes.c_void_p),
        ("bbox_xMin", ctypes.c_long),
        ("bbox_yMin", ctypes.c_long),
        ("bbox_xMax", ctypes.c_long),
        ("bbox_yMax", ctypes.c_long),
        ("units_per_EM", ctypes.c_ushort),
        ("ascender", ctypes.c_short),
        ("descender", ctypes.c_short),
        ("height", ctypes.c_short),
        ("max_advance_width", ctypes.c_short),
        ("max_advance_height", ctypes.c_short),
        ("underline_position", ctypes.c_short),
        ("underline_thickness", ctypes.c_short),
        ("glyph", ctypes.POINTER(GlyphSlot)),
        ("size", ctypes.c_void_p),
        ("charmap", ctypes.c_void_p),
    ]


def _ft():
    lib = ctypes.CDLL("libfreetype.so.6")
    lib.FT_Init_FreeType.argtypes = [ctypes.POINTER(ctypes.c_void_p)]
    lib.FT_New_Face.argtypes = [
        ctypes.c_void_p, ctypes.c_char_p, ctypes.c_long, ctypes.POINTER(ctypes.c_void_p)
    ]
    lib.FT_Set_Pixel_Sizes.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_uint]
    lib.FT_Load_Char.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int]
    lib.FT_Done_Face.argtypes = [ctypes.c_void_p]
    lib.FT_Done_FreeType.argtypes = [ctypes.c_void_p]
    return lib


def render_glyphs(font: str, px: int, cell: int,
                  ramp: str = RAMP) -> tuple[bytes, list[tuple[int, float]]]:
    """Gray atlas (levels * cell) by cell, plus the codepoint chosen per level."""
    ft = _ft()
    lib = ctypes.c_void_p()
    face_p = ctypes.c_void_p()
    if ft.FT_Init_FreeType(ctypes.byref(lib)):
        raise SystemExit("FT_Init_FreeType failed")
    if ft.FT_New_Face(lib, font.encode(), 0, ctypes.byref(face_p)):
        raise SystemExit(f"cannot open font {font}")
    if ft.FT_Set_Pixel_Sizes(face_p, 0, px):
        raise SystemExit("FT_Set_Pixel_Sizes failed")
    face = ctypes.cast(face_p, ctypes.POINTER(Face)).contents
    levels = len(ramp)
    atlas = bytearray(levels * CELL * CELL)
    chosen: list[tuple[int, float]] = []
    for lv, ch in enumerate(ramp):
        cp = ord(ch)
        buf = bytearray(cell * cell)
        if ch != " " and not ft.FT_Load_Char(face_p, cp, 4):
            slot = face.glyph.contents
            bm = slot.bitmap
            if bm.buffer and bm.width and bm.rows:
                ox = (cell - int(bm.width)) // 2
                oy = (cell - int(bm.rows)) // 2
                pitch = bm.pitch
                for y in range(bm.rows):
                    row = oy + y
                    if row < 0 or row >= cell:
                        continue
                    src = y * abs(pitch)
                    for x in range(bm.width):
                        col = ox + x
                        if 0 <= col < cell:
                            buf[row * cell + col] = bm.buffer[src + x]
        cov = sum(buf) / (255.0 * cell * cell)
        chosen.append((cp, cov))
        off = lv * cell
        for y in range(cell):
            start = y * levels * cell + off
            atlas[start : start + cell] = buf[y * cell : (y + 1) * cell]
    ft.FT_Done_Face(face_p)
    ft.FT_Done_FreeType(lib)
    return bytes(atlas), chosen


def write_png(path: Path, gray: bytes, width: int, height: int,
              legacy_dates: bool = False) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    # ImageMagick otherwise writes the wall clock into three tEXt chunks.
    # Preserve the committed ASCII atlas exactly; new sets omit those chunks.
    metadata = (
        ["-set", "date:create", LEGACY_PNG_DATE,
         "-set", "date:modify", LEGACY_PNG_DATE,
         "-set", "date:timestamp", LEGACY_PNG_DATE]
        if legacy_dates else
        ["+set", "date:create", "+set", "date:modify", "+set", "date:timestamp"]
    )
    subprocess.run(
        ["magick", "-size", f"{width}x{height}", "-depth", "8", "gray:-",
         "-type", "TrueColor", *metadata, "PNG24:" + str(path)],
        input=gray, check=True,
    )


def load_rgb(path: Path) -> tuple[int, int, bytes]:
    ident = subprocess.run(
        ["magick", "identify", "-format", "%w %h", str(path)],
        check=True, capture_output=True, text=True,
    ).stdout.split()
    w, h = int(ident[0]), int(ident[1])
    raw = subprocess.run(
        ["magick", str(path), "-depth", "8", "rgb:-"],
        check=True, capture_output=True,
    ).stdout
    if len(raw) != w * h * 3:
        raise SystemExit(f"rgb size {len(raw)} != {w * h * 3}")
    return w, h, raw


def preview(frame: Path, atlas: bytes, out: Path, mode: str,
            levels: int = LEVELS) -> None:
    import numpy as np

    fw, fh, raw = load_rgb(frame)
    rgb = np.frombuffer(raw, dtype=np.uint8).reshape(fh, fw, 3)
    luma = (0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]) / 255.0
    if mode == "quantile":
        order = np.argsort(luma, axis=None)
        rank = np.empty(luma.size, dtype=np.float32)
        rank[order] = np.linspace(0, 1, luma.size, dtype=np.float32)
        density = rank.reshape(luma.shape)
    else:
        density = np.clip(luma, 0, 1) ** 0.8
    idx = np.clip(np.rint(density * (levels - 1)).astype(np.int32), 0, levels - 1)
    sheet = np.frombuffer(atlas, dtype=np.uint8).reshape(CELL, levels * CELL)
    image = np.zeros((fh * CELL, fw * CELL, 3), dtype=np.uint8)
    for y in range(fh):
        for x in range(fw):
            g = int(idx[y, x])
            ink = sheet[:, g * CELL : (g + 1) * CELL].astype(np.float32) / 255.0
            color = rgb[y, x].astype(np.float32)
            image[y * CELL : (y + 1) * CELL, x * CELL : (x + 1) * CELL] = (
                ink[:, :, None] * color[None, None, :]
            ).astype(np.uint8)
    out.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["magick", "-size", f"{fw * CELL}x{fh * CELL}", "-depth", "8", "rgb:-", str(out)],
        input=image.tobytes(), check=True,
    )
    print(f"{out}: {fw}x{fh} cells, {len(set(idx.ravel().tolist()))} levels, mode={mode}")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--glyph-set", type=int, default=0,
                    help="0 ASCII, 1 Kanji, 2 Katakana, 3 Hiragana, 4 Blocks")
    ap.add_argument("--font", default=None)
    ap.add_argument("--ramp", default=None,
                    help="custom brightness ramp (overrides the selected set)")
    ap.add_argument("--random-glyphs", action="store_true",
                    help="use the full coverage-sorted pool instead of the fixed ramp")
    ap.add_argument("--px", type=int, default=None)
    ap.add_argument("--out", required=True)
    ap.add_argument("--preview", default="")
    ap.add_argument("--preview-out", default="")
    ap.add_argument("--mode", choices=("linear", "quantile"), default="linear")
    ap.add_argument("--style", choices=("shaded", "edges"), default="shaded",
                    help="shaded is the luma ramp; edges writes the edge-glyph atlas")
    args = ap.parse_args()
    if args.style == "edges":
        from glyph_edges import rasterize, write_atlas, atlas_image

        glyphs, bitmaps = rasterize()
        out = Path(args.out)
        write_atlas(out, atlas_image(bitmaps))
        print(f"{out}: {bitmaps.shape[2] * len(glyphs)}x{bitmaps.shape[1]} glyphs={''.join(glyphs)}")
        return 0
    try:
        glyph_set = get_glyph_set(args.glyph_set)
    except GlyphSetError as exc:
        ap.error(str(exc))
    if args.random_glyphs:
        from glyph_random import fitted_font_scale, get_random_pool

        ramp = get_random_pool(glyph_set) if args.ramp is None else args.ramp
    else:
        ramp = glyph_set.ramp if args.ramp is None else args.ramp
    if not ramp:
        ap.error("glyph ramp must not be empty")
    font = glyph_set.font if args.font is None else args.font
    if args.px is None and args.random_glyphs:
        px = round(CELL * fitted_font_scale(glyph_set, ramp))
    else:
        px = glyph_set.atlas_px if args.px is None else args.px
    gray, chosen = render_glyphs(font, px, CELL, ramp)
    out = Path(args.out)
    legacy_default = (
        glyph_set.index == 0 and args.font is None and args.ramp is None
        and not args.random_glyphs
        and px == 34
    )
    write_png(out, gray, len(ramp) * CELL, CELL, legacy_default)
    uniq = sorted({chr(cp) for cp, _ in chosen if cp != 32})
    print(f"{out}: {len(ramp) * CELL}x{CELL} levels={len(ramp)} unique={len(uniq)} {''.join(uniq)}")
    if args.preview:
        preview(Path(args.preview), gray, Path(args.preview_out or "/tmp/atlas-preview.png"),
                args.mode, len(ramp))
    return 0


if __name__ == "__main__":
    sys.exit(main())
