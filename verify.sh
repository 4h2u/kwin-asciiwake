#!/usr/bin/env bash
# Prüft den User-Patch. Schreibt nichts, startet nichts.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=common.sh
source "$ROOT/common.sh"

PREFIX="$(kwin_alpha_prefix)"
refuse_prefix "$PREFIX"
VER="$(kwin_version)"
fail=0
ok() { printf '  OK   %s\n' "$1"; }
bad() { printf '  FAIL %s\n' "$1"; fail=1; }

echo "verify KWin $VER prefix $PREFIX"

mark="$(cat "$PREFIX/share/kwin-alpha/version" 2>/dev/null || true)"
lib="$PREFIX/lib/kwin-alpha/libkwin.so.$VER"
hashf="$PREFIX/share/kwin-alpha/lib.sha256"
plugin="$PREFIX/lib/qt6/plugins/kwin/effects/plugins/asciiwake2.so"
dropin="$HOME/.config/systemd/user/plasma-kwin_wayland.service.d/55-kwin-alpha.conf"
leak="$HOME/.config/systemd/user/plasma-kwin_wayland.service.d/60-asciiwake-plugin.conf"
launch="$PREFIX/bin/kwin-alpha-launch"

if [[ "$mark" == "$VER" ]]; then ok "version $VER"; else bad "version marker '${mark:-leer}' != $VER"; fi
if [[ -f "$lib" ]]; then ok "lib $lib"; else bad "lib fehlt: $lib"; fi
if [[ -f "$lib" && -f "$hashf" ]]; then
  got="$(sha256sum "$lib" | awk '{print $1}')"
  want="$(awk '{print $1}' "$hashf")"
  if [[ "$got" == "$want" ]]; then ok "hash"; else bad "hash weicht ab"; fi
else
  bad "hash-marker fehlt"
fi
if [[ -f "$plugin" ]]; then
  if grep -q -a -F 'asciiwake2' "$plugin"; then
    ok "plugin asciiwake2"
  else
    bad "plugin ohne eingebettete Id asciiwake2"
  fi
else
  bad "plugin fehlt: $plugin"
fi
if [[ -e "$PREFIX/lib/qt6/plugins/kwin/effects/plugins/asciiwake.so" ]]; then
  bad "alte asciiwake.so liegt noch im Plugin-Pfad"
else
  ok "keine alte asciiwake.so"
fi
if [[ -f "$launch" ]]; then ok "launcher"; else bad "launcher fehlt"; fi
if [[ -f "$dropin" ]] && grep -q 'kwin-alpha-launch' "$dropin"; then
  ok "drop-in"
else
  bad "drop-in fehlt oder zeigt nicht auf kwin-alpha-launch"
fi
if [[ -e "$leak" ]]; then
  bad "60-asciiwake-plugin.conf setzt QT_PLUGIN_PATH bedingungslos"
else
  ok "kein QT_PLUGIN_PATH-Leck"
fi

usr_live=0
shopt -s nullglob
for p in /usr/lib/qt6/plugins/kwin/effects/plugins/asciiwake*.so; do
  echo "  FAIL Greeter-Plugin: $p" 
  usr_live=1
done
shopt -u nullglob
if [[ "$usr_live" -eq 0 ]]; then ok "kein Effekt-Plugin unter /usr"; else fail=1; fi
wall="$HOME/.local/share/plasma/wallpapers/org.fj.asciiwake/metadata.json"
if [[ -f "$wall" ]] && grep -q 'org.fj.asciiwake' "$wall"; then
  ok "Wallpaper-Plugin org.fj.asciiwake"
else
  bad "Wallpaper-Plugin fehlt: $wall"
fi
if [[ -x "$PREFIX/share/kwin-alpha/bridge/asciiwake_bridge.py" ]]; then
  ok "Bridge"
else
  bad "Bridge fehlt"
fi
if [[ -f "$HOME/.local/share/kwin/scripts/asciiwake-bridge.js" ]]; then
  ok "KWin-Script"
else
  bad "KWin-Script fehlt"
fi
if [[ -f /usr/lib/libkwin.so.6.8.3 || -f "/usr/lib/libkwin.so.$VER" ]]; then
  ok "System-libkwin vorhanden (nicht angefasst)"
fi

if [[ "$fail" -ne 0 ]]; then
  echo "verify FAIL"
  exit 1
fi
echo "verify OK"
