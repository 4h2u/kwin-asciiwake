# Performance-Analyse (Branch `performance`)

Stand: `55588f6` (main). Ziel: FPS/Budget beim Maus-Effekt und im Video-Modus,
ohne Bildänderung.

## Gemessene/abgeleitete Hot Paths

| # | Stelle | Aufwand | Anmerkung |
|---|---|---|---|
| 1 | `shaders/recolor.frag`, Schleife `j,i in [-3..3]` | 49 Iterationen pro Pixel, jede mit `displaceTexture` + `videoTexture` + `lutTexture` + `atlasTexture` | 1920×1200 ≈ 2,3 M Pixel → bis ~450 M Texture-Samples/Frame. Dominanter Posten während Mausbewegung. |
| 2 | `GlyphField.qml`, `ticker` (`FrameAnimation`) | läuft mit Bildwiederholrate (auch 120 Hz) | Physik + Canvas-Repaint pro Frame. |
| 3 | `GlyphField.qml`, `videoDisplace.requestPaint()` | Canvas 300×101, Neuzeichnen + Upload pro Frame | ~120 KB/Farbtextur pro Frame. |
| 4 | `asciiwake_bridge.py` `cursor_due()` | 8 ms Floor → bis 125 DBus-Calls/s + WS-Broadcast + JSON-Parse in QML | 60 Hz reichen für die Optik. |
| 5 | `stepWave()` | baut pro Frame ein neues Objekt-`wave`-Map | GC-Druck bei aktiver Welle. |
| 6 | Video-Modus | `AnimatedImage` (WebP) dekodiert fortlaufend | Nur relevant, wenn Video-Loop aktiv ist. |

## Kandidaten, absteigend nach Wirkung

1. **Nicht-bewegte Nachbarzellen überspringen** (`recolor.frag`)
   Ein Glyph ohne Verschiebung bedeckt nur seine eigene Zelle. Also:
   `if (!moved && (i != 0 || j != 0)) continue;`
   → im Normalfall 1 + wenige bewegte Zellen statt 49 Samples. Keine sichtbare
   Änderung, größter Hebel bei Maus-Interaktion.
2. **Effekt-Hue-Zweig zusammenlegen** – `moved` einmal berechnen (macht der
   Neon-Stand schon), Hue nur auf bewegten Zellen.
3. **Bridge auf 12–16 ms drosseln** (`POLL_MIN`/`cursor_due`), QML bekommt
   weiterhin ≥60 Updates/s.
4. **`ticker` auf 60 Hz begrenzen** (Zeitvergleich im `FrameAnimation`), spart
   auf 120-Hz-Displays die Hälfte der Physik/Canvas-Arbeit.
5. **`stepWave` ohne Objekt-Neubau** (zwei Float-Arrays, Swap) – weniger GC.
6. **Canvas nur bei echter Änderung neu zeichnen** (Dirty-Flag statt jedem Tick).

## Messen

```bash
# CPU der Shell und von KWin während Mausbewegung
pidstat -p $(pgrep -x plasmashell) 1 10
pidstat -p $(pgrep -x kwin_wayland) 1 10
# GPU-Auslastung
radeontop   # bzw. nvidia-smi dmon
```

Vergleich immer gleiche Bildschirmposition + gleiche Bewegung, einmal mit
`Mouse=0` (Repel) und einmal mit `Mouse=7` (Wave).

## Prompt für Gemini Neon

Sobald ein Google-/Vertex-Key in omp liegt (`omp` → `/login`), reicht:

```bash
omp --model google-vertex/gemini-4-neon -p --cwd /home/fj/Schreibtisch/kwin-alpha-patch "
Lies PERFORMANCE.md und wallpaper/org.fj.asciiwake/contents/{shaders/recolor.frag,ui/GlyphField.qml,ui/VideoField.qml,ui/main.qml}.
Das ist ein KDE-Plasma-6-Wallpaper: QML + GLSL, 300 Spalten, Atlas-Glyphen, ein
Displacement-Canvas (300x101), Shader mit 7x7-Schleife pro Pixel.
Welche konkreten Änderungen bringen am meisten Performance, ohne das Bild zu
verändern? Nenne pro Vorschlag: Datei/Zeile, Erwartung (groß/mittel/klein),
Risiko und einen kurzen Code-Sketch. Prüfe besonders, ob die 7x7-Schleife
verkürzt werden kann (displaceScale=3.0, Zellgröße ~6.4 px) und ob nicht
verschobene Nachbarzellen übersprungen werden dürfen."
```
