# Shaders

`recolor.frag`/`recolor.vert` are compiled with Qt 6 `qsb`:

```bash
qsb --qt6 -o recolor.vert.qsb recolor.vert
qsb --qt6 -o recolor.frag.qsb recolor.frag
qsb --qt6 -o partial-tint.frag.qsb partial-tint.frag
```

`partial-tint.frag` is the pass-through/tint shader for the partial-conversion
photo and its small moving-glyph overlay. It does not grade or re-rasterize the
already converted image.

The fragment shader samples a low-resolution colour video/loop. `atlasMode`
0 (default) multiplies a fixed ASCII mask. `atlasMode` 1 picks a glyph from
`density-atlas.png` by cell luma. Characters stay put in mode 0; only colour changes.
`glyphMode` 0 is that luma ramp. `glyphMode` 1 reads a glyph id from
`glyphIndexTexture` and samples that cell of the atlas. Style 1's atlas is
edge glyphs. Style 2's atlas is those glyphs plus the brightness ramp, and
`atlasLevels` is the combined count. Static images only.

QML resolves the `.qsb` files next to `VideoField.qml` (`contents/ui/shaders/`).
