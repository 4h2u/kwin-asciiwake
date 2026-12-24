#!/usr/bin/env bash
# Timer entry. Checks only; does not pull, notify about KWin, or restart anything.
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
  echo "kwin mismatch: installed ${VER}, patched ${MARK:-unknown}"
else
  echo "ok ${VER:-unknown}"
fi
