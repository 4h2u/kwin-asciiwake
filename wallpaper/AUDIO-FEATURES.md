# Lightweight audio features

ASCII Wake uses output-monitor audio only. It does not capture a microphone and
does not ship a neural model. The native PipeWire helper keeps its existing 32
bars and beat flag; version 2 appends seven little-endian `f32` descriptors:

| Offset | Field | Meaning |
|---|---|---|
| 0 | 32 × `f32` | normalized logarithmic bars |
| 128 | `u32` | native beat flag |
| 132 | `u64` | timestamp in milliseconds |
| 140 | `f32` | voice-band power ratio |
| 144 | `f32` | normalized spectral centroid / brightness |
| 148 | `f32` | spectral flatness |
| 152 | `f32` | spectral concentration (peak magnitude / L2 norm of total power) |
| 156 | `f32` | mono zero-crossing rate per frame |
| 160 | `f32` | stereo mid / (mid + side) energy proxy |
| 164 | `f32` | native spectral-flux onset strength |

Legacy 140-byte helpers remain valid. A successful native build writes an
`asciiwake-capture.features` marker beside the helper; the bridge uses 168-byte
frames only when that marker is present, so old helpers never desynchronize. Cava's existing ASCII protocol is
unchanged. It has no PCM/stereo descriptors, so its voice confidence is capped
at a conservative fallback value.

The WebSocket `audio` object retains `level`, `levelRaw`, `low`, `mid`, `high`,
`beat`, and `pulse`, and adds:

- `voice`: fast-attack/slow-release voice-band (335–3409 Hz)/formant proxy, 0..1;
- `voiceConfidence`: agreement of band, flatness, ZCR, concentration and stereo
  center cues, 0..1; this is **not** a semantic speech classifier or vocal stem;
- `voiceActive`: confidence with hysteresis (on 0.32, off 0.20);
- `transient`: fast-attack/release onset envelope, 0..1 (drives Voice Aura spark/ring flashes and Spectrum Bloom motion crests);
- `onsetConfidence`: normalized spectral-flux strength, 0..1 (native only);
- `brightness` / `tonal`: normalized spectral centroid and tonality proxy, 0..1 (modulate Voice Aura palette and Spectrum Bloom tip shimmer);
- `voiceNative`: true only when the descriptors came from the native helper;
  Cava's fallback values are display-only and must not replace its old
  mid-band fire or full-strength beat pulse.

The existing loudness-fire effect prefers the native voice proxy only when
`voiceNative` is true and otherwise retains the mid-band Cava behavior. Beat
pulses use native onset confidence with a minimum visible amplitude; Cava keeps
its full-strength pulse. No new persistent setting is required.

The 512-sample window at 48 kHz covers 10.67 ms; the 512-sample hop gives a
10.67 ms analysis cadence (up to 93.75 native frames/s). The existing writer
publishes analog state every 21 ms (up to 47.6/s), while the bridge's existing
WebSocket throttle emits analog state about every 45 ms; beat events bypass it. All native feature arrays are fixed-size;
there is no per-frame PCM allocation in the added Rust path. The Python path
reuses its existing spectral arrays and adds scalar envelopes only.

## Research basis and deliberate exclusions

- Silero VAD: 30 ms chunks, small MIT model, sub-ms advertised CPU inference;
  useful if an optional ONNX VAD is ever packaged, but not a mandatory runtime.
- Demucs/Open-Unmix: STFT masks and stem envelopes are useful concepts, but the
  bidirectional/model inference, segment latency and dependencies are not a fit
  for this wallpaper. Open-Unmix's `umxl` weights are CC BY-NC-SA; no weights are
  bundled. Demucs shift averaging multiplies inference cost and is not used.
- RNNoise/DeepFilterNet: band gains, noise floors and smoothing inspire the
  envelopes/gating; no denoising model or PipeWire filter-chain is installed.
- aubio/librosa/Essentia: spectral flux, centroid, flatness and HPSS motivate the
  descriptors. A full median-filter HPSS/STFT history is intentionally omitted
  to avoid its latency and allocation cost; spectral concentration is a cheaper
  proxy, not equivalent source separation.

Run `python3 wallpaper/test_audio_features.py` for deterministic fixtures and a
local timing benchmark. Real music/speech mixes and PipeWire/PulseAudio routing
still require an interactive VM or host-session verification.
