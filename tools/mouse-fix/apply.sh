#!/usr/bin/env bash
# Apply the ASCII Wake mouse/click safety fix on its own branch.
#
# What it changes:
#   1. asciiwake_bridge.py  SetPaused signal body (stops the DBus tracebacks)
#   2. main.qml             global -> screen-local pointer mapping
#   3. asciiwake-bridge.js  reload guard (no double timers)
#   4. load script          loads the click effect only when it is not active
#   5. effect/metadata.json drops the explicit plugin Id
#
# Rollback at any time:  ./rollback.sh   (or: git -C <repo> switch main)
set -euo pipefail

REPO="${REPO:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)}"
BRANCH="${BRANCH:-experiment/mouse-click-safe}"
BASE="${BASE:-187a263}"
WALL="${WALL:-$HOME/.local/share/plasma/wallpapers/org.fj.asciiwake}"
BRIDGE="${BRIDGE:-$HOME/.local/share/camoufox-mcp/tools/asciiwake_bridge.py}"
JS="${JS:-$HOME/.local/share/kwin/scripts/asciiwake-bridge.js}"
LOADER="${LOADER:-$HOME/.local/bin/asciiwake-load-script.sh}"
HERE="$(cd "$(dirname "$0")" && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACK="${BACK:-$HOME/.local/share/kwin-asciiwake-backup/mouse-fix-$STAMP}"

uid="$(id -u)"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$uid/bus}"

say() { printf '%s\n' "== $*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

say "preflight"
[ -d "$REPO/.git" ] || die "kein Repo: $REPO"
[ -f "$WALL/contents/ui/main.qml" ] || die "Wallpaper fehlt: $WALL"
[ -f "$BRIDGE" ] || die "Bridge fehlt: $BRIDGE"
[ -f "$JS" ] || die "KWin-Skript fehlt: $JS"
[ -f "$LOADER" ] || die "Loader fehlt: $LOADER"
[ -z "$(git -C "$REPO" status --porcelain)" ] || die "Arbeitsbaum ist nicht sauber"
git -C "$REPO" rev-parse --verify "$BASE" >/dev/null 2>&1 || die "Basis-Commit $BASE fehlt"

say "backup -> $BACK"
mkdir -p "$BACK/wall/contents/ui" "$BACK/kwin-scripts"
cp -a "$WALL/contents/ui/main.qml" "$BACK/wall/contents/ui/main.qml"
cp -a "$BRIDGE" "$BACK/asciiwake_bridge.py"
cp -a "$JS" "$BACK/kwin-scripts/asciiwake-bridge.js"
cp -a "$LOADER" "$BACK/asciiwake-load-script.sh"
printf 'base=%s\nbranch=%s\n' "$BASE" "$BRANCH" > "$BACK/baseline.txt"
sha256sum "$WALL/contents/ui/main.qml" "$BRIDGE" "$JS" "$LOADER" >> "$BACK/baseline.txt"

say "branch $BRANCH"
if git -C "$REPO" show-ref --verify --quiet "refs/heads/$BRANCH"; then
  git -C "$REPO" switch "$BRANCH" >/dev/null
else
  git -C "$REPO" switch -c "$BRANCH" "$BASE" >/dev/null
fi

say "patch"
if git -C "$REPO" log --format=%s -1 | grep -q '^Fix mouse input'; then
  echo "     Branch traegt den Fix schon, nur installieren."
else
  python3 "$HERE/patch.py" --repo "$REPO" --bridge "$BRIDGE" --wall "$WALL" \
    --js "$JS" --loader "$LOADER"
fi

say "commit"
if git -C "$REPO" status --porcelain | grep -q .; then
  git -C "$REPO" add -A
  git -C "$REPO" commit -q -m "Fix mouse input: screen-local pointer and single click-effect load

- SetPaused sent a list for a single BOOLEAN out arg (dbus_next rejects it).
- Pointer coordinates are global; subtract Screen.virtualX/virtualY so
  effects work on monitors right of the primary one.
- Stop the previous script timer on reload to avoid doubled DBus calls.
- Load asciiwakeclick only when it is not loaded; a second load made KWin
  crash in EffectsHandler::unloadEffect."
fi
git -C "$REPO" log --oneline -1

say "install runtime copies"
install -Dm644 "$REPO/wallpaper/org.fj.asciiwake/contents/ui/main.qml" "$WALL/contents/ui/main.qml"
install -Dm755 "$REPO/wallpaper/asciiwake_bridge.py" "$BRIDGE"
install -Dm644 "$REPO/wallpaper/asciiwake-bridge.js" "$JS"
install -Dm755 "$REPO/wallpaper/asciiwake-load-script.sh" "$LOADER"

say "restart bridge"
if systemctl --user restart asciiwake-bridge.service 2>/dev/null; then
  sleep 1
else
  echo "WARN: systemctl --user nicht erreichbar; Bridge laeuft noch mit alter Datei." >&2
fi

say "reload KWin script"
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript asciiwake-bridge >/dev/null 2>&1 || true
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$JS" asciiwake-bridge >/dev/null 2>&1 || true
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.start >/dev/null 2>&1 || true

say "verify"
fail=0
pong="$(qdbus6 org.fj.AsciiWake /org/fj/AsciiWake org.fj.AsciiWake.Ping 2>/dev/null || true)"
[ "$pong" = "pong" ] && echo "OK   bridge antwortet" || { echo "FAIL bridge antwortet nicht"; fail=1; }
loaded="$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded asciiwakeclick 2>/dev/null || true)"
echo "     Klick-Effekt geladen: $loaded"
script="$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded asciiwake-bridge 2>/dev/null || true)"
[ "$script" = "true" ] && echo "OK   KWin-Skript geladen" || { echo "FAIL KWin-Skript nicht geladen"; fail=1; }

# The old bridge threw SignatureBodyMismatchError on every SetPaused call.
qdbus6 org.fj.AsciiWake /org/fj/AsciiWake org.fj.AsciiWake.SetPaused false >/dev/null 2>&1 || true
qdbus6 org.fj.AsciiWake /org/fj/AsciiWake org.fj.AsciiWake.SetPaused true >/dev/null 2>&1 || true
sleep 1
recent="$(journalctl --user -u asciiwake-bridge --since '6 seconds ago' -o cat 2>/dev/null || true)"
if printf '%s' "$recent" | grep -q SignatureBodyMismatchError; then
  echo "FAIL SetPaused wirft weiterhin SignatureBodyMismatchError"; fail=1
elif printf '%s' "$recent" | grep -q 'paused='; then
  echo "OK   SetPaused ohne Traceback, Bridge hat den Aufruf gesehen"
else
  echo "WARN SetPaused: kein Log-Eintrag gesehen (Bridge-Restart verzoegert?)"
fi

echo
say "done (branch $BRANCH)"
git -C "$REPO" status -sb | head -3
echo "Rollback: $HERE/rollback.sh   (Backup: $BACK)"
echo "Hinweis: main.qml wird erst nach einem plasmashell-Neustart aktiv."
exit "$fail"
