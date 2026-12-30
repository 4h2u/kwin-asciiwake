#!/usr/bin/env bash
# User-local installer. Builds nothing into /usr. Does not restart KWin.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=common.sh
source "$ROOT/common.sh"

CURRENT_STEP="initializing"
unexpected_failure() {
  local rc="$?" line="$1" command="$2"
  printf 'ERROR: step=%s line=%s exit=%s command=%s\n' \
    "$CURRENT_STEP" "$line" "$rc" "$command" >&2
  if grep -Eiq 'permission denied|read-only file system|operation not permitted' <<< "$command"; then
    installer_error "A file operation was denied during $CURRENT_STEP. Check source readability and write access to ~/.local; builds belong outside the read-only source/9p tree."
    exit "$rc"
  fi
  case "$CURRENT_STEP" in
    *bridge*) installer_error "The wallpaper bridge could not be installed or started. Check Python imports and systemctl --user status asciiwake-bridge.service, then retry." ;;
    *plasma*) installer_error "Plasmashell could not be reloaded. Check systemctl --user status plasma-plasmashell.service; log out and back in after repairing it." ;;
    *permission*|*copy*) installer_error "A required file could not be copied. Check source readability and write access to ~/.local; the source/9p tree may remain read-only." ;;
    *build*) installer_error "A native build failed. Review the CMake/compiler output in the log, install the named development dependency, then retry." ;;
    *) installer_error "The installer stopped during $CURRENT_STEP. Review the failing command in the log, correct it, then retry." ;;
  esac
  exit "$rc"
}
trap 'unexpected_failure "$LINENO" "$BASH_COMMAND"' ERR
restore_wallpaper_on_exit() {
  local rc=$?
  if [[ "$rc" -ne 0 ]]; then
    restore_wallpaper_backup || true
  fi
}
trap restore_wallpaper_on_exit EXIT
ASCIIWAKE_WALLPAPER_KEEP_BACKUP=1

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

if ! VER="$(kwin_version)"; then
  installer_error "KWin/Plasma 6 could not be detected. Install Plasma 6/KWin and ensure kwin_wayland or libkwin.so.6 is readable, then retry."
  exit 1
fi
if ! command -v plasmashell >/dev/null 2>&1; then
  installer_error "KDE Plasma desktop (plasmashell) was not found. Install Plasma 6, then retry."
  exit 1
fi
LIB="$PREFIX/lib/kwin-alpha/libkwin.so.$VER"
HASHF="$PREFIX/share/kwin-alpha/lib.sha256"
PLUGIN="$PREFIX/lib/qt6/plugins/kwin/effects/plugins/asciiwakeclick.so"
DROPIN="$HOME/.config/systemd/user/plasma-kwin_wayland.service.d/55-kwin-alpha.conf"
LEAK="$HOME/.config/systemd/user/plasma-kwin_wayland.service.d/60-asciiwake-plugin.conf"
UNIT_D="$HOME/.config/systemd/user"

for dest in "$LIB" "$PLUGIN" "$PREFIX/bin/kwin-alpha-launch" "$DROPIN"; do
  refuse_dest "$dest"
done

INPUTS="$PREFIX/share/kwin-alpha/lib.inputs"
lib_ok=0
LIB_RESULT=full
if [[ "$REBUILD" -eq 0 && -f "$LIB" && -f "$HASHF" && -f "$INPUTS" ]] && kwin_alpha_lib_hash_ok "$VER" "$PREFIX"; then
  mark="$(cat "$PREFIX/share/kwin-alpha/version" 2>/dev/null || true)"
  have_inputs="$(awk 'NR==1 {print $1}' "$INPUTS")"
  now_inputs="$(kwin_alpha_lib_inputs_stamp "$ROOT" || true)"
  if [[ "$mark" == "$VER" && -n "$now_inputs" && "$have_inputs" == "$now_inputs" ]]; then
    lib_ok=1
    LIB_RESULT=effect-only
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
  CURRENT_STEP="dependency installation"
  ensure_system_dependencies
fi

CURRENT_STEP="checking required commands"
for cmd in cmake ninja git patchelf python3 rustc cc ar pkg-config; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    installer_error "Required command '$cmd' is missing or not executable. Install it, ensure it is on PATH, then retry."
    if command -v pacman >/dev/null 2>&1; then
      echo "sudo pacman -S --needed cmake ninja extra-cmake-modules git patchelf python plasma-wayland-protocols wayland-protocols vulkan-headers rust gcc binutils pkgconf libpipewire pipewire" >&2
    elif command -v dnf >/dev/null 2>&1; then
      echo "sudo dnf install -y cmake ninja-build extra-cmake-modules git patchelf python3 kwin-devel qt6-qtbase-devel qt6-qtdeclarative-devel plasma-wayland-protocols-devel wayland-protocols-devel vulkan-headers rust cargo gcc gcc-c++ binutils pkgconf-pkg-config pipewire-devel pipewire" >&2
    elif command -v apt-get >/dev/null 2>&1; then
      echo "sudo apt-get install -y cmake ninja-build extra-cmake-modules git patchelf python3 python3-venv kwin-dev qt6-base-dev qt6-declarative-dev plasma-wayland-protocols wayland-protocols libvulkan-dev rustc cargo build-essential binutils pkg-config libpipewire-0.3-dev pipewire" >&2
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
  installer_error "PipeWire development headers (pkg-config libpipewire-0.3) are missing. Install libpipewire/pipewire development packages, then retry."
  if command -v pacman >/dev/null 2>&1; then
    echo "sudo pacman -S --needed libpipewire pipewire" >&2
  elif command -v dnf >/dev/null 2>&1; then
    echo "sudo dnf install -y pipewire-devel pipewire" >&2
  elif command -v apt-get >/dev/null 2>&1; then
    echo "sudo apt-get install -y libpipewire-0.3-dev pipewire" >&2
  else
    echo "install the PipeWire development headers with your package manager" >&2
  fi
  exit 1
fi
if ! qt6_websockets_available; then
  echo "missing: Qt6 WebSockets (QML module QtWebSockets)" >&2
  missing=1
fi
if ! qdbus6_command >/dev/null 2>&1; then
  echo "missing: qdbus6 / qdbus-qt6 (Qt6 tools)" >&2
  missing=1
fi
if [[ "$missing" -eq 1 ]]; then
  if command -v pacman >/dev/null 2>&1; then
    echo "sudo pacman -S --needed qt6-websockets qt6-tools python imagemagick python-pyqt6" >&2
  elif command -v dnf >/dev/null 2>&1; then
    echo "sudo dnf install -y qt6-qtwebsockets qt6-qtwebsockets-devel qt6-qttools python3 ImageMagick python3-pyqt6" >&2
  elif command -v apt-get >/dev/null 2>&1; then
    echo "sudo apt-get install -y qml6-module-qtwebsockets qt6-websockets-dev qdbus-qt6 qt6-tools-dev-tools python3 imagemagick python3-pyqt6 python3-pyqt6.qtquick" >&2
  else
    echo "install Qt6 WebSockets, Qt6 tools (qdbus6), Python and ImageMagick with your package manager" >&2
  fi
  installer_error "Required Qt/image tools are missing. Install the packages listed above, then retry; the bridge and settings UI need them."
  exit 1
fi
# Keep Python dependencies user-local. The bridge and the image/video
# converters share this venv; no packages are installed into /usr.
PYENV="$PREFIX/share/kwin-alpha/venv"
VPY="$PYENV/bin/python"
CURRENT_STEP="Python dependency installation"
ensure_bridge_python_env "$ROOT/requirements.txt" "$PYENV"
if ! ensure_cava; then
  echo "cava is required for music reactivity; install it and re-run install.sh" >&2
  exit 1
fi
if [[ "$lib_ok" -eq 0 ]]; then
  echo "First install compiles KWin $VER from the matching tag. That takes several minutes and needs a network. KWin is not restarted."
fi

if [[ "$lib_ok" -eq 1 ]]; then
  CURRENT_STEP="effect build"
  installer_event "stage effect"
  "$ROOT/build.sh" --effect-only
else
  CURRENT_STEP="KWin build"
  installer_event "stage kwin-build"
  "$ROOT/build.sh"
  LIB_RESULT=full
fi
CURRENT_STEP="outline build"
"$ROOT/outline/build.sh"
if [[ "$LIB_RESULT" == "full" ]]; then
  if ! stamp="$(kwin_alpha_lib_inputs_stamp "$ROOT")"; then
    installer_error "Could not hash patch.diff and build.sh. Refusing to mark the previous library as current."
    exit 1
  fi
  printf '%s\n' "$stamp" > "$INPUTS"
fi

CURRENT_STEP="copying runtime files"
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
share="$HOME/.local/share/kwin-alpha"
src="$(cat "$share/source" 2>/dev/null || true)"
if [[ -n "$src" && -x "$src/update.sh" && -f "$src/install.sh" ]]; then
  exec "$src/update.sh" "$@"
fi
if [[ -x /usr/share/kwin-asciiwake/update.sh && -f /usr/share/kwin-asciiwake/install.sh ]]; then
  exec /usr/share/kwin-asciiwake/update.sh "$@"
fi
if [[ -n "${ASCIIWAKE_SOURCE_FALLBACK:-}" && -x "${ASCIIWAKE_SOURCE_FALLBACK}/update.sh" && -f "${ASCIIWAKE_SOURCE_FALLBACK}/install.sh" ]]; then
  exec "${ASCIIWAKE_SOURCE_FALLBACK}/update.sh" "$@"
fi
if [[ -x "$share/update.sh" ]]; then
  exec "$share/update.sh" "$@"
fi
echo "no installer tree. The source marker is missing or stale, and no package tree was found." >&2
echo "Run install.sh from the checkout, or set ASCIIWAKE_SOURCE_FALLBACK to that checkout." >&2
exit 1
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
  installer_error "Wallpaper files could not be replaced; the previous tree was preserved. Check ~/.local permissions and free space, then retry."
  exit 1
fi
install_bridge_modules "$ROOT/wallpaper" "$BRIDGE"
if "$ROOT/wallpaper/native/build.sh" "$BRIDGE/asciiwake-capture"; then
  echo "Native audio capture helper installed; Cava remains the default."
else
  echo "WARN: optional native audio capture helper not built; Cava fallback stays. Re-run wallpaper/native/build.sh for compiler details." >&2
fi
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
  installer_error "The bridge Python environment is incomplete. Reinstall dbus-next, websockets, Pillow and NumPy, then retry."
  exit 1
fi
CURRENT_STEP="systemd user daemon reload"
if ! systemctl --user daemon-reload; then
  installer_error "The user systemd manager is unreachable. Start the graphical user session or set DBUS_SESSION_BUS_ADDRESS/XDG_RUNTIME_DIR correctly, then rerun install.sh."
  exit 1
fi
if [[ "$ENABLE" -eq 1 ]] && command -v kwriteconfig6 >/dev/null 2>&1; then
  CURRENT_STEP="KWin plugin configuration"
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
  installer_error "Installed files failed verification. Review the FAIL lines above; the KWin drop-in was removed and the library kept for diagnosis."
  "$ROOT/uninstall.sh" --dropin-only
  exit 1
fi

# Start services only after the complete installation has passed verification.
# Failed runs must not restart new code or commit success markers.
CURRENT_STEP="bridge service startup"
if systemctl --user enable asciiwake-bridge.service && systemctl --user restart asciiwake-bridge.service && \
   systemctl --user is-active --quiet asciiwake-bridge.service; then
  true
else
  systemctl --user --no-pager --full status asciiwake-bridge.service >&2 || true
  installer_error "The bridge service did not become active. Check systemctl --user status asciiwake-bridge.service and the Python import errors above; desktop settings cannot open until this is fixed."
  exit 1
fi
CURRENT_STEP="KWin script watcher startup"
if systemctl --user enable asciiwake-kwin-watch.service && systemctl --user restart asciiwake-kwin-watch.service && \
   systemctl --user is-active --quiet asciiwake-kwin-watch.service; then
  true
else
  systemctl --user --no-pager --full status asciiwake-kwin-watch.service >&2 || true
  installer_error "The KWin script watcher did not become active. Check qdbus6, the user session bus and the watcher service status, then retry."
  exit 1
fi
CURRENT_STEP="update timer startup"
if systemctl --user daemon-reload; then
  if ! systemctl --user enable --now kwin-alpha-check.timer; then
    installer_error "The update timer could not be enabled. Check systemctl --user status kwin-alpha-check.timer; installation files are present but update checks will not run."
    exit 1
  fi
else
  installer_error "The user systemd session is not reachable. Start/install the user session and rerun install.sh; services and update checks cannot be activated without it."
  exit 1
fi

CURRENT_STEP="plasma reload"
if [[ "${ASCIIWAKE_NO_PLASMA_RESTART:-0}" != "1" ]]; then
  session="$(kwin_alpha_wayland_session || true)"
  if [[ -n "$session" ]]; then
    run="${session%% *}"
    wayland="${session##* }"
    export XDG_RUNTIME_DIR="$run"
    export WAYLAND_DISPLAY="$wayland"
    export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=$run/bus}"
    if [[ -S "$run/$wayland" ]]; then
      if systemctl --user restart plasma-plasmashell.service; then
        if ! systemctl --user is-active --quiet plasma-plasmashell.service; then
          installer_error "The systemd plasmashell service is inactive after restart. A manually started plasmashell (check: pgrep -a plasmashell) can block systemd from taking over. Stop that instance, then retry; no success markers were committed."
          exit 1
        fi
        echo "Plasmashell reloaded; wallpaper QML and desktop context actions are active."
      else
        installer_error "Plasmashell could not be reloaded. Check systemctl --user status plasma-plasmashell.service, then retry or log out and back in. KWin was not restarted."
        exit 1
      fi
    else
      echo "No active Wayland session; log out and back in to load the wallpaper."
    fi
  else
    echo "No active Wayland session; log out and back in to load the wallpaper."
  fi
fi
# Commit markers only after verification, services and the optional Plasma
# reload have all succeeded.
printf '%s\n' "$VER" > "$PREFIX/share/kwin-alpha/version"
if git -C "$ROOT" rev-parse --verify HEAD >/dev/null 2>&1; then
  git -C "$ROOT" rev-parse HEAD > "$PREFIX/share/kwin-alpha/rev"
else
  echo package > "$PREFIX/share/kwin-alpha/rev"
fi
printf '%s\n' "$LIB_RESULT" > "$PREFIX/share/kwin-alpha/lib.rebuild"
commit_wallpaper_backup
CURRENT_STEP="finished"
trap - ERR
installer_event "done"
echo "ASCIIWAKE_RESULT lib=$LIB_RESULT"
echo "OK. Log out and back in so the patched KWin loads. KWin was not restarted by this script. Updates: kwin-asciiwake-update."
echo "Why log out: restarting the Wayland compositor would close open applications, so the patched libkwin is only loaded when KWin starts a new session."
