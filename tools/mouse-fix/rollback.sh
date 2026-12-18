#!/usr/bin/env bash
# Roll the mouse/neon change back to the last stable build.
#
#   ./rollback.sh
#
# The repository is checked out detached at the tag below, the installed
# wallpaper/shaders/bridge/script are replaced with that exact version, and
# the bridge + KWin script are reloaded. main keeps the new version; return
# with:  git -C <repo> switch main
set -euo pipefail

REPO="${REPO:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)}"
BASE="${BASE:-stable}"
WALL="${WALL:-$HOME/.local/share/plasma/wallpapers/org.fj.asciiwake}"
BRIDGE="${BRIDGE:-$HOME/.local/share/camoufox-mcp/tools/asciiwake_bridge.py}"
JS="${JS:-$HOME/.local/share/kwin/scripts/asciiwake-bridge.js}"
LOADER="${LOADER:-$HOME/.local/bin/asciiwake-load-script.sh}"

uid="$(id -u)"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$uid/bus}"

say() { printf '%s\n' "== $*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[ -d "$REPO/.git" ] || die "kein Repo: $REPO"
git -C "$REPO" rev-parse --verify "$BASE" >/dev/null 2>&1 || die "Tag/Commit fehlt: $BASE"
[ -z "$(git -C "$REPO" status --porcelain)" ] || die "Arbeitsbaum ist nicht sauber"

say "repo -> $BASE (detached)"
git -C "$REPO" switch --detach "$BASE" >/dev/null
git -C "$REPO" log --oneline -1

SRC="$REPO/wallpaper/org.fj.asciiwake/contents"
say "installierte Dateien zurueck"
install -Dm644 "$SRC/ui/main.qml" "$WALL/contents/ui/main.qml"
install -Dm644 "$SRC/ui/GlyphField.qml" "$WALL/contents/ui/GlyphField.qml"
install -Dm644 "$SRC/shaders/recolor.frag" "$WALL/contents/shaders/recolor.frag"
install -Dm644 "$SRC/shaders/recolor.frag.qsb" "$WALL/contents/shaders/recolor.frag.qsb"
install -Dm644 "$SRC/ui/shaders/recolor.frag.qsb" "$WALL/contents/ui/shaders/recolor.frag.qsb"
install -Dm755 "$REPO/wallpaper/asciiwake_bridge.py" "$BRIDGE"
install -Dm644 "$REPO/wallpaper/asciiwake-bridge.js" "$JS"
install -Dm755 "$REPO/wallpaper/asciiwake-load-script.sh" "$LOADER"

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
echo
echo "Rollback fertig (Repo detached auf $BASE). main behaelt die neue Version:"
echo "  git -C $REPO switch main"
echo "Neon- und QML-Aenderungen wirken erst nach einem plasmashell-Neustart."
