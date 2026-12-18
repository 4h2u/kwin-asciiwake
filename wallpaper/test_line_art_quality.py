#!/usr/bin/env python3
"""Static line-art topology and filled-region regression tests."""
from __future__ import annotations

import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from glyph_edges import (
    convert_array, edge_overrides, fast_line_ids, index_stamp, line_art_ids,
    line_art_ids_2x, line_art_mask, rasterize, sobel_line_mask,
)


def _step_image() -> np.ndarray:
    image = np.full((64, 64, 3), 240, dtype=np.uint8)
    image[:, 32:] = 16
    return image


def test_crossings() -> None:
    glyphs, _ = rasterize()
    horizontal = np.zeros((16, 32), dtype=bool)
    horizontal[8, :] = True
    ids = line_art_ids(horizontal, 2, 1)
    assert np.all(ids == glyphs.index("─"))

    vertical = np.zeros((32, 16), dtype=bool)
    vertical[:, 8] = True
    ids = line_art_ids(vertical, 1, 2)
    assert np.all(ids == glyphs.index("│"))

    corner = np.zeros((16, 16), dtype=bool)
    corner[8, 8:] = True
    corner[8:, 8] = True
    assert line_art_ids(corner, 1, 1)[0, 0] == glyphs.index("┌")
    assert line_art_ids(np.zeros((16, 16), dtype=bool), 1, 1)[0, 0] == 0


def test_filled_region_is_outline_only() -> None:
    image = np.full((128, 128, 3), 255, dtype=np.uint8)
    image[30:90, 30:90] = 0
    mask = line_art_mask(image, 3)
    assert mask.any()
    assert not mask[64, 64]
    assert mask[27:34, 27:34].any()
    ids = line_art_ids(mask, 8, 8)
    assert ids[3, 3] == 0
    assert (ids > 0).any()


def test_video_ports() -> None:
    glyphs, _ = rasterize()
    horizontal = np.zeros((2, 8), dtype=bool)
    horizontal[0, :] = True
    gx = np.zeros(horizontal.shape)
    gy = np.ones(horizontal.shape)
    ids = line_art_ids_2x(horizontal, 4, 1, gx, gy)
    assert ids.shape == (1, 4)
    assert np.all(ids == glyphs.index("─"))
    vertical = np.zeros((8, 2), dtype=bool)
    vertical[:, 0] = True
    ids = line_art_ids_2x(vertical, 1, 4, np.ones(vertical.shape), gy=gx)
    assert np.all(ids == glyphs.index("│"))
    parallel = np.zeros((4, 4), dtype=bool)
    parallel[0, :] = True
    parallel[2, :] = True
    doubled = line_art_ids_2x(parallel, 2, 2, np.zeros(parallel.shape), np.ones(parallel.shape))
    assert doubled[0, 0] == glyphs.index("─") and doubled[1, 0] == 0


def test_sobel_threshold_and_strength() -> None:
    flat = np.full((32, 32, 3), 127, dtype=np.uint8)
    assert not sobel_line_mask(flat).any()

    hard = _step_image()
    mask = sobel_line_mask(hard, strength=1.0, threshold=0.5)
    assert mask[:, 30:35].any()
    assert not mask[:, :24].any()
    assert not mask[:, 40:].any()
    assert not sobel_line_mask(hard, strength=0.0).any()
    # vkpaint uses a strict comparison and clamps edge ink to one.
    assert not sobel_line_mask(hard, strength=4.0, threshold=1.0).any()

    weak = np.full((32, 32, 3), 200, dtype=np.uint8)
    weak[:, 16:] = 151
    assert not sobel_line_mask(weak, strength=1.0, threshold=0.25).any()
    assert sobel_line_mask(weak, strength=2.0, threshold=0.25).any()


def test_sobel_selection_preserves_dog_and_line_only_mapping() -> None:
    image = _step_image()
    dog = line_art_mask(image, 3)
    assert np.array_equal(dog, line_art_mask(
        image, 3, line_art_effect=0, sobel_strength=4.0, sobel_threshold=0.9))
    selected = line_art_mask(image, 3, line_art_effect=1,
                             sobel_strength=1.2, sobel_threshold=0.12)
    assert np.array_equal(selected, sobel_line_mask(image, 1.2, 0.12))

    grid = convert_array(image, 8, 8, line_art=True, line_art_effect=1,
                         sobel_strength=1.2, sobel_threshold=0.12)
    work = np.asarray(Image.fromarray(image, "RGB").resize((128, 128), Image.Resampling.BOX))
    work_mask = line_art_mask(work, 3, line_art_effect=1,
                              sobel_strength=1.2, sobel_threshold=0.12)
    expected = line_art_ids(work_mask, 8, 8)
    assert np.array_equal(grid.ids, expected)
    assert (grid.ids > 0).any()
    assert not grid.ids[:, :2].any()
    assert not grid.ids[:, -2:].any()
    video_source = np.asarray(Image.fromarray(image, "RGB").resize((32, 32), Image.Resampling.BOX))
    video_ids = fast_line_ids(video_source, 8, 8, line_art_effect=1,
                              sobel_strength=1.2, sobel_threshold=0.12)
    assert (video_ids > 0).any()
    assert not fast_line_ids(np.full_like(video_source, 128), 8, 8,
                             line_art_effect=1).any()


def test_sobel_static_cache_plumbing() -> None:
    assert edge_overrides() == {}
    kw = edge_overrides(3, 8, 1, 9.0, -1.0)
    assert kw["line_art_effect"] == 1
    assert kw["sobel_strength"] == 4.0
    assert kw["sobel_threshold"] == 0.0
    stamp = index_stamp(3, 17, 3, 8)
    assert stamp == index_stamp(3, 17, 3, 8, line_art_effect=0,
                                sobel_strength=4.0, sobel_threshold=0.9)
    assert ":sobel:3.3:0.26" in index_stamp(
        3, 17, 3, 8, line_art_effect=1,
        sobel_strength=3.3, sobel_threshold=0.26)


def test_sobel_bridge_cache_hash() -> None:
    # The converter venv intentionally has no WebSocket/DBus runtime. Stub only
    # those unused imports; state_hash itself and all clamp helpers run for real.
    import importlib.util
    import types

    if importlib.util.find_spec("websockets") is None:
        sys.modules["websockets"] = types.ModuleType("websockets")
    if importlib.util.find_spec("dbus_next") is None:
        dbus = types.ModuleType("dbus_next")
        aio = types.ModuleType("dbus_next.aio")
        service = types.ModuleType("dbus_next.service")
        dbus.Message = type("Message", (), {})
        aio.MessageBus = type("MessageBus", (), {})
        service.ServiceInterface = type("ServiceInterface", (), {})
        service.method = lambda: (lambda fn: fn)
        service.signal = lambda: (lambda fn: fn)
        sys.modules["dbus_next"] = dbus
        sys.modules["dbus_next.aio"] = aio
        sys.modules["dbus_next.service"] = service
    from asciiwake_bridge import state_hash

    with tempfile.TemporaryDirectory() as tmp:
        source = Path(tmp) / "source.png"
        source.write_bytes(b"temporary test source")
        default_hash = state_hash(str(source), style=3)
        assert default_hash == state_hash(
            str(source), style=3, line_art_effect=0,
            sobel_strength=4.0, sobel_threshold=0.9)
        sobel_hash = state_hash(str(source), style=3, line_art_effect=1)
        assert sobel_hash != default_hash
        assert sobel_hash != state_hash(str(source), style=3, line_art_effect=1,
                                        sobel_strength=3.3)
        assert sobel_hash != state_hash(str(source), style=3, line_art_effect=1,
                                        sobel_threshold=0.26)


if __name__ == "__main__":
    test_crossings()
    test_video_ports()
    test_filled_region_is_outline_only()
    test_sobel_threshold_and_strength()
    test_sobel_selection_preserves_dog_and_line_only_mapping()
    test_sobel_static_cache_plumbing()
    test_sobel_bridge_cache_hash()
    print("line-art crossings, DoG/Sobel selection, and cache plumbing OK")
