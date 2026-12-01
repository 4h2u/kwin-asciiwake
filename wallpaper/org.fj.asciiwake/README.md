# ASCII Wake (Glyph-Renderer + KWin-Bridge)

Echte Zeichen statt Quads:

```bash
python3 ~/.local/share/camoufox-mcp/tools/glyph_cells.py BILD \
  --cols 200 --rows 68 --lift 0.35 \
  --out ~/.local/share/plasma/wallpapers/org.fj.asciiwake/contents/ui/glyphcells.js
systemctl --user restart plasma-plasmashell.service
```

- `--cols/--rows`: Raster; `rows ≈ 0.6 * cols * H/W`, damit Monospace-Zellen passen.
- `--lift 0..1`: hebt die Bildfarben Richtung Weiß (Lesbarkeit auf Schwarz).
- Maus: Zeichen unter dem Cursor wachsen, leuchten cyan und verglühen; Nachbarn
  reagieren schwächer. Cursor kommt von der KWin-Bridge (kein Layer-Input).

Bridge:
- `asciiwake-bridge.service` (DBus + WebSocket 127.0.0.1:8765)
- `~/.local/share/kwin/scripts/asciiwake-bridge.js`
- `~/.config/autostart/asciiwake-kwin-bridge.desktop`

## Automatische Umwandlung

Beim Auswählen des Wallpaper-Typs **ASCII Wake** (oder wenn `Image` in den
Einstellungen geändert wird) schickt das Plugin `{"convert": "<pfad>"}` an die
Bridge. Ist der Pfad leer, wird das aktuelle `org.kde.image`-Wallpaper genommen
(mit Fallback auf `~/Schreibtisch/wallpaper/`). Die Bridge rendert
`base.png` + `glyphcells.js` und startet plasmashell einmal neu (2–3 s).
Danach sendet das Plugin erneut; ein Hash verhindert die Endlosschleife.
