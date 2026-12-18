# Accent Outline: CSD corner radii

The effect uses the decoration radius first, then KWin's native
`Window::borderRadius()`. For CSD windows without either value, a per-window-class
fallback can be configured in `kwinrc`:

```ini
[WindowRadii]
cosmic-files=12
com.system76.CosmicFiles=12
```

Keys are matched case-insensitively against the complete `windowClass()` and, for
X11-style values, its whitespace-separated resource name/class. Values are logical
pixels: either one radius for all four corners or `top-left,top-right,bottom-right,bottom-left`.
Set a class to `0` to disable its fallback. The two COSMIC Files defaults above are
used only when their keys are absent. They follow libcosmic's standard outer window
radius (`radius_s = 8`, plus `4`), not a guessed measurement of window contents.

KWin 6.8 does not expose the visible CSD alpha contour through the scene API:
`WindowItem` inherits the empty `Item::shape()`, and `SurfaceItemWayland::shape()`
returns its rectangular `rect()`. The ring therefore remains a child of `WindowItem`
and uses the same four-corner path for native and configured radii. SSD and Aurorae
handling is unchanged.
