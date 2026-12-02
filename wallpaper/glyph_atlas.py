#!/usr/bin/env python3
"""Density-sorted glyph atlas for the video experiment.

Measures real ink of a monospace face and packs 64 levels into one PNG.
Level 0 is empty. Cell size matches a ~300-column wallpaper (about 8 px),
so nearest sampling still reads as a character instead of a subsampled blob.

  python3 glyph_atlas.py --out density-atlas.png
  python3 glyph_atlas.py --preview frame.png --preview-out /tmp/atlas-preview.png
"""
from __future__ import annotations

import argparse
import ctypes
import subprocess
import sys
from pathlib import Path

LEVELS = 64
CELL = 8
FONT = "/usr/share/fonts/TTF/DejaVuSansMono-Bold.ttf"
SKIP = {ord("_"), ord("`")}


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


def render_glyphs(font: str, px: int, cell: int) -> tuple[bytes, list[tuple[int, float]]]:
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
    glyphs: list[tuple[int, float, bytearray]] = []
    for cp in range(33, 127):
        if cp in SKIP:
            continue
        if ft.FT_Load_Char(face_p, cp, 4):  # FT_LOAD_RENDER
            continue
        slot = face.glyph.contents
        bm = slot.bitmap
        buf = bytearray(cell * cell)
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
        if cov > 0:
            glyphs.append((cp, cov, buf))
    ft.FT_Done_Face(face_p)
    ft.FT_Done_FreeType(lib)
    if not glyphs:
        raise SystemExit("no glyphs rendered")
    maxc = max(g[1] for g in glyphs)
    atlas = bytearray(LEVELS * cell * cell)
    chosen: list[tuple[int, float]] = [(32, 0.0)]
    for lv in range(1, LEVELS):
        target = maxc * lv / (LEVELS - 1)
        best = min(glyphs, key=lambda g: abs(g[1] - target))
        chosen.append((best[0], best[1]))
        off = lv * cell
        for y in range(cell):
            start = y * LEVELS * cell + off
            atlas[start : start + cell] = best[2][y * cell : (y + 1) * cell]
    return bytes(atlas), chosen


def write_png(path: Path, gray: bytes, width: int, height: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["magick", "-size", f"{width}x{height}", "-depth", "8", "gray:-",
         "-type", "TrueColor", "PNG24:" + str(path)],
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


def preview(frame: Path, atlas: bytes, out: Path, mode: str) -> None:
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
    idx = np.clip(np.rint(density * (LEVELS - 1)).astype(np.int32), 0, LEVELS - 1)
    sheet = np.frombuffer(atlas, dtype=np.uint8).reshape(CELL, LEVELS * CELL)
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
    ap.add_argument("--font", default=FONT)
    ap.add_argument("--px", type=int, default=7)
    ap.add_argument("--out", required=True)
    ap.add_argument("--preview", default="")
    ap.add_argument("--preview-out", default="")
    ap.add_argument("--mode", choices=("linear", "quantile"), default="linear")
    args = ap.parse_args()
    gray, chosen = render_glyphs(args.font, args.px, CELL)
    out = Path(args.out)
    write_png(out, gray, LEVELS * CELL, CELL)
    uniq = sorted({chr(cp) for cp, _ in chosen if cp != 32})
    print(f"{out}: {LEVELS * CELL}x{CELL} unique={len(uniq)} {''.join(uniq)}")
    if args.preview:
        preview(Path(args.preview), gray, Path(args.preview_out or "/tmp/atlas-preview.png"), args.mode)
    return 0


if __name__ == "__main__":
    sys.exit(main())
