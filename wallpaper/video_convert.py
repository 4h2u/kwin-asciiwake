#!/usr/bin/env python3
"""Convert a video into a low-resolution animated colour loop.

The ASCII characters and their grid are fixed elsewhere; this file only
produces the per-cell colour source. No glyphs are rendered here.
"""
from __future__ import annotations

import argparse
import os
import select
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path


def run_group(cmd: list[str], timeout: float, **kwargs) -> subprocess.CompletedProcess:
    proc = subprocess.Popen(cmd, start_new_session=True, **kwargs)
    try:
        out, err = proc.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        proc.wait(timeout=2)
        raise
    return subprocess.CompletedProcess(cmd, proc.returncode, out, err)


def video_size(src: Path) -> tuple[int, int] | None:
    """Probe display size for aspect-correct auto rows."""
    ffprobe = shutil.which("ffprobe")
    if not ffprobe:
        return None
    try:
        done = run_group(
            [ffprobe, "-v", "error", "-select_streams", "v:0",
             "-show_entries", "stream=width,height", "-of", "csv=p=0:s=x", str(src)],
            20, capture_output=True, text=True)
        if done.returncode != 0:
            return None
        head = done.stdout.strip().splitlines()[0]
        w, h = (int(x) for x in head.split("x")[:2])
        if w > 0 and h > 0:
            return w, h
    except Exception:
        pass
    return None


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
    ap.add_argument("--line-art-effect", type=int, choices=(0, 1, 2), default=0,
                    help="line art: 0 Contour (DoG), 1 Sobel Lines, 2 AI Line-Art (full per-frame vkpaint)")
    ap.add_argument("--sobel-strength", type=float, default=1.2)
    ap.add_argument("--sobel-threshold", type=float, default=0.12)
    ap.add_argument("--line-art-glyphs", action=argparse.BooleanOptionalAction,
                    default=True, help="glyph-index line art; --no-line-art-glyphs writes coloured masks")
    ap.add_argument("--line-art-glyph-set", type=int, choices=tuple(range(6)), default=0,
                    help="shared topology atlas: 0 box, 1 ASCII, 2 Kanji, 3 Katakana, 4 Hiragana, 5 Blocks")
    ap.add_argument("--line-direct-out", default="")
    ap.add_argument("--line-background", default="#ffffff")
    ap.add_argument("--line-edge", default="#000000")
    args = ap.parse_args()

    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        print("ffmpeg missing", file=sys.stderr)
        return 2
    src = Path(args.video)
    if not src.is_file():
        print(f"video missing: {src}", file=sys.stderr)
        return 2
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    cols = max(8, args.cols)
    rows = args.rows
    size = video_size(src)
    if rows > 0:
        rows = max(4, rows)
        if size:
            cols = max(8, round(rows * size[0] / size[1]))
    elif size:
        if size[0] >= size[1]:
            rows = round(cols * size[1] / size[0])
        else:
            rows = cols
            cols = max(8, round(rows * size[0] / size[1]))
    else:
        rows = round(cols * 9 / 16)
    rows = max(18, min(400, rows))
    cols = min(800, cols)
    if cols * rows > 300 * 400:
        rows = max(18, (300 * 400) // cols)
    args.cols, args.rows = cols, rows
    vf = f"fps={max(1, args.fps)},scale={cols}:{rows}:flags=area"
    cmd = [ffmpeg, "-hide_banner", "-loglevel", "error", "-y"]
    if args.start > 0:
        cmd += ["-ss", f"{args.start:.3f}"]
    cmd += ["-i", str(src)]
    if args.duration > 0:
        cmd += ["-t", f"{args.duration:.3f}"]
    cmd += ["-vf", vf, "-c:v", "libwebp_anim", "-lossless", "0",
            "-q:v", str(max(1, min(100, args.quality))), "-loop", "0", str(out)]
    try:
        done = run_group(cmd, 180)
    except subprocess.TimeoutExpired:
        print("ffmpeg conversion timed out", file=sys.stderr)
        return 2
    if done.returncode != 0:
        print("ffmpeg conversion failed", file=sys.stderr)
        return done.returncode
    print(f"{out}: {args.cols}x{args.rows} @ {args.fps} fps")
    if args.line_art:
        direct = not args.line_art_glyphs
        if not direct and not args.line_index_out:
            print("--line-index-out missing", file=sys.stderr)
            return 2
        if direct and not args.line_direct_out:
            print("--line-direct-out missing", file=sys.stderr)
            return 2
        import numpy as np
        from PIL import Image
        from glyph_edges import (
            ai_line_mask, fast_line_ids, fast_line_ids_from_mask, line_art_mask,
            stabilize_ai_masks, vpaint_ai_lineart_available,
        )
        if args.line_art_effect == 2 and not vpaint_ai_lineart_available()[0]:
            print("AI Line-Art unavailable: vpaint binary or lineart-anime model not installed",
                  file=sys.stderr)
            return 2
        from glyph_sets import normalize_color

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
        direct_path = args.line_direct_out if direct else args.line_index_out
        direct_background = normalize_color(args.line_background, "#ffffff")
        direct_edge = normalize_color(args.line_edge, "#000000")
        direct_bg = tuple(int(direct_background[i:i + 2], 16) for i in (1, 3, 5))
        direct_ink = tuple(int(direct_edge[i:i + 2], 16) for i in (1, 3, 5))
        encoder = subprocess.Popen([
            ffmpeg, "-hide_banner", "-loglevel", "error", "-y",
            "-f", "rawvideo", "-pix_fmt", "rgb24" if direct else "gray",
            "-s", f"{aw}x{ah}" if direct else f"{cols}x{rows}",
            "-r", str(fps), "-i", "-", "-c:v", "libwebp_anim",
            "-lossless", "1", "-loop", "0", direct_path,
        ], stdin=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
        decoder = subprocess.Popen(
            decode, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            start_new_session=True)
        frame_size = aw * ah * 3
        frames = 0
        ai_frames: list[np.ndarray] = []
        ai_masks: list[np.ndarray] = []
        deadline = time.monotonic() + (600 if args.line_art_effect == 2 else 180)
        completed = False
        try:
            while True:
                if time.monotonic() > deadline:
                    raise TimeoutError("video decode timed out")
                ready, _, _ = select.select([decoder.stdout], [], [], 5)
                if not ready:
                    if decoder.poll() is not None:
                        break
                    continue
                raw = decoder.stdout.read(frame_size)
                if not raw:
                    break
                if len(raw) != frame_size:
                    raise RuntimeError("incomplete video frame")
                rgb = np.frombuffer(raw, dtype=np.uint8).reshape(ah, aw, 3)
                if args.line_art_effect == 2:
                    # Full per-frame AI Line-Art -> Ink Sketch -> Contrast max.
                    # Glyph-index mode runs at 2x (the exact working grid of
                    # fast_line_ids), cutting per-frame GPU time nearly in half.
                    work_rgb = rgb if direct else np.asarray(
                        Image.fromarray(rgb, "RGB").resize((cols * 2, rows * 2), Image.Resampling.BOX))
                    ai_masks.append(ai_line_mask(work_rgb))
                    if not direct:
                        ai_frames.append(rgb.copy())
                    frames += 1
                    if frames % 10 == 0:
                        print(f"AI Line-Art: processed {frames} frames...", flush=True)
                    continue
                elif direct:
                    mask = line_art_mask(
                        rgb, args.edge_threshold, args.line_art_effect,
                        args.sobel_strength, args.sobel_threshold)
                    pixels = np.empty((ah, aw, 3), dtype=np.uint8)
                    pixels[:] = direct_bg
                    pixels[mask] = direct_ink
                    encoder.stdin.write(pixels.tobytes())
                else:
                    ids = fast_line_ids(
                        rgb, cols, rows, threshold=args.edge_threshold,
                        line_art_effect=args.line_art_effect,
                        sobel_strength=args.sobel_strength,
                        sobel_threshold=args.sobel_threshold,
                        line_art_glyph_set=args.line_art_glyph_set)
                    encoder.stdin.write(ids.tobytes())
                frames += 1
            if args.line_art_effect == 2 and ai_masks:
                stable = stabilize_ai_masks(ai_masks)
                for idx, mask in enumerate(stable):
                    if direct:
                        pixels = np.empty((ah, aw, 3), dtype=np.uint8)
                        pixels[:] = direct_bg
                        pixels[mask] = direct_ink
                        encoder.stdin.write(pixels.tobytes())
                    else:
                        ids = fast_line_ids_from_mask(
                            ai_frames[idx], mask, cols, rows,
                            line_art_glyph_set=args.line_art_glyph_set)
                        encoder.stdin.write(ids.tobytes())
            completed = True
        except TimeoutError:
            print("video decode timed out", file=sys.stderr)
            return 2
        finally:
            if decoder.poll() is None:
                try:
                    os.killpg(decoder.pid, signal.SIGKILL)
                except ProcessLookupError:
                    decoder.kill()
            # Only abort the encoder on a failure. On success it must receive
            # EOF on stdin and finish writing the animated WebP; killing it
            # here makes line-art video conversion fail with exit status -9.
            if not completed and encoder.poll() is None:
                try:
                    os.killpg(encoder.pid, signal.SIGKILL)
                except ProcessLookupError:
                    encoder.kill()
            decoder.stdout.close()
            if encoder.stdin:
                encoder.stdin.close()
        decode_error = decoder.stderr.read().decode(errors="replace")
        encode_error = encoder.stderr.read().decode(errors="replace")
        decoder.wait()
        encode_status = encoder.wait()
        if not frames or encode_status != 0:
            print(f"line-art video failed: {decode_error or encode_error}", file=sys.stderr)
            return 2
        print(f"{direct_path}: {frames} {'direct line-mask' if direct else 'monochrome edge-index'} frames")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
