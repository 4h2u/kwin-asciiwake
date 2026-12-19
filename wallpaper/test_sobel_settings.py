#!/usr/bin/env python3
"""Isolated Sobel settings defaults and float-parser regression tests."""
from __future__ import annotations

import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from asciiwake_settings import DEFAULTS, read_config


def main() -> int:
    assert DEFAULTS["LineArtEffect"] == 0
    assert DEFAULTS["SobelStrength"] == 1.2
    assert DEFAULTS["SobelThreshold"] == 0.12
    assert DEFAULTS["LineArtGlyphs"] is True
    assert DEFAULTS["LineArtGlyphSet"] == 0
    assert DEFAULTS["FluidStrength"] == 1.0
    assert DEFAULTS["WaveStrength"] == 1.0
    assert DEFAULTS["ScrambleSpeed"] == 1.0
    assert DEFAULTS["GlitchStrength"] == 1.0
    with tempfile.TemporaryDirectory() as tmp:
        config = Path(tmp) / "appletsrc"
        config.write_text(
            "[Containments][1][Wallpaper][org.fj.asciiwake][General]\n"
            "LineArtEffect=1\nSobelStrength=3.3\nSobelThreshold=0.26\n"
            "EdgeThreshold=7\nLineArtGlyphs=false\nLineArtGlyphSet=2\nFluidStrength=2.25\n"
            "WaveStrength=1.8\nScrambleSpeed=2.0\nGlitchStrength=1.5\n", encoding="utf-8")
        saved = read_config(config)
        assert saved["LineArtEffect"] == 1
        assert saved["SobelStrength"] == 3.3
        assert saved["SobelThreshold"] == 0.26
        assert saved["EdgeThreshold"] == 7
        assert saved["LineArtGlyphs"] is False
        assert saved["LineArtGlyphSet"] == 2
        assert saved["FluidStrength"] == 2.25
        assert saved["WaveStrength"] == 1.8
        assert saved["ScrambleSpeed"] == 2.0
        assert saved["GlitchStrength"] == 1.5

    print("Sobel settings defaults and float parsing OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
