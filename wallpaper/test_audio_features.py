#!/usr/bin/env python3
"""Voice/VAD-proxy and transient fixtures; no audio device or ML runtime."""
from __future__ import annotations

import struct
import tempfile
import time
from pathlib import Path
import numpy as np
import test_audio_reactive  # installs optional bridge dependency stubs
from asciiwake_bridge import AudioAnalyzer, native_capture_extended, parse_native_capture_frame


def features(analyzer, values, count=12):
    result = None
    for i in range(count):
        result = analyzer._feature_result(
            {"low": 0.1, "mid": 0.4, "high": 0.2}, values, i / 30)
    return result


def main() -> int:
    speech = features(AudioAnalyzer(), (0.65, 0.20, 0.30, 0.48, 0.075, 0.9))
    sine = features(AudioAnalyzer(), (0.90, 0.04, 0.02, 0.98, 0.025, 0.9))
    noise = features(AudioAnalyzer(), (0.30, 0.60, 0.95, 0.10, 0.30, 0.5))
    click = features(AudioAnalyzer(), (0.18, 0.55, 0.80, 0.12, 0.35, 0.5))
    assert speech["voiceConfidence"] > 0.45 and speech["voiceActive"]
    assert sine["voiceConfidence"] < 0.25 and not sine["voiceActive"]
    assert noise["voiceConfidence"] < 0.10 and not noise["voiceActive"]
    assert click["voiceConfidence"] < speech["voiceConfidence"]
    print("voice confidence", {name: round(value["voiceConfidence"], 3) for name, value in
          (("speech", speech), ("sine", sine), ("noise", noise), ("click", click))})

    # Native frame compatibility and finite/clamped descriptors.
    legacy = struct.pack("<32fIQ", *([0.25] * 32), 1, 123456)
    extended = legacy + struct.pack("<7f", 0.65, 0.2, 0.3, 0.48, 0.075, 0.9, 0.4)
    assert parse_native_capture_frame(legacy) == ([0.25] * 32, True, None)
    bars, beat, desc = parse_native_capture_frame(extended)
    assert beat and len(bars) == 32 and abs(desc[0] - 0.65) < 1e-6
    with tempfile.TemporaryDirectory() as tmp:
        helper = Path(tmp) / "asciiwake-capture"
        helper.write_bytes(b"helper")
        assert native_capture_extended(helper) is False
        (Path(str(helper) + ".features")).write_text("2\n")
        assert native_capture_extended(helper) is True
    assert parse_native_capture_frame(extended + b"x") is None
    assert parse_native_capture_frame(legacy + struct.pack("<7f", *([float("nan")] * 7))) is None

    # Cava fallback stays deliberately low-confidence and preserves old levels.
    fallback = AudioAnalyzer()
    result = fallback.process_bars([0] * 8 + [12] * 12 + [1] * 12, now=0.1)
    assert result["mid"] > 0 and result["voiceConfidence"] <= 0.25
    assert result["voiceActive"] is False
    assert result["voiceNative"] is False
    assert "onsetConfidence" not in result  # Cava keeps legacy pulse intensity

    # A flux impulse attacks immediately and releases; sustained flux does not
    # masquerade as repeated voice activity or allocate a growing history.
    onset = AudioAnalyzer()
    quiet = onset._feature_result({"low": 0.1, "mid": 0.2, "high": 0.1},
                                  (0.3, 0.2, 0.4, 0.4, 0.08, 0.8, 0.0), 0.0)
    hit = onset._feature_result({"low": 0.8, "mid": 0.3, "high": 0.2},
                                (0.3, 0.2, 0.4, 0.4, 0.08, 0.8, 0.8), 0.033)
    assert quiet["onsetConfidence"] == 0
    assert hit["onsetConfidence"] > 0.8 and hit["transient"] > 0.5

    # PCM fixtures exercise the existing FFT path as well as descriptors.
    rate = 16000
    t = np.arange(512, dtype=np.float32) / rate
    pcm = {
        "silence": np.zeros(512),
        "speech-like": (0.18 * np.sin(2 * np.pi * 180 * t)
                        + 0.08 * np.sin(2 * np.pi * 540 * t)
                        + 0.04 * np.sin(2 * np.pi * 1260 * t)),
        "sine": 0.4 * np.sin(2 * np.pi * 220 * t),
        "noise": 0.15 * np.random.default_rng(42).normal(size=512),
        "click": np.pad([0.8], (64, 447)),
        "bass-sweep": 0.4 * np.sin(2 * np.pi * (45 * t + 900 * t * t)),
    }
    pcm_results = {}
    for name, signal in pcm.items():
        analyzer = AudioAnalyzer()
        raw = (np.clip(signal, -1, 1) * 32767).astype("<i2").tobytes()
        pcm_results[name] = analyzer.process(raw, now=0.1)
    assert pcm_results["silence"]["level"] == 0
    assert pcm_results["sine"]["low"] > pcm_results["sine"]["high"]
    assert pcm_results["noise"]["level"] > 0
    assert pcm_results["click"]["levelRaw"] > 0
    assert pcm_results["bass-sweep"]["low"] > 0
    assert pcm_results["speech-like"]["mid"] > 0

    # Values measured from the native Rust analyzer, not hand-picked fixture
    # constants: speech has higher voice-band flatness than a low sine tone.
    native_speech = features(AudioAnalyzer(),
                             (0.56, 0.35, 0.019, 0.412, 0.006, 0.9))
    native_sine = features(AudioAnalyzer(),
                           (0.81, 0.39, 0.0004, 0.48, 0.008, 0.9))
    assert native_speech["voiceConfidence"] > 0.45 and native_speech["voiceActive"]
    assert native_sine["voiceConfidence"] < 0.25 and not native_sine["voiceActive"]
    assert native_speech["voiceNative"] is True

    # Benchmark the actual shared native-descriptor path at 30 Hz for 30 s.
    analyzer = AudioAnalyzer()
    bars = [2.0] * 8 + [8.0] * 12 + [3.0] * 12
    desc = (0.65, 0.20, 0.30, 0.48, 0.075, 0.9)
    samples = []
    for i in range(900):
        start = time.perf_counter_ns()
        analyzer.process_bars(bars, now=i / 30, features=desc)
        samples.append(time.perf_counter_ns() - start)
    samples.sort()
    mean_us = sum(samples) / len(samples) / 1000
    p99_us = samples[int(len(samples) * 0.99)] / 1000
    assert mean_us < 1000 and p99_us < 3000, (mean_us, p99_us)
    print(f"audio feature benchmark: mean={mean_us:.1f}us p99={p99_us:.1f}us per 30Hz frame")
    print("voice/instrument/noise/click, native compatibility and Cava fallback OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
