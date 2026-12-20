#!/usr/bin/env python3
"""Deterministic 32-bar signals through the production AudioAnalyzer path."""
from __future__ import annotations

import math
import test_audio_reactive  # installs the bridge's offline dependency stubs
from asciiwake_bridge import AudioAnalyzer


def frame(low: int = 0, mid: int = 0, high: int = 0) -> list[int]:
    return [low] * 8 + [mid] * 12 + [high] * 12


def quiet(analyzer: AudioAnalyzer, values=None, start: float = 0.0) -> None:
    values = frame() if values is None else values
    for i in range(10):
        analyzer.process_bars(values, now=start + i * 0.03)


def main() -> int:
    silent = AudioAnalyzer()
    quiet(silent)
    result = silent.process_bars(frame(), now=0.5)
    assert result["level"] == result["low"] == result["mid"] == result["high"] == 0
    assert result["levelRaw"] == 0
    assert result["beat"] is False

    bass = AudioAnalyzer()
    quiet(bass, frame(low=1), start=0.05)
    peaked = frame(low=2, mid=1)
    peaked[0] = 12
    bass_result = bass.process_bars(peaked, now=0.50)
    assert bass_result["beat"] and bass_result["low"] > bass_result["mid"]
    assert bass_result["low"] > bass_result["high"]
    peak = 12 / 96
    rms = math.sqrt((12 * 12 + 7 * 2 * 2) / 8) / 96
    expected = 0.80 * peak + 0.20 * rms
    assert abs(bass_result["low"] - expected) < 1e-6, (bass_result["low"], expected)

    mid = AudioAnalyzer()
    quiet(mid)
    result = mid.process_bars(frame(mid=8), now=0.50)
    assert result["mid"] > result["low"] and result["mid"] > result["high"]
    assert result["beat"], "mid-band onset should be recognized"

    high = AudioAnalyzer()
    quiet(high)
    result = high.process_bars(frame(high=12), now=0.50)
    assert result["high"] > result["low"] and result["high"] > result["mid"]
    assert not result["beat"], "high-only bars are outside bass/mid beat flux"

    crescendo = AudioAnalyzer()
    for step in range(10):
        values = frame(low=max(1, step // 2), mid=1)
        assert crescendo.process_bars(values, now=0.03 + step * 0.03)["beat"] is False, \
            "slow bass crescendo must not become a beat"

    kicks = AudioAnalyzer()
    quiet(kicks)
    first = kicks.process_bars(frame(low=12, mid=3), now=0.50)
    assert first["beat"], "single kick must be recognized"
    second = kicks.process_bars(frame(low=16, mid=4), now=0.64)
    assert not second["beat"], "140ms double kick must respect 0.24s refractory"

    clipped = AudioAnalyzer()
    quiet(clipped, frame(low=12, mid=1), start=0.10)
    clipped_result = clipped.process_bars(frame(low=12, mid=6), now=0.90)
    assert clipped_result["beat"], "mid onset must survive saturated bass"

    # QML applies boost/dynamics, so identical raw bars have identical beats.
    # The low peak/RMS blend is only the visual mapping.
    again = AudioAnalyzer()
    quiet(again, frame(low=1), start=0.05)
    repeated = again.process_bars(peaked, now=0.50)
    assert repeated["beat"] == bass_result["beat"]
    assert abs(repeated["low"] - expected) < 1e-6
    print("Production 32-bar silence/bass/mid/high/crescendo/kick/clipped-bass mapping OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
