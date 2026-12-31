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

# If launched from inside asciiwake-bridge.service or plasma-plasmashell.service,
# restarting those services later would send SIGTERM to update.sh itself before
# $SHARE/rev is written, causing an infinite update loop. Escape to a transient scope.
if [[ "$CHECK" -eq 0 && "${ASCIIWAKE_UPDATE_SCOPED:-0}" != 1 && -r /proc/self/cgroup ]]; then
  if grep -Eq '(asciiwake-bridge|plasma-plasmashell)\.service' /proc/self/cgroup 2>/dev/null; then
    if command -v systemd-run >/dev/null 2>&1; then
      ASCIIWAKE_UPDATE_SCOPED=1 exec systemd-run --user --scope --quiet --collect \
        --unit="asciiwake-update-$$" -- "$0" "$@"
    fi
  fi
fi

SHARE="$HOME/.local/share/kwin-alpha"
PREFIX="$HOME/.local"
HERE="$(cd "$(dirname "$0")" && pwd)"
resolve_installer_source() {
  local candidate saved extra="${ASCIIWAKE_SOURCE_FALLBACK:-}"
  saved="$(cat "$SHARE/source" 2>/dev/null || true)"
  for candidate in "$saved" "$HERE" "$extra" "/usr/share/kwin-asciiwake" "$HOME/.local/share/kwin-asciiwake"; do
    [[ -n "$candidate" && -f "$candidate/install.sh" && -f "$candidate/common.sh" ]] || continue
    printf '%s\n' "$candidate"
    return 0
  done
  return 1
}
if ! SOURCE="$(resolve_installer_source)"; then
  echo "no installer tree. The source marker is missing or stale, and no package tree was found at /usr/share/kwin-asciiwake or \$HOME/.local/share/kwin-asciiwake." >&2
  echo "Run install.sh from the checkout, or set ASCIIWAKE_SOURCE_FALLBACK to that checkout." >&2
  exit 1
fi
mkdir -p "$SHARE"
if [[ "$SOURCE" != "$(cat "$SHARE/source" 2>/dev/null || true)" ]]; then
  printf '%s\n' "$SOURCE" > "$SHARE/source"
fi
# shellcheck source=common.sh
source "$SOURCE/common.sh"
ASCIIWAKE_WALLPAPER_KEEP_BACKUP=1
restore_wallpaper_on_exit() {
  local rc=$?
  if [[ "$rc" -ne 0 ]]; then
    restore_wallpaper_backup || true
  fi
}
trap restore_wallpaper_on_exit EXIT

notify() {
  notify-send -a "ASCII Wake" "$1" "$2" 2>/dev/null || true
  echo "$1: $2"
}

is_runtime_path() {
  if asciiwake_nonruntime_path "$1"; then
    return 1
  fi
  return 0
}

VER="$(kwin_version)"
MARK="$(cat "$SHARE/version" 2>/dev/null || true)"
REV="$(cat "$SHARE/rev" 2>/dev/null || true)"
STALE=0
HASH_BAD=0
if [[ -n "$VER" && "$VER" != "$MARK" ]]; then
  STALE=1
fi
if [[ -n "$VER" && -f "$SHARE/lib.sha256" ]] && ! kwin_alpha_lib_hash_ok "$VER" "$PREFIX"; then
  HASH_BAD=1
fi

git_ok=0
if git -C "$SOURCE" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git_ok=1
fi

runtime_behind=0
docs_behind=0
diverged=0
upstream=""
head=""
if [[ "$git_ok" -eq 1 ]]; then
  if ! GIT_TERMINAL_PROMPT=0 timeout 20 git -C "$SOURCE" fetch --quiet origin; then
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
    if git -C "$SOURCE" merge-base --is-ancestor "$upstream" "$head"; then
      : # local HEAD already contains upstream
    elif ! git -C "$SOURCE" merge-base --is-ancestor "$head" "$upstream"; then
      diverged=1
    else
      runtime_changed=0
      if changed_files="$(git -C "$SOURCE" diff --name-only "$base" "$upstream" 2>/dev/null)"; then
        while IFS= read -r path; do
          [[ -n "$path" ]] || continue
          if is_runtime_path "$path"; then
            runtime_changed=1
            break
          fi
        done <<< "$changed_files"
      else
        runtime_changed=1
      fi
      if [[ "$runtime_changed" -eq 1 ]]; then
        runtime_behind=1
      else
        docs_behind=1
      fi
    fi
  fi
fi

if [[ "$CHECK" -eq 1 ]]; then
  if [[ "$STALE" -eq 1 ]]; then
    echo "kwin mismatch: installed ${VER:-unknown}, patched ${MARK:-unknown}"
  fi
  if [[ "$HASH_BAD" -eq 1 ]]; then
    echo "library hash mismatch"
  fi
  if [[ "$diverged" -eq 1 ]]; then
    echo "diverged: local checkout is not a fast-forward of upstream"
    notify "ASCII Wake diverged" "Local commits are not contained in upstream. Merge or rebase, then run kwin-asciiwake-update. Nothing will be applied automatically."
  elif [[ "$runtime_behind" -eq 1 ]]; then
    notify "ASCII Wake update" "Run kwin-asciiwake-update. Wallpaper changes reload plasmashell. A library change waits for the next login."
  elif [[ "$STALE" -eq 0 && "$HASH_BAD" -eq 0 ]]; then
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
if [[ "$diverged" -eq 1 ]]; then
  echo "diverged: $SOURCE is not a fast-forward of upstream." >&2
  echo "Merge or rebase onto origin, then run the update again. Nothing was pulled." >&2
  exit 2
fi
if [[ "$runtime_behind" -eq 1 || "$docs_behind" -eq 1 ]]; then
  if ! git -C "$SOURCE" merge-base --is-ancestor "$before" "$upstream"; then
    echo "diverged: $SOURCE is not a fast-forward of upstream." >&2
    echo "Merge or rebase onto origin, then run the update again. Nothing was pulled." >&2
    exit 2
  fi
  git -C "$SOURCE" merge --ff-only "$upstream"
fi

head="$(git -C "$SOURCE" rev-parse HEAD)"
if [[ "${ASCIIWAKE_UPDATE_REEXEC:-0}" != 1 && "$head" != "$before" ]]; then
  if git -C "$SOURCE" diff --name-only "$before" "$head" | grep -Eq '^(update\.sh|common\.sh)$'; then
    echo "re-exec update.sh after pull"
    ASCIIWAKE_UPDATE_REEXEC=1 ASCIIWAKE_UPDATE_BEFORE="$before" exec "$SOURCE/update.sh" "$@"
  fi
fi

old="${REV:-${ASCIIWAKE_UPDATE_BEFORE:-$before}}"
mapfile -t changed < <(git -C "$SOURCE" diff --name-only "$old" "$head" || true)

need_kwin_rebuild=$STALE
if [[ "$HASH_BAD" -eq 1 ]]; then
  need_kwin_rebuild=1
fi
need_install=0
need_wall=0
need_shell=0
need_effect=0
need_script=0
need_bridge=0
need_outline=0
for f in "${changed[@]}"; do
  case "$f" in
    patch.diff|build.sh)
      need_kwin_rebuild=1 ;;
    effect/src/*|effect/CMakeLists.txt|install.sh|common.sh|kwin-alpha-launch|systemd/*)
      need_install=1 ;;
    wallpaper/org.fj.asciiwake/*)
      need_wall=1; need_shell=1 ;;
    effect/package/*)
      need_wall=1; need_effect=1 ;;
    wallpaper/test_*.py)
      ;;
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
    README.md|LICENSE|PKGBUILD|kwin-asciiwake.install|*.md|docs/*|tests/*|tools/*|.github/*|.gitignore|.gitattributes)
      ;;
    "") ;;
    *)
      echo "WARN: no install mapping for $f; not rebuilding libkwin" >&2
      ;;
  esac
done

if [[ "$need_kwin_rebuild" -eq 0 && "$need_install" -eq 0 && "$need_wall" -eq 0 && "$need_bridge" -eq 0 && "$need_outline" -eq 0 ]]; then
  printf '%s\n' "$head" > "$SHARE/rev"
  if [[ "$head" != "$old" ]]; then
    echo "no runtime install $head"
  else
    echo "up to date $head"
  fi
  exit 0
fi

# Preflight: before mutating any installed files, verify that
# plasma-plasmashell.service is active (not a manually spawned plasmashell).
# Never silently kill a manual plasmashell; abort with distinct exit code 42.
if [[ "$CHECK" -eq 0 && "${ASCIIWAKE_SKIP_PLASMA_PREFLIGHT:-0}" != 1 ]]; then
  if [[ "$need_wall" -eq 1 || "$need_kwin_rebuild" -eq 1 || "$need_install" -eq 1 ]]; then
    if command -v systemctl >/dev/null 2>&1; then
      if ! systemctl --user is-active --quiet plasma-plasmashell.service 2>/dev/null; then
        manual_pid="$(pgrep -u "${EUID:-$(id -u)}" -x plasmashell 2>/dev/null | head -n1 || true)"
        if [[ -n "$manual_pid" ]]; then
          echo "ASCIIWAKE_PREFLIGHT_PLASMA_MANUAL: plasmashell (PID $manual_pid) is running outside systemd (plasma-plasmashell.service is inactive)." >&2
        else
          echo "ASCIIWAKE_PREFLIGHT_PLASMA_INACTIVE: plasma-plasmashell.service is inactive." >&2
        fi
        echo "No files were modified. Stop the manual plasmashell, start plasma-plasmashell.service via systemd, and retry the update." >&2
        exit 42
      fi
    fi
  fi
fi

if [[ "$need_kwin_rebuild" -eq 1 || "$need_install" -eq 1 ]]; then
  # install.sh verifies files, starts services, reloads plasmashell when needed
  # and commits markers only after those steps succeed. --rebuild is required
  # when the KWin library inputs changed; effect-only must not claim a lib update.
  install_args=()
  if [[ "$need_kwin_rebuild" -eq 1 ]]; then
    install_args+=(--rebuild)
  fi
  "$SOURCE/install.sh" "${install_args[@]}"
  result="$(cat "$SHARE/lib.rebuild" 2>/dev/null || true)"
  if [[ "$result" == "full" ]]; then
    notify "ASCII Wake library updated" "Log out and back in to load it."
  else
    notify "ASCII Wake updated" "Runtime files were refreshed. The KWin library was not rebuilt."
  fi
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
mkdir -p "$HOME/.config/systemd/user" "$HOME/.config/autostart"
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

session="$(kwin_alpha_wayland_session || true)"
if [[ -n "$session" ]]; then
  export XDG_RUNTIME_DIR="${session%% *}"
  export WAYLAND_DISPLAY="${session##* }"
  export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=$XDG_RUNTIME_DIR/bus}"
fi
if [[ "$need_bridge" -eq 1 ]]; then
  if ! systemctl --user restart asciiwake-bridge.service || ! systemctl --user is-active --quiet asciiwake-bridge.service; then
    systemctl --user --no-pager --full status asciiwake-bridge.service >&2 || true
    installer_error "The updated bridge is not active. Check Python imports and the service status above; revision marker was not advanced so the update can be retried."
    exit 1
  fi
fi
QDBUS="$(qdbus6_command 2>/dev/null || echo qdbus6)"
if [[ "$need_effect" -eq 1 ]]; then
  "$QDBUS" org.kde.KWin /Effects org.kde.kwin.Effects.unloadEffect asciiwakeclick >/dev/null 2>&1 || true
  "$QDBUS" org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect asciiwakeclick >/dev/null 2>&1 || true
fi
if [[ "$need_script" -eq 1 ]]; then
  "$QDBUS" org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript asciiwake-bridge >/dev/null 2>&1 || true
  if ! "$PREFIX/bin/asciiwake-load-script.sh"; then
    installer_error "The updated KWin cursor script could not be loaded. Check qdbus6 and KWin scripting; revision marker was not advanced."
    exit 1
  fi
fi
if [[ "$need_shell" -eq 1 ]]; then
  if [[ -n "${WAYLAND_DISPLAY:-}" && -n "${XDG_RUNTIME_DIR:-}" && -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ]]; then
    systemctl --user set-environment WAYLAND_DISPLAY="$WAYLAND_DISPLAY" || true
    notify "ASCII Wake updated" "plasmashell restarts now. The screen goes black briefly."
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
    notify "ASCII Wake updated" "No Wayland socket. Log out and back in to load the wallpaper."
  fi
else
  notify "ASCII Wake updated" "Files copied."
fi
commit_wallpaper_backup
printf '%s\n' "$head" > "$SHARE/rev"
echo "applied $head"
exit 0
