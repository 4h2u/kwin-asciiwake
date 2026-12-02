#!/usr/bin/env python3
"""Convert a video into a low-resolution animated colour loop.

The ASCII characters and their grid are fixed elsewhere; this file only
produces the per-cell colour source. No glyphs are rendered here.
"""
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("video")
    ap.add_argument("--out", required=True)
    ap.add_argument("--cols", type=int, default=300)
    ap.add_argument("--rows", type=int, default=169)
    ap.add_argument("--fps", type=int, default=15)
    ap.add_argument("--start", type=float, default=0.0)
    ap.add_argument("--duration", type=float, default=0.0,
                    help="0 = whole video")
    ap.add_argument("--quality", type=int, default=55)
    args = ap.parse_args()

    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        print("ffmpeg fehlt", file=sys.stderr)
        return 2
    src = Path(args.video)
    if not src.is_file():
        print(f"Video fehlt: {src}", file=sys.stderr)
        return 2
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    vf = f"fps={max(1, args.fps)},scale={max(8, args.cols)}:{max(8, args.rows)}:flags=area"
    cmd = [ffmpeg, "-hide_banner", "-loglevel", "error", "-y"]
    if args.start > 0:
        cmd += ["-ss", f"{args.start:.3f}"]
    cmd += ["-i", str(src)]
    if args.duration > 0:
        cmd += ["-t", f"{args.duration:.3f}"]
    cmd += ["-vf", vf, "-c:v", "libwebp_anim", "-lossless", "0",
            "-q:v", str(max(1, min(100, args.quality))), "-loop", "0", str(out)]
    done = subprocess.run(cmd)
    if done.returncode != 0:
        print("ffmpeg-Konvertierung fehlgeschlagen", file=sys.stderr)
        return done.returncode
    print(f"{out}: {args.cols}x{args.rows} @ {args.fps} fps")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
