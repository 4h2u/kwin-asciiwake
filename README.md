<div align="center">

# 🌸 ASCII WAKE 🌸

**Interactive colored ASCII wallpaper for KDE Plasma 6**
*Sakura Editorial · Tokyo Atelier · user-local · never writes to `/usr`*

![KDE Plasma 6](https://img.shields.io/badge/KDE_Plasma-6-7a173a?style=flat-square&labelColor=fbe7ea)
![License GPL-2.0-or-later](https://img.shields.io/badge/License-GPL--2.0--or--later-e7a3b4?style=flat-square&labelColor=7a173a)
![Sakura Editorial](https://img.shields.io/badge/Theme-Sakura_Editorial-7a173a?style=flat-square&labelColor=fffafb)

<br>

> ### 🌸 Sakura Editorial
> **Blush** `#fbe7ea` · **Paper** `#fffafb` · **Burgundy** `#7a173a` · **Rose** `#e7a3b4` · **Ink** `#3d2730`

</div>

> *Work in progress — stable and working, still polishing a few edges.*

Turn an image or animated video into a colored ASCII wallpaper for KDE Plasma 6. Glyphs react to your mouse and to your music, and a small user-local KWin patch lets effects composite with alpha. Personal settings stay in your home directory; the project never writes to `/usr`.

## 🌸 Screenshots

| Settings | Performance |
|---|---|
| ![ASCII Wake settings](docs/screenshots/ascii-wake-settings.jpg) | ![ASCII Wake performance](docs/screenshots/ascii-wake-performance.jpg) |

## 🌸 Style previews

The same source image as original and in the three main glyph styles (they are more green themed than the original because i used a taint effect) also you can  control through the row option how detailed the pictures get, in this sample they row options isn't that hight because i like the raw ascii look more:

| Original | Shaded |
|---|---|
| ![Original image](docs/screenshots/style-original.jpg) | ![Shaded style](docs/screenshots/style-shaded.png) |

| Edges only | Edges + shading |
|---|---|
| ![Edges only style](docs/screenshots/style-edges-only.png) | ![Edges and shading style](docs/screenshots/style-edges-plus-shading.png) |

### Line art

Background color and Glyph color are fully changeable as you like in the examples i used a pink background and black Kanji glyphs. Something nice about this is that you can easily upscale random gifs you have without them looking not sharp, which is the usual problem when you want to upsacle something

| Cat line-art preview | Original `cat.gif` |
|---|---|
| ![Cat line-art preview](docs/screenshots/style-line-art-cat-pink.gif) | ![Original cat.gif](docs/screenshots/style-line-art-cat.gif) |

| Pink Girl line-art preview | Original `pinkgirl.gif` |
|---|---|
| ![Pink Girl line-art preview](docs/screenshots/style-line-art-pinkgirl.gif) | <img src="docs/screenshots/style-line-art-pinkgirl-source.gif" width="400" alt="Original pinkgirl.gif"> |

### Glow and black-and-white previews

The same angel image with the optional RGB glow (left) and the Black-and-White weighted-luma effect (right).

| Glow | Black and white |
|---|---|
| ![Glow preview](docs/screenshots/style-glow.jpg) | ![Black and white preview](docs/screenshots/style-black-and-white.jpg) |

### Music preview

[**Watch the music-reactive preview on r/ASCII**](https://www.reddit.com/r/ASCII/s/uNA8qng9Dd)

### Partial conversion preview

There are multiple styles you can pick in the preview picture here i used the scattered style which is also set as default, the real photo share is alo configureable here it's 30% 

![Partial conversion with Shattered style](docs/screenshots/partial-shattered.jpg)

**Partial (photo + ASCII)** mixes the unchanged photo with the rendered ASCII image. Both the real-photo share and the partial style are configurable.

### Installer preview

![ASCII Wake Installer](docs/screenshots/asciiwake-installer.jpg)

Just download the repo and run:

```bash
./asciiwake-installer
```

From a terminal, `./install.sh --ui` opens the same graphical installer.

The graphical installer needs **PyQt6**. On Arch/EndeavourOS, install it with:

```bash
sudo pacman -S --needed python-pyqt6
```

The CLI installer can install missing dependencies automatically.

## 🌸 Features

- **Image and video conversion** — photos, GIFs and common video formats become colored ASCII on the desktop.
- **Glyph styles** — Shaded, Edges only, Edges + shading, and Line art, with ASCII, Kanji, Katakana, Hiragana and Block glyph sets.
- **Partial conversion** — mix the original photo with ASCII in several geometric and image-aware styles.
- **Pointer effects** — Repel, Attract, Ripple, Swirl, Glitch, Shock, Scramble, Wave and Fluid, plus click shockwaves.
- **Music reactivity** — reads the system output monitor (never the microphone), with motion modes, color palettes, presets and optional native PipeWire capture. Lightweight voice/VAD and transient/onset proxies improve effect selection without a neural-model dependency; see [audio feature protocol](wallpaper/AUDIO-FEATURES.md).
- **Color glow** — optional vkpaint-style RGB bloom: a local 3×3 Gaussian approximation with edge repeat, then screen blending `1 − (1 − base)(1 − blur)` at fixed intensity 1. There is no brightness/saturation threshold and alpha is not filtered. The existing **Glow** checkbox maps to vkpaint's `EffectSpec::Glow { radius, intensity }` (`crates/vpaint-core/src/effects.rs:3086-3119`, `crates/vpaint-gpu/shaders/glow.wgsl:1-77`). vkpaint's full default is radius 8, intensity 1 with separable multi-pass blur; ASCII Wake deliberately trades that radius for a single-pass cell-local kernel. Line art stays flat, and Black-and-White is applied before grading/bloom.
- **Black and white** — optional instant runtime shader effect for static images, partial conversion and video. The fixed screenshot preset uses RGB weights `2.000 / 0.300 / 0.110`, normalized by `2.410`; source alpha is not modified. The control is hidden in Line art mode. Toggling it does not run image conversion, change the conversion hash or rewrite original/generated assets; disabling it immediately restores the original colors. This mirrors vkpaint's `BlackAndWhite` formula (`crates/vpaint-core/src/effects.rs:1694-1722`, GPU mode 35 in `crates/vpaint-gpu/shaders/effect.wgsl:871-885`). vkpaint's current default is Rec.601 (`0.299/0.587/0.114`); ASCII Wake deliberately uses the requested screenshot preset instead.
- **Ambient effects** — three optional slots for subtle Breathing, Drift, CRT, Dust, Fireflies, Sunlight and Vignette. They fade out rapidly when system sound is detected and return smoothly after silence, even with Music Reactive disabled; only the output monitor is used. See [ambient design](wallpaper/AMBIENT.md).
- **Custom settings and installer** — Sakura-styled windows, live preview, persistent logs and an **Open Installer** button in the Performance tab.
- **Safe updates** — a timer checks for new commits; the settings window offers an update popup with **Later** and **Update now**.

## 🌸 Extra tools

The custom settings window bundles and wires the small companion tools we use:

| Extra | Location | What it does |
|---|---|---|
| **System accent** | Settings → *System accent* | **Off / Wallpaper accent / Manual**. Applies live through `plasma-apply-colorscheme -a`; if the bundled `accent/` engine is present, it also recolors Plasma, Kitty, Konsole, Starship, fastfetch, cava, audio visualizer, Firefox tab edge, cursors, Aurorae, folder icons, panel bars and hexagon glow. Missing targets are skipped. |
| **Desk Clear** | Settings → *Desk Clear* · `deskclear/` | Hides/shows desktop folders and loose files; panels and widgets stay. Restarts plasmashell once. MIT-licensed bundled tool. |
| **Window Outline** | Settings → *Window outline* · `outline/` | Enable/disable the bundled KWin effect `winborder43` – a thin window outline in the current accent color. Toggle applies live. |
| **Desktop context action** | Right-click desktop · `main.qml` | **ASCII Wake Settings…** via `WallpaperItem.contextualActions`; installed/verified by the installer. |
| **Accent tool** | `accent/` | `akzent` + `darkwater` engine and templates, installed to `~/.local/bin` and `~/.local/share/akzent`. |

All bundled extras are installed by `install.sh`, updated by `update.sh`, removed by `uninstall.sh`, packed by `PKGBUILD`, and checked by `verify.sh`.

## 🌸 Settings at a glance

| Setting | Range | Default |
|---|---|---|
| Detail | 24–300 cells on the longer side when Rows is Auto; disabled for fixed Rows | 84 |
| Effect size | 8–32 | 13 at 1920 px wide, scaled on other screens |
| Sample rate | 16–33 ms | 16 |
| Smoothness | Fewer glyphs or Thinner stroke | Thinner stroke |
| Contrast | −100–100 | 0, unchanged |
| Hue | −180–180 degrees | 0, unchanged |
| Saturation | −100–100 | 0, unchanged |
| Fit | Keep aspect or Stretched | Stretched |
| Downscale | 20–100 %, only with Keep aspect | 95 % |
| Rows | 4–300, or auto | 93 |
| Style | Shaded, Edges only, Edges + shading, or Line art | Edges + shading |
| Line-art colors | Background color and Edge color, hex or color dialogs | white / black |
| Glyph set | ASCII ramp, Kanji, Katakana, Hiragana, or Blocks | Kanji |
| Random glyphs | Vary characters within ten measured ink-coverage bands; disabled for Edges only | on |
| Partial style | 10 geometric layouts plus Contour ink, Texture mosaic, Heavy strokes, Shadow cut, Highlight cut, Subject spotlight, Directional hatch, Chroma pop | Scattered |
| Partial rectangles | 4–60 | 60 |
| Real photo share | 0–100 % | 30 % |
| Edge threshold | 1–12 edge pixels before a cell takes an edge glyph | 3 |
| Edge colours | 2–8 flat colours the edges are taken from | 8 |
| Mouse effect | Repel, Attract, Ripple, Swirl, Glitch, Shock, Scramble, Wave, Fluid | Glitch |
| Click shockwave | on or off | on |
| Music reactive | Reacts to beats from the default output monitor | on |
| Pause under windows | Pause music visualization when the active normal window covers the screen | on |
| Native capture | Optional low-latency PipeWire helper instead of Cava (Cava default/fallback) | off |
| Loudness fire | Glyph flames on the figure contour on loudness rises in the mid/voice band (no beat required) | on |
| Difference to base tone strength | Relative mid/voice rise needed to trigger fire | 0.61 |
| Base tone strength | Minimum previous and current mid/voice level for fire | 0.12 |
| Flame gradient | 0–1 flame reach/falloff | 0.6 |
| Flame colors | Ember, hot, and core hex colors for the glyph flames | #ff2e05, #ffa82e, #fff2c7 |
| Beat origin | Canvas line, Top, Bottom, Left, Right, Diagonal, Center | Center |
| Music effect | Vibrate, Repel, Ripple, Swirl, Shake, Wave, or Mosaic | Shake |
| Vibrate speed | 0.5–2.5× phase rate | 1.0 |
| Repel sway / falloff | 0–2× sway, 0.6–1.5× reach | 1.0 each |
| Ripple speed / spacing | 0.5–2.5× time rate and distance phase | 1.0 each |
| Swirl speed / radial | 0.5–2.5× phase, 0–2× radial component | 1.5 / 0.55 |
| Shake speed / beat | 0.5–2.5× phase rate, 0–1 beat envelope | 1.0 each |
| Wave speed / spacing | 0.5–2.5× time rate and distance phase | 1.0 each |
| Mosaic size | 2–8 cells per random-direction block | 8 |
| Music colors | Off, Cava gradient, Rainbow, Bands, Dominant, Aurora, Pulse | Bands |
| Music gradient | 0.25–3.0 color gradient width | 2.0 |
| Color sensitivity | 0.25–3.0, additive color response only | 1.2 |
| Vibration sensitivity | 0.25–3.0, selected music motion response only | 1.0 |
| Color strength | 0.2–2.5, additive color light only | 1.5 |
| Vibration strength | 0.2–2.5, selected music motion only | 2.0 |
| Music smoothness | 0–1 time-based analog attack/release; 0 is direct | 0.15 |
| Smooth audio visualization | Checkbox: let levels, bands, and pulse fade out on audio loss instead of cutting; flames are excluded | on |
| Dynamics | 0–1 loud/quiet contrast, `level^(1+dynamics)`; 0 is identity | 0.5 |
| Bass boost | 0.5–2.5× low-band visual weight after dynamics | 2.2 |
| Gradient colors | four color stops for Cava gradient | #ff3939, #0098ff, #ff4086, #a433ff |
| On battery | Full, 3/4, half, paused | Full speed |
| Effect color | None, or a neon hue 0–359 | None, photo color |
| Image tint | on/off plus a hue 0–359 | off, hue 172° |
| Color glow | Soft glow for bright, saturated glyph colors; line art stays flat | off |

## 🌸 Install

As your user, not as root:

```bash
./install.sh
./verify.sh
```

Or use the graphical installer:

```bash
./asciiwake-installer
# or
./install.sh --ui
```

The installer checks the requirements first, installs missing packages on Arch/EndeavourOS through `pacman` using `sudo` or `doas`, and shows progress, logs and errors in the window. The project itself always stays under `~/.local`.

After installation, log out and back in so the patched KWin loads. The installer reloads plasmashell when a Wayland session is active, so the wallpaper and desktop context action appear immediately; use `ASCIIWAKE_NO_PLASMA_RESTART=1` to skip that reload. KWin is not restarted automatically.

**Requirements:** Plasma 6 and KWin, plus a user systemd session. Arch and EndeavourOS are tested; other distributions need equivalent packages for CMake/Ninja, Qt6 WebSockets/Tools, Python, ImageMagick, Cava, Rust and PipeWire. `./install.sh --dry-run` shows what is missing without installing anything.

The installer logs to `${XDG_STATE_HOME:-~/.local/state}/asciiwake/installer.log`; the window can show, copy or open the log. Started from a terminal, the installer detaches itself; use `--foreground` to keep it attached.

## 🌸 Updates

Apply updates with:

```bash
kwin-asciiwake-update
```

The update timer checks for new commits and KWin version changes. Deleted or modified files are handled without touching `/usr`.

When the settings window opens, it also checks the installed checkout revision and the current checkout. If an update is available, a dialog offers **Later** and **Update now**. Wallpaper changes reload plasmashell; a KWin library update takes effect after the next login. KWin itself is never restarted by the updater.

Documentation-only commits (README, `*.md`, `docs/`, license files) do not trigger an update popup or timer notification.

## 🌸 Why user-local?

The login greeter uses the system KWin library and effect plugins from `/usr`. Putting the patched library there can leave the greeter black, so ASCII Wake installs only under `~/.local` and uses a user systemd drop-in for the session. On a KWin update, the launcher automatically falls back to the system library instead of loading an incompatible patch.

## Uninstall

```bash
./uninstall.sh
```

This removes the user-local drop-in, timer, plugin, library and markers. It does not touch `/usr`; the next login uses the system library.

## Community

- [Contributing and tests](CONTRIBUTING.md)
- [Support and diagnostics](SUPPORT.md)
- [Security policy](SECURITY.md)

License: **GPL-2.0-or-later**.
