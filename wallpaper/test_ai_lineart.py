#!/usr/bin/env python3
"""Regression tests for LineArtEffect=2 (full per-frame AI Line-Art via vpaint).

Uses a fake vpaint executable and fake model directory so base tests never
require the user's installed vpaint binary or lineart-anime weights.
"""
from __future__ import annotations

import json
import os
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import glyph_edges as ge


def _make_fake_vpaint(td: Path, log_path: Path) -> tuple[Path, Path]:
    ai_dir = td / "ai"
    (ai_dir / "models" / "lineart-anime").mkdir(parents=True)
    script = td / "fake-vpaint"
    script.write_text(f"""#!{sys.executable}
import json, sys
from pathlib import Path
from PIL import Image

args = sys.argv[1:]
inp = Path(args[args.index("--input") + 1])
out = Path(args[args.index("--output") + 1])
recipe_path = Path(args[args.index("--recipe") + 1])
recipe = json.loads(recipe_path.read_text(encoding="utf-8"))
with open({str(log_path)!r}, "a", encoding="utf-8") as fh:
    fh.write(json.dumps(recipe) + "\\n")
im = Image.open(inp).convert("L")
# Produce deterministic dark line in the center on white background
arr = im.load()
w, h = im.size
res = Image.new("L", (w, h), 255)
r = res.load()
for y in range(h // 3, 2 * h // 3):
    r[w // 2, y] = 0
res.save(out)
""", encoding="utf-8")
    script.chmod(script.stat().st_mode | stat.S_IXUSR)
    return script, ai_dir


def test_clamp_and_qml_video_key_markers() -> None:
    assert ge.clamp_line_art_effect(0) == 0
    assert ge.clamp_line_art_effect(1) == 1
    assert ge.clamp_line_art_effect(2) == 2
    assert ge.clamp_line_art_effect(3) == 0
    ui = HERE / "org.fj.asciiwake/contents/ui"
    for name in ("settings.qml", "config.qml", "main.qml"):
        text = (ui / name).read_text(encoding="utf-8")
        assert "|ai-lineart:v1" in text, f"{name} missing |ai-lineart:v1 video key marker"


def test_image_cache_stamps_include_ai_marker() -> None:
    stamp_sobel = ge.index_stamp(3, 17, 3, 8, 0, False,
                                 "#ffffff", "#000000", 1, 1.2, 0.12, True, 0)
    stamp_ai = ge.index_stamp(3, 17, 3, 8, 0, False,
                              "#ffffff", "#000000", 2, 1.2, 0.12, True, 0)
    stamp_contour = ge.index_stamp(3, 17, 3, 8, 0, False,
                                   "#ffffff", "#000000", 0, 1.2, 0.12, True, 0)
    assert ":ai-lineart:v1" in stamp_ai
    assert stamp_ai != stamp_sobel and stamp_ai != stamp_contour
    # The bridge's static-image state hash must also distinguish AI from 0/1.
    import asciiwake_bridge as bridge
    src = str(HERE / "org.fj.asciiwake/contents/ui/ascii.png")
    hashes = {
        effect: bridge.state_hash(src, style=3, line_art_effect=effect)
        for effect in (0, 1, 2)
    }
    assert len(set(hashes.values())) == 3, hashes


def test_recipe_cache_and_explicit_missing_error() -> None:
    rgb = np.full((32, 48, 3), 200, dtype=np.uint8)
    with tempfile.TemporaryDirectory() as td_str:
        td = Path(td_str)
        log = td / "calls.jsonl"
        fake_bin, ai_dir = _make_fake_vpaint(td, log)
        cache_dir = td / "cache"
        old_env = {k: os.environ.get(k) for k in ("AW_VPAINT_BIN", "VPAINT_AI_DIR", "AW_AI_CACHE_DIR")}
        try:
            os.environ["AW_VPAINT_BIN"] = str(fake_bin)
            os.environ["VPAINT_AI_DIR"] = str(ai_dir)
            os.environ["AW_AI_CACHE_DIR"] = str(cache_dir)

            # First call invokes fake vpaint and verifies exact recipe chain/order
            m1 = ge.ai_line_mask(rgb)
            assert m1.shape == (32, 48) and m1.dtype == bool and m1.any()
            calls = [json.loads(line) for line in log.read_text(encoding="utf-8").splitlines()]
            assert len(calls) == 1
            assert calls[0] == {
                "version": 1,
                "effects": [
                    {"ai": {"effect": "lineart"}},
                    {"ink_sketch": {"strength": 1.0}},
                    {"brightness_contrast": {"brightness": 0.0, "contrast": 1.0}},
                ],
            }

            # Second call hits content cache without spawning fake vpaint
            m2 = ge.ai_line_mask(rgb)
            assert np.array_equal(m1, m2)
            assert len(log.read_text(encoding="utf-8").splitlines()) == 1

            # Missing binary/model raises RuntimeError (no silent Sobel fallback)
            os.environ["AW_VPAINT_BIN"] = str(td / "missing-vpaint")
            os.environ["VPAINT_AI_DIR"] = str(td / "missing-ai")
            try:
                ge.ai_line_mask(rgb)
                raise AssertionError("expected RuntimeError when vpaint/model missing")
            except RuntimeError as exc:
                assert "AI Line-Art unavailable" in str(exc)
        finally:
            for k, v in old_env.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v


def test_stabilize_ai_masks_majority() -> None:
    a = np.zeros((4, 4), dtype=bool); a[1, 1] = True
    b = np.zeros((4, 4), dtype=bool); b[1, 1] = True; b[2, 2] = True  # 1-frame flicker at (2,2)
    c = np.zeros((4, 4), dtype=bool); c[1, 1] = True
    out = ge.stabilize_ai_masks([a, b, c])
    assert out[1][1, 1] and not out[1][2, 2], "1-frame flicker pixel must be suppressed"


def test_video_convert_full_per_frame_with_fake_vpaint() -> None:
    with tempfile.TemporaryDirectory() as td_str:
        td = Path(td_str)
        log = td / "calls.jsonl"
        fake_bin, ai_dir = _make_fake_vpaint(td, log)
        # Tiny 4-frame synthetic GIF
        gif = td / "clip.gif"
        frames = [Image.new("RGB", (64, 36), (180 + i * 10, 180, 180)) for i in range(4)]
        frames[0].save(gif, save_all=True, append_images=frames[1:], duration=67, loop=0)
        out_webp = td / "loop.webp"
        out_idx = td / "idx.webp"
        env = os.environ.copy()
        env["AW_VPAINT_BIN"] = str(fake_bin)
        env["VPAINT_AI_DIR"] = str(ai_dir)
        env["AW_AI_CACHE_DIR"] = str(td / "cache")
        done = subprocess.run(
            [sys.executable, str(HERE / "video_convert.py"), str(gif),
             "--out", str(out_webp), "--cols", "16", "--rows", "18", "--fps", "15",
             "--line-art", "--line-art-effect", "2", "--line-index-out", str(out_idx)],
            env=env, capture_output=True, text=True, timeout=30, check=False)
        assert done.returncode == 0, f"video_convert failed: {done.stderr}"
        assert out_idx.is_file()
        assert len(log.read_text(encoding="utf-8").splitlines()) >= 1


if __name__ == "__main__":
    test_clamp_and_qml_video_key_markers()
    test_image_cache_stamps_include_ai_marker()
    test_recipe_cache_and_explicit_missing_error()
    test_stabilize_ai_masks_majority()
    test_video_convert_full_per_frame_with_fake_vpaint()
    print("AI Line-Art recipe, cache, explicit error, temporal majority, video keys and video_convert OK")
