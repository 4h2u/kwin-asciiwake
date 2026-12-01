# ASCII Wake FPS Benchmarks

Branch: `fps-optimierung`

## Method

- 8 s synthetic cursor movement around the ASCII desktop area, ~60 calls/s.
- `FrameAnimation` counts 120 frames and logs `FPSBENCH <fps>`.
- CPU: delta of `/proc/<plasmashell>/stat` utime+stime over wall time, one core = 100 %.
- Same Jade image, partial mode, mask active, 1920x1200.
- One run per variant; expect ±2 fps / ±2 % CPU noise.

## Results

| Variant | FPS avg | CPU | Decision |
|---|---:|---:|---|
| Baseline: FrameAnimation, cache true, pool 20 | 59.4 | 97.1 % | keep |
| `partialImage.cache: false` | 57.6 | 100.6 % | reject |
| `Timer` 16 ms instead of FrameAnimation | 45.6 | 102.4 % | reject |
| Partial JPEG instead of PNG | 59.2 | 97.4 % | reject (no runtime gain) |
| Canvas overlay at 0.5 resolution | 56.5 | 98.8 % | reject |
| Partial pool 12 instead of 20 | 57.2 | 101.1 % | reject |
| `Canvas.Threaded` | 59.3 | 98.8 % | reject |
| FBO render target | — | — | rejected, rendered dark |

## Conclusions

- The bottleneck is the **full-screen compositing of the photo texture plus transparent overlay**, not glyph physics.
- `FrameAnimation` + `cache: true` are the only measured wins.
- Reducing glyph count, canvas resolution, or Canvas threading does not help; CPU stays at ~1 core.
- Real headroom requires moving rendering out of Plasma QML (layer-shell BACKGROUND + OpenGL/Vulkan glyph atlas).

## Functional (non-FPS) optimizations in this branch

- Unique `partial-<hash>.png` + no Plasma restart -> no blackscreen after layouts.
- ASCII mask (`partial-<hash>.json`) -> physics only on ASCII rectangles.
- Removed fallback full-screen image texture.
- `partialImage.asynchronous: true`.
