#!/usr/bin/env bash
# Removes the user patch. The system libkwin stays.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=common.sh
source "$ROOT/common.sh"

DRY=0
DROPIN_ONLY=0
usage() {
  cat <<'EOF'
usage: uninstall.sh [--dry-run] [--dropin-only]

Removes the launcher, drop-in, timer, plugin, patched library, wallpaper
plugin, bridge, and hash marker under ~/.local. /usr/lib/libkwin.so.* stays.
KWin is not restarted. Log out and back in afterwards.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --dropin-only) DROPIN_ONLY=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
  echo "not as root." >&2
  exit 2
fi

PREFIX="$(kwin_alpha_prefix)"
refuse_prefix "$PREFIX"

DROPIN_D="$HOME/.config/systemd/user/plasma-kwin_wayland.service.d"
UNIT_D="$HOME/.config/systemd/user"
paths=(
  "$DROPIN_D/55-kwin-alpha.conf"
  "$DROPIN_D/60-asciiwake-plugin.conf"
  "$UNIT_D/kwin-alpha-check.service"
  "$UNIT_D/kwin-alpha-check.timer"
  "$PREFIX/bin/kwin-alpha-launch"
)
if [[ "$DROPIN_ONLY" -eq 0 ]]; then
  paths+=(
    "$PREFIX/lib/qt6/plugins/kwin/effects/plugins/asciiwake2.so"
    "$PREFIX/lib/qt6/plugins/kwin/effects/plugins/asciiwakeclick.so"
    "$PREFIX/lib/qt6/plugins/kwin/effects/plugins/asciiwake.so"
    "$PREFIX/lib/qt6/plugins/kwin/effects/plugins/winborder43.so"
    "$PREFIX/share/kwin/effects/asciiwake"
    "$PREFIX/lib/kwin-alpha"
    "$PREFIX/share/kwin-alpha"
    "$HOME/.local/share/plasma/wallpapers/org.fj.asciiwake"
    "$HOME/.local/share/kwin/scripts/asciiwake-bridge.js"
    "$HOME/.config/autostart/asciiwake-kwin-bridge.desktop"
    "$UNIT_D/asciiwake-bridge.service"
    "$UNIT_D/asciiwake-kwin-watch.service"
    "$PREFIX/bin/asciiwake-load-script.sh"
    "$PREFIX/bin/kwin-asciiwake-update"
    "$PREFIX/bin/asciiwake-settings"
    "$PREFIX/bin/asciiwake-installer"
    "$HOME/.local/share/applications/asciiwake-settings.desktop"
    "$HOME/.local/share/applications/asciiwake-installer.desktop"
    "$HOME/.local/share/icons/hicolor/256x256/apps/asciiwake-settings.png"
    "$PREFIX/bin/deskclear"
    "$HOME/.local/share/applications/deskclear.desktop"
    "$PREFIX/bin/akzent"
    "$PREFIX/bin/darkwater"
    "$HOME/.local/share/applications/akzent.desktop"
    "$HOME/.local/share/akzent"
  )
  shopt -s nullglob
  for old in "$PREFIX/lib/qt6/plugins/kwin/effects/plugins/"asciiwake*.so.disabled-*; do
    paths+=("$old")
  done
  shopt -u nullglob
fi

echo "Rollback. KWin is not restarted"
for p in "${paths[@]}"; do
  refuse_dest "$p"
  if [[ -e "$p" || -L "$p" ]]; then
    echo "  remove  $p"
  else
    echo "  missing  $p"
  fi
done
if [[ -f /usr/lib/libkwin.so.6 ]]; then
  echo "  kept  /usr/lib/libkwin.so.6 -> $(readlink /usr/lib/libkwin.so.6)"
fi

if [[ "$DRY" -eq 1 ]]; then
  echo "dry-run: nothing removed"
  exit 0
fi

if systemctl --user disable --now kwin-alpha-check.timer 2>/dev/null; then
  true
fi
if [[ "$DROPIN_ONLY" -eq 0 ]]; then
  systemctl --user disable --now asciiwake-bridge.service 2>/dev/null || true
  systemctl --user disable --now asciiwake-kwin-watch.service 2>/dev/null || true
fi
for p in "${paths[@]}"; do
  rm -rf "$p"
done

if [[ "$DROPIN_ONLY" -eq 0 ]] && command -v kwriteconfig6 >/dev/null 2>&1; then
  kwriteconfig6 --file kwinrc --group Plugins --key asciiwakeclickEnabled false
  kwriteconfig6 --file kwinrc --group Plugins --key asciiwake2Enabled false
  kwriteconfig6 --file kwinrc --group Plugins --key asciiwakeEnabled false
fi

systemctl --user daemon-reload 2>/dev/null || true
echo "OK. System libkwin untouched. Log out and back in for the stock compositor."
