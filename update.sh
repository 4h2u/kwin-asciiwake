#!/usr/bin/env bash
# Tells the user about an update, or applies one when they run it.
# Never restarts KWin. A bad library must not take the running session.
set -euo pipefail

usage() {
  cat <<'EOF'
usage: update.sh [--check]

The graphical installer is install.sh --ui. This script does not open it.

--check   notify only. This is what the timer runs.
          A wallpaper or script update is applied only when you run this
          without --check. That restarts plasmashell, so the screen goes
          black briefly. A library update is built and waits for the next login.
EOF
}

CHECK=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --check) CHECK=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
  echo "not as root." >&2
  exit 2
fi

SHARE="$HOME/.local/share/kwin-alpha"
PREFIX="$HOME/.local"
HERE="$(cd "$(dirname "$0")" && pwd)"
SOURCE="$(cat "$SHARE/source" 2>/dev/null || true)"
if [[ -z "$SOURCE" || ! -f "$SOURCE/install.sh" ]]; then
  if [[ -f "$HERE/install.sh" ]]; then
    SOURCE="$HERE"
  fi
fi
if [[ -z "$SOURCE" || ! -f "$SOURCE/install.sh" ]]; then
  echo "no installer tree. Run install.sh from the checkout or the package." >&2
  exit 1
fi
# shellcheck source=common.sh
source "$SOURCE/common.sh"

notify() {
  notify-send -a "ASCII Wake" "$1" "$2" 2>/dev/null || true
  echo "$1: $2"
}

is_runtime_path() {
  case "$1" in
    README.md|LICENSE|PKGBUILD|kwin-asciiwake.install|*.md|docs/*) return 1 ;;
    *) return 0 ;;
  esac
}

VER="$(kwin_version)"
MARK="$(cat "$SHARE/version" 2>/dev/null || true)"
REV="$(cat "$SHARE/rev" 2>/dev/null || true)"
STALE=0
if [[ -n "$VER" && "$VER" != "$MARK" ]]; then
  STALE=1
fi

git_ok=0
if git -C "$SOURCE" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git_ok=1
fi

behind=0
upstream=""
if [[ "$git_ok" -eq 1 ]]; then
  if ! GIT_TERMINAL_PROMPT=0 timeout 20 git -C "$SOURCE" fetch --quiet origin; then
    if [[ "$STALE" -eq 1 ]]; then
      notify "KWin update: $VER" "The overlay is off. Run kwin-asciiwake-update. It does not restart KWin."
    fi
    if [[ "$CHECK" -eq 1 ]]; then
      echo "fetch failed"
      exit 0
    fi
    echo "fetch failed" >&2
    exit 1
  fi
  upstream="$(git -C "$SOURCE" rev-parse --verify -q '@{u}' || git -C "$SOURCE" rev-parse --verify -q origin/main || true)"
  head="$(git -C "$SOURCE" rev-parse HEAD)"
  base="${REV:-$head}"
  if [[ -n "$upstream" && "$base" != "$upstream" ]]; then
    # An ancestor already contained in HEAD is not an update. This suppresses
    # false positives for local-ahead checkouts while preserving diverged work.
    if ! git -C "$SOURCE" merge-base --is-ancestor "$upstream" "$head"; then
      behind=1
      # Documentation-only commits do not change the installed runtime.
      if changed_files="$(git -C "$SOURCE" diff --name-only "$base" "$upstream" 2>/dev/null)"; then
        runtime_changed=0
        while IFS= read -r path; do
          [[ -n "$path" ]] || continue
          if is_runtime_path "$path"; then
            runtime_changed=1
            break
          fi
        done <<< "$changed_files"
        if [[ "$runtime_changed" -eq 0 ]]; then
          behind=0
        fi
      fi
    fi
  fi
fi

if [[ "$CHECK" -eq 1 ]]; then
  if [[ "$STALE" -eq 1 ]]; then
    notify "KWin update: $VER" "The overlay is off. Run kwin-asciiwake-update. It does not restart KWin."
  elif [[ "$behind" -eq 1 ]]; then
    notify "ASCII Wake update" "Run kwin-asciiwake-update. Wallpaper changes reload plasmashell. A library change waits for the next login."
  else
    echo "ok ${VER:-unknown}"
  fi
  exit 0
fi

if [[ "$git_ok" -eq 0 ]]; then
  echo "Package tree, no git history. Applying the installed package files."
  echo "After pacman -Syu, run this again. KWin is not restarted."
  exec "$SOURCE/install.sh"
fi

if [[ -n "$(git -C "$SOURCE" status --porcelain)" ]]; then
  echo "checkout is dirty: $SOURCE" >&2
  echo "Commit or stash, then run the update again. Nothing was pulled." >&2
  exit 2
fi

before="$(git -C "$SOURCE" rev-parse HEAD)"
if [[ "$behind" -eq 1 ]]; then
  git -C "$SOURCE" pull --ff-only
fi

head="$(git -C "$SOURCE" rev-parse HEAD)"
old="${REV:-$before}"
mapfile -t changed < <(git -C "$SOURCE" diff --name-only "$old" "$head" || true)

need_lib=$STALE
need_wall=0
need_shell=0
need_effect=0
need_script=0
need_bridge=0
need_outline=0
for f in "${changed[@]}"; do
  case "$f" in
    effect/src/*|effect/CMakeLists.txt|patch.diff|build.sh|install.sh|common.sh|kwin-alpha-launch)
      need_lib=1 ;;
    wallpaper/org.fj.asciiwake/*)
      need_wall=1; need_shell=1 ;;
    effect/package/*)
      need_wall=1; need_effect=1 ;;
    wallpaper/*.py|wallpaper/asciiwake-bridge.js|wallpaper/asciiwake-load-script.sh|requirements.txt|installer/*|asciiwake-installer)
      need_wall=1; need_bridge=1
      [[ "$f" == *.js ]] && need_script=1
      ;;
    wallpaper/*)
      need_wall=1; need_bridge=1 ;;
    deskclear/*|accent/*)
      need_wall=1 ;;
    outline/*)
      need_wall=1; need_outline=1 ;;
    update.sh|check-update.sh)
      install -Dm755 "$SOURCE/$f" "$SHARE/$f" ;;
    README.md|LICENSE|PKGBUILD|kwin-asciiwake.install|*.md|docs/*)
      ;;
    "") ;;
    *) need_lib=1 ;;
  esac
done

if [[ "$need_lib" -eq 0 && "$need_wall" -eq 0 && "$need_bridge" -eq 0 && "$need_outline" -eq 0 ]]; then
  printf '%s\n' "$head" > "$SHARE/rev"
  echo "up to date $head"
  exit 0
fi

if [[ "$need_lib" -eq 1 ]]; then
  # install.sh verifies files, starts services, reloads plasmashell when needed
  # and commits the revision marker only after those steps succeed. A second
  # reload here could fail after the marker was already committed.
  "$SOURCE/install.sh"
  notify "ASCII Wake library updated" "KWin was not restarted. Log out and back in to load it."
  exit 0
fi

# Wallpaper, script, or effect QML only. The running compositor stays.
if [[ "$need_wall" -eq 1 || "$need_bridge" -eq 1 ]]; then
  ensure_system_dependencies || exit 1
  ensure_bridge_python_env "$SOURCE/requirements.txt" "$SHARE/venv"
  if ! ensure_cava; then
    echo "cava is required for music reactivity; install it and run the update again" >&2
    exit 1
  fi
fi
install_bridge_modules "$SOURCE/wallpaper" "$SHARE/bridge"
if "$SOURCE/wallpaper/native/build.sh" "$SHARE/bridge/asciiwake-capture"; then
  echo "Native audio capture helper updated; Cava remains the default."
else
  echo "WARN: native audio capture helper not built; Cava fallback stays." >&2
fi
install -Dm755 "$SOURCE/wallpaper/asciiwake_settings.py" "$PREFIX/bin/asciiwake-settings"
install -Dm755 "$SOURCE/asciiwake-installer" "$PREFIX/bin/asciiwake-installer"
install -Dm644 "$SOURCE/wallpaper/asciiwake-settings.desktop" "$HOME/.local/share/applications/asciiwake-settings.desktop"
install -Dm644 "$SOURCE/installer/asciiwake-installer.desktop" "$HOME/.local/share/applications/asciiwake-installer.desktop"
install -Dm644 "$SOURCE/wallpaper/asciiwake-settings-icon.png" "$HOME/.local/share/icons/hicolor/256x256/apps/asciiwake-settings.png"
rm -f "$PREFIX/bin/deskclear"
install -Dm755 "$SOURCE/deskclear/deskclear" "$PREFIX/bin/deskclear"
install -Dm644 "$SOURCE/deskclear/deskclear.desktop" "$HOME/.local/share/applications/deskclear.desktop"
rm -f "$PREFIX/bin/akzent" "$PREFIX/bin/darkwater"
install -Dm755 "$SOURCE/accent/akzent" "$PREFIX/bin/akzent"
install -Dm755 "$SOURCE/accent/darkwater" "$PREFIX/bin/darkwater"
install -Dm644 "$SOURCE/accent/akzent.desktop" "$HOME/.local/share/applications/akzent.desktop"
mkdir -p "$HOME/.local/share/akzent"
cp -a "$SOURCE/accent/templates/." "$HOME/.local/share/akzent/"
install -Dm644 "$SOURCE/wallpaper/asciiwake-bridge.js" "$HOME/.local/share/kwin/scripts/asciiwake-bridge.js"
install -Dm755 "$SOURCE/wallpaper/asciiwake-load-script.sh" "$PREFIX/bin/asciiwake-load-script.sh"
cat > "$HOME/.config/systemd/user/asciiwake-bridge.service" <<EOF
[Unit]
Description=ASCII Wake cursor bridge
After=graphical-session.target

[Service]
Type=simple
ExecStart=$SHARE/venv/bin/python $SHARE/bridge/asciiwake_bridge.py
Environment=AW_VENV=$SHARE/venv/bin/python
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target
EOF
cat > "$HOME/.config/systemd/user/asciiwake-kwin-watch.service" <<EOF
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
WALL="$HOME/.local/share/plasma/wallpapers/org.fj.asciiwake"
if ! replace_wallpaper "$SOURCE/wallpaper/org.fj.asciiwake" "$WALL" "$SOURCE/wallpaper/asciiwake-settings-icon.png"; then
  echo "ERROR: wallpaper replacement failed; the previous tree was preserved." >&2
  exit 1
fi
# The click effect is a native plugin now; its old QML package is not used.
if [[ "$need_outline" -eq 1 || ! -f "$PREFIX/lib/qt6/plugins/kwin/effects/plugins/winborder43.so" ]]; then
  "$SOURCE/outline/build.sh"
fi
if ! systemctl --user daemon-reload; then
  installer_error "The user systemd manager is unreachable; updated services were not activated and the revision marker was not advanced."
  exit 1
fi
if ! systemctl --user enable --now asciiwake-kwin-watch.service || ! systemctl --user is-active --quiet asciiwake-kwin-watch.service; then
  installer_error "The updated KWin script watcher is not active. Check systemctl --user status asciiwake-kwin-watch.service; revision marker was not advanced."
  exit 1
fi

uid="$(id -u)"
run="/run/user/$uid"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-$run}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=$run/bus}"
if [[ "$need_bridge" -eq 1 ]]; then
  if ! systemctl --user restart asciiwake-bridge.service || ! systemctl --user is-active --quiet asciiwake-bridge.service; then
    systemctl --user --no-pager --full status asciiwake-bridge.service >&2 || true
    installer_error "The updated bridge is not active. Check Python imports and the service status above; revision marker was not advanced so the update can be retried."
    exit 1
  fi
fi
if [[ "$need_effect" -eq 1 ]]; then
  qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.unloadEffect asciiwakeclick >/dev/null 2>&1 || true
  qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect asciiwakeclick >/dev/null 2>&1 || true
fi
if [[ "$need_script" -eq 1 ]]; then
  qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript asciiwake-bridge >/dev/null 2>&1 || true
  if ! "$PREFIX/bin/asciiwake-load-script.sh"; then
    installer_error "The updated KWin cursor script could not be loaded. Check qdbus6 and KWin scripting; revision marker was not advanced."
    exit 1
  fi
fi
if [[ "$need_shell" -eq 1 ]]; then
  if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
    for name in wayland-0 wayland-1; do
      if [[ -S "$run/$name" ]]; then
        export WAYLAND_DISPLAY="$name"
        break
      fi
    done
  fi
  if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    systemctl --user set-environment WAYLAND_DISPLAY="$WAYLAND_DISPLAY" || true
    notify "ASCII Wake updated" "plasmashell restarts now. The screen goes black briefly. KWin stays up."
    sleep 1
    if ! systemctl --user restart plasma-plasmashell.service; then
      installer_error "Plasmashell could not be reloaded. Check systemctl --user status plasma-plasmashell.service; revision marker was not advanced."
      exit 1
    fi
    if ! systemctl --user is-active --quiet plasma-plasmashell.service; then
      installer_error "The systemd plasmashell service is inactive after restart. A manually started plasmashell (check: pgrep -a plasmashell) can block systemd from taking over. Stop that instance, then retry; revision marker was not advanced."
      exit 1
    fi
  else
    notify "ASCII Wake updated" "No Wayland socket. Log out and back in to load the wallpaper. KWin was not restarted."
  fi
else
  notify "ASCII Wake updated" "Files copied. KWin was not restarted."
fi
printf '%s\n' "$head" > "$SHARE/rev"
echo "applied $head"
exit 0
