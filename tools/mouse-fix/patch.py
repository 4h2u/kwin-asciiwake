#!/usr/bin/env python3
"""Mouse/click safety fix for ASCII Wake.

Drei Eingriffe, alle mit exakt einem Anker (sonst Abbruch):

1. Bridge: `SetPaused` sendet ein DBus-BOOLEAN-Signal mit Liste als Body.
   dbus_next verlangt bei genau einem Out-Arg den Wert selbst.
   Folge: jeder Fullscreen-Wechsel warf eine SignatureBodyMismatchError.
2. Wallpaper-QML: KWin liefert globale Cursor-Koordinaten. Ohne Abzug von
   Screen.virtualX/virtualY landen Maus-Effekte auf dem zweiten Monitor
   außerhalb des Rasters (und wirkten dort überhaupt nicht).
3. KWin-Skript: beim Reload blieb der alte QTimer stehen (doppelte
   DBus-Aufrufe). Ausserdem wird der Klick-Effekt nur noch geladen, wenn er
   nicht schon aktiv ist (zweiter loadEffect -> SIGSEGV in unloadEffect).
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

LOADER = """#!/usr/bin/env bash
# Loads the KWin script that forwards cursor and clicks to the bridge.
#
# The click effect is the only reliable pointer-button source: KWin 6.12
# workspace has no mouseButtons property. It is loaded only when it is not
# already active. A second loadEffect call made KWin fail the load and then
# crash in EffectsHandler::unloadEffect (journal 2026-12-02 01:53/01:56).
set -u
uid="$(id -u)"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$uid/bus}"
SCRIPT="$HOME/.local/share/kwin/scripts/asciiwake-bridge.js"

effect_enabled="$(kreadconfig6 --file kwinrc --group Plugins --key asciiwakeclickEnabled 2>/dev/null \
    || grep -i '^asciiwakeclickEnabled=' "$HOME/.config/kwinrc" 2>/dev/null | cut -d= -f2 \
    || true)"
effect_loaded="$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded asciiwakeclick 2>/dev/null || true)"
if [ "${effect_enabled:-true}" != "false" ] && [ "$effect_loaded" != "true" ]; then
    qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect asciiwakeclick >/dev/null 2>&1 || true
fi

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
"""

PATCHES = [
    # (label, relative repo path, runtime path, old, new)
    (
        "bridge SetPaused signal",
        "wallpaper/asciiwake_bridge.py",
        "BRIDGE",
        "        return [bool(paused)]\n",
        "        return bool(paused)\n",
    ),
    (
        "QML screen offset",
        "wallpaper/org.fj.asciiwake/contents/ui/main.qml",
        "WALL/contents/ui/main.qml",
        """                if (p.click && p.x !== undefined) {
                    field.click(p.x * field.width / Math.max(1, Screen.width),
                               p.y * field.height / Math.max(1, Screen.height))
                } else if (p.x !== undefined) {
                    field.note(p.x * field.width / Math.max(1, Screen.width),
                               p.y * field.height / Math.max(1, Screen.height))
                }
""",
        """                // KWin reports global cursor coordinates. Without the
                // screen offset a pointer on the second monitor maps outside
                // the grid and the effect never fires there.
                var vx = Screen.virtualX !== undefined ? Screen.virtualX : 0
                var vy = Screen.virtualY !== undefined ? Screen.virtualY : 0
                var lx = (p.x - vx) * field.width / Math.max(1, Screen.width)
                var ly = (p.y - vy) * field.height / Math.max(1, Screen.height)
                if (p.click && p.x !== undefined) {
                    field.click(lx, ly)
                } else if (p.x !== undefined) {
                    field.note(lx, ly)
                }
""",
    ),
    (
        "KWin script reload guard",
        "wallpaper/asciiwake-bridge.js",
        "JS",
        "var asciiwakeTimer = new QTimer();\n",
        """// KWin scripting keeps the global object across a script reload. Without
// this guard the old timer keeps running and every DBus call happens twice.
if (typeof asciiwakeTimer !== "undefined" && asciiwakeTimer)
    asciiwakeTimer.stop();
var asciiwakeTimer = new QTimer();
""",
    ),
    (
        "effect metadata Id",
        "effect/metadata.json",
        None,
        '    "Id": "asciiwakeclick",\n',
        "",
    ),
]


def validate(path: Path, old: str, label: str) -> str:
    if not path.is_file():
        sys.exit(f"MISSING {label}: {path}")
    text = path.read_text(encoding="utf-8")
    count = text.count(old)
    if count != 1:
        sys.exit(f"ANCHOR FAIL {label}: {path} expected 1 match, found {count}")
    return text


def patch(path: Path, old: str, new: str, label: str, dry: bool) -> None:
    text = validate(path, old, label)
    if dry:
        print(f"ok    {label}: {path}")
        return
    path.write_text(text.replace(old, new), encoding="utf-8")
    print(f"write {label}: {path}")


def write_loader(path: Path, dry: bool) -> None:
    if dry:
        print(f"ok    loader: {path}")
        return
    path.write_text(LOADER, encoding="utf-8")
    path.chmod(0o755)
    print(f"write loader: {path}")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", required=True)
    ap.add_argument("--bridge", required=True, help="runtime asciiwake_bridge.py")
    ap.add_argument("--wall", required=True, help="runtime wallpaper package dir")
    ap.add_argument("--js", required=True, help="runtime asciiwake-bridge.js")
    ap.add_argument("--loader", required=True, help="runtime asciiwake-load-script.sh")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    repo = Path(args.repo)
    runtime = {
        "BRIDGE": Path(args.bridge),
        "WALL/contents/ui/main.qml": Path(args.wall) / "contents/ui/main.qml",
        "JS": Path(args.js),
    }

    for label, rel, rt, old, new in PATCHES:
        patch(repo / rel, old, new, f"{label} (repo)", args.dry_run)
        if rt:
            patch(runtime[rt], old, new, f"{label} (installed)", args.dry_run)

    write_loader(repo / "wallpaper/asciiwake-load-script.sh", args.dry_run)
    write_loader(Path(args.loader), args.dry_run)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
