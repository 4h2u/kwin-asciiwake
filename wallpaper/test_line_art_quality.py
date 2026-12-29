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
    atlas_image, convert_array, edge_overrides, fast_line_ids, index_stamp,
    line_art_ids, line_art_ids_2x, line_art_mask, line_art_rasterize, rasterize,
    render_line_mask, scharr_dizenzo_line_mask, sobel_line_mask,
)
from glyph_sets import get_glyph_set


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
    assert index_stamp(3, 17, 3, 8, line_art_glyphs=False).endswith(":direct\n")
    assert index_stamp(3, 17, 3, 8) == index_stamp(
        3, 17, 3, 8, line_art_glyphs=True)
    assert ":lgs:2" in index_stamp(3, 17, 3, 8, line_art_glyph_set=2)
    assert ":lgs:" not in index_stamp(3, 17, 3, 8)
    assert index_stamp(3, 17, 3, 8, line_art_glyphs=False) == index_stamp(
        3, 17, 3, 8, line_art_glyphs=False, line_art_glyph_set=5)


def test_direct_line_mask_colors_without_glyphs() -> None:
    background = (251, 231, 234)
    ink = (122, 23, 58)
    flat = np.full((64, 64, 3), 127, dtype=np.uint8)
    flat_grid = convert_array(flat, 4, 4, line_art=True, line_art_effect=1)
    flat_grid.atlas = None
    flat_image = render_line_mask(flat_grid, 64, 64, background, ink)
    assert {tuple(p) for p in np.asarray(flat_image).reshape(-1, 3)} == {background}

    grid = convert_array(_step_image(), 4, 4, line_art=True, line_art_effect=1)
    grid.atlas = None
    direct = np.asarray(render_line_mask(grid, 64, 64, background, ink))
    assert grid.line_mask is not None and grid.line_mask.any()
    assert np.all(direct[grid.line_mask] == ink)
    assert np.all(direct[~grid.line_mask] == background)
    direct_colors = {tuple(p) for p in direct.reshape(-1, 3)}
    assert direct_colors == {background, ink}


def test_line_art_glyph_sets_share_ids_and_use_selected_atlases() -> None:
    box_glyphs, box_bitmaps = rasterize()
    default_glyphs, default_bitmaps = line_art_rasterize(0)
    assert default_glyphs == box_glyphs
    assert np.array_equal(default_bitmaps, box_bitmaps)
    image = _step_image()
    default_grid = convert_array(image, 4, 4, line_art=True,
                                 line_art_effect=1, line_art_glyph_set=0)
    video_source = np.asarray(Image.fromarray(image).resize((16, 16), Image.Resampling.BOX))
    default_video = fast_line_ids(video_source, 4, 4, line_art_effect=1,
                                  line_art_glyph_set=0)
    for selection in range(1, 6):
        spec = get_glyph_set(selection - 1)
        glyphs, bitmaps = line_art_rasterize(selection)
        assert glyphs == tuple(spec.ramp)
        assert bitmaps.shape[0] == len(glyphs)
        assert glyphs[0] == " "
        assert all(ch in spec.ramp for ch in glyphs)
        grid = convert_array(image, 4, 4, line_art=True, line_art_effect=1,
                             line_art_glyph_set=selection)
        assert grid.glyphs == glyphs
        assert np.array_equal(grid.atlas, atlas_image(bitmaps))
        assert grid.render_atlas is not None
        assert grid.render_atlas.shape[0] == 64
        assert int(grid.ids.max()) < len(glyphs)
        assert np.array_equal(grid.ids > 0, default_grid.ids > 0)
        video = fast_line_ids(video_source, 4, 4, line_art_effect=1,
                              line_art_glyph_set=selection)
        assert int(video.max()) < len(glyphs)
        assert (video > 0).sum() == (default_video > 0).sum()
    assert np.array_equal(default_grid.ids, line_art_ids(default_grid.line_mask, 4, 4))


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
    import asciiwake_bridge as bridge

    with tempfile.TemporaryDirectory() as tmp:
        source = Path(tmp) / "source.png"
        source.write_bytes(b"temporary test source")
        default_hash = bridge.state_hash(str(source), style=3)
        assert default_hash == bridge.state_hash(
            str(source), style=3, line_art_effect=0,
            sobel_strength=4.0, sobel_threshold=0.9)
        sobel_hash = bridge.state_hash(str(source), style=3, line_art_effect=1)
        assert sobel_hash != default_hash
        assert sobel_hash != bridge.state_hash(str(source), style=3, line_art_effect=1,
                                               sobel_strength=3.3)
        assert sobel_hash != bridge.state_hash(str(source), style=3, line_art_effect=1,
                                               sobel_threshold=0.26)
        assert default_hash == bridge.state_hash(str(source), style=3,
                                                 line_art_glyphs=True)
        assert default_hash != bridge.state_hash(str(source), style=3,
                                                 line_art_glyphs=False)
        assert default_hash != bridge.state_hash(str(source), style=3,
                                                 line_art_glyph_set=2)
        assert bridge.state_hash(str(source), style=3, line_art_glyph_set=2) != bridge.state_hash(
            str(source), style=3, line_art_glyph_set=3)
        assert bridge.state_hash(str(source), style=3, line_art_glyphs=False,
                                 line_art_glyph_set=5) == bridge.state_hash(
            str(source), style=3, line_art_glyphs=False)

        old_plugin = bridge.PLUGIN
        try:
            bridge.PLUGIN = Path(tmp)
            direct_loop = Path(tmp) / "direct.webp"
            direct_loop.write_bytes(b"direct video")
            bridge.save_video_cache("direct-key", source, direct_loop, None, True)
            cached = bridge.load_video_cache("direct-key")
            assert cached is not None and cached["direct"] is True
            payload = bridge.cache_video_payload(cached)
            assert payload["videoDirect"] is True
            assert payload["videoReady"] == str(direct_loop)
            assert payload["videoGlyphIndex"] == ""
        finally:
            bridge.PLUGIN = old_plugin

        scharr_hash = bridge.state_hash(str(source), style=3, line_art_effect=2)
        assert scharr_hash != default_hash
        assert scharr_hash != sobel_hash
        assert scharr_hash != bridge.state_hash(str(source), style=3, line_art_effect=2,
                                                sobel_strength=3.3)
        assert scharr_hash != bridge.state_hash(str(source), style=3, line_art_effect=2,
                                                sobel_threshold=0.26)


def test_scharr_dizenzo_color_edges_and_hysteresis() -> None:
    flat = np.full((32, 32, 3), 120, dtype=np.uint8)
    assert not scharr_dizenzo_line_mask(flat, strength=4.0, threshold=0.0).any()
    assert not scharr_dizenzo_line_mask(_step_image(), strength=0.0, threshold=0.1).any()
    assert not scharr_dizenzo_line_mask(_step_image(), strength=2.0, threshold=1.0).any()

    # Isoluminant red vs teal (both Rec.601 luma ~= 108): luma Sobel misses it, Di Zenzo finds it.
    isoluminant = np.zeros((48, 48, 3), dtype=np.uint8)
    isoluminant[:, :24] = (220, 60, 60)
    isoluminant[:, 24:] = (0, 165, 165)
    assert not sobel_line_mask(isoluminant, strength=1.77, threshold=0.28).any()
    color_edges = scharr_dizenzo_line_mask(isoluminant, strength=1.77, threshold=0.28)
    assert color_edges[:, 23:25].all()
    assert not color_edges[:, :20].any()
    assert not color_edges[:, 28:].any()

    # Subtle texture noise is suppressed by the 3x3 guided filter.
    yy, xx = np.indices((48, 48))
    noisy = np.full((48, 48, 3), 128, dtype=np.uint8)
    noisy[(xx + yy) % 2 == 0] = 144
    assert not scharr_dizenzo_line_mask(noisy, strength=1.77, threshold=0.28).any()

    # Dispatch, glyph conversion, video path, and cache stamp plumbing for effect 2.
    step = _step_image()
    assert np.array_equal(
        line_art_mask(step, 3, line_art_effect=2, sobel_strength=1.5, sobel_threshold=0.2),
        scharr_dizenzo_line_mask(step, 1.5, 0.2),
    )
    grid = convert_array(isoluminant, 4, 4, line_art=True, line_art_effect=2,
                         sobel_strength=1.77, sobel_threshold=0.28)
    assert (grid.ids > 0).any()
    video_ids = fast_line_ids(isoluminant[::3, ::3], 4, 4, line_art_effect=2,
                              sobel_strength=1.77, sobel_threshold=0.28)
    assert (video_ids > 0).any()
    assert edge_overrides(3, 8, 2)["line_art_effect"] == 2
    assert ":scharr:3.3:0.26" in index_stamp(
        3, 17, 3, 8, line_art_effect=2, sobel_strength=3.3, sobel_threshold=0.26)


if __name__ == "__main__":
    test_crossings()
    test_video_ports()
    test_filled_region_is_outline_only()
    test_sobel_threshold_and_strength()
    test_sobel_selection_preserves_dog_and_line_only_mapping()
    test_sobel_static_cache_plumbing()
    test_direct_line_mask_colors_without_glyphs()
    test_line_art_glyph_sets_share_ids_and_use_selected_atlases()
    test_sobel_bridge_cache_hash()
    test_scharr_dizenzo_color_edges_and_hysteresis()
    print("line-art crossings, DoG/Sobel/Scharr selection, and cache plumbing OK")
