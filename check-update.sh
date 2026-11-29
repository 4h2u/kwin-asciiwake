#!/usr/bin/env bash
set -euo pipefail
VER="$(pacman -Q kwin | awk '{print $2}' | cut -d- -f1)"
MARK="$(cat "$HOME/.local/share/kwin-alpha/version" 2>/dev/null || true)"
ROOT="$(cd "$(dirname "$0")" && pwd)"
if [[ "$VER" != "$MARK" ]]; then
  notify-send -a "KWin Alpha" "KWin update: $VER" \
    "Overlay is off. Run $ROOT/install.sh." 2>/dev/null || true
else
  echo "ok $VER"
fi
