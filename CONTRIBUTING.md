# Contributing

## Development setup

Use KDE Plasma 6. Arch and EndeavourOS are the tested environments. On Arch, the common build dependencies are:

```bash
sudo pacman -S --needed cmake ninja extra-cmake-modules git patchelf \
  plasma-wayland-protocols wayland-protocols vulkan-headers \
  qt6-websockets qt6-tools python imagemagick cava
```

The wallpaper also needs Pillow and NumPy. QML smoke tests need PyQt6. Other distributions may work through the version and Qt module fallbacks, but are not promised build environments.

Work on a branch and keep changes focused. Review the existing implementation before adding another rendering path or configuration key.

## Build and install

Run everything as a normal user, never as root:

```bash
./install.sh
./verify.sh
```

The installer builds the KWin version reported by `common.sh`, installs only under `~/.local`, and does not restart KWin. Never install the patch, plugins, wallpaper, or test artifacts into `/usr`, `/usr/local`, or the greeter environment. System packages are the only permitted system-wide changes and are installed by the distribution's package manager.

## Tests

Run shell checks and offline version fixtures:

```bash
bash -n common.sh install.sh build.sh verify.sh update.sh check-update.sh kwin-alpha-launch
bash tests/test_common.sh
```

Run the JavaScript suite:

```bash
for test in wallpaper/test_*.js; do node "$test"; done
```

Run the Python suite with its dependencies available:

```bash
for test in wallpaper/test_*.py; do python3 "$test"; done
```

Run QML and syntax checks when the Qt tools are installed:

```bash
qmllint wallpaper/org.fj.asciiwake/contents/ui/{main,GlyphField,VideoField,settings,config}.qml
python3 -m py_compile wallpaper/{asciiwake_bridge,asciiwake_settings,glyph_cells}.py
```

Use temporary configuration paths such as `AW_TEST_CONFIG`, `AW_TEST_SAVE`, `AW_TEST_UI_CONFIG`, and `AW_TEST_RESULT` for settings smoke tests. Never run tests against your live `plasma-appletsrc`, Akzent/Darkwater configuration, or wallpaper cache. Do not restart KWin for a test.

## Shader and performance rules

After changing `wallpaper/org.fj.asciiwake/contents/shaders/recolor.frag`, rebuild **both** QSB copies with Qt's `qsb --qt6` and verify that their SHA-256 hashes match:

```text
contents/shaders/recolor.frag.qsb
contents/ui/shaders/recolor.frag.qsb
```

Keep data-oriented state in flat arrays or typed arrays and avoid per-frame object/list allocation in hot loops. Preserve the existing Body/Wave SoA layout, Wave `fillRect` path, occupancy/tile rules, and audio/pulse buffering. Fast-math changes need numeric reference tests and explicit error bounds.

Do not add a native scene graph, glyph quads, a rendering prepass, handwritten assembly, or Canvas `ImageData` batching. Do not change Cava AGC/smoothing or detection thresholds without reproducible fixtures. Measure before claiming a performance win.

## Review workflow

Before opening a pull request, run the relevant complete suites, `git diff --check`, and `bash -n` for touched shell scripts. Rebuild synchronized generated artifacts rather than editing them manually. Document changed files, measured versus inferred results, configuration compatibility, and remaining visual/GPU checks. Small reviewed commits are preferred; never commit credentials, private images, live user configuration, or local test output.

See [SUPPORT.md](SUPPORT.md) for diagnostics and [SECURITY.md](SECURITY.md) for private vulnerability reports.
