#!/usr/bin/env bash
# Roll the ASCII Wake mouse fix back to the stable build.
#
#   ./rollback.sh                 # newest backup, branch main
#   ./rollback.sh <backup-dir>    # explicit backup
#
# The experiment stays on its branch; main and the installed files return to
# the state before apply.sh ran.
set -euo pipefail

REPO="${REPO:-/home/fj/Schreibtisch/kwin-alpha-patch}"
WALL="${WALL:-$HOME/.local/share/plasma/wallpapers/org.fj.asciiwake}"
BRIDGE="${BRIDGE:-$HOME/.local/share/camoufox-mcp/tools/asciiwake_bridge.py}"
JS="${JS:-$HOME/.local/share/kwin/scripts/asciiwake-bridge.js}"
LOADER="${LOADER:-$HOME/.local/bin/asciiwake-load-script.sh}"
BASE="${BASE:-187a263}"

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/1000}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/1000/bus}"

say() { printf '%s\n' "== $*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

BACK="${1:-}"
if [ -z "$BACK" ]; then
  BACK="$(ls -1dt "$HOME/.local/share/kwin-asciiwake-backup"/mouse-fix-* 2>/dev/null | head -1 || true)"
fi
[ -n "$BACK" ] && [ -d "$BACK" ] || die "kein Backup gefunden (erwartet unter ~/.local/share/kwin-asciiwake-backup/mouse-fix-*)"

say "rollback aus $BACK"
cat "$BACK/baseline.txt" 2>/dev/null || true

say "repo -> main"
git -C "$REPO" switch main >/dev/null
[ "$(git -C "$REPO" rev-parse --short HEAD)" = "$BASE" ] \
  && echo "OK   main ist $BASE" \
  || echo "WARN main ist $(git -C "$REPO" rev-parse --short HEAD), erwartet $BASE"

say "installierte Dateien zurueck"
install -Dm644 "$BACK/wall/contents/ui/main.qml" "$WALL/contents/ui/main.qml"
install -Dm755 "$BACK/asciiwake_bridge.py" "$BRIDGE"
install -Dm644 "$BACK/kwin-scripts/asciiwake-bridge.js" "$JS"
install -Dm755 "$BACK/asciiwake-load-script.sh" "$LOADER"

say "bridge neu starten"
systemctl --user restart asciiwake-bridge.service 2>/dev/null \
  || echo "WARN systemctl --user nicht erreichbar" >&2
sleep 1

say "KWin-Skript neu laden"
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript asciiwake-bridge >/dev/null 2>&1 || true
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$JS" asciiwake-bridge >/dev/null 2>&1 || true
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.start >/dev/null 2>&1 || true

say "verify"
[ "$(qdbus6 org.fj.AsciiWake /org/fj/AsciiWake org.fj.AsciiWake.Ping 2>/dev/null || true)" = "pong" ] \
  && echo "OK   bridge antwortet" || echo "FAIL bridge antwortet nicht"
echo "     Effekt geladen: $(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded asciiwakeclick 2>/dev/null || true)"
echo "     Skript geladen: $(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded asciiwake-bridge 2>/dev/null || true)"
echo
echo "Rollback fertig. main.qml wirkt erst nach einem plasmashell-Neustart."
