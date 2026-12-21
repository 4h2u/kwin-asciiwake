#!/usr/bin/env python3
"""Regression: line-art video conversion must let the encoder finish."""
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
FFMPEG = shutil.which("ffmpeg")
assert FFMPEG, "ffmpeg is required for line-art video"

with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)
    gif = tmp / "source.gif"
    subprocess.run([
        FFMPEG, "-hide_banner", "-loglevel", "error", "-y",
        "-f", "lavfi", "-i", "testsrc=size=64x64:rate=5:duration=0.8",
        str(gif),
    ], check=True)
    loop = tmp / "loop.webp"
    index = tmp / "index.webp"
    result = subprocess.run([
        sys.executable, str(ROOT / "video_convert.py"), str(gif),
        "--out", str(loop), "--cols", "32", "--rows", "32",
        "--fps", "5", "--duration", "1", "--line-art",
        "--line-art-effect", "1", "--sobel-strength", "1.2",
        "--sobel-threshold", "0.12", "--line-art-glyphs",
        "--line-index-out", str(index), "--line-art-glyph-set", "0",
    ], capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    assert loop.is_file() and loop.stat().st_size > 0
    assert index.is_file() and index.stat().st_size > 0
print("Line-art GIF/video conversion completes with an intact encoder OK")
