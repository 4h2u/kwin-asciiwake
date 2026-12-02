# Shaders

`recolor.frag`/`recolor.vert` are compiled with Qt 6 `qsb`:

```bash
qsb --qt6 -o recolor.vert.qsb recolor.vert
qsb --qt6 -o recolor.frag.qsb recolor.frag
```

The fragment shader samples a fixed ASCII mask and a low-resolution colour
video/loop. Characters and grid stay fixed; only the colour changes.

QML resolves the `.qsb` files next to `VideoField.qml` (`contents/ui/shaders/`).
