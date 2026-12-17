#!/usr/bin/env python3
"""Measured glyph pools and deterministic per-cell random selection."""
from __future__ import annotations

import ctypes
import hashlib
from functools import lru_cache

from PIL import Image, ImageDraw, ImageFont

from glyph_sets import GlyphSet, GlyphSetError, RANDOM_POOLS

RANDOM_BANDS = 10
MAX_POOL_SIZE = 128
_MEASURE_CELL = 64


def _check_codepoints(spec: GlyphSet, pool: str) -> None:
    """FT_Get_Char_Index == 0 is the .notdef/tofu glyph, not a real character."""
    ft = ctypes.CDLL("libfreetype.so.6")
    ft.FT_Init_FreeType.argtypes = [ctypes.POINTER(ctypes.c_void_p)]
    ft.FT_New_Face.argtypes = [
        ctypes.c_void_p, ctypes.c_char_p, ctypes.c_long,
        ctypes.POINTER(ctypes.c_void_p),
    ]
    ft.FT_Get_Char_Index.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
    ft.FT_Get_Char_Index.restype = ctypes.c_uint
    ft.FT_Done_Face.argtypes = [ctypes.c_void_p]
    ft.FT_Done_FreeType.argtypes = [ctypes.c_void_p]
    library = ctypes.c_void_p()
    face = ctypes.c_void_p()
    if ft.FT_Init_FreeType(ctypes.byref(library)):
        raise GlyphSetError("FreeType initialization failed")
    try:
        if ft.FT_New_Face(library, spec.font.encode(), 0, ctypes.byref(face)):
            raise GlyphSetError(f"cannot open font {spec.font}")
        try:
            missing = [ch for ch in pool if not ft.FT_Get_Char_Index(face, ord(ch))]
        finally:
            ft.FT_Done_Face(face)
    finally:
        ft.FT_Done_FreeType(library)
    if missing:
        raise GlyphSetError(
            f"{spec.label}: font has no glyph for "
            + " ".join(f"U+{ord(ch):04X}" for ch in missing)
        )


def _coverage(ch: str, font: ImageFont.FreeTypeFont) -> float:
    cell = _MEASURE_CELL
    image = Image.new("L", (cell, cell), 0)
    if ch != " ":
        box = font.getbbox(ch, anchor="lm")
        x = cell / 2.0 - (box[0] + box[2]) / 2.0
        y = cell / 2.0 - (box[1] + box[3]) / 2.0
        ImageDraw.Draw(image).text((x, y), ch, font=font, fill=255, anchor="lm")
    return sum(image.tobytes()) / (255.0 * cell * cell)


@lru_cache(maxsize=16)
def measured_pool(spec: GlyphSet) -> tuple[str, tuple[float, ...]]:
    """Return unique, renderable glyphs in stable ink-coverage order.

    Codepoint order breaks coverage ties, including space at the low end. The
    same sorted string drives Python rasterization, atlas ids and the shader.
    """
    source = RANDOM_POOLS[spec.index]
    if len(source) != len(set(source)):
        raise GlyphSetError(f"{spec.label}: duplicate random-pool characters")
    if not 2 <= len(source) <= MAX_POOL_SIZE:
        raise GlyphSetError(f"{spec.label}: invalid random-pool size {len(source)}")
    _check_codepoints(spec, source)
    font = ImageFont.truetype(
        spec.font, max(4, round(_MEASURE_CELL * spec.font_scale)))
    measured = [(ch, _coverage(ch, font)) for ch in source]
    for ch, coverage in measured:
        if ch != " " and coverage <= 0.0:
            raise GlyphSetError(f"{spec.label}: empty glyph U+{ord(ch):04X}")
    measured.sort(key=lambda item: (item[1], ord(item[0])))
    return "".join(ch for ch, _ in measured), tuple(cov for _, cov in measured)


def get_random_pool(spec: GlyphSet) -> str:
    return measured_pool(spec)[0]


@lru_cache(maxsize=16)
def fitted_font_scale(spec: GlyphSet, pool: str) -> float:
    """Largest shared scale whose real ink boxes fit a 64 px cell with margin.

    The full ASCII pool contains taller glyphs than the original ten-character
    ramp. Fit the whole pool once so base.png, both atlases and the QML overlay
    use the same font size instead of clipping only the newly added characters.
    """
    cell = _MEASURE_CELL
    font_px = max(4, round(cell * spec.font_scale))
    while font_px > 4:
        font = ImageFont.truetype(spec.font, font_px)
        boxes = [font.getbbox(ch, anchor="lm") for ch in pool if ch != " "]
        if all(box[2] - box[0] <= cell - 2
               and box[3] - box[1] <= cell - 2 for box in boxes):
            break
        font_px -= 1
    return font_px / cell


def selection_seed(raw: bytes, spec: GlyphSet, cols: int, rows: int,
                   style: int, pool: str) -> bytes:
    """Image pixels plus all glyph-relevant settings; no clock or process salt."""
    digest = hashlib.sha256()
    digest.update(b"asciiwake-random-glyphs-v1\0")
    digest.update(raw)
    digest.update(f"\0{spec.index}:{cols}x{rows}:style{style}:{pool}".encode())
    return digest.digest()


def seed_number(seed: bytes) -> int:
    """An unsigned 32-bit seed serialisable to JS and normalized in QML."""
    return int.from_bytes(seed[:4], "little")


def band_bounds(level: int, pool_size: int) -> tuple[int, int]:
    """Ten equal-count bands over the coverage-sorted pool."""
    level = max(0, min(RANDOM_BANDS - 1, int(level)))
    start = level * pool_size // RANDOM_BANDS
    end = (level + 1) * pool_size // RANDOM_BANDS
    return start, max(start + 1, end)


def randomize_chars(chars: list[str], ramp: str, pool: str, seed: bytes) -> list[str]:
    """Keep each cell's luminance bucket, randomize only within that bucket.

    Hashing the cell index makes the result independent of iteration order and
    stable across processes. Adjacent equal-brightness cells can differ, while
    the coverage-sorted bands retain the photograph's brightness structure.
    """
    levels = {ch: i for i, ch in enumerate(ramp)}
    out: list[str] = []
    for i, ch in enumerate(chars):
        start, end = band_bounds(levels[ch], len(pool))
        value = hashlib.blake2s(
            seed + i.to_bytes(4, "little"), digest_size=8).digest()
        offset = int.from_bytes(value, "little") % (end - start)
        out.append(pool[start + offset])
    return out
