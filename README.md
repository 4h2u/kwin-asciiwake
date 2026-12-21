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

Turn an image or animated video into a colored ASCII wallpaper for KDE Plasma 6. Glyphs react to your pointer and to your music, and a small user-local KWin patch lets effects composite with alpha. Personal settings stay in your home directory; the project never writes to `/usr`.

## 🌸 Screenshots

| Settings | Performance |
|---|---|
| ![ASCII Wake settings](docs/screenshots/ascii-wake-settings.jpg) | ![ASCII Wake performance](docs/screenshots/ascii-wake-performance.jpg) |

## 🌸 Style previews

The same source image as original and in the three main glyph styles:

| Original | Shaded |
|---|---|
| ![Original image](docs/screenshots/style-original.jpg) | ![Shaded style](docs/screenshots/style-shaded.png) |

| Edges only | Edges + shading |
|---|---|
| ![Edges only style](docs/screenshots/style-edges-only.png) | ![Edges and shading style](docs/screenshots/style-edges-plus-shading.png) |

### Line art

| Cat line-art preview | Original `cat.gif` |
|---|---|
| ![Cat line-art preview](docs/screenshots/style-line-art-cat-pink.gif) | ![Original cat.gif](docs/screenshots/style-line-art-cat.gif) |

| Pink Girl line-art preview | Original `pinkgirl.gif` |
|---|---|
| ![Pink Girl line-art preview](docs/screenshots/style-line-art-pinkgirl.gif) | <img src="docs/screenshots/style-line-art-pinkgirl-source.gif" width="400" alt="Original pinkgirl.gif"> |

### Music preview

[**Watch the music-reactive preview on r/ASCII**](https://www.reddit.com/r/ASCII/s/uNA8qng9Dd)

### Partial conversion preview

![Partial conversion with Shattered style](docs/screenshots/partial-shattered.jpg)

**Partial (photo + ASCII)** mixes the unchanged photo with the rendered ASCII image. Both the real-photo share and the partial style are configurable.

### Installer preview

![ASCII Wake Installer](docs/screenshots/asciiwake-installer.jpg)

Just download the repo and run:

```bash
./asciiwake-installer
```

From a terminal, `./install.sh --ui` opens the same graphical installer.

## 🌸 Features

- **Image and video conversion** — photos, GIFs and common video formats become colored ASCII on the desktop.
- **Glyph styles** — Shaded, Edges only, Edges + shading, and Line art, with ASCII, Kanji, Katakana, Hiragana and Block glyph sets.
- **Partial conversion** — mix the original photo with ASCII in several geometric and image-aware styles.
- **Pointer effects** — Repel, Attract, Ripple, Swirl, Glitch, Shock, Scramble, Wave and Fluid, plus click shockwaves.
- **Music reactivity** — reads the system output monitor (never the microphone), with motion modes, color palettes, presets and optional native PipeWire capture.
- **Color glow** — optional soft white halo around bright, saturated glyphs.
- **Custom settings and installer** — Sakura-styled windows, live preview, persistent logs and an **Open Installer** button in the Performance tab.
- **Safe updates** — a timer checks for new commits; the settings window offers an update popup with **Later** and **Update now**.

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

After installation, log out and back in so the patched KWin loads. If **ASCII Wake** is missing from the wallpaper list, restart plasmashell once. KWin is not restarted automatically.

**Requirements:** Plasma 6 and KWin, plus a user systemd session. Arch and EndeavourOS are tested; other distributions need equivalent packages for CMake/Ninja, Qt6 WebSockets/Tools, Python, ImageMagick, Cava, Rust and PipeWire. `./install.sh --dry-run` shows what is missing without installing anything.

The installer logs to `${XDG_STATE_HOME:-~/.local/state}/asciiwake/installer.log`; the window can show, copy or open the log. Started from a terminal, the installer detaches itself; use `--foreground` to keep it attached.

## 🌸 Updates

Apply updates with:

```bash
kwin-asciiwake-update
```

The update timer checks for new commits and KWin version changes. Deleted or modified files are handled without touching `/usr`.

When the settings window opens, it also checks the installed checkout revision and the current checkout. If an update is available, a dialog offers **Later** and **Update now**. Wallpaper changes reload plasmashell; a KWin library update takes effect after the next login. KWin itself is never restarted by the updater.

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
