#!/usr/bin/env python3
"""Source-first B/W conversion, partial compositing and reversible cache."""
from __future__ import annotations

import json
import os
import sys
import tempfile
from pathlib import Path

import test_audio_reactive  # offline bridge dependency stubs
import asciiwake_bridge as bridge
from grade import black_and_white_file
from PIL import Image


def main() -> int:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        source = root / "source.png"
        Image.new("RGB", (8, 8), (200, 20, 10)).save(source)
        original = source.read_bytes()
        converted = root / "converted.png"
        black_and_white_file(source, converted)
        assert source.read_bytes() == original
        pixel = Image.open(converted).convert("RGB").getpixel((0, 0))
        expected = round((200 * 2.0 + 20 * .3 + 10 * .11) / 2.41)
        assert pixel == (expected, expected, expected)

        os.environ["AW_STATE"] = str(root / "state.json")
        bridge.VENV = Path(sys.executable)
        plain_hash = bridge.state_hash(str(source), black_and_white=False)
        bw_hash = bridge.state_hash(str(source), black_and_white=True)
        assert plain_hash != bw_hash

        def convert(name: str, enabled: bool):
            plugin = root / name
            plugin.mkdir()
            bridge.PLUGIN = plugin
            ok, message = bridge.convert_blocking(
                str(source), cols=8, rows=8, rects=4, black_and_white=enabled)
            assert ok, message
            state = json.loads((root / "state.json").read_text())
            assert state["blackAndWhite"] is enabled
            return (plugin / "partial.png").read_bytes(), state["hash"]

        bw_png, on_hash = convert("bw", True)
        off_png, off_hash = convert("off", False)
        restored_png, restored_hash = convert("restored", False)
        assert bw_png != off_png
        assert off_png == restored_png, "toggle off must restore original-source assets"
        assert on_hash != off_hash and off_hash == restored_hash
        assert source.read_bytes() == original
        gray = Image.open(root / "bw/partial.png").convert("RGB")
        assert all(r == g == b for r, g, b in gray.getdata())
    print("source-first B/W, partial grayscale, cache and original restoration OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
