#!/usr/bin/env python3
"""Curated, deterministic brightness ramps shared by all glyph converters."""
from __future__ import annotations

from dataclasses import dataclass, replace
from pathlib import Path
import subprocess


ASCII_FONT = "/usr/share/fonts/TTF/DejaVuSansMono-Bold.ttf"
CJK_FONT = "/usr/share/fonts/noto-cjk/NotoSansCJK-Bold.ttc"


class GlyphSetError(ValueError):
    """A selected glyph set cannot be rendered with the installed fonts."""


@dataclass(frozen=True)
class GlyphSet:
    index: int
    label: str
    ramp: str
    font: str
    family: str
    weight: str = "bold"
    font_scale: float = 1.2
    atlas_px: int = 34
    full_width: bool = False

    @property
    def levels(self) -> int:
        return len(self.ramp)


# Non-ASCII ramps are ordered by measured ink coverage, not Unicode order.
# Every set has ten levels; the ASCII entry must remain byte-for-byte stable.
GLYPH_SETS = (
    GlyphSet(0, "ASCII ramp", " .:-=+*#%@", ASCII_FONT, "DejaVu Sans Mono"),
    GlyphSet(1, "Kanji", " 一二三口日林田森龍", CJK_FONT,
             "Noto Sans CJK JP", font_scale=0.9, atlas_px=30, full_width=True),
    GlyphSet(2, "Katakana", " ・ーイナメサカタモ", CJK_FONT,
             "Noto Sans CJK JP", font_scale=0.9, atlas_px=30, full_width=True),
    GlyphSet(3, "Hiragana", " ・ーりさたかなまあ", CJK_FONT,
             "Noto Sans CJK JP", font_scale=0.9, atlas_px=30, full_width=True),
    GlyphSet(4, "Blocks", " .▁▂▃▄▅▆▇█", ASCII_FONT, "DejaVu Sans Mono",
             font_scale=0.8, atlas_px=26),
)


def clamp_glyph_set(value) -> int:
    try:
        index = int(value)
    except (TypeError, ValueError):
        return 0
    return index if 0 <= index < len(GLYPH_SETS) else 0


def _resolve_font(spec: GlyphSet) -> str:
    if Path(spec.font).is_file():
        return spec.font
    try:
        done = subprocess.run(
            ["fc-match", "-f", "%{file}\\n%{family}", f"{spec.family}:style=Bold"],
            check=True, capture_output=True, text=True, timeout=5,
        )
        lines = done.stdout.splitlines()
        candidate = lines[0].strip() if lines else ""
        families = lines[1].lower().split(",") if len(lines) > 1 else []
        if (candidate and Path(candidate).is_file()
                and spec.family.lower() in families):
            return candidate
    except (OSError, subprocess.SubprocessError):
        pass
    package = "noto-fonts-cjk" if spec.full_width else "DejaVu Sans Mono"
    raise GlyphSetError(
        f"{spec.label}: font missing ({spec.font}); install {package} "
        "or choose ASCII ramp"
    )


def get_glyph_set(value=0) -> GlyphSet:
    """Clamp the index and resolve a real font file, or raise a clear error."""
    spec = GLYPH_SETS[clamp_glyph_set(value)]
    return replace(spec, font=_resolve_font(spec))
