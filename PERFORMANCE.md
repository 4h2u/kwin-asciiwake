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


## Review vom 2026-12-03 (Gemini)

**Neon nicht erreichbar.** `gemini-4-neon` läuft sowohl über den DSH-Subagenten
als auch direkt gegen `generativelanguage.googleapis.com` in einen Timeout
(> 2 min, auch mit `streamGenerateContent`). `gemini-4-carbon` und
`gemini-4-hydrogen` antworten in 2–10 s. Die DSH-Modellauswahl wurde dafür
aktiviert (`subagent-model-selection-settings`, Routen `google/gemini-4-*` und
`deepseek-official/deepseek-flash`).

**Carbon-Befund, gegengeprüft:**

1. **Radius ±3 ist exakt richtig.** Mit `home = floor(pix)`, `f = pix - home`
   in `[0,1)` und `off` in `[-3,3]` folgt aus `0 <= f - idx - off < 1`:
   `idx >= -3` und `idx <= 3`. ±4 wäre unnötig. (Carbon widersprach sich:
   erste Antwort ±4, zweite ±3 – die Rechnung entscheidet.)
2. **`!moved`-Skip ist *nicht* verlustfrei**, wenn `moved` mit
   `dot(off,off) > 0.01` geprüft wird: Verschiebungen bis 0.1 Zellen ragen in
   die Nachbarzelle. Bei exakt `off == 0` verwirft der `local`-Test die
   Nachbarn ohnehin schon.
3. **Größter Hebel: grobe Bewegungsmaske.** Ein Max-/Mip-Kanal der
   300×101-Displacement-Textur sagt pro Region, ob überhaupt etwas verschoben
   ist. In Ruhebereichen schrumpft die Schleife von 49 auf 1 Iteration, ohne
   Bildänderung.
4. **`graded()` nur einmal** auf den Gewinner anwenden, `luma` roh pro
   Kandidat. Spart 48 Grading-Durchläufe pro Pixel.
5. **`texelFetch` + Clamp** statt Branch im inneren Loop (klein).

**Reihenfolge nach Wirkung:** (3) Grobmaske → (4) Grading hoisten →
Bridge-Rate 8→16 ms → Ticker auf 60 Hz → `stepWave` ohne Allokationen.

**Baseline (idle, statisches Wallpaper):** plasmashell 44 Ticks/5 s (~8.8 %),
kwin_wayland 58 Ticks/5 s (~11.6 %).


## Zurückgerollt: grobe Bewegungsmaske (`fc42c7a` -> Revert `be1d7b8`)

Die Maske hat den Maus-Effekt komplett verschluckt: der Skip-Pfad griff
offenbar überall, auch in bewegten Zellen. Ein Burst-Test zeigt das direkt –
mit Maske ~29 Pixel Differenz, ohne Maske ~54.800 Pixel. Die Idee bleibt
richtig, die Umsetzung braucht eine Verifikation mit echter Mausbewegung,
bevor sie wieder auf `main` darf. Der Zwischenstand (Maske pro Zelle) liegt
als Stash (`git stash list`).

Ursprünglicher Stand:

- `GlyphField.qml`: zweites Canvas `motionMask` (Zellen/4) markiert jeden
  4×4-Block, der eine verschobene Zelle innerhalb ±3 Zellen enthält;
  `ShaderEffectSource motionMaskTex`, Update zusammen mit `videoDisplace`.
- `VideoField.qml`: `motionSource`, `motionEnabled`, `motionGrid`.
- `recolor.frag`: `useMotion`/`motionGrid`; in Ruheblöcken läuft die Schleife
  nur über die eigene Zelle (`lo = hi = 0`).

### Messung (Klick-Sturm, 8 s, Burst an, 3 Läufe)

| | GPU | plasmashell-Ticks | kwin-Ticks |
|---|---|---|---|
| Maske aus | 45–47 % | 533–648 | 111–149 |
| Maske an | 20–27 % | 431–449 | 89–98 |

Ruhebild mit/ohne Maske: **0 Pixel Differenz** (ImageMagick AE, Panel
ausgeschnitten).

Der Klick-Sturm ist ein Surrogat für echte Mausbewegung: auch er verschiebt
nur einen Ring von Zellen, also markiert die Maske nur einen kleinen Teil des
Bildes – der reale Hover-Effekt verhält sich gleich.
