# Ambient effects

Three optional slots are available under **Ambient Effects**. Each selects Off,
Breathing, Drift, CRT, Dust, Fireflies, Sunlight or Vignette. All are off by
default. `AmbientNEffect` selects the effect; `AmbientNAmount` controls strength,
`AmbientNSpeed` controls motion where applicable, and `AmbientNDensity` controls
Dust/Fireflies population. Values are persisted through the existing backend and
`contents/config/main.xml`.

The bridge maintains an independent ambient client set. Enabling any slot starts
output-monitor capture even when `MusicReactive` is false. Capture continues to
use the default sink monitor only; no microphone source is opened. Each audio
packet carries `ambientGate`: sound above 0.025 rapidly fades the gate toward
zero (32/s), while one second of silence is required before it slowly returns
(0.8/s). This avoids flicker and does not change music's own activation or
effects.

`ambient.frag` runs after the existing recolor output for static images/video;
`partial-tint.frag` applies the same slots after B/W, glow and ImageTint. Alpha
is preserved. Effects use fixed small loops and arithmetic only: no full-frame
readback, textures of previous frames, ML runtime or new dependency. The QML
clock runs at 20 Hz only while an effect is enabled and the gate is nonzero.
The shader skips all ambient work at gate zero.

Real GPU verification should check subtle appearance, partial overlays, LineArt,
B/W interactions and actual sound/silence timing on PipeWire/PulseAudio routing.
