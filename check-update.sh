#!/usr/bin/env bash
# Timer entry. Notifies. Does not pull and does not restart anything.
set -euo pipefail
cmd="$HOME/.local/bin/kwin-asciiwake-update"
if [[ -x "$cmd" ]]; then
  exec "$cmd" --check
fi
if [[ -x "$HOME/.local/share/kwin-alpha/update.sh" ]]; then
  exec "$HOME/.local/share/kwin-alpha/update.sh" --check
fi
HERE="$(cd "$(dirname "$0")" && pwd)"
if [[ -f "$HERE/common.sh" ]]; then
  source "$HERE/common.sh"
else
  source "$HOME/.local/share/kwin-alpha/common.sh"
fi
VER="$(kwin_version || true)"
MARK="$(cat "$HOME/.local/share/kwin-alpha/version" 2>/dev/null || true)"
if [[ -n "$VER" && "$VER" != "$MARK" ]]; then
  notify-send -a "ASCII Wake" "KWin update: $VER" \
    "The overlay is off. Run install.sh from the checkout. It does not restart KWin." \
    2>/dev/null || true
else
  echo "ok ${VER:-unknown}"
fi
