<div align="center">

# 🌸 ASCII WAKE 🌸

**Interactive colored ASCII wallpaper for KDE Plasma 6**
*Sakura Editorial · Tokyo Atelier · user-local · never writes to `/usr`*

![KDE Plasma 6](https://img.shields.io/badge/KDE_Plasma-6-7a173a?style=flat-square&labelColor=fbe7ea)
![License GPL-2.0-or-later](https://img.shields.io/badge/License-GPL--2.0--or--later-e7a3b4?style=flat-square&labelColor=7a173a)
![Sakura Editorial](https://img.shields.io/badge/Theme-Sakura_Editorial-7a173a?style=flat-square&labelColor=fffafb)
![Vulkan](https://img.shields.io/badge/KWin-user--local-7a173a?style=flat-square&labelColor=e7a3b4)

> ### 🌸 Sakura Editorial
> **Blush** `#fbe7ea` · **Paper** `#fffafb` · **Burgundy** `#7a173a` · **Rose** `#e7a3b4` · **Ink** `#3d2730`
>
> *A quiet Japanese-editorial face for an interactive ASCII wallpaper.*

</div>

> *Work in progress — stable and working, still polishing a few edges. Adding some features and doing hardening*

Interactive colored ASCII wallpaper for KDE Plasma 6, plus a user-local KWin patch so a QML effect can composite with alpha. It does not replace `kwin`. It never writes to `/usr`. License: GPL-2.0-or-later. Tested on Arch and EndeavourOS; Plasma 6 itself is not tied to those two.

## 🌸 Screenshots

| 🌸 Settings | 🕯 Performance |
|---|---|
| ![ASCII Wake settings](docs/screenshots/ascii-wake-settings.jpg) | ![ASCII Wake performance](docs/screenshots/ascii-wake-performance.jpg) |

## 🌸 Style previews

The same source image as **original** and rendered with three built-in glyph
styles. **Shaded** uses the full luma ramp, **Edges only** keeps the contour
glyphs, and **Edges + shading** combines both.

These screenshots use a slightly adjusted color setup, which is why the glyphs
have their green/cyan tones instead of the default palette.

| Original | Shaded |
|---|---|
| ![Original image](docs/screenshots/style-original.jpg) | ![Shaded style](docs/screenshots/style-shaded.png) |

| Edges only | Edges + shading |
|---|---|
| ![Edges only style](docs/screenshots/style-edges-only.png) | ![Edges and shading style](docs/screenshots/style-edges-plus-shading.png) |

### Line-art preview

Line-art conversion of `cat.gif` with a pink (`#ffb6c1`) background and black
line art. The original animated GIF is shown next to it; the **background
color** and **line-art/edge color** are configurable in the settings.

| Line-art preview | Original `cat.gif` |
|---|---|
| ![Cat line-art preview](docs/screenshots/style-line-art-cat-pink.gif) | ![Original cat.gif](docs/screenshots/style-line-art-cat.gif) |

### Pink Girl line-art preview

Line-art conversion of `pinkgirl.gif` with a pink (`#ffb6c1`) background and
black line art. The original animated GIF is shown next to it.

| Line-art preview | Original `pinkgirl.gif` |
|---|---|
| ![Pink Girl line-art preview](docs/screenshots/style-line-art-pinkgirl.gif) | <img src="docs/screenshots/style-line-art-pinkgirl-source.gif" width="400" alt="Original pinkgirl.gif"> |

### Music preview

[**Watch the music-reactive preview on r/ASCII**](https://www.reddit.com/r/ASCII/s/uNA8qng9Dd)

### Partial conversion preview

![Partial conversion with Shattered style](docs/screenshots/partial-shattered.jpg)

**Partial (photo + ASCII)** mixes the unchanged photo with the rendered ASCII image. Both **Real photo share** and **Partial style** can be configured; the screenshot shows the **Shattered** style (listed as **Scattered** in the style selector).

### Installer preview

![ASCII Wake Installer](docs/screenshots/asciiwake-installer.jpg)

Just download the repo and run:

```bash
./asciiwake-installer
```

From a terminal, `./install.sh --ui` opens the same graphical installer.

## 🌸 the long readme with all the stuff is mainly for ai's so they know whats in it, if ur human reading this ig its just an in depth description of all the stuff and not necessary i would recommend to not read it and just watch the video if i ever put one out 

## 🌸 What it does

Pick **ASCII Wake** in the wallpaper settings, the same place as the other wallpaper types. Point it at an image. The desktop becomes colored ASCII of that image. When the pointer crosses a cell, that cell reacts. Icons and right-click stay with Plasma. The settings preview shows the image only, not the pointer.

**Rows** controls how many glyph rows are used. More rows means more glyphs and a more detailed picture; the slider goes up to 300, or use **Auto** to let Detail choose it. Very high row counts can be expensive for the GPU.

The **Open ASCII Wake Settings** button or the standalone **ASCII Wake Settings** application opens the custom settings window. Apply writes all ASCII Wake containments through Plasma in one operation and sends a `configPush` refresh to the running wallpaper; it never writes the appletsrc file directly. Video conversion starts only on Convert/Apply, and its sidecar survives application/shell restarts. Escape closes the window without cancelling bridge work.

###  Extra tools & settings extras

The custom settings window bundles and wires the small companion tools we use:

| Extra | Location | What it does |
|---|---|---|
| **System accent** | Settings → *System accent* | **Off / Wallpaper accent / Manual**. Applies live through `plasma-apply-colorscheme -a`; if the bundled `accent/` engine is present, it also recolors Plasma, Kitty, Konsole, Starship, fastfetch, cava, audio visualizer, Firefox tab edge, cursors, Aurorae, folder icons, panel bars and hexagon glow. Missing targets are skipped. |
| **Desk Clear** | Settings → *Desk Clear* · `deskclear/` | Hides/shows desktop folders and loose files; panels and widgets stay. Restarts plasmashell once. MIT-licensed bundled tool. |
| **Window Outline** | Settings → *Window outline* · `outline/` | Enable/disable the bundled KWin effect `winborder43` – a thin window outline in the current accent color. Toggle applies live. |
| **Desktop context action** | Right-click desktop · `main.qml` | **ASCII Wake Settings…** via `WallpaperItem.contextualActions`; installed/verified by the installer. |
| **Accent tool** | `accent/` | `akzent` + `darkwater` engine and templates, installed to `~/.local/bin` and `~/.local/share/akzent`. |

All bundled extras are installed by `install.sh`, updated by `update.sh`, removed by `uninstall.sh`, packed by `PKGBUILD`, and checked by `verify.sh`.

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

Every glyph the pointer moves takes the chosen effect color as a fully saturated neon hue with a bright core and a soft halo; it returns to its photo color when it settles. A rising click sends a shockwave through the cells.

###  Fluid, jelly and chunks

**Mouse → Fluid** is a local, picture-only hover interaction. An internal density/velocity field bends a soft-body version of the wallpaper's own glyph cells. **Fluid strength** (0.5–2.5) appears in the Motion section only when Fluid is selected and scales impulses, flow, splats and clicks. No smoke glyphs, substitute characters, white-cyan clouds or Effect-hue recolouring are drawn: every visible moved or detached cell keeps its original glyph and photo colour. Away from existing picture cells the pointer creates no visible effect.

Motion controls are shown only when applicable: **Wave intensity** (0.5–2.5) for Wave, **Scramble speed** (0.25–3.0, 1.0 = the 50 ms cycle) for Scramble, **Glitch strength** (0.5–2.5) for Glitch, and **Fluid strength** for Fluid. Effect size is hidden for Wave/Fluid, Smoothness is hidden for both, and Click shockwave is hidden for Fluid. Sample rate now rate-limits cursor forwarding in the bridge; the Performance TICK display uses the same value. Contour threshold is shown for Line art with Contour (DoG) and hidden for Sobel. Partial rectangles, Real photo %, and New random layout are enabled only for the partial styles that consume them.

### Music reactivity

Enable **Music reactive (system output)** in the Music section. The bridge reads the default PulseAudio/PipeWire **output monitor** through Cava's raw ASCII bars — never the microphone. From those bars it computes overall level plus low/mid/high bands and detects onsets with log-compressed positive spectral flux over bass/mid bars, an adaptive median threshold, and a 240 ms refractory period. Compact `audio` updates are sent at about 22 Hz; the Cava audio process runs only while the feature is enabled and not paused by fullscreen. A window under the cursor does not stop the audio monitor; pointer effects still pause. No microphone access or conversion cache is needed; the installer installs Cava automatically when it is missing.

**Pause under windows** is enabled by default. The KWin script checks the active normal window on the current desktop against `clientArea(FullScreenArea, activeScreen, currentDesktop)`, so maximized, borderless, and fullscreen-like windows pause music even when KWin does not set `fullScreen`. Smaller windows do not count. This is separate from cursor-over-window coverage and does not pause video playback. Turning the option off resumes music promptly; an actual fullscreen window still pauses regardless.

**Native capture** is an optional, user-local PipeWire capture helper (`MusicCapture`, default off). It requests a 32-sample graph latency and sends fixed 140-byte frames (32 bars + beat + timestamp) from the default output monitor, never a microphone. Its beat path combines a sliding 512-sample energy onset evaluated every 64 samples with the helper's spectral-flux beat, so dense hardtekk patterns are not lost; the bridge additionally ORs in the Python `AudioAnalyzer` beat. Output is written by a lock-free writer outside the PipeWire callback. The bridge falls back to Cava automatically when the helper is missing, exits, or is disabled; Cava remains the default. Building it requires `rustc`, `cc`, and the PipeWire development headers; the Arch/EndeavourOS installer installs those packages automatically and builds it under `~/.local` (if the build still fails, Cava fallback stays). The helper follows the default sink and is paused by the same music pause gates.

**Loudness fire** (`MusicBlast`, default on) reacts to a **sudden relative loudness jump** in the **mid/voice band** (`audio.mid`), not on absolute volume and not on a slow ramp. Bass and high percussion therefore do not trigger it on their own; if mid is absent the trigger falls back to the unsaturated raw RMS (`levelRaw`). **Difference to Base Tone Strength** (`MusicBlastThreshold`, default 0.61) means a +61 % rise relative to the previous packet (0.1–0.99); it also requires a real onset (`level ≥ 0.18`, absolute mid rise `≥ 0.05`) and a 300 ms warm-up after a cold start, so quiet noise/start artifacts cannot trigger it. **Base Tone Strength** (`MusicBlastBase`, default 0.12, 0–0.5) requires both the previous and current mid level to be above the base tone, so silence/noise-to-tone transitions do not trigger. The fire envelope is triggered by this jump and decays independently of beat/pulse. Animated glyph flames extend outward from the bright figure contour into the black (for example the angel's wings/dress). The visible fire is rendered from the active glyph atlas, not as filled pixel cells. The **Flame gradient** (`MusicBlastFlameGradient`, 0–1, default 0.6) controls reach/falloff; **Flame colors** (`MusicBlastFlameColor1` ember `#ff2e05`, `MusicBlastFlameColor2` hot `#ffa82e`, `MusicBlastFlameColor3` core `#fff2c7`) are blended by heat. There is no additive ring/core glow; deep black interior and the rest of the background stay black. It is shader-only and works with every music color mode (including Off).

**Smooth audio visualization** (`MusicSmooth`, default on) is a global release checkbox for music levels, bands, and pulse: when the sound drops or stops they fade over the existing **Music smoothness** amount instead of cutting. Turning it off uses the direct response and hard reset. **Flames are excluded** from this release and cut off when audio is gone.

**Music effect** chooses how the glyphs react to the beat: **Vibrate** moves them in place; **Repel** pushes glyphs near the beat origin outward; **Ripple** sends distance/time rings along the outward normal; **Swirl** orbits along the tangent with a small radial component; **Shake** uses deterministic per-cell fast jitter with a beat boost; **Wave** travels along the origin tangent; **Mosaic** gives each coarse block one of eight pseudo-random directions. Mosaic uses `floor(cell / Mosaic size)`, hashes the block with `mod(x·37 + y·91 + 17, 1000)/1000`, and selects `floor(hash·8)·π/4`. Cells in a block move together while neighboring blocks vary, producing a maze-like field rather than a separator line. All modes are strongest near the selected **Beat origin** and fall off exponentially with distance: `Canvas line` (center horizontal), `Top`, `Bottom`, `Left`, `Right`, `Diagonal` (main diagonal), or `Center` (middle point, radial). In **Repel**, the Canvas line pushes vertically away from the center line, Top/Bottom push down/up, Left/Right push right/left, Diagonal pushes perpendicular from the main diagonal, and Center pushes radially outward. A small deterministic tangential sway keeps the outward component. Repel motion uses `.035 + .22·level + .30·low + .65·pulse`; beat pulses provide the main push and decay faster (`7.5/s` when Smooth is off), while continuous level/bass remains visible. The QML neighbor-search radius uses the same weights, so displaced glyphs are not clipped; the resulting black gaps are normal Repel displacement. Stopping audio or switching modes repaints old offsets back to neutral. The default is **Shake**.

Each effect exposes only its own controls while Music reactive is enabled: speed changes that mode's time rate; Ripple/Wave spacing changes the distance phase; Repel falloff changes reach and sway changes its lateral component; Swirl radial changes the radial part of its orbit; Shake beat scales the pulse envelope. Defaults are 1.0 unless the table lists another value (Swirl speed defaults to 1.5). Global Color/Vibration sensitivity and strength and Music smoothness remain available for every mode.

**Music colors** adds additive coloring: `Off`, `Cava gradient`, `Rainbow`, `Bands`, `Dominant`, `Aurora`, or `Pulse`. The music light is added to glyph ink while the black background and black source cells stay black; it does not replace the existing photo/ink color or the image tint. The color follows sound level and beat, is strongest near the selected Beat origin, and falls off with distance. **Music gradient** changes how many color bands span the picture (0.25–3.0). **Color sensitivity** and **Color strength** affect only additive color; **Vibration sensitivity** and **Vibration strength** affect only music motion (all modes), including its conservative search radius. **Music smoothness** (0–1) applies a wall-clock one-pole filter once per audio packet, smoothing analog attack/release without delaying beats; 0 preserves the direct response. **Smooth audio visualization** controls whether that release also applies when audio stops; it does not affect flames. **Music dynamics** expands the visual loud/quiet contrast after smoothing, and **Bass boost** raises the low band before the additive color/motion paths; above 0.6 a soft knee keeps headroom so strong and extremely strong signals remain distinguishable instead of clipping to the same value. **Gradient color 1–4** choose the four stops of the Cava gradient individually; Rainbow ignores these stops. The **Gradient preview** row is collapsible, starts collapsed, and shows the selected stops vertically. At the bottom of the Music section is the warning `might fry your pc if you have a lot of rows on!`.

**Dynamics** expands loud/quiet contrast after smoothing with `x^(1+dynamics)` for level, low, mid, and high; 0 is identity. **Bass boost** then scales only the low visual band and clamps it to 1. It does not scale the beat pulse, beat detector, or sensitivity a second time. For bass visibility, the production analyzer uses `0.80*max(lowBars) + 0.20*RMS(lowBars)` while spectral flux continues to use the unmodified bars. Native capture additionally ORs its energy-onset and spectral-flux beats with the Python analyzer's beat, so fast dense beats reach the visualizer. Both controls apply once per audio packet, preserve Pulse-only behavior, and leave old configurations working with their defaults.

### Music presets

Both settings UIs offer a compact **Music preset** selector while Music reactive is enabled. Choosing a preset updates the music values immediately but changes nothing on disk until **Apply** is pressed; it does not start a conversion or restart anything. **MusicColor1–4 and MusicReactive are never overwritten**, and subsequent slider edits work normally.

- **Balanced:** Bands + Shake + Center, Gradient 2.0, Color/Vibration sensitivity 1.2/1.0, Color/Vibration strength 1.5/2.0, Smoothness 0.15, Dynamics 0.5, Bass boost 2.2, and the promoted mode defaults (Swirl speed 1.5, Swirl radial 0.55, Mosaic size 8).
- **Bass Focus:** Bands + Shake + Center, sensitivity 1.1/1.0, strength 1.3/1.8, Smoothness 0.12, Dynamics 0.35, Bass boost 2.1.
- **EDM Pulse:** Pulse + Ripple + Center, sensitivity 1.15/1.0, strength 1.6/1.8, Smoothness 0.08, Dynamics 0.3, Bass boost 1.5, Ripple speed 1.2.
- **Ambient:** Aurora + Swirl + Center, Gradient 1.7, sensitivity 1.0/0.8, strength 1.0/1.0, Smoothness 0.45, Dynamics 0.25, Bass boost 1.0, Swirl speed 1.2, Swirl radial 0.6.
- **Mosaic Labyrinth:** Bands + Mosaic + Center, sensitivity 1.2/1.0, strength 1.4/1.7, Smoothness 0.2, Dynamics 0.4, Bass boost 1.6, Mosaic size 4.

The default table and **Balanced** use the same promoted values, so a fresh configuration has no preset migration. Other presets reset mode-specific controls to the promoted defaults before applying their own exceptions.

**Bands** is an additional additive color mode. `MusicColor1` is the Low/Bass color, `MusicColor2` is Mid, `MusicColor3` is High, and `MusicColor4` is the Beat pulse accent. Their raw band levels are mixed additively, then use the same Beat origin, falloff, Color sensitivity, and Color strength as the other modes. Black background and black source cells remain black. In Bands the four color pickers and optional preview are labeled as band colors, while **Music gradient** is hidden because it is unused. The Off/Cava/Rainbow behavior is unchanged; defaults are listed in the table above.

**Dominant** uses the same Low/Mid/High/Beat palette, but squares and normalizes the four weights before mixing. The strongest band therefore dominates without adding all colors toward white. Its pickers and preview are visible; **Music gradient** is hidden.

**Aurora** is a liquid analytic field: two slow domain-warped waves flow through normalized space and time, with Low/Mid/High and Beat shifting the result through the four-color Cava palette. **Music gradient** controls field density, and its pickers/preview remain visible.

**Pulse** is beat-only color. The four palette colors provide a spatial gradient and pulse shifts its phase, while activation and brightness come only from `audioPulse` through the shared falloff and Color strength path. Sustained level/bass without a beat produces no music color. **Music gradient**, pickers, and preview are visible. Dominant/Aurora/Pulse remain additive on ink, preserve black backgrounds and source cells, and use the same origin falloff and pause/battery rules as the other modes.

Existing `MusicSensitivity` and `MusicStrength` values are not discarded: when the corresponding new keys are absent, each inherits that legacy value at read time. The new settings then save independently with `MusicSplitMigrated=true`, so subsequent color and vibration changes do not overwrite or reinterpret the old values.

Music reactivity uses the existing glyph displacement/shader path, so glyphs keep their original characters and music works in full static/video glyph styles. The direct line-mask renderer and the partial-photo compositor bypass the displacement texture and are not music reactive yet.

Strong strokes and clicks dent a small neighbour-spring region, open healing holes and tear off up to eight rotating 5×5 chunks. Only mask-visible, non-space source cells can move or join a chunk; clicking empty, background or partial-photo cells creates nothing. Each chunk carries snapshots of the actual glyphs and photo colours, and every source home stays hidden until the chunk expires. Partial conversion restores the original photo only in genuine holes, avoiding white flicker from repainting ordinary wobble cells. Full/video modes use the existing shader displacement with a ±2-cell Fluid search. Partial conversion redraws the original photo into damaged home cells before drawing moved glyphs, so holes reveal the photo rather than duplicating the picture.

The simulation uses typed arrays, at most 1600 cells, six pressure iterations, two diffusion iterations and a 30 Hz update rate. Pointer emission is throttled and the active spring region is capped at 32 cells across. Only existing cells and small bounded chunk overlays are painted. Once everything has settled the original picture is restored and the animation ticker stops; the resting picture is unchanged.

The effect only follows the pointer on the bare desktop; hidden or off-desktop windows never count as cover, while a visible normal window on the current desktop still pauses the effect. Coverage is debounced over three samples and uncovering resends the current cursor position so the effect recovers even without pointer movement. Fullscreen pauses apply only to the current desktop; over any ordinary window it stays still. On battery the simulation follows the **On battery** setting: full speed, 3/4, half (default) or paused.

### Glyph styles

- **Shaded** (default) – the brightness ramp. Every cell picks a glyph by luminance, so photos and gradients stay recognisable.
- **Edges only** – quantises the picture to a few flat colours and draws only the borders between them with box-drawing glyphs. Made for line art, comics, logos and cel shading; a photo becomes a contour map.
- **Edges + shading** – the border cells keep their edge glyph, every other cell falls back to the brightness ramp. Best of both: sharp outlines and a recognisable photo.

Edge threshold controls how much edge a cell needs before it takes an edge glyph; Edge colours sets how many flat colours the borders come from (more colours = more detail, more lines, slower). Both only apply to the two edge styles and are static-image only. Video uses the brightness ramp unless **Random glyphs** is enabled.

### Color glow

**Color glow** (`Glow`, default off) is a menu toggle for a soft **white** bloom
around strong glyph colors. Brightness leads and saturation amplifies it, so
bright, vivid glyph colors glow more than weak or dark ones; very dark and
black areas stay subdued, while white highlights get a lighter glow. The glow
is added outside the glyph strokes and works for static and video glyphs.
**Line art** is excluded to keep its flat two-color palette. Pointer halo,
music colors and fire are separate and unchanged.

### Line art (2D image space)

**Style → Line art** shows only the existing box-drawing edge glyphs in one solid **Edge color** on one solid **Background color** (default black on white). There are no photo tiles, shading/fill glyphs, random glyphs, tint, neon or foreign particles. Partial conversion is ignored/disabled and the generated partial PNG is the same full-frame monochrome image with an empty mask. Pointer effects can move or tear only visible edge cells; holes reveal the solid background and chunks keep the edge color.

The static detector uses image-relative difference-of-Gaussians hysteresis, adaptive contrast, and a separate one-pixel inner outline for dark, low-variance filled regions; outer-image and tiny portless noise are suppressed. Topology-based N/S/E/W cell crossings keep strokes connected instead of dropping curved cells or isolated chain links. Higher Edge threshold values raise the adaptive contour quantiles. This remains a 2D image-space approximation inspired by [DeCarlo et al., Suggestive Contours for Conveying Shape](https://gfx.cs.princeton.edu/pubs/DeCarlo_2003_SCF/DeCarlo2003.pdf), not the paper's 3D object-space algorithm: a single photo has no mesh normals or radial curvature \(\kappa_r\). It is not the paper's 3D object-space algorithm: a single photo has no mesh normals or radial curvature \(\kappa_r\). Edge threshold still controls contour sensitivity; Edge colours is disabled in Line art and keeps its internal value.

**Line effect** defaults to **Sobel Lines** and keeps the existing adaptive **Contour (DoG)** detector as an option: Sobel Lines runs the vkpaint Sobel-Lines effect directly on the source image (Rec.601 luma, edge-repeat 3×3 Sobel, `edge = clamp(magnitude / 4 × Strength, 0…1)`, strict `edge > Threshold`) and lets the surviving black lines be redrawn with box-drawing glyphs. Only the line mask is used; there is no photo or shading fill. Strength (0–4, default 1.2) and Threshold (0–1, default 0.12) are configurable; the existing Contour threshold is disabled while Sobel Lines is selected. The effect works for static images and line-art video.

**Use glyphs** switches between the existing box-drawing glyph rendering (on, default) and the direct line mask image (off), colored with the existing Edge and Background colors. Direct mode works for static images and video; pointer/particle simulation is intentionally disabled there.

**Line-art glyphs** selects the glyph set used when Use glyphs is on: Box drawing (default, preserving the existing line-art look), ASCII, Kanji, Katakana, Hiragana, or Blocks. The line topology is preserved and mapped to characters from the selected set; selected font sets are rendered in a 64 px font atlas (the same crisp glyph style as static images), and changing the set invalidates static and video caches.

Video is supported by converting each frame to the same adaptive ink/contour grid and storing a synchronized lossless animated glyph-index WebP. Video follows the static Columns/Rows rule, including portrait and fixed-row aspect anchoring. A 4× ink mask is max-pooled into the vectorized 2× topology grid to retain thin strokes, while adjacent duplicate straight port rows are collapsed. QML samples it through the existing edge atlas, so animation uses only edge glyphs and the two current colors. Source/grid/edge changes reconvert the index; color changes are shader uniforms. A successful conversion atomically writes `video-cache.json` with the versioned key, original source, mtime/size and output paths. Runtime and shell restarts use this sidecar instead of treating wallpaper QML as the KConfig owner, so unchanged videos do not reconvert and replaced source files do. Other styles' video paths are unchanged.

The video chooser accepts MP4, MKV, WebM, MOV, animated WebP, and animated GIF sources; ffmpeg decodes them before the grid conversion.

### Glyph sets

**Glyph set** selects the ten-level brightness ramp used by **Shaded**, the fill cells of **Edges + shading**, and video. **ASCII ramp** is the original ` .:-=+*#%@`; **Kanji**, **Katakana**, and **Hiragana** use Noto Sans CJK JP Bold; **Blocks** uses DejaVu Sans Mono Bold. The non-ASCII characters are curated in measured ink-coverage order. **Edges only** always uses its box-drawing glyphs, so the glyph-set selector is disabled for that style.

The CJK sets need the optional **noto-fonts-cjk** package. If its font is unavailable, conversion reports the missing dependency instead of rendering fallback boxes. ASCII and Blocks need only the existing DejaVu font.

### Native rendering resolution

Base and partial PNGs are rendered at the actual letterboxed content size in physical pixels, including the window's device pixel ratio. Rows Auto and fixed Rows both use this native width and height in landscape and portrait. A screen, content-size or DPR change is part of the conversion key and rebuilds the textures; the random glyph choice remains identical because its seed depends only on the source pixels, cell grid and glyph settings. Both direct and edge/ramp PNG rendering use 2× supersampling followed by Lanczos rather than a final nearest-neighbour downsample. Full-mode shader atlases and glyph indices are unchanged. Standalone converter calls without an explicit height retain the legacy long-side sizing.

### Random glyphs

**Random glyphs** replaces the ten fixed ramp characters with a larger pool: printable ASCII (95), curated common Kanji (80), full Katakana/Hiragana pools (86 each, including archaic kana), or all block elements plus geometric fillers (61). Every codepoint is checked against the selected font, then the pool is sorted by measured ink coverage and divided into ten equal-count bands. A cell keeps its original luminance band but receives a deterministic hash-selected character inside it, so equal-brightness neighbours can differ without losing the photo's light/dark structure.

Static Shaded images and partial conversions bake those exact characters; an index texture drives the full-screen shader, and `glyphcells.js` supplies the same characters to moved-glyph overlays. Edges + shading randomizes only the 64 px grayscale fill glyphs, leaving edge matching and box-drawing unchanged. Video uses the same coverage bands and a stable per-cell shader hash. The seed comes from the image pixels, glyph set, grid and style, so rebuilds and reboots are stable; there is no separate glyph reroll button, and **New random layout** changes only the partial layout. Edges only ignores/disables this option.

### Partial conversion styles

**Conversion → Partial (photo + ASCII)** mixes the unchanged photo with the rendered ASCII image. **Partial style** selects the layout: **Random mosaic** (default) keeps the original random split rectangles; **Scattered** places many small boxes; **Two face** makes the left half ASCII; **Top / bottom** makes the top half ASCII; **Diagonal split** uses an ASCII triangle; **Spotlight** opens a central ASCII circle; **Horizontal bands** and **Vertical bands** distribute ASCII strips; **Checkerboard** alternates ASCII tiles; **ASCII frame** leaves the photo in the centre.

Eight styles analyse the photo instead of using fixed geometry, but only add bounded ASCII accents so the photo stays recognisable. **Contour ink** selects strong Sobel contours (25% tile cap); **Texture mosaic** selects coherent, genuinely detailed patches (35%); **Heavy strokes** selects only eroded thick-stroke cores (15%); **Shadow cut** and **Highlight cut** select coherent extreme-luminance regions (30% each); **Subject spotlight** fills only the compact core of a saliency covariance ellipse, without a centre prior (25%); **Directional hatch** places sparse tangent-aligned stripes only on strong edges (25%); **Chroma pop** selects the most saturated patches (25%). Their masks are merged into at most 400 pointer rectangles.

Partial rectangles controls the mosaic splits, nine times as many Scattered boxes (capped at 450), band count, checkerboard density, or image-analysis grid resolution. Real photo share applies to Random mosaic, Scattered, both band styles, and every image-driven style. For the latter it scales the style's ASCII cap linearly: 100% means no ASCII, 30% targets 75.5–89.5% photo tiles, with feature gates potentially leaving even more, and 0% reaches only the 15–35% cap rather than converting the whole picture. The other fixed layouts disable controls they do not use. **New random layout** rerolls Random mosaic and Scattered only. Image styles make no random calls and use stable row-major tie-breaking; every layout is deterministic across rebuilds and reboots for the same settings and nonce. Pointer effects remain limited to the ASCII boxes.

Contrast, hue, saturation, detail, Rows, Style, Glyph set, and Random glyphs rebuild the ASCII image only after Apply or OK, and only if one of those changed. Edges + shading is the default. Edges only draws the borders between a few flat colours with DejaVu box-drawing shapes instead of the brightness ramp. Edges + shading keeps those outlines and fills every other cell from the same ramp, so a photo stays recognisable. Edge threshold and Edge colours apply to both edge styles and also rebuild after Apply. Video uses the selected brightness ramp or its random coverage bands. Detail is the cell count of the longer side, not the screen width; 24 gives large glyphs with the aspect kept, 300 the finest raster. Rows anchors the grid to a fixed row count instead: leave it on Auto to follow Detail, or set it so the columns follow the photo ratio and the glyphs get bigger. The rebuild takes a few seconds. The picture updates in place, so the settings window stays open. Cancel does not rebuild. Smoothness, effect size, sample rate, and effect color do not rebuild. Fit and Downscale rebuild only when they change the native content pixel size. None keeps each moved glyph in its photo color; any hue paints the moved glyphs neon in that hue. Image tint matches the partial conversion's visible hue strength on full static glyphs while the black background stays black; it applies after Apply and does not rebuild the texture. Keep aspect is the current letterbox; the Downscale slider shrinks that letterboxed picture around its centre, so the glyphs get smaller without changing the aspect. Stretched fills the screen and distorts the picture.

## ⛩ Why the KWin patch

`QuickSceneEffect` builds its offscreen view with alpha off:

```
src/effect/quickeffect.cpp
-    : OffscreenQuickView(ExportMode::Texture, false)
+    : OffscreenQuickView(ExportMode::Texture, true)
```

`false` means the view is opaque. A QML effect then paints a solid sheet over the desktop, usually black. `true` keeps the alpha channel, so glyphs can sit on top of the desktop instead of covering it.

That one flag is the whole patch. The rest of the repo is the installer, the wallpaper plugin, and the guards that keep the patched library away from the login screen.

## 🕯 Why it stays out of `/usr`

The login greeter loads `libkwin` and effect plugins from `/usr`. A patched library or an effect plugin there leaves the greeter black. A package that `provides` or `conflicts` with `kwin` does the same thing: it replaces the system library the greeter needs.

This installer refuses root and refuses a prefix of `/usr` or `/usr/local`. It writes only under `~/.local` and a user systemd drop-in. `install.sh` does not restart KWin. The greeter keeps the distro library.

That is also what makes updates safe. Pacman replaces `/usr/lib/libkwin.so.*` as usual. The patched copy is not in that path, so the update does not overwrite it and the greeter does not pick it up.

On the next KWin start, `kwin-alpha-launch` compares the installed KWin version with `~/.local/share/kwin-alpha/version`:

- Same version: the session loads the patched library and the effect.
- Different version: the session falls back to the system library and does not load the effect. No ABI crash. A notification says the patch is stale.

The effect also checks the mapped library. It loads only if that path contains `kwin-alpha` and the SHA-256 matches `~/.local/share/kwin-alpha/lib.sha256`. A system library, even a patched one dropped into `/usr`, does not pass that check.

## Requirements

Plasma 6. The wallpaper plugin needs a Plasma 6 session. The installer prefers `pacman -Q kwin`, then tries `kwin_wayland --version`, versioned `libkwin.so.6` files under `/usr/lib`, `/usr/lib64`, and `/usr/local/lib`, and finally `ldconfig`. Versions are normalized by removing epoch/package revision and are validated before they become paths. If none works, installation stops with an actionable error. It will not run as root. Arch and EndeavourOS are tested; these fallbacks are not a promise of support on other distributions.

Already part of that session: `kwin`, plasmashell, and a user systemd instance.

On Arch/EndeavourOS, `install.sh` installs all missing build, runtime and
native-helper packages automatically through `pacman` (using `sudo` or `doas`):
`cmake`, `ninja`, `extra-cmake-modules`, `git`, `patchelf`, `python`,
`plasma-wayland-protocols`, `wayland-protocols`, `vulkan-headers`,
`qt6-websockets`, `qt6-tools`, `imagemagick`, `cava`, `rust`, `gcc`, `binutils`,
`pkgconf`, `libpipewire`, `pipewire`, and `python-pyqt6`. The project itself still stays under
`~/.local`; only the package manager touches `/usr`.

`install.sh --dry-run` prints missing packages without installing them.
`install.sh --skip-deps` skips automatic package installation and leaves the
manual checks in charge. On other distributions the installer reports the
missing tools and package list instead of guessing package names.

Manual package reference for non-Arch systems / `--skip-deps`:

```bash
sudo pacman -S --needed cmake ninja extra-cmake-modules git patchelf \
  plasma-wayland-protocols wayland-protocols vulkan-headers
```

The KWin headers come with the `kwin` package. `vulkan-headers` is required by the KWin CMake build even though this patch does not use Vulkan.

Runtime, for the wallpaper, pointer bridge and native helper:

```bash
sudo pacman -S --needed qt6-websockets qt6-tools python imagemagick cava \
  rust gcc binutils pkgconf libpipewire pipewire python-pyqt6
```

`qt6-websockets` is the QML `WebSocket` the wallpaper uses; the installer checks the Arch package, `pkg-config`, and Qt's QML installation directories. `qt6-tools` provides `qdbus6`. The bridge converts the chosen image with Pillow and ImageMagick. On first install, `install.sh` creates a user-local Python environment at `~/.local/share/kwin-alpha/venv` and installs the version ranges in `requirements.txt` with pip; it does not install Python packages into `/usr`. The bridge listens on loopback and refuses browser `Origin` headers. See [SECURITY.md](SECURITY.md). This needs network access on the first install (like the KWin source build).

## 🌸 Install

As your user, not as root:

```bash
./install.sh
./verify.sh
```

### Graphical installer

Run the Sakura-styled installer window without touching the CLI path:

```bash
./asciiwake-installer
# or
./install.sh --ui
```

The window shows a requirement screen before allowing an install: it detects
KWin/Plasma 6, the package manager, sudo/doas when packages are missing, Python
and PyQt6. A failed requirement blocks the Install button and explains why.
Missing packages are listed before installation; while the CLI runs in the
background the window shows the current stage, the package names being
installed, pacman output, and failures with exit code and the stage where it
stopped. Retry runs the checks again. If ASCII Wake is already installed it
reports **Existing installation** and labels the button **Reinstall / repair**.
It needs PyQt6 before the project venv
exists (the Arch package list installs `python-pyqt6` before using this UI); the
CLI installer and `install.sh --skip-deps` remain available. After a real
install the launcher is available as `asciiwake-installer` in `~/.local/bin`.
It also appears in the KDE application launcher as **ASCII Wake Installer**
(installed desktop entry `asciiwake-installer.desktop`).

The installer uses the same frameless Sakura title bar as the main settings
window (cat mark, centered title, draggable header and its own close button;
no native window title bar). It is resizable through the diagonal grip in the
bottom-right corner (minimum 820×620). Inside the main settings window, the
**Performance** tab has an **Open Installer** button at the top.

When started from a terminal, `asciiwake-installer` detaches itself with
`setsid -f` and returns the prompt immediately; no external `gui-detach` zsh
plugin is required. Use `asciiwake-installer --foreground` (or
`install.sh --ui`'s launcher with that flag) when you want to keep it attached
for terminal logs.

Every installer run appends to the user-local log
`${XDG_STATE_HOME:-~/.local/state}/asciiwake/installer.log` (mode 0600). The
window shows the log path and **View log** on every step; the dialog can copy
the full log or open the file. Logs include timestamps, stdout/stderr markers,
requirements, stages, package-manager output and the final exit status; failures
keep the stage and exit code and suggest checking the log, package manager and
free disk space.

`verify OK` means the patched library, the effect, the wallpaper plugin, and the cursor bridge are under `~/.local`, and nothing landed in `/usr`.
The first run clones the KWin tag that matches the detected version and compiles it. That takes several minutes and needs a network. It does not restart the running session.

Log out and back in so the patched KWin loads. Restart plasmashell once if **ASCII Wake** is not in the wallpaper list yet. KWin itself is not restarted by the installer.

## 🗂 Where the files go

| Path | What |
|---|---|
| `~/.local/lib/kwin-alpha/libkwin.so.<ver>` | patched library |
| `~/.local/lib/qt6/plugins/kwin/effects/plugins/asciiwakeclick.so` | click-forwarding effect |
| `~/.local/share/plasma/wallpapers/org.fj.asciiwake/` | wallpaper plugin |
| `~/.local/share/kwin-alpha/bridge/` | cursor bridge |
| `~/.local/bin/kwin-alpha-launch` | version-checked launcher |
| `~/.config/systemd/user/plasma-kwin_wayland.service.d/55-kwin-alpha.conf` | session drop-in |
| `~/.local/share/kwin-alpha/lib.sha256` | hash the effect requires |

## Updates

`kwin-alpha-check.timer` only notifies. It does not pull and it does not restart anything. Every 6 hours, and once after boot, it checks two things: whether the detected KWin version still matches `~/.local/share/kwin-alpha/version`, and whether the git checkout has new commits.

Opening the settings window checks the installed checkout marker
(`~/.local/share/kwin-alpha/rev`) against the current checkout `HEAD` first, so
local commits show up even before a push. Only when those match does it fetch
the git remote for upstream commits. If a newer revision is available, a Sakura
dialog offers **Later** and **Update now** (**Update now** starts
`kwin-asciiwake-update`; wallpaper changes may reload plasmashell, while a KWin
library update waits for the next login). No dialog appears when the checkout is
current.

Apply an update yourself:

```bash
kwin-asciiwake-update
```

A wallpaper, script, or effect-QML change is copied and plasmashell restarts, so the screen goes black briefly. KWin stays up. A library change, or a new KWin version, runs `install.sh` and waits for the next login. The command refuses a dirty checkout and never force-pulls.

A package install has no git history. After `pacman -Syu`, run `kwin-asciiwake-update`. That applies the files pacman already installed. It still does not restart KWin.

## Uninstall

```bash
./uninstall.sh
```

This removes the drop-in, the timer, the plugin, the library, and the hash marker under `~/.local`. It does not touch `/usr`. The next login uses the system library. The effect is not loaded.

## Community

- [Contributing and tests](CONTRIBUTING.md)
- [Support and diagnostics](SUPPORT.md)
- [Security policy](SECURITY.md)

## Runtime performance toggles

Two independent optimizations are enabled by default for testing:

- `PerfHalfResolution=true` renders the glyph shader at half size and uses an
  explicit nearest upscale. Set it to `false` in Plasma config or the Sakura
  Performance tab to restore the direct full-resolution path instantly.
- `PerfMusicTexture=true` computes music offsets into the existing displacement
  texture and combines them with pointer/wave motion. Set it to `false` to
  restore the original shader-side music cell calculation instantly.

Both keys are optional; missing keys mean enabled. No KWin restart is needed
for a rollback, only the normal wallpaper/settings reload.
