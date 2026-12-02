#!/usr/bin/env bash
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/1000}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/1000/bus}"
SCRIPT="$HOME/.local/share/kwin/scripts/asciiwake-bridge.js"
# The click effect is the only reliable pointer-button source (no workspace.mouseButtons in KWin 6.12).
qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect asciiwakeclick >/dev/null 2>&1 || true
for _ in $(seq 1 30); do
  if qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded asciiwake-bridge 2>/dev/null | grep -q true; then
    exit 0
  fi
  qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$SCRIPT" asciiwake-bridge >/dev/null 2>&1
  qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.start >/dev/null 2>&1
  qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded asciiwake-bridge 2>/dev/null | grep -q true && exit 0
  sleep 1
done
exit 1
