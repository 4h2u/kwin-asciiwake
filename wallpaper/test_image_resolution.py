#!/usr/bin/env python3
"""A missing configured image must not silently fall back to an unrelated file."""
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from asciiwake_bridge import resolve_image

with tempfile.TemporaryDirectory() as tmp:
    missing = Path(tmp) / "not-a-real-aw-image.jpg"
    assert resolve_image(str(missing)) == str(missing)
    assert resolve_image("file://" + str(missing)) == str(missing)
    assert resolve_image("") == ""
print("Missing image paths stay missing instead of choosing another image OK")
