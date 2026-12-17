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
    ap.add_argument("--line-art", action="store_true")
    ap.add_argument("--line-index-out", default="")
    ap.add_argument("--edge-threshold", type=int, default=3)
    ap.add_argument("--edge-colors", type=int, default=8)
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
    if args.line_art:
        if not args.line_index_out:
            print("--line-index-out fehlt", file=sys.stderr)
            return 2
        import numpy as np
        from glyph_edges import convert_array

        cols, rows = max(8, args.cols), max(8, args.rows)
        fps = max(1, min(30, args.fps))
        aw, ah = cols * 4, rows * 4
        decode = [ffmpeg, "-hide_banner", "-loglevel", "error"]
        if args.start > 0:
            decode += ["-ss", f"{args.start:.3f}"]
        decode += ["-i", str(src)]
        if args.duration > 0:
            decode += ["-t", f"{args.duration:.3f}"]
        decode += ["-vf", f"fps={fps},scale={aw}:{ah}:flags=area",
                   "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
        encoder = subprocess.Popen([
            ffmpeg, "-hide_banner", "-loglevel", "error", "-y",
            "-f", "rawvideo", "-pix_fmt", "gray", "-s", f"{cols}x{rows}",
            "-r", str(fps), "-i", "-", "-c:v", "libwebp_anim",
            "-lossless", "1", "-loop", "0", str(args.line_index_out),
        ], stdin=subprocess.PIPE, stderr=subprocess.PIPE)
        decoder = subprocess.Popen(decode, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        frame_size = aw * ah * 3
        frames = 0
        try:
            while True:
                raw = decoder.stdout.read(frame_size)
                if not raw:
                    break
                if len(raw) != frame_size:
                    raise RuntimeError("unvollstaendiger Video-Frame")
                rgb = np.frombuffer(raw, dtype=np.uint8).reshape(ah, aw, 3)
                grid = convert_array(rgb, cols, rows, colors=args.edge_colors,
                                     threshold=args.edge_threshold, line_art=True)
                encoder.stdin.write(grid.ids.tobytes())
                frames += 1
        finally:
            decoder.stdout.close()
            if encoder.stdin:
                encoder.stdin.close()
        decode_error = decoder.stderr.read().decode(errors="replace")
        encode_error = encoder.stderr.read().decode(errors="replace")
        decoder.wait()
        encode_status = encoder.wait()
        if not frames or encode_status != 0:
            print(f"Line-art Video fehlgeschlagen: {decode_error or encode_error}", file=sys.stderr)
            return 2
        print(f"{args.line_index_out}: {frames} monochrome edge-index frames")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
