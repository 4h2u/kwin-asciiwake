# ASCII Wake

User-local KWin alpha patch and Plasma wallpaper. It does not replace `kwin` and never writes to `/usr`. License: GPL-2.0-or-later.

# KWin Alpha Patch für ASCII Wake

Einstieg: `./install.sh`. Rückgängig: `./uninstall.sh`. Prüfen: `./verify.sh`.
Nur `~/.local`. Ein Paket mit `provides/conflicts=kwin` gibt es nicht: der Greeter lädt Plugins aus `/usr` und bleibt sonst schwarz. `install.sh` startet KWin nicht neu.


## Warum

`QuickSceneEffect` erzeugt seine View mit `OffscreenQuickView(..., false)` —
also **ohne Alpha**. Dadurch ist jeder QML-KWin-Effekt opak und überdeckt den
Desktop schwarz. Der Patch setzt das Flag auf `true`.

```
src/effect/quickeffect.cpp
-    : OffscreenQuickView(ExportMode::Texture, false)
+    : OffscreenQuickView(ExportMode::Texture, true)
```

## Aufbau (alles user-lokal, kein /usr-Eingriff)

| Pfad | Inhalt |
|---|---|
| `~/.local/lib/kwin-alpha/libkwin.so.<ver>` | gepatchte Bibliothek |
| `~/.local/lib/qt6/plugins/kwin/effects/plugins/asciiwake2.so` | Effekt |
| `~/.local/share/kwin/effects/asciiwake/` | QML + Glyphdaten |
| `~/.local/bin/kwin-alpha-launch` | Wrapper mit Versions-Check |
| `~/.config/systemd/user/plasma-kwin_wayland.service.d/55-kwin-alpha.conf` | ExecStart-Override |
| `~/.local/share/kwin-alpha/version` | gebaute KWin-Version |

## Update-Strategie

1. Pacman updatet `kwin` normal. Die gepatchte Lib liegt **nicht** in `/usr`
   und wird nicht überschrieben.
2. Beim nächsten KWin-Start vergleicht `kwin-alpha-launch` die installierte
   KWin-Version mit `~/.local/share/kwin-alpha/version`.
   - **gleich** → `LD_LIBRARY_PATH` + `QT_PLUGIN_PATH` werden gesetzt,
     gepatchte Lib und Effekt werden geladen.
   - **ungleich** → Fallback auf die System-Lib, Effekt wird **nicht** geladen,
     Notification „Patch veraltet". Kein Crash durch ABI-Mismatch.
3. `kwin-alpha-check.timer` prüft alle 6 h und nach dem Boot und erinnert.
4. Nach dem Update:
   ```bash
   ./install.sh
   ```
   Das baut Lib + Effekt aus dem passenden KDE-Tag neu und setzt den Marker.
   Nächster KWin-Start (Logout/Login oder Dienst-Restart) nutzt den Patch.

## Rollback

```bash
./uninstall.sh
# nimmt Drop-in, Timer, Plugin, Lib und Hash-Marker unter ~/.local weg
```
Danach startet KWin wieder die System-Lib; der Effekt wird nicht geladen.

## Build-Abhängigkeiten

Einmalig (pacman): `plasma-wayland-protocols`, `wayland-protocols`,
`cmake`, `ninja`, `extra-cmake-modules`, KWin-Header (im `kwin`-Paket).

## Nach einem KWin-Update

Pacman ersetzt `/usr/lib/libkwin.so.*` durch die Originalversion. Das ist
gewollt: der Greeter muss die System-Lib behalten. Der Effekt startet nur,
wenn die **gemappte** Lib unter `kwin-alpha` liegt und ihr Hash zu
`~/.local/share/kwin-alpha/lib.sha256` passt. Neu bauen:

```bash
./install.sh
```

Das Skript schreibt nur nach `~/.local`. Nie `libkwin` oder `asciiwake2.so`
nach `/usr` legen: der Greeter lädt Plugins von dort und bleibt schwarz.
