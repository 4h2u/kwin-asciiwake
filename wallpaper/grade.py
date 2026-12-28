#!/usr/bin/env python3
"""Grade a photo before the ASCII convert.

Contrast and brightness are the GEGL brightness-contrast point op,
applied to the sRGB bytes the glyph scripts already read. GEGL itself runs
that line in linear light; the basic GIMP tool the slider is copied from
does not. Factor 1 and brightness 0 are unchanged:

    out = (channel - 0.5) * factor + 0.5 + brightness / 100
    factor = 1 + contrast / 100

Hue and saturation are GIMP's map_hue and map_saturation on HSL.
The hue slider is degrees. GIMP stores ±180° as ±1 and map_hue adds half
of that, which is degrees/360, then wraps into 0..1.
Saturation −100..100 is GIMP's −1..1 config:

    saturation *= (v + 1)
    clamp to 0..1

Zero on all four skips the file. An HSL round-trip would move 8-bit pixels.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path


def clamp_int(value, lo: int, hi: int) -> int:
    try:
        n = int(value)
    except (TypeError, ValueError):
        return 0
    return max(lo, min(hi, n))


def clamp_contrast(value) -> int:
    return clamp_int(value, -100, 100)


def clamp_hue(value) -> int:
    return clamp_int(value, -180, 180)


def clamp_saturation(value) -> int:
    return clamp_int(value, -100, 100)


def _rgb_to_hsl(r: float, g: float, b: float) -> tuple[float, float, float]:
    hi = max(r, g, b)
    lo = min(r, g, b)
    light = (hi + lo) / 2
    if hi == lo:
        return 0.0, 0.0, light
    span = hi - lo
    if light > 0.5:
        sat = span / (2 - hi - lo)
    else:
        sat = span / (hi + lo)
    if hi == r:
        hue = ((g - b) / span) % 6
    elif hi == g:
        hue = (b - r) / span + 2
    else:
        hue = (r - g) / span + 4
    return hue / 6, sat, light


def _hue_to_rgb(p: float, q: float, t: float) -> float:
    if t < 0:
        t += 1
    if t > 1:
        t -= 1
    if t < 1 / 6:
        return p + (q - p) * 6 * t
    if t < 1 / 2:
        return q
    if t < 2 / 3:
        return p + (q - p) * (2 / 3 - t) * 6
    return p


def _hsl_to_rgb(h: float, s: float, light: float) -> tuple[float, float, float]:
    if s == 0:
        return light, light, light
    q = light * (1 + s) if light < 0.5 else light + s - light * s
    p = 2 * light - q
    return (
        _hue_to_rgb(p, q, h + 1 / 3),
        _hue_to_rgb(p, q, h),
        _hue_to_rgb(p, q, h - 1 / 3),
    )


def grade_rgb(r: float, g: float, b: float, contrast: int, hue: int, saturation: int,
              brightness: int = 0) -> tuple[float, float, float]:
    factor = 1 + contrast / 100
    shift = brightness / 100
    r = (r - 0.5) * factor + 0.5 + shift
    g = (g - 0.5) * factor + 0.5 + shift
    b = (b - 0.5) * factor + 0.5 + shift
    h, s, light = _rgb_to_hsl(
        min(1.0, max(0.0, r)),
        min(1.0, max(0.0, g)),
        min(1.0, max(0.0, b)),
    )
    h = (h + hue / 360) % 1
    s = min(1.0, max(0.0, s * (saturation / 100 + 1)))
    return _hsl_to_rgb(h, s, light)


def grade_file(src: Path, dest: Path, contrast: int, hue: int, saturation: int, brightness: int = 0) -> None:
    from PIL import Image

    from bridge_guard import open_rgb
    img = open_rgb(src, Image)
    try:
        import numpy as np
    except ImportError:
        out = Image.new("RGB", img.size)
        px = img.load()
        dst = out.load()
        for y in range(img.size[1]):
            for x in range(img.size[0]):
                r, g, b = px[x, y]
                rr, gg, bb = grade_rgb(r / 255, g / 255, b / 255, contrast, hue, saturation, brightness)
                dst[x, y] = (round(rr * 255), round(gg * 255), round(bb * 255))
    else:
        arr = np.asarray(img, dtype=np.float64) / 255.0
        factor = 1.0 + contrast / 100.0
        shift = brightness / 100.0
        arr = np.clip((arr - 0.5) * factor + 0.5 + shift, 0.0, 1.0)
        r = arr[..., 0]
        g = arr[..., 1]
        b = arr[..., 2]
        hi = np.maximum(np.maximum(r, g), b)
        lo = np.minimum(np.minimum(r, g), b)
        light = (hi + lo) * 0.5
        span = hi - lo
        nz = span != 0.0
        safe_span = np.where(nz, span, 1.0)
        denom = np.where(light > 0.5, 2.0 - hi - lo, hi + lo)
        safe_denom = np.where(nz & (denom != 0.0), denom, 1.0)
        s = np.where(nz, span / safe_denom, 0.0)
        h_r = ((g - b) / safe_span) % 6.0
        h_g = (b - r) / safe_span + 2.0
        h_b = (r - g) / safe_span + 4.0
        h = np.where(hi == r, h_r, np.where(hi == g, h_g, h_b)) / 6.0
        h = np.where(nz, h, 0.0)
        h = (h + hue / 360.0) % 1.0
        s = np.clip(s * (saturation / 100.0 + 1.0), 0.0, 1.0)
        q = np.where(light < 0.5, light * (1.0 + s), light + s - light * s)
        p = 2.0 * light - q

        def hue_to_rgb(t: np.ndarray) -> np.ndarray:
            t = np.where(t < 0.0, t + 1.0, t)
            t = np.where(t > 1.0, t - 1.0, t)
            return np.where(
                t < 1.0 / 6.0, p + (q - p) * 6.0 * t,
                np.where(t < 0.5, q,
                         np.where(t < 2.0 / 3.0, p + (q - p) * (2.0 / 3.0 - t) * 6.0, p)))

        achromatic = s == 0.0
        rr = np.where(achromatic, light, hue_to_rgb(h + 1.0 / 3.0))
        gg = np.where(achromatic, light, hue_to_rgb(h))
        bb = np.where(achromatic, light, hue_to_rgb(h - 1.0 / 3.0))
        rgb = np.stack((rr, gg, bb), axis=-1)
        out = Image.fromarray(np.clip(np.rint(rgb * 255.0), 0.0, 255.0).astype(np.uint8), "RGB")
    dest.parent.mkdir(parents=True, exist_ok=True)
    out.save(dest, "PNG")


def _check() -> None:
    red = grade_rgb(1, 0, 0, 0, 180, 0)
    assert all(abs(c - e) < 1e-6 for c, e in zip(red, (0, 1, 1))), red
    gray = grade_rgb(1, 0, 0, 0, 0, -100)
    assert all(abs(c - 0.5) < 1e-6 for c in gray), gray
    blown = grade_rgb(0.75, 0.5, 0.25, 100, 0, 0)
    assert all(abs(c - e) < 1e-6 for c, e in zip(blown, (1, 0.5, 0))), blown
    same = grade_rgb(0.2, 0.4, 0.6, 0, 0, 0)
    assert all(abs(c - e) < 1e-6 for c, e in zip(same, (0.2, 0.4, 0.6))), same
    lifted = grade_rgb(0.5, 0.5, 0.5, 0, 0, 0, 100)
    assert all(abs(c - 1.0) < 1e-6 for c in lifted), lifted
    sunk = grade_rgb(0.5, 0.5, 0.5, 0, 0, 0, -100)
    assert all(abs(c) < 1e-6 for c in sunk), sunk
    held = grade_rgb(0.2, 0.4, 0.6, 0, 0, 0, 0)
    assert all(abs(c - e) < 1e-6 for c, e in zip(held, (0.2, 0.4, 0.6))), held


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("src", nargs="?")
    ap.add_argument("dest", nargs="?")
    ap.add_argument("--contrast", type=int, default=0)
    ap.add_argument("--hue", type=int, default=0)
    ap.add_argument("--saturation", type=int, default=0)
    ap.add_argument("--brightness", type=int, default=0)
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()
    if args.check:
        _check()
        print("grade ok")
        return 0
    if not args.src or not args.dest:
        ap.error("src and dest are required")
    grade_file(
        Path(args.src),
        Path(args.dest),
        clamp_contrast(args.contrast),
        clamp_hue(args.hue),
        clamp_saturation(args.saturation),
        clamp_contrast(args.brightness),
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
