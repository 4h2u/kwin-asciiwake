#!/usr/bin/env bash
# User-local installer. Builds nothing into /usr. Does not restart KWin.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=common.sh
source "$ROOT/common.sh"

DRY=0
UI=0
REBUILD=0
ENABLE=1
SKIP_DEPS=0
usage() {
  cat <<'EOF'
usage: install.sh [--ui] [--dry-run] [--rebuild] [--no-enable] [--skip-deps]

Builds the patched libkwin and asciiwakeclick under ~/.local only, and installs
the launcher, the systemd drop-in, and the hash marker. It does not restart
KWin. Log out and back in afterwards.

  --ui         open the graphical installer instead of installing now
  --dry-run    print the plan, write nothing
  --rebuild    rebuild libkwin even when the version and hash already match
  --no-enable  do not touch kwinrc
  --skip-deps  do not install missing system packages automatically
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ui) UI=1 ;;
    --dry-run) DRY=1 ;;
    --rebuild) REBUILD=1 ;;
    --no-enable) ENABLE=0 ;;
    --skip-deps) SKIP_DEPS=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

if [[ "$UI" -eq 1 ]]; then
  exec "$ROOT/asciiwake-installer"
fi

if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
  echo "not as root. The patch belongs in \$HOME/.local, not in /usr." >&2
  exit 2
fi

PREFIX="$(kwin_alpha_prefix)"
refuse_prefix "$PREFIX"

VER="$(kwin_version)"
LIB="$PREFIX/lib/kwin-alpha/libkwin.so.$VER"
HASHF="$PREFIX/share/kwin-alpha/lib.sha256"
PLUGIN="$PREFIX/lib/qt6/plugins/kwin/effects/plugins/asciiwakeclick.so"
DROPIN="$HOME/.config/systemd/user/plasma-kwin_wayland.service.d/55-kwin-alpha.conf"
LEAK="$HOME/.config/systemd/user/plasma-kwin_wayland.service.d/60-asciiwake-plugin.conf"
UNIT_D="$HOME/.config/systemd/user"

for dest in "$LIB" "$PLUGIN" "$PREFIX/bin/kwin-alpha-launch" "$DROPIN"; do
  refuse_dest "$dest"
done

lib_ok=0
if [[ "$REBUILD" -eq 0 && -f "$LIB" && -f "$HASHF" ]]; then
  mark="$(cat "$PREFIX/share/kwin-alpha/version" 2>/dev/null || true)"
  got="$(sha256sum "$LIB" | awk '{print $1}')"
  want="$(awk '{print $1}' "$HASHF")"
  if [[ "$mark" == "$VER" && "$got" == "$want" ]]; then
    lib_ok=1
  fi
fi

echo "KWin $VER -> $PREFIX"
if [[ "$lib_ok" -eq 1 ]]; then
  echo "libkwin hash matches, effect and wiring only"
else
  echo "rebuilding libkwin"
fi
echo "Wallpaper org.fj.asciiwake -> ~/.local/share/plasma/wallpapers"

if [[ "$DRY" -eq 1 ]]; then
  if [[ "$SKIP_DEPS" -eq 0 ]]; then
    ensure_system_dependencies --dry-run || true
  fi
  echo "dry-run: nothing written"
  exit 0
fi

if [[ "$SKIP_DEPS" -eq 0 ]]; then
  ensure_system_dependencies
fi

for cmd in cmake ninja git patchelf python3 rustc cc ar pkg-config; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "missing: $cmd" >&2
    if command -v pacman >/dev/null 2>&1; then
      echo "sudo pacman -S --needed cmake ninja extra-cmake-modules git patchelf python plasma-wayland-protocols wayland-protocols vulkan-headers rust gcc binutils pkgconf libpipewire pipewire" >&2
    else
      echo "install CMake, Ninja, Git, patchelf, Python 3, extra-cmake-modules and Wayland protocol headers with your package manager" >&2
    fi
    exit 1
  fi
done
missing=0
if ! command -v magick >/dev/null 2>&1 && ! command -v convert >/dev/null 2>&1; then
  echo "missing: imagemagick" >&2
  missing=1
fi
if ! pkg-config --exists libpipewire-0.3; then
  echo "missing: PipeWire development headers (libpipewire-0.3)" >&2
  if command -v pacman >/dev/null 2>&1; then
    echo "sudo pacman -S --needed libpipewire pipewire" >&2
  else
    echo "install the PipeWire development headers with your package manager" >&2
  fi
  exit 1
fi
if ! qt6_websockets_available; then
  echo "missing: Qt6 WebSockets (QML module QtWebSockets)" >&2
  missing=1
fi
if ! command -v qdbus6 >/dev/null 2>&1; then
  echo "missing: qdbus6 (Qt6 tools)" >&2
  missing=1
fi
if [[ "$missing" -eq 1 ]]; then
  if command -v pacman >/dev/null 2>&1; then
    echo "sudo pacman -S --needed qt6-websockets qt6-tools python imagemagick python-pyqt6" >&2
  else
    echo "install Qt6 WebSockets, Qt6 tools (qdbus6), Python and ImageMagick with your package manager" >&2
  fi
  exit 1
fi
# Keep Python dependencies user-local. The bridge and the image/video
# converters share this venv; no packages are installed into /usr.
PYENV="$PREFIX/share/kwin-alpha/venv"
VPY="$PYENV/bin/python"
ensure_python_env() {
  if [[ -x "$VPY" ]] && "$VPY" -c 'import dbus_next, websockets, PIL, numpy' >/dev/null 2>&1; then
    return 0
  fi
  if [[ ! -x "$VPY" ]]; then
    installer_event "stage python-venv"
    echo "Creating user-local Python environment: $PYENV" >&2
    if ! python3 -m venv --system-site-packages "$PYENV"; then
      echo "cannot create venv; install python (with venv/ensurepip)" >&2
      exit 1
    fi
  fi
  installer_event "stage python-packages"
  echo "Installing Python dependencies into $PYENV (pip)" >&2
  if ! "$VPY" -m pip install --disable-pip-version-check --quiet \
      -r "$ROOT/requirements.txt"; then
    echo "could not install dbus-next websockets pillow numpy into $PYENV" >&2
    exit 1
  fi
  if ! "$VPY" -c 'import dbus_next, websockets, PIL, numpy' >/dev/null 2>&1; then
    echo "Python environment is still missing dbus_next, websockets, PIL, or numpy" >&2
    exit 1
  fi
}
ensure_python_env
if ! ensure_cava; then
  echo "cava is required for music reactivity; install it and re-run install.sh" >&2
  exit 1
fi
if [[ "$lib_ok" -eq 0 ]]; then
  echo "First install compiles KWin $VER from the matching tag. That takes several minutes and needs a network. KWin is not restarted."
fi

if [[ "$lib_ok" -eq 1 ]]; then
  installer_event "stage effect"
  "$ROOT/build.sh" --effect-only
else
  installer_event "stage kwin-build"
  "$ROOT/build.sh"
fi
"$ROOT/outline/build.sh"

install -Dm755 "$ROOT/kwin-alpha-launch" "$PREFIX/bin/kwin-alpha-launch"
install -Dm755 "$ROOT/asciiwake-installer" "$PREFIX/bin/asciiwake-installer"
install -Dm644 "$ROOT/installer/asciiwake-installer.desktop" "$HOME/.local/share/applications/asciiwake-installer.desktop"
install -Dm644 "$ROOT/common.sh" "$PREFIX/share/kwin-alpha/common.sh"

mkdir -p "$(dirname "$DROPIN")" "$UNIT_D"
cat > "$DROPIN" <<'EOF'
[Service]
ExecStart=
ExecStart=%h/.local/bin/kwin-alpha-launch --xwayland
EOF
# 60- still sets QT_PLUGIN_PATH when the launcher rejects the patch.
rm -f "$LEAK"

install -Dm755 "$ROOT/check-update.sh" "$PREFIX/share/kwin-alpha/check-update.sh"
install -Dm755 "$ROOT/update.sh" "$PREFIX/share/kwin-alpha/update.sh"
printf '%s\n' "$ROOT" > "$PREFIX/share/kwin-alpha/source"
cat > "$PREFIX/bin/kwin-asciiwake-update" <<'EOF'
#!/usr/bin/env bash
src="$(cat "$HOME/.local/share/kwin-alpha/source" 2>/dev/null || true)"
if [[ -n "$src" && -x "$src/update.sh" ]]; then
  exec "$src/update.sh" "$@"
fi
exec "$HOME/.local/share/kwin-alpha/update.sh" "$@"
EOF
chmod 755 "$PREFIX/bin/kwin-asciiwake-update"
cat > "$UNIT_D/kwin-alpha-check.service" <<'EOF'
[Unit]
Description=Check whether patched KWin matches installed KWin

[Service]
Type=oneshot
ExecStart=%h/.local/share/kwin-alpha/check-update.sh
EOF
cp "$ROOT/systemd/kwin-alpha-check.timer" "$UNIT_D/kwin-alpha-check.timer"

WALL="$HOME/.local/share/plasma/wallpapers/org.fj.asciiwake"
BRIDGE="$PREFIX/share/kwin-alpha/bridge"
refuse_dest "$WALL"
refuse_dest "$BRIDGE"
mkdir -p "$BRIDGE" "$HOME/.local/share/kwin/scripts" "$HOME/.config/autostart" "$PREFIX/bin"
if ! replace_wallpaper "$ROOT/wallpaper/org.fj.asciiwake" "$WALL" "$ROOT/wallpaper/asciiwake-settings-icon.png"; then
  echo "ERROR: wallpaper replacement failed; the previous tree was preserved." >&2
  exit 1
fi
install -Dm755 "$ROOT/wallpaper/asciiwake_bridge.py" "$BRIDGE/asciiwake_bridge.py"
install -Dm755 "$ROOT/wallpaper/bridge_guard.py" "$BRIDGE/bridge_guard.py"
if "$ROOT/wallpaper/native/build.sh" "$BRIDGE/asciiwake-capture" >/dev/null 2>&1; then
  echo "Native audio capture helper installed; Cava remains the default."
else
  echo "WARN: native audio capture helper not built (missing rustc/cc/PipeWire headers); Cava fallback stays." >&2
fi
install -Dm755 "$ROOT/wallpaper/glyph_cells.py" "$BRIDGE/glyph_cells.py"
install -Dm755 "$ROOT/wallpaper/glyph_png.py" "$BRIDGE/glyph_png.py"
install -Dm755 "$ROOT/wallpaper/glyph_atlas.py" "$BRIDGE/glyph_atlas.py"
install -Dm755 "$ROOT/wallpaper/glyph_edges.py" "$BRIDGE/glyph_edges.py"
install -Dm755 "$ROOT/wallpaper/glyph_fit.py" "$BRIDGE/glyph_fit.py"
install -Dm755 "$ROOT/wallpaper/glyph_sets.py" "$BRIDGE/glyph_sets.py"
install -Dm755 "$ROOT/wallpaper/glyph_random.py" "$BRIDGE/glyph_random.py"
install -Dm755 "$ROOT/wallpaper/video_convert.py" "$BRIDGE/video_convert.py"
install -Dm755 "$ROOT/wallpaper/asciiwake_settings.py" "$PREFIX/bin/asciiwake-settings"
install -Dm644 "$ROOT/wallpaper/asciiwake-settings.desktop" "$HOME/.local/share/applications/asciiwake-settings.desktop"
install -Dm644 "$ROOT/wallpaper/asciiwake-settings-icon.png" "$HOME/.local/share/icons/hicolor/256x256/apps/asciiwake-settings.png"
rm -f "$PREFIX/bin/deskclear"
install -Dm755 "$ROOT/deskclear/deskclear" "$PREFIX/bin/deskclear"
install -Dm644 "$ROOT/deskclear/deskclear.desktop" "$HOME/.local/share/applications/deskclear.desktop"
rm -f "$PREFIX/bin/akzent" "$PREFIX/bin/darkwater"
install -Dm755 "$ROOT/accent/akzent" "$PREFIX/bin/akzent"
install -Dm755 "$ROOT/accent/darkwater" "$PREFIX/bin/darkwater"
install -Dm644 "$ROOT/accent/akzent.desktop" "$HOME/.local/share/applications/akzent.desktop"
mkdir -p "$HOME/.local/share/akzent"
cp -a "$ROOT/accent/templates/." "$HOME/.local/share/akzent/"
install -Dm755 "$ROOT/wallpaper/grade.py" "$BRIDGE/grade.py"
install -Dm644 "$ROOT/wallpaper/asciiwake-bridge.js" "$HOME/.local/share/kwin/scripts/asciiwake-bridge.js"
install -Dm755 "$ROOT/wallpaper/asciiwake-load-script.sh" "$PREFIX/bin/asciiwake-load-script.sh"
cat > "$UNIT_D/asciiwake-bridge.service" <<EOF
[Unit]
Description=ASCII Wake cursor bridge
After=graphical-session.target

[Service]
Type=simple
ExecStart=$VPY $BRIDGE/asciiwake_bridge.py
Environment=AW_VENV=$VPY
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target
EOF
cat > "$UNIT_D/asciiwake-kwin-watch.service" <<EOF
[Unit]
Description=Keep ASCII Wake KWin cursor script loaded
After=graphical-session.target
PartOf=graphical-session.target

[Service]
Type=simple
ExecStart=$PREFIX/bin/asciiwake-load-script.sh --watch
Restart=always
RestartSec=2

[Install]
WantedBy=default.target
EOF
cat > "$HOME/.config/autostart/asciiwake-kwin-bridge.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=ASCII Wake KWin Script
Exec=$PREFIX/bin/asciiwake-load-script.sh
X-KDE-autostart-after=panel
X-KDE-StartupNotify=false
NoDisplay=true
EOF
if ! "$VPY" -c 'import dbus_next, websockets, PIL, numpy' >/dev/null 2>&1; then
  echo "WARN: the bridge env is missing Python dependencies; re-run install.sh." >&2
fi
systemctl --user daemon-reload || true
if [[ "$ENABLE" -eq 1 ]] && command -v kwriteconfig6 >/dev/null 2>&1; then
  kwriteconfig6 --file kwinrc --group Plugins --key asciiwakeclickEnabled true
  kwriteconfig6 --file kwinrc --group Plugins --key asciiwake2Enabled false
  kwriteconfig6 --file kwinrc --group Plugins --key asciiwakeEnabled false
fi

# Old plugin ids. Do not load them, or two effects or the wrong id appear.
for old in "$PREFIX/lib/qt6/plugins/kwin/effects/plugins/asciiwake.so" \
           "$PREFIX/lib/qt6/plugins/kwin/effects/plugins/asciiwake2.so"; do
  if [[ -f "$old" ]]; then
    mv -f "$old" "$old.disabled-$(date +%Y%m%d)"
  fi
done

if ! ASCIIWAKE_PENDING_MARKER=1 "$ROOT/verify.sh"; then
  echo "verify failed — drop-in removed, library kept." >&2
  "$ROOT/uninstall.sh" --dropin-only
  exit 1
fi

# Commit markers and start services only after the complete installation has
# passed verification. Failed runs must not look current or restart new code.
printf '%s\n' "$VER" > "$PREFIX/share/kwin-alpha/version"
if git -C "$ROOT" rev-parse --verify HEAD >/dev/null 2>&1; then
  git -C "$ROOT" rev-parse HEAD > "$PREFIX/share/kwin-alpha/rev"
else
  echo package > "$PREFIX/share/kwin-alpha/rev"
fi
if systemctl --user enable asciiwake-bridge.service && systemctl --user restart asciiwake-bridge.service; then
  true
else
  echo "WARN: the bridge service starts after the next login." >&2
fi
if systemctl --user enable asciiwake-kwin-watch.service && systemctl --user restart asciiwake-kwin-watch.service; then
  true
else
  echo "WARN: the KWin script watcher starts after the next login." >&2
fi
if systemctl --user daemon-reload; then
  systemctl --user enable --now kwin-alpha-check.timer
else
  echo "WARN: user systemd is not reachable. Files are in place; the timer starts after the next login." >&2
fi

installer_event "done"
if [[ "${ASCIIWAKE_NO_PLASMA_RESTART:-0}" != "1" ]]; then
  uid="$(id -u)"
  run="${XDG_RUNTIME_DIR:-/run/user/$uid}"
  wayland="${WAYLAND_DISPLAY:-}"
  if [[ -z "$wayland" ]]; then
    for name in wayland-0 wayland-1; do
      if [[ -S "$run/$name" ]]; then
        wayland="$name"
        break
      fi
    done
  fi
  if [[ -n "$wayland" && -S "$run/$wayland" ]]; then
    export XDG_RUNTIME_DIR="$run"
    export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=$run/bus}"
    if systemctl --user restart plasma-plasmashell.service; then
      echo "Plasmashell reloaded; wallpaper QML and desktop context actions are active."
    else
      echo "WARN: could not reload plasmashell; log out and back in to load the wallpaper." >&2
    fi
  else
    echo "No active Wayland session; log out and back in to load the wallpaper."
  fi
fi
echo "OK. Log out and back in so the patched KWin loads. KWin was not restarted by this script. Updates: kwin-asciiwake-update."
