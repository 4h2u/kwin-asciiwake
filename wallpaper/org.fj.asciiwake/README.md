# ASCII Wake — Plasma wallpaper plugin

This directory is the KDE Plasma 6 wallpaper plugin packaged by the ASCII Wake
project. Full installation, settings, music reactivity, glyph-fire, performance
and update documentation lives in the [project README](../../README.md).

## Contents

- `contents/ui/` — QML wallpaper, settings UI, glyph atlas and field logic.
- `contents/shaders/` — GLSL sources and compiled QSB artifacts for the
  compositor shader.
- `contents/config/main.xml` — KConfig schema and defaults.

The plugin itself is installed under
`~/.local/share/plasma/wallpapers/org.fj.asciiwake/` by the project installer.
