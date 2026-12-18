# Maus-Fix (Branch `experiment/mouse-click-safe`)

Basis: `187a263` (main, letzter als stabil bestätigter Build).

## Was hier drin ist

| Datei | Änderung | Wirkt |
|---|---|---|
| `wallpaper/asciiwake_bridge.py` | `SetPaused` gibt `bool` statt `[bool]` zurück | sofort (Bridge-Neustart) |
| `wallpaper/asciiwake-bridge.js` | alter QTimer wird vor dem Neuaufbau gestoppt | sofort (Skript-Reload) |
| `wallpaper/asciiwake-load-script.sh` | lädt `asciiwakeclick` nur, wenn nicht schon aktiv | ab nächstem Login |
| `wallpaper/org.fj.asciiwake/contents/ui/main.qml` | globale → bildschirm-lokale Cursor-Koordinaten | nur mit >1 Monitor |
| `effect/metadata.json` | explizite Plugin-`Id` entfernt | erst nach Neubau des `.so` |

## Verifiziert

- `Ping` → `pong`; `SetPaused false/true` erzeugt keinen
  `SignatureBodyMismatchError` mehr (vorher bei jedem Fullscreen-Wechsel).
- KWin-Skript und Klick-Effekt geladen; `plasmashell` neu gestartet (PID
  487823 → 503981), Wallpaper rendert, keine QML-Fehler im Journal.
- Synthetischer Klick (`SetClick 960 600`) löst die Welle sichtbar aus
  (Screenshot-Diff 373513 Pixel).

## Rollback

```bash
tools/mouse-fix/rollback.sh            # Repo + installierte Dateien auf den Tag stable
git -C "$REPO" switch main             # zurück zur neuen Version
```

`rollback.sh` und `apply.sh` leiten das Repo aus ihrem eigenen Pfad ab
(`tools/mouse-fix/../../`). Liegt das Checkout woanders, reicht
`REPO=/pfad/zum/repo tools/mouse-fix/rollback.sh`.

Der Rollback benutzt den gleitenden Tag `stable` (aktuell `e3f49de`, letzter bestätigter Build) und
stellt Wallpaper, Shader, Bridge, KWin-Skript und Loader daraus wieder her.

## Offen

- `asciiwakeclick.so` stürzt beim **Entladen** weiterhin in
  `EffectsHandler::unloadEffect` ab (SIGSEGV). Der Fix verhindert nur den
  zweiten `loadEffect`, nicht den Unload selbst.
- Effektfarbe: bewegte Zellen bekommen jetzt die volle Neon-Farbe des
  gewählten Hue (gesättigt, heller Kern, weicher Halo); ruhende Zeichen
  behalten ihre Bildfarbe.
