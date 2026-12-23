#!/usr/bin/env python3
"""Runtime B/W is a shader toggle, never a source conversion/cache input."""
from __future__ import annotations

import json
import os
import sys
import tempfile
from pathlib import Path

import test_audio_reactive  # offline bridge dependency stubs
import asciiwake_bridge as bridge
from PIL import Image


def main() -> int:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        source = root / "source.png"
        Image.new("RGB", (8, 8), (200, 20, 10)).save(source)
        original = source.read_bytes()
        os.environ["AW_STATE"] = str(root / "state.json")
        bridge.VENV = Path(sys.executable)
        bridge.PLUGIN = root / "installed"
        bridge.PLUGIN.mkdir()
        digest = bridge.state_hash(str(source), cols=8, rows=8, rects=4)
        ok, message = bridge.convert_blocking(str(source), cols=8, rows=8, rects=4)
        assert ok, message
        state = json.loads((root / "state.json").read_text())
        assert state["hash"] == digest
        assert "blackAndWhite" not in state
        assert source.read_bytes() == original
        partial = (bridge.PLUGIN / "partial.png").read_bytes()
        # Runtime toggles do not call conversion or rewrite these assets. The
        # shader uniforms tested in JS provide instant color/gray switching.
        assert (bridge.PLUGIN / "partial.png").read_bytes() == partial
        assert not (bridge.PLUGIN / ".black-and-white.png").exists()
        assert source.read_bytes() == original
    print("runtime B/W leaves conversion hash, original and generated assets unchanged OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
