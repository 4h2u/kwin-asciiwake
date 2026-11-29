#!/usr/bin/env bash
# Load the KWin script that sends the cursor to the bridge.
uid="$(id -u)"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$uid/bus}"
SCRIPT="$HOME/.local/share/kwin/scripts/asciiwake-bridge.js"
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
