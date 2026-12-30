#!/usr/bin/env bash
# Loads the KWin script that forwards cursor and clicks to the bridge.
#
# The click effect is the only reliable pointer-button source: KWin 6.12
# workspace has no mouseButtons property. It is loaded only when it is not
# already active. A second loadEffect call made KWin fail the load and then
# crash in EffectsHandler::unloadEffect (journal 2026-12-02 01:53/01:56).
set -u
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/1000}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/1000/bus}"
SCRIPT="$HOME/.local/share/kwin/scripts/asciiwake-bridge.js"
QDBUS="$(command -v qdbus6 2>/dev/null || command -v qdbus-qt6 2>/dev/null || ([ -x /usr/lib/qt6/bin/qdbus ] && printf '/usr/lib/qt6/bin/qdbus') || printf 'qdbus6')"

# Keep the script (and the click effect) alive when KWin restarts. The oneshot
# invocation below still exits after one successful load; --watch is only used
# by the systemd user service.
if [[ "${1:-}" == "--watch" ]]; then
    while true; do
        if ! "$QDBUS" org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded asciiwake-bridge 2>/dev/null | grep -q true; then
            "$0" >/dev/null 2>&1 || true
        fi
        sleep 3
    done
fi

effect_enabled="$(kreadconfig6 --file kwinrc --group Plugins --key asciiwakeclickEnabled 2>/dev/null     || grep -i '^asciiwakeclickEnabled=' "$HOME/.config/kwinrc" 2>/dev/null | cut -d= -f2     || true)"

# KWin may still be starting at login (or just restarted). Both the effect and
# the script are retried until KWin answers; loadEffect is only called while
# the effect is not loaded, because a second load can crash KWin on unload.
for _ in $(seq 1 30); do
    effect_loaded="$("$QDBUS" org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded asciiwakeclick 2>/dev/null || true)"
    if [ "${effect_enabled:-true}" != "false" ] && [ "$effect_loaded" != "true" ]; then
        "$QDBUS" org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect asciiwakeclick >/dev/null 2>&1 || true
    fi
    if "$QDBUS" org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded asciiwake-bridge 2>/dev/null | grep -q true; then
        exit 0
    fi
    "$QDBUS" org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$SCRIPT" asciiwake-bridge >/dev/null 2>&1
    "$QDBUS" org.kde.KWin /Scripting org.kde.kwin.Scripting.start >/dev/null 2>&1
    "$QDBUS" org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded asciiwake-bridge 2>/dev/null | grep -q true && exit 0
    sleep 1
done
exit 1
