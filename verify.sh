#!/usr/bin/env bash
# Checks the user patch. Writes nothing, starts nothing.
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
plugin="$PREFIX/lib/qt6/plugins/kwin/effects/plugins/asciiwakeclick.so"
dropin="$HOME/.config/systemd/user/plasma-kwin_wayland.service.d/55-kwin-alpha.conf"
leak="$HOME/.config/systemd/user/plasma-kwin_wayland.service.d/60-asciiwake-plugin.conf"
launch="$PREFIX/bin/kwin-alpha-launch"

if [[ "$mark" == "$VER" ]]; then
  ok "version $VER"
elif [[ "${ASCIIWAKE_PENDING_MARKER:-0}" == "1" ]]; then
  ok "version marker will be committed after verification"
else
  bad "version marker '${mark:-empty}' != $VER"
fi
if [[ -f "$lib" ]]; then ok "lib $lib"; else bad "lib missing: $lib"; fi
if [[ -f "$lib" && -f "$hashf" ]]; then
  got="$(sha256sum "$lib" | awk '{print $1}')"
  want="$(awk '{print $1}' "$hashf")"
  if [[ "$got" == "$want" ]]; then ok "hash"; else bad "hash mismatch"; fi
else
  bad "hash marker missing"
fi
inputs="$PREFIX/share/kwin-alpha/lib.inputs"
if [[ -f "$inputs" ]]; then
  have_inputs="$(awk 'NR==1 {print $1}' "$inputs")"
  now_inputs="$(kwin_alpha_lib_inputs_stamp "$ROOT" || true)"
  if [[ -n "$now_inputs" && "$have_inputs" == "$now_inputs" ]]; then
    ok "lib inputs match patch.diff and build.sh"
  else
    bad "lib inputs do not match patch.diff and build.sh; run install.sh --rebuild"
  fi
else
  echo "  WARN lib input stamp missing; the next install rebuilds libkwin once"
fi
if [[ -f "$plugin" ]]; then
  if grep -q -a -F 'ASCII Wake Click' "$plugin"; then
    ok "plugin asciiwakeclick"
  else
    bad "plugin has no embedded click-effect metadata"
  fi
else
  bad "plugin missing: $plugin"
fi
if [[ -e "$PREFIX/lib/qt6/plugins/kwin/effects/plugins/asciiwake.so" ]]; then
  bad "old asciiwake.so is still on the plugin path"
else
  ok "no old asciiwake.so"
fi
if [[ -f "$launch" ]]; then ok "launcher"; else bad "launcher missing"; fi
if [[ -f "$PREFIX/share/kwin-alpha/common.sh" ]]; then ok "shared version detection"; else bad "shared version detection missing"; fi
if [[ -f "$dropin" ]] && grep -q 'kwin-alpha-launch' "$dropin"; then
  ok "drop-in"
else
  bad "drop-in missing or does not point at kwin-alpha-launch"
fi
if [[ -e "$leak" ]]; then
  bad "60-asciiwake-plugin.conf sets QT_PLUGIN_PATH unconditionally"
else
  ok "no QT_PLUGIN_PATH leak"
fi

usr_live=0
shopt -s nullglob
for p in /usr/lib/qt6/plugins/kwin/effects/plugins/asciiwake*.so; do
  echo "  FAIL greeter plugin: $p"
  usr_live=1
done
shopt -u nullglob
if [[ "$usr_live" -eq 0 ]]; then ok "no effect plugin under /usr"; else fail=1; fi
wall="$HOME/.local/share/plasma/wallpapers/org.fj.asciiwake/metadata.json"
wall_root="$HOME/.local/share/plasma/wallpapers/org.fj.asciiwake"
if [[ -f "$wall" ]] && grep -q 'org.fj.asciiwake' "$wall"; then
  ok "wallpaper plugin org.fj.asciiwake"
else
  bad "wallpaper plugin missing: $wall"
fi
wall_main="$wall_root/contents/ui/main.qml"
if [[ -f "$wall_main" ]] && grep -q 'contextualActions' "$wall_main"; then
  ok "desktop context-menu action (ASCII Wake Settings)"
else
  bad "desktop context-menu action missing from main.qml: $wall_main"
fi
# These are the tracked runtime resources, not generated conversion caches.
# Check every file so a missing QML component, font or QSB cannot pass verify.
resource_fail=0
while IFS= read -r resource; do
  if [[ -f "$wall_root/$resource" && -r "$wall_root/$resource" ]]; then
    continue
  fi
  bad "wallpaper resource missing or unreadable: $resource"
  resource_fail=1
done < <(cd "$ROOT/wallpaper/org.fj.asciiwake" && find . -type f \
  ! -name README.md -printf '%P\n' | sort)
if [[ "$resource_fail" -eq 0 ]]; then ok "wallpaper QML, shaders, fonts and images"; fi
if [[ -f "$HOME/.local/share/icons/hicolor/256x256/apps/asciiwake-settings.png" ]]; then
  ok "ASCII Wake Settings icon"
else
  bad "ASCII Wake Settings icon missing"
fi
if [[ -x "$PREFIX/bin/asciiwake-installer" && -f "$HOME/.local/share/applications/asciiwake-installer.desktop" ]]; then
  ok "ASCII Wake Installer launcher"
else
  bad "ASCII Wake Installer launcher missing"
fi
if [[ -x "$PREFIX/bin/deskclear" && -f "$HOME/.local/share/applications/deskclear.desktop" ]]; then
  ok "Desk Clear"
else
  bad "Desk Clear tool missing"
fi
if [[ -x "$PREFIX/bin/akzent" && -x "$PREFIX/bin/darkwater" && -f "$HOME/.local/share/applications/akzent.desktop" ]]; then
  ok "Akzent accent tool + Darkwater engine"
else
  bad "Akzent accent tool missing"
fi
bridge_ok=1
for module in "${ASCIIWAKE_BRIDGE_MODULES[@]}"; do
  if [[ ! -f "$PREFIX/share/kwin-alpha/bridge/$module" || ! -r "$PREFIX/share/kwin-alpha/bridge/$module" ]]; then
    bad "bridge module missing or unreadable: $module"
    bridge_ok=0
  fi
done
if [[ "$bridge_ok" -eq 1 ]]; then ok "Bridge modules"; fi
if [[ -x "$PREFIX/share/kwin-alpha/bridge/asciiwake-capture" ]]; then
  ok "native audio capture helper"
elif command -v cava >/dev/null 2>&1; then
  echo "  WARN native audio capture helper missing; Cava fallback is available"
else
  bad "native audio capture helper and Cava fallback are missing"
fi
if [[ -x "$PREFIX/share/kwin-alpha/venv/bin/python" ]] && \
   "$PREFIX/share/kwin-alpha/venv/bin/python" -c 'import dbus_next, websockets, PIL, numpy' >/dev/null 2>&1; then
  ok "Python bridge env"
else
  bad "Python bridge env missing dependencies"
fi
if [[ -x "$PREFIX/share/kwin-alpha/venv/bin/python" ]] && \
   (cd "$PREFIX/share/kwin-alpha/bridge" && \
    "$PREFIX/share/kwin-alpha/venv/bin/python" -c 'import asciiwake_bridge, glyph_cells, glyph_png, glyph_atlas, video_convert, grade' >/dev/null 2>&1); then
  ok "installed bridge and converter imports"
else
  bad "installed bridge/converter import failed"
  if [[ -x "$PREFIX/share/kwin-alpha/venv/bin/python" && -d "$PREFIX/share/kwin-alpha/bridge" ]]; then
    (cd "$PREFIX/share/kwin-alpha/bridge" && \
     "$PREFIX/share/kwin-alpha/venv/bin/python" -c 'import asciiwake_bridge, glyph_cells, glyph_png, glyph_atlas, video_convert, grade') || true
  fi
fi
if [[ -x "$PREFIX/bin/asciiwake-settings" && \
      -f "$HOME/.local/share/applications/asciiwake-settings.desktop" ]] && \
   grep -q '^Exec=asciiwake-settings$' "$HOME/.local/share/applications/asciiwake-settings.desktop"; then
  ok "ASCII Wake Settings launcher"
else
  bad "ASCII Wake Settings executable or desktop entry missing"
fi
if [[ -f "$HOME/.local/share/kwin/scripts/asciiwake-bridge.js" ]]; then
  ok "KWin script"
else
  bad "KWin script missing"
fi
unit="$HOME/.config/systemd/user/asciiwake-bridge.service"
if [[ -f "$unit" ]] && grep -q '^ExecStart=.*/venv/bin/python .*/bridge/asciiwake_bridge.py$' "$unit" && \
   grep -q '^Environment=AW_VENV=.*/venv/bin/python$' "$unit"; then
  ok "bridge service environment"
else
  bad "bridge service missing or has invalid Python/AW_VENV wiring"
fi
if systemctl --user is-active --quiet asciiwake-bridge.service 2>/dev/null; then
  ok "bridge service active"
elif [[ "${ASCIIWAKE_PENDING_MARKER:-0}" == "1" ]]; then
  ok "bridge service will be started after verification"
else
  bad "bridge service is not active; desktop settings/context action cannot reach it"
fi
unit="$HOME/.config/systemd/user/asciiwake-kwin-watch.service"
if [[ -f "$unit" && -x "$PREFIX/bin/asciiwake-load-script.sh" ]] && \
   grep -q '^ExecStart=.*/bin/asciiwake-load-script.sh --watch$' "$unit"; then
  ok "KWin script watcher service"
else
  bad "KWin script watcher service or loader missing"
fi
if [[ -f "$HOME/.config/systemd/user/kwin-alpha-check.service" && \
      -f "$HOME/.config/systemd/user/kwin-alpha-check.timer" && \
      -x "$PREFIX/share/kwin-alpha/check-update.sh" ]]; then
  ok "update check service and timer"
else
  bad "update check service, timer or helper missing"
fi
if [[ -f "$PREFIX/lib/qt6/plugins/kwin/effects/plugins/winborder43.so" ]]; then
  ok "Window outline effect"
else
  bad "Window outline effect missing"
fi
if [[ -x "$PREFIX/bin/kwin-asciiwake-update" && -x "$PREFIX/share/kwin-alpha/update.sh" ]]; then
  ok "updater"
else
  bad "updater missing"
fi
if [[ -f /usr/lib/libkwin.so.6.8.3 || -f "/usr/lib/libkwin.so.$VER" ]]; then
  ok "system libkwin present (untouched)"
fi

if [[ "$fail" -ne 0 ]]; then
  echo "verify FAIL"
  exit 1
fi
echo "verify OK"
