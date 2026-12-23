#!/usr/bin/env python3
"""Offline PCM analysis and adaptive beat-detection regression tests."""
from __future__ import annotations

import importlib.util
import asyncio
from collections import deque
import struct
import sys
import types
import tempfile
import time
from unittest.mock import patch
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))

# The converter test venv intentionally omits the bridge's network/DBus
# packages. AudioAnalyzer itself does not use them.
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

from asciiwake_bridge import (
    AudioAnalyzer, apply_music_interest, audio_emit_allowed, audio_needs_restart, audio_should_run,
    broadcast, client_report, default_sink_monitor, nudge_audio, parse_native_capture_frame,
    read_cells,
    wallpaper_occluded,
    CLIENTS, MUSIC_CLIENTS, MOTION_CLIENTS,
)


def tone(hz: float, amplitude: float) -> bytes:
    t = np.arange(512, dtype=np.float32) / 16000.0
    return (np.sin(2 * np.pi * hz * t) * amplitude * 32767).astype("<i2").tobytes()


def test_monitor_selection() -> None:
    calls = []

    class Process:
        returncode = 0

        async def communicate(self):
            return b"alsa_output.test-sink\n", b""

    async def fake_exec(*args, **kwargs):
        calls.append(args)
        return Process()

    with patch("asciiwake_bridge.asyncio.create_subprocess_exec", new=fake_exec):
        monitor = asyncio.run(default_sink_monitor())
    assert monitor == "alsa_output.test-sink.monitor"
    assert calls == [("pactl", "get-default-sink")]


def test_covered_does_not_gate_audio() -> None:
    assert wallpaper_occluded() is None
    assert audio_should_run({"screen"}, paused=False, covered=True) is True
    assert audio_should_run({"screen"}, paused=True, covered=False) is False
    assert audio_should_run(set(), paused=False, covered=False) is False
    saved = set(MUSIC_CLIENTS)
    MUSIC_CLIENTS.clear()
    try:
        ws = object()
        assert apply_music_interest(ws, True) is True
        assert apply_music_interest(ws, True) is False
        assert client_report()["musicClients"] == 1
        assert apply_music_interest(ws, False) is True
        assert apply_music_interest(ws, False) is False
        assert client_report()["musicClients"] == 0
        assert client_report()["occlusion"] is None
    finally:
        MUSIC_CLIENTS.clear()
        MUSIC_CLIENTS.update(saved)


def test_dead_task_recovers_without_new_client() -> None:
    import asciiwake_bridge as bridge

    saved_clients = set(MUSIC_CLIENTS)
    saved_paused = bridge.PAUSED
    saved_task = bridge.AUDIO_TASK
    MUSIC_CLIENTS.clear()
    bridge.PAUSED = False

    async def fatal():
        raise RuntimeError("cava died")

    async def healthy():
        await asyncio.sleep(30)

    started = []

    def fake_refresh():
        started.append("start")
        bridge.AUDIO_TASK = asyncio.get_running_loop().create_task(healthy())

    async def run():
        client = object()
        assert apply_music_interest(client, True) is True
        assert apply_music_interest(client, True) is False
        bridge.AUDIO_TASK = asyncio.get_running_loop().create_task(fatal())
        try:
            await bridge.AUDIO_TASK
        except RuntimeError:
            pass
        assert bridge.AUDIO_TASK.done()
        assert audio_needs_restart() is True
        with patch("asciiwake_bridge.refresh_audio", new=fake_refresh):
            assert nudge_audio() is True
            assert nudge_audio() is False
        assert started == ["start"]
        bridge.AUDIO_TASK.cancel()

    try:
        asyncio.run(run())
    finally:
        if bridge.AUDIO_TASK is not None and not bridge.AUDIO_TASK.done():
            bridge.AUDIO_TASK.cancel()
        MUSIC_CLIENTS.clear()
        MUSIC_CLIENTS.update(saved_clients)
        bridge.PAUSED = saved_paused
        bridge.AUDIO_TASK = saved_task


def test_domain_broadcasts_do_not_wake_settings() -> None:
    import asciiwake_bridge as bridge

    class FakeSocket:
        def __init__(self):
            self.messages = []

        async def send(self, text):
            self.messages.append(text)

    saved = (set(CLIENTS), set(MUSIC_CLIENTS), set(MOTION_CLIENTS))
    wallpaper = FakeSocket()
    settings = FakeSocket()
    CLIENTS.clear(); CLIENTS.update({wallpaper, settings})
    MUSIC_CLIENTS.clear(); MUSIC_CLIENTS.add(wallpaper)
    MOTION_CLIENTS.clear(); MOTION_CLIENTS.add(wallpaper)

    async def run():
        await broadcast({"audio": {"level": 0.2}}, "music")
        await broadcast({"x": 1, "y": 2}, "motion")
        await broadcast({"perf": {"fps": 60}})

    try:
        asyncio.run(run())
        assert len(wallpaper.messages) == 3
        assert len(settings.messages) == 1
        assert "audio" not in settings.messages[0]
    finally:
        CLIENTS.clear(); CLIENTS.update(saved[0])
        MUSIC_CLIENTS.clear(); MUSIC_CLIENTS.update(saved[1])
        MOTION_CLIENTS.clear(); MOTION_CLIENTS.update(saved[2])


def test_set_covered_does_not_refresh_audio() -> None:
    source = Path(__file__).resolve().parent.joinpath("asciiwake_bridge.py").read_text()
    start = source.index("    def SetCovered")
    end = source.index("    def Note")
    body = source[start:end]
    assert "refresh_audio()" not in body


def main() -> int:
    # Regression: native publish() increments AUDIO_BEAT from a nested function;
    # without the global declaration the first beat restarts the capture loop.
    bridge_source = (Path(__file__).resolve().parent / "asciiwake_bridge.py").read_text()
    assert "camoufox-mcp" not in bridge_source
    assert "/home/fj" not in bridge_source
    native_loop = bridge_source[bridge_source.index("async def audio_loop"):]
    publish = native_loop[native_loop.index("async def publish"):]
    assert "global AUDIO_BEAT" in publish[:300]
    assert "analyzer_beat" in native_loop and "beat or analyzer_beat" in native_loop
    native_source = (Path(__file__).resolve().parent / "native" / "main.rs").read_text()
    assert "flux_beat" in native_source and "let mut beat = false" in native_source
    test_monitor_selection()
    test_covered_does_not_gate_audio()
    test_dead_task_recovers_without_new_client()
    test_domain_broadcasts_do_not_wake_settings()
    test_set_covered_does_not_refresh_audio()
    analyzer = AudioAnalyzer()
    assert isinstance(analyzer.history, deque)
    for i in range(60):
        analyzer.process_bars([0] * 32, now=2.0 + i * 0.033)
    assert len(analyzer.flux_history) == 48
    assert analyzer.sorted_flux == sorted(analyzer.flux_history)
    silent = analyzer.process(bytes(512 * 2), now=0.0)
    assert silent["level"] == 0.0 and silent["beat"] is False
    assert analyzer.process(b"short")["level"] == 0.0

    for i in range(12):
        result = analyzer.process(tone(80, 0.002), now=0.05 + i * 0.032)
        assert not result["beat"]
    kick = analyzer.process(tone(80, 0.8), now=0.55)
    assert kick["beat"] and kick["low"] > 0.012 and kick["level"] > 0.5
    sustained = analyzer.process(tone(80, 0.8), now=0.582)
    assert not sustained["beat"], "a sustained tone must not retrigger every frame"

    for i in range(12):
        analyzer.process(tone(80, 0.002), now=0.65 + i * 0.032)
    later = analyzer.process(tone(80, 0.8), now=1.2)
    assert later["beat"], "a separated kick after quiet should retrigger"

    bands = AudioAnalyzer().process(tone(4000, 0.8), now=2.0)
    assert bands["high"] > bands["low"]
    assert 0.0 <= bands["level"] <= 1.0

    bars = AudioAnalyzer()
    quiet = bars.process_bars([0] * 32, now=0.0)
    assert quiet["level"] == 0.0 and quiet["beat"] is False
    for i in range(12):
        bars.process_bars([1] * 32, now=0.05 + i * 0.03)
    beat = bars.process_bars([8] * 8 + [1] * 24, now=0.5)
    assert beat["beat"] and beat["low"] > 0.05
    assert abs(beat["mid"] - 1.0 / 96.0) < 1e-6, "Cava mid band must stay a level"
    assert bars.process_bars([8] * 8 + [1] * 24, now=0.54)["beat"] is False

    flux = AudioAnalyzer()
    for i in range(8):
        assert flux.process_bars([0] * 32, now=i * 0.03)["beat"] is False
    tone_onset = flux.process_bars([4] * 8 + [1] * 24, now=0.30)
    assert tone_onset["beat"], "first nonzero onset should trigger"
    for i in range(8):
        assert flux.process_bars([4] * 8 + [1] * 24, now=0.34 + i * 0.03)["beat"] is False
    gain = flux.process_bars([8] * 8 + [2] * 24, now=0.70)
    assert gain["beat"], "one global gain jump is one onset"
    assert flux.process_bars([8] * 8 + [2] * 24, now=0.74)["beat"] is False
    first_kick = flux.process_bars([12] * 8 + [3] * 24, now=1.05)
    assert first_kick["beat"]
    assert flux.process_bars([16] * 8 + [4] * 24, now=1.19)["beat"] is False, \
        "140 ms double kick must remain inside the refractory window"

    clipped = AudioAnalyzer()
    for i in range(12):
        clipped.process_bars([12] * 8 + [1] * 24, now=0.30 + i * 0.03)
    clipped_kick = clipped.process_bars([12] * 8 + [6] * 12 + [1] * 12, now=0.90)
    assert clipped_kick["beat"], "mid-band onset must survive saturated bass"
    assert clipped.process_bars([12] * 8 + [6] * 12 + [1] * 12, now=0.94)["beat"] is False

    crescendo = AudioAnalyzer()
    for step in range(10):
        values = [max(1, step // 2)] * 8 + [1] * 24
        assert crescendo.process_bars(values, now=0.03 + step * 0.03)["beat"] is False, \
            "slow bass swell is not a discrete beat"
    assert flux.sorted_flux == sorted(flux.flux_history)
    assert clipped.sorted_flux == sorted(clipped.flux_history)
    # Beats bypass the 45 ms analog emit throttle; levels stay rate-limited.
    assert not audio_emit_allowed(0.01, 0.0, False)
    assert audio_emit_allowed(0.01, 0.0, True)
    assert audio_emit_allowed(0.045, 0.0, False)
    assert audio_emit_allowed(0.02, 0.0, True)
    # Native helper frames are fixed-size, clamped and reject non-finite bars.
    frame = struct.pack("<32fIQ", *([0.25] * 32), 1, 123456)
    assert parse_native_capture_frame(frame) == ([0.25] * 32, True, None)
    assert parse_native_capture_frame(frame[:-1]) is None
    bad = struct.pack("<32fIQ", *([float("nan")] * 32), 0, 0)
    assert parse_native_capture_frame(bad) is None
    assert parse_native_capture_frame(
        struct.pack("<32fIQ", *([2.0] * 32), 0, 0))[0] == [1.0] * 32
    # An unchanged conversion must retain the same content token, even when
    # responses arrive at different wall-clock times.
    with tempfile.TemporaryDirectory() as tmp:
        cells = Path(tmp) / "glyphcells.js"
        cells.write_text(
            "var cols = 2;\nvar rows = 1;\nvar chars = [\"x\"];\n"
            "var colors = [[1, 2, 3]];\nvar style = 2;\n", encoding="utf-8")
        with patch("asciiwake_bridge.PLUGIN", Path(tmp)):
            first = read_cells(cells)["reload"]
            time.sleep(0.002)
            assert read_cells(cells)["reload"] == first
            cells.write_text(cells.read_text().replace("style = 2", "style = 1"))
            assert read_cells(cells)["reload"] != first
    print("unchanged cell conversion keeps a stable content reload token OK")
    print("audio PCM/Cava levels, spectral-flux onsets, clipped bass and refractory period OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
