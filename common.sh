# shellcheck shell=bash
# Shared paths. Source this file, do not run it.
# The greeter loads libkwin and effect plugins from /usr. Nothing may land there.

# Keep the runtime payload in one list. install.sh, update.sh and verify.sh all
# source this file; adding a converter must not silently fix only one of them.
ASCIIWAKE_BRIDGE_MODULES=(
  asciiwake_bridge.py bridge_guard.py grade.py
  glyph_atlas.py glyph_cells.py glyph_edges.py glyph_fit.py glyph_png.py
  glyph_random.py glyph_sets.py video_convert.py
)

install_bridge_modules() {
  local source="$1" dest="$2" module
  for module in "${ASCIIWAKE_BRIDGE_MODULES[@]}"; do
    install -Dm755 "$source/$module" "$dest/$module"
  done
}

ensure_bridge_python_env() {
  local requirements="$1" pyenv="$2"
  local vpy="$pyenv/bin/python"
  if [[ ! -r "$requirements" ]]; then
    installer_error "Python requirements are missing or unreadable: $requirements. Restore the checkout/package and file read permissions."
    return 1
  fi
  if [[ -x "$vpy" ]] && "$vpy" -c 'import dbus_next, websockets, PIL, numpy' >/dev/null 2>&1; then
    return 0
  fi
  if [[ ! -x "$vpy" ]]; then
    installer_event "stage python-venv"
    echo "Creating user-local Python environment: $pyenv" >&2
    if ! python3 -m venv --system-site-packages "$pyenv"; then
      installer_error "Cannot create the Python environment under ~/.local. Install Python venv/ensurepip support and check home-directory permissions/free space."
      return 1
    fi
  fi
  installer_event "stage python-packages"
  echo "Installing Python dependencies into $pyenv (pip)" >&2
  if ! "$vpy" -m pip install --disable-pip-version-check --quiet -r "$requirements"; then
    installer_error "Python dependencies could not be installed. Check the pip error above, network access and write access to ~/.local, then retry."
    return 1
  fi
  if ! "$vpy" -c 'import dbus_next, websockets, PIL, numpy' >/dev/null 2>&1; then
    installer_error "The Python environment still lacks dbus_next, websockets, Pillow or NumPy. Install those dependencies and rerun the installer."
    return 1
  fi
}

trusted_binary() {
  local name="$1" path mode
  for path in "/usr/bin/$name" "/usr/sbin/$name" "/bin/$name" "/sbin/$name"; do
    [[ -f "$path" && ! -L "$path" && -x "$path" ]] || continue
    [[ "$(/usr/bin/stat -c '%u' -- "$path" 2>/dev/null)" == "0" ]] || continue
    mode="$(/usr/bin/stat -c '%a' -- "$path" 2>/dev/null || true)"
    [[ -n "$mode" ]] || continue
    if (( 8#$mode & 8#022 )); then
      continue
    fi
    printf '%s\n' "$path"
    return 0
  done
  return 1
}

# Print a safe upstream KWin version, without epoch or package revision.
normalize_kwin_version() {
  local raw="${1##*:}"
  raw="${raw%-*}"
  if [[ "$raw" =~ ^[0-9]+([.][0-9]+){1,3}$ ]]; then
    printf '%s\n' "$raw"
    return 0
  fi
  return 1
}

kwin_version() {
  local ver="" raw="" candidate base dir pacman_bin
  if pacman_bin="$(trusted_binary pacman)"; then
    raw="$("$pacman_bin" -Q kwin 2>/dev/null | awk 'NR==1 {print $2; exit}' || true)"
    ver="$(normalize_kwin_version "$raw" || true)"
  fi
  if [[ -z "$ver" ]] && command -v kwin_wayland >/dev/null 2>&1; then
    raw="$(kwin_wayland --version 2>/dev/null | awk 'NR==1 {print $2; exit}' || true)"
    ver="$(normalize_kwin_version "$raw" || true)"
  fi
  if [[ -z "$ver" ]]; then
    local dirs="${KWIN_ALPHA_LIBDIRS:-/usr/lib:/usr/lib64:/usr/local/lib:/usr/lib/x86_64-linux-gnu:/usr/lib/aarch64-linux-gnu}"
    local old_ifs="$IFS"
    IFS=':'
    for dir in $dirs; do
      [[ -n "$dir" ]] || continue
      for candidate in "$dir"/libkwin.so.6 "$dir"/libkwin.so.6.*; do
        [[ -n "$candidate" && -e "$candidate" ]] || continue
        base="$(basename "$(readlink -f "$candidate")")"
        ver="$(normalize_kwin_version "${base#libkwin.so.}" || true)"
        if [[ -n "$ver" ]]; then break 2; fi
      done
    done
    IFS="$old_ifs"
  fi
  if [[ -z "$ver" ]] && command -v ldconfig >/dev/null 2>&1; then
    candidate="$(ldconfig -p 2>/dev/null | awk '$1 == "libkwin.so.6" {print $NF; exit}' || true)"
    if [[ -n "$candidate" && -e "$candidate" ]]; then
      base="$(basename "$(readlink -f "$candidate")")"
      ver="$(normalize_kwin_version "${base#libkwin.so.}" || true)"
    fi
  fi
  if [[ -z "$ver" ]]; then
    echo "cannot determine the KWin version. Install KWin or make pacman -Q kwin, kwin_wayland --version, or libkwin.so.6 available; then rerun install.sh" >&2
    return 1
  fi
  printf '%s\n' "$ver"
}

qt6_websockets_available() {
  local pacman_bin rpm_bin dpkg_bin
  if pacman_bin="$(trusted_binary pacman)"; then
    if "$pacman_bin" -Q qt6-websockets >/dev/null 2>&1; then
      return 0
    fi
  elif rpm_bin="$(trusted_binary rpm)"; then
    if "$rpm_bin" -q qt6-qtwebsockets >/dev/null 2>&1; then
      return 0
    fi
  elif dpkg_bin="$(trusted_binary dpkg-query)"; then
    if "$dpkg_bin" -W -f='${Status}\n' qml6-module-qtwebsockets 2>/dev/null | grep -q "install ok installed"; then
      return 0
    fi
  fi
  if command -v pkg-config >/dev/null 2>&1 && pkg-config --exists Qt6WebSockets >/dev/null 2>&1; then
    return 0
  fi
  local qml_dirs="${KWIN_ALPHA_QML_DIRS:-/usr/lib/qt6/qml:/usr/lib64/qt6/qml:/usr/local/lib/qt6/qml:/usr/lib/x86_64-linux-gnu/qt6/qml:/usr/lib/aarch64-linux-gnu/qt6/qml}"
  if command -v qtpaths6 >/dev/null 2>&1; then
    qml_dirs="$(qtpaths6 --install-qml 2>/dev/null || true):$qml_dirs"
  elif command -v qmake6 >/dev/null 2>&1; then
    qml_dirs="$(qmake6 -query QT_INSTALL_QML 2>/dev/null || true):$qml_dirs"
  fi
  local old_ifs="$IFS" dir
  IFS=':'
  for dir in $qml_dirs; do
    if [[ -n "$dir" && -d "$dir/QtWebSockets" ]]; then
      IFS="$old_ifs"
      return 0
    fi
  done
  IFS="$old_ifs"
  return 1
}

# GUI children have no controlling terminal for sudo. Prefer the desktop's
# Polkit askpass path there; command-line installs keep sudo/doas as before.
elevation_command() {
  local bin
  if [[ "${ASCIIWAKE_INSTALLER_UI:-0}" == "1" ]] && bin="$(trusted_binary pkexec)"; then
    printf '%s\n' "$bin"
    return 0
  fi
  if bin="$(trusted_binary sudo)"; then
    printf '%s\n' "$bin"
    return 0
  elif bin="$(trusted_binary doas)"; then
    printf '%s\n' "$bin"
    return 0
  fi
  return 1
}

kwin_alpha_prefix() {
  realpath -m "${KWIN_ASCIIWAKE_PREFIX:-$HOME/.local}"
}

# The only allowed destination. /usr and /usr/local are not install locations:
# the greeter also sees /usr/lib/qt6/plugins and /usr/lib/libkwin.so.*.
refuse_prefix() {
  local want have
  want="$(realpath -m "$HOME/.local")"
  have="$(realpath -m "$1")"
  if [[ "$have" != "$want" ]]; then
    echo "Prefix $have refused. Only $want." >&2
    echo "Not /usr and not /usr/local: the greeter would stay black." >&2
    return 2
  fi
}

# True for paths that must not trigger a runtime install or a desktop notice.
# Keep wallpaper/asciiwake_settings.py:_runtime_changes in step with this list.
asciiwake_nonruntime_path() {
  case "$1" in
    README.md|LICENSE|PKGBUILD|kwin-asciiwake.install|*.md|docs/*)
      return 0 ;;
    tests/*|tools/*|.github/*|.gitignore|.gitattributes|.mailmap)
      return 0 ;;
    *)
      return 1 ;;
  esac
}

# patch.diff and build.sh are the inputs of libkwin itself. Effect sources are not.
asciiwake_kwin_lib_input() {
  case "$1" in
    patch.diff|build.sh) return 0 ;;
    *) return 1 ;;
  esac
}

# A reused ~/.local build directory is tied to the source path in CMakeCache.
# A later checkout or package path must not fail with a stale cache.
kwin_alpha_reset_stale_build() {
  local build="$1" src="$2" cache cached
  cache="$build/CMakeCache.txt"
  [[ -f "$cache" ]] || return 0
  cached="$(awk -F= '/^CMAKE_HOME_DIRECTORY:INTERNAL=/{print $2; exit}' "$cache")"
  if [[ "$cached" != "$src" ]]; then
    echo "Stale build cache was configured for ${cached:-unknown}; recreating $build" >&2
    rm -rf "$build"
  fi
}

kwin_alpha_lib_inputs_stamp() {
  local root="$1"
  [[ -f "$root/patch.diff" && -f "$root/build.sh" ]] || return 1
  # Strip filenames before the outer hash: the stamp must not depend on
  # whether the caller passes a relative or absolute checkout path.
  sha256sum "$root/patch.diff" "$root/build.sh" | awk '{print $1}' | sha256sum | awk '{print $1}'
}

# 0 when the installed libkwin.so.$ver matches lib.sha256. Missing files fail.
kwin_alpha_lib_hash_ok() {
  local ver="$1" prefix="${2:-$(kwin_alpha_prefix)}"
  local lib="$prefix/lib/kwin-alpha/libkwin.so.$ver"
  local hashf="$prefix/share/kwin-alpha/lib.sha256"
  local got want
  [[ -n "$ver" && -f "$lib" && -f "$hashf" ]] || return 1
  got="$(sha256sum "$lib" | awk '{print $1}')"
  want="$(awk 'NR==1 {print $1}' "$hashf")"
  [[ -n "$got" && "$got" == "$want" ]]
}

# Print "runtime_dir display" for the first usable Wayland socket.
# XDG_RUNTIME_DIR is preferred; /run/user/$uid is the fallback. Any wayland-N counts.
kwin_alpha_wayland_session() {
  local uid dir name base seen="|"
  uid="$(id -u)"
  local -a dirs=()
  [[ -n "${XDG_RUNTIME_DIR:-}" ]] && dirs+=("$XDG_RUNTIME_DIR")
  dirs+=("/run/user/$uid")
  if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    for dir in "${dirs[@]}"; do
      if [[ -n "$dir" && -S "$dir/$WAYLAND_DISPLAY" ]]; then
        printf '%s %s\n' "$dir" "$WAYLAND_DISPLAY"
        return 0
      fi
    done
  fi
  for dir in "${dirs[@]}"; do
    [[ -n "$dir" && -d "$dir" ]] || continue
    case "$seen" in
      *"|$dir|"*) continue ;;
    esac
    seen="${seen}${dir}|"
    for name in "$dir"/wayland-[0-9]*; do
      [[ -S "$name" ]] || continue
      base="$(basename "$name")"
      printf '%s %s\n' "$dir" "$base"
      return 0
    done
  done
  return 1
}

refuse_dest() {
  local dest="$1" canon home_local home_config
  [[ -n "$dest" ]] || return 2
  canon="$(realpath -m -- "$dest" 2>/dev/null || true)"
  if [[ -z "$canon" ]]; then
    echo "Destination $dest could not be resolved — refused." >&2
    return 2
  fi
  case "$canon" in
    /usr|/usr/*)
      echo "Destination $dest resolves to $canon under /usr — refused (greeter)." >&2
      return 2
      ;;
  esac
  home_local="$(realpath -m -- "$HOME/.local")"
  home_config="$(realpath -m -- "$HOME/.config")"
  case "$canon" in
    "$home_local"|"$home_local"/*|"$home_config"|"$home_config"/*)
      return 0
      ;;
  esac
  echo "Destination $dest resolves to $canon, outside ~/.local and ~/.config — refused." >&2
  return 2
}

# Replace the wallpaper atomically. The live tree remains untouched until the
# staged tree is complete and validated. Existing generated UI assets survive.
replace_wallpaper() {
  local source="$1" dest="$2" icon="${3:-}"
  local parent stage backup=""
  parent="$(dirname "$dest")"
  if [[ ! -d "$source" || ! -r "$source" ]]; then
    echo "ERROR: wallpaper source is missing or unreadable: $source" >&2
    return 1
  fi
  if ! mkdir -p "$parent"; then
    echo "ERROR: cannot create wallpaper parent $parent; check ~/.local permissions" >&2
    return 1
  fi
  if ! stage="$(mktemp -d "$parent/.asciiwake-new.XXXXXX")"; then
    echo "ERROR: cannot stage wallpaper under $parent; check permissions and free space" >&2
    return 1
  fi
  if ! cp -a "$source/." "$stage/"; then
    echo "ERROR: could not read/copy wallpaper source $source; check tracked-file modes over 9p" >&2
    rm -rf "$stage"
    return 1
  fi
  if [[ -d "$dest/contents/ui" ]]; then
    mkdir -p "$stage/contents/ui"
    cp -an "$dest/contents/ui/." "$stage/contents/ui/" 2>/dev/null || true
    # glyphcells.js is a tracked starter now, so no-clobber would replace a
    # real converted grid with the starter on every update.
    if [[ -f "$dest/contents/ui/glyphcells.js" ]]; then
      cp -a "$dest/contents/ui/glyphcells.js" "$stage/contents/ui/glyphcells.js" || true
    fi
  fi
  if ! grep -q 'contextualActions' "$stage/contents/ui/main.qml"; then
    echo "ERROR: desktop context-menu action missing from staged main.qml" >&2
    rm -rf "$stage"
    return 1
  fi
  if [[ -n "$icon" ]]; then
    if ! install -Dm644 "$icon" "$stage/contents/ui/asciiwake-settings-icon.png"; then
      rm -rf "$stage"
      return 1
    fi
  fi
  if [[ -e "$dest" ]]; then
    backup="$(mktemp -d "$parent/.asciiwake-old.XXXXXX")"
    rmdir "$backup"
    if ! mv "$dest" "$backup"; then
      echo "ERROR: cannot move existing wallpaper $dest; check ownership and permissions" >&2
      rm -rf "$stage"
      return 1
    fi
  fi
  if ! mv "$stage" "$dest"; then
    echo "ERROR: cannot activate staged wallpaper at $dest; previous tree will be restored" >&2
    if [[ -n "$backup" && -e "$backup" ]]; then
      mv "$backup" "$dest" || true
    fi
    rm -rf "$stage"
    return 1
  fi
  if [[ -n "$backup" ]]; then
    if [[ "${ASCIIWAKE_WALLPAPER_KEEP_BACKUP:-0}" == 1 ]]; then
      # Caller commits or restores. A later failure must still have the old tree.
      ASCIIWAKE_WALLPAPER_BACKUP="$backup"
      ASCIIWAKE_WALLPAPER_DEST="$dest"
    else
      rm -rf "$backup"
    fi
  fi
}

commit_wallpaper_backup() {
  if [[ -n "${ASCIIWAKE_WALLPAPER_BACKUP:-}" && -e "${ASCIIWAKE_WALLPAPER_BACKUP}" ]]; then
    rm -rf "$ASCIIWAKE_WALLPAPER_BACKUP"
  fi
  ASCIIWAKE_WALLPAPER_BACKUP=""
  ASCIIWAKE_WALLPAPER_DEST=""
}

restore_wallpaper_backup() {
  local dest="${ASCIIWAKE_WALLPAPER_DEST:-}" backup="${ASCIIWAKE_WALLPAPER_BACKUP:-}" failed
  [[ -n "$backup" && -e "$backup" && -n "$dest" ]] || return 0
  failed="$(mktemp -d "$(dirname "$dest")/.asciiwake-fail.XXXXXX")" || return 1
  if mv "$dest" "$failed" && mv "$backup" "$dest"; then
    rm -rf "$failed"
    ASCIIWAKE_WALLPAPER_BACKUP=""
    ASCIIWAKE_WALLPAPER_DEST=""
    echo "restored previous wallpaper tree at $dest" >&2
    return 0
  fi
  echo "ERROR: wallpaper rollback incomplete; backup remains at $backup" >&2
  return 1
}

# Music reactivity reads the system output monitor through Cava. Install the
# package when it is missing; the user-local install still refuses root and
# only the system package manager may touch system paths.
qdbus6_command() {
  local bin
  for bin in qdbus6 qdbus-qt6; do
    if command -v "$bin" >/dev/null 2>&1; then
      command -v "$bin"
      return 0
    fi
  done
  if [[ -x /usr/lib/qt6/bin/qdbus ]]; then
    printf '/usr/lib/qt6/bin/qdbus\n'
    return 0
  fi
  return 1
}

find_dnf_binary() {
  local bin
  for bin in dnf5 dnf-3 dnf; do
    if trusted_binary "$bin" 2>/dev/null; then
      return 0
    fi
  done
  return 1
}

ensure_cava() {
  if command -v cava >/dev/null 2>&1; then
    return 0
  fi
  local elevate=()
  if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    local helper
    if helper="$(elevation_command)"; then
      elevate=("$helper")
    else
      installer_error "Cava is missing and no privilege helper is available. Install pkexec/Polkit for GUI installs or sudo/doas for CLI installs, then retry."
      return 1
    fi
  fi
  echo "cava is missing; installing it for music reactivity..." >&2
  local pm
  if pm="$(trusted_binary pacman)"; then
    if ! run_pacman_install "$pm" "${elevate[0]:-}" cava; then
      return 1
    fi
  elif pm="$(trusted_binary apt-get)"; then
    if ! "${elevate[@]}" "$pm" update -qq || ! "${elevate[@]}" "$pm" install -y cava; then
      echo "could not install cava with apt-get" >&2
      return 1
    fi
  elif pm="$(find_dnf_binary)"; then
    if ! "${elevate[@]}" "$pm" install -y cava; then
      echo "could not install cava with dnf" >&2
      return 1
    fi
  elif pm="$(trusted_binary zypper)"; then
    if ! "${elevate[@]}" "$pm" --non-interactive install cava; then
      echo "could not install cava with zypper" >&2
      return 1
    fi
  else
    installer_error "Cava is missing and no supported package manager was found. Install Cava with your distribution package manager, then retry."
    return 1
  fi
  if ! command -v cava >/dev/null 2>&1; then
    installer_error "Cava is still not executable after package installation. Check the package manager output and PATH, then retry."
    return 1
  fi
}

# The graphical installer sets this so it can show the current stage.
# A normal CLI run prints nothing extra.
installer_event() {
  if [[ "${ASCIIWAKE_INSTALLER_UI:-0}" == "1" ]]; then
    printf 'EVENT %s\n' "$*"
  fi
}

installer_error() {
  local message="$*"
  installer_event "error $message"
  printf 'ERROR: %s\n' "$message" >&2
}

diagnose_command_failure() {
  local output="$1" step="$2"
  if grep -Eiq 'a terminal is required to read the password|no password was supplied' <<< "$output"; then
    installer_error "The privilege helper cannot ask for a password without a terminal. Run ./install.sh in a terminal, or use the GUI with pkexec/Polkit installed."
  elif grep -Eiq 'error authenticating|authentication failed|dismissed|cancelled|canceled|not authorized' <<< "$output"; then
    installer_error "Package installation was not authorized. Approve the Polkit dialog or run the CLI installer with a working sudo/doas prompt, then retry."
  elif grep -Eiq 'breaks dependency|unresolvable package conflicts|partial upgrade|failed to prepare transaction' <<< "$output"; then
    installer_error "The system has pending or conflicting package upgrades. Run sudo pacman -Syu, resolve conflicts, then retry."
  elif grep -Eiq 'permission denied|read-only file system|operation not permitted' <<< "$output"; then
    installer_error "A file operation was denied during $step. Check source readability and write access to ~/.local; builds belong outside the read-only source/9p tree."
  elif grep -Eiq 'no space left on device' <<< "$output"; then
    installer_error "The disk is full. Free space in the home and temporary directories, then retry."
  elif grep -Eiq 'could not resolve host|connection timed out|network is unreachable|failed retrieving file' <<< "$output"; then
    installer_error "A download failed during $step. Check the network and repository/mirror status, then retry."
  elif grep -Eiq 'modulenotfounderror|importerror' <<< "$output"; then
    installer_error "A Python import failed during $step. Check the module name and traceback in the log, reinstall dependencies, then retry."
  else
    return 1
  fi
}

package_manager_error() {
  local log="$1"
  if grep -Eiq 'error authenticating|authentication failed|authentication is required|dismissed|cancelled|canceled|incorrect password|not authorized' "$log"; then
    installer_error "Package installation was not authorized. Approve the Polkit dialog and enter the correct password, then retry. In a terminal, run ./install.sh so sudo can prompt."
  elif grep -Eiq 'a terminal is required to read the password|no password was supplied' "$log"; then
    installer_error "The privilege helper cannot ask for a password without a terminal. Run ./install.sh in a terminal, or use the GUI with pkexec/Polkit installed."
  elif grep -Eiq 'breaks dependency|unresolvable package conflicts|partial upgrade|failed to prepare transaction' "$log"; then
    installer_error "The system has pending or conflicting package upgrades. Run sudo pacman -Syu, resolve any conflicts, then retry. The installer will not force a partial upgrade."
  elif grep -Eiq 'unable to lock database|failed to init transaction|lock file|could not get lock|dpkg frontend lock|holding the yum lock' "$log"; then
    installer_error "The package database is locked. Close other package managers and wait for them to finish, then retry."
  elif grep -Eiq 'could not resolve host|failed retrieving file|connection timed out|temporary failure in name resolution|network is unreachable' "$log"; then
    installer_error "Packages could not be downloaded. Check the network and package mirrors, then retry."
  else
    installer_error "The package manager could not install the required packages. Review its output in the log, resolve the reported error, then retry."
  fi
}

run_pacman_install() {
  local pacman_bin="$1" helper="${2:-}"
  shift 2
  local log rc=0
  if ! log="$(mktemp "${TMPDIR:-/tmp}/asciiwake-pacman.XXXXXX")"; then
    installer_error "Cannot create a temporary package-manager log. Check /tmp permissions and free space."
    return 1
  fi
  if [[ -n "$helper" ]]; then
    "$helper" "$pacman_bin" -S --needed --noconfirm "$@" 2>&1 | tee "$log"
    rc=${PIPESTATUS[0]}
  else
    "$pacman_bin" -S --needed --noconfirm "$@" 2>&1 | tee "$log"
    rc=${PIPESTATUS[0]}
  fi
  if [[ "$rc" -ne 0 ]]; then
    package_manager_error "$log"
    rm -f "$log"
    return "$rc"
  fi
  rm -f "$log"
}

detect_package_manager() {
  if trusted_binary pacman >/dev/null 2>&1; then
    printf 'pacman\n'
    return 0
  fi
  if find_dnf_binary >/dev/null 2>&1; then
    printf 'dnf\n'
    return 0
  fi
  if trusted_binary apt-get >/dev/null 2>&1; then
    printf 'apt\n'
    return 0
  fi
  return 1
}

run_dnf_install() {
  local dnf_bin="$1" helper="${2:-}"
  shift 2
  local log rc=0
  if ! log="$(mktemp "${TMPDIR:-/tmp}/asciiwake-dnf.XXXXXX")"; then
    installer_error "Cannot create a temporary package-manager log. Check /tmp permissions and free space."
    return 1
  fi
  if [[ -n "$helper" ]]; then
    "$helper" "$dnf_bin" install -y "$@" 2>&1 | tee "$log"
    rc=${PIPESTATUS[0]}
  else
    "$dnf_bin" install -y "$@" 2>&1 | tee "$log"
    rc=${PIPESTATUS[0]}
  fi
  if [[ "$rc" -ne 0 ]]; then
    package_manager_error "$log"
    rm -f "$log"
    return "$rc"
  fi
  rm -f "$log"
}

run_apt_install() {
  local apt_bin="$1" helper="${2:-}"
  shift 2
  local log rc=0
  if ! log="$(mktemp "${TMPDIR:-/tmp}/asciiwake-apt.XXXXXX")"; then
    installer_error "Cannot create a temporary package-manager log. Check /tmp permissions and free space."
    return 1
  fi
  if [[ -n "$helper" ]]; then
    "$helper" env DEBIAN_FRONTEND=noninteractive "$apt_bin" update -qq 2>&1 | tee "$log"
    rc=${PIPESTATUS[0]}
    if [[ "$rc" -eq 0 ]]; then
      "$helper" env DEBIAN_FRONTEND=noninteractive "$apt_bin" install -y "$@" 2>&1 | tee -a "$log"
      rc=${PIPESTATUS[0]}
    fi
  else
    DEBIAN_FRONTEND=noninteractive "$apt_bin" update -qq 2>&1 | tee "$log"
    rc=${PIPESTATUS[0]}
    if [[ "$rc" -eq 0 ]]; then
      DEBIAN_FRONTEND=noninteractive "$apt_bin" install -y "$@" 2>&1 | tee -a "$log"
      rc=${PIPESTATUS[0]}
    fi
  fi
  if [[ "$rc" -ne 0 ]]; then
    package_manager_error "$log"
    rm -f "$log"
    return "$rc"
  fi
  rm -f "$log"
}

# Install all system packages needed for the KWin build, wallpaper runtime and
# the native PipeWire helper. The project itself still stays under ~/.local;
# only the distro package manager touches /usr. Supports pacman (Arch/EndeavourOS),
# dnf (Fedora KDE) and apt-get (Debian/Ubuntu/Kubuntu/KDE Neon).
ensure_system_dependencies() {
  local dry_run="${1:-0}"
  local pm_kind="" pm_bin=""
  pm_kind="$(detect_package_manager || true)"
  if [[ -z "$pm_kind" ]]; then
    local missing=()
    command -v cmake >/dev/null 2>&1 || missing+=(cmake)
    command -v ninja >/dev/null 2>&1 || missing+=(ninja)
    command -v git >/dev/null 2>&1 || missing+=(git)
    command -v patchelf >/dev/null 2>&1 || missing+=(patchelf)
    command -v python3 >/dev/null 2>&1 || missing+=(python3)
    command -v rustc >/dev/null 2>&1 || missing+=(rustc)
    command -v cc >/dev/null 2>&1 || missing+=(cc)
    command -v pkg-config >/dev/null 2>&1 || missing+=(pkg-config)
    command -v magick >/dev/null 2>&1 || command -v convert >/dev/null 2>&1 || missing+=(imagemagick)
    if ! qdbus6_command >/dev/null 2>&1; then missing+=(qdbus6); fi
    if ! qt6_websockets_available; then missing+=(Qt6WebSockets); fi
    if ! command -v cava >/dev/null 2>&1; then missing+=(cava); fi
    if [[ ${#missing[@]} -gt 0 ]]; then
      echo "Automatic dependency install is implemented for pacman (Arch/EndeavourOS), dnf (Fedora) and apt (Debian/Ubuntu/KDE Neon)." >&2
      echo "Missing system dependencies: ${missing[*]}" >&2
      echo "Install CMake, Ninja, extra-cmake-modules, Git, patchelf, Python 3, Rust, C compiler," >&2
      echo "PipeWire headers, Qt6 WebSockets, Qt6 tools (qdbus6), ImageMagick and Cava" >&2
      echo "with your package manager, then rerun install.sh." >&2
      installer_error "Required dependencies are missing and automatic installation is unavailable without pacman, dnf or apt: ${missing[*]}. Install them manually, then retry."
      return 1
    fi
    return 0
  fi

  local -a packages=()
  local -a missing=()
  local -a elevate=()
  local pkg rpm_bin="" dpkg_bin=""
  if [[ "$pm_kind" == "pacman" ]]; then
    pm_bin="$(trusted_binary pacman)"
    packages=(
      cmake ninja extra-cmake-modules git patchelf python
      plasma-wayland-protocols wayland-protocols vulkan-headers
      qt6-websockets qt6-tools imagemagick cava
      rust gcc binutils pkgconf libpipewire pipewire
      python-pyqt6
    )
    for pkg in "${packages[@]}"; do
      if ! "$pm_bin" -Q "$pkg" >/dev/null 2>&1; then
        missing+=("$pkg")
      fi
    done
  elif [[ "$pm_kind" == "dnf" ]]; then
    pm_bin="$(find_dnf_binary)"
    rpm_bin="$(trusted_binary rpm || true)"
    packages=(
      cmake ninja-build extra-cmake-modules git patchelf python3
      kwin-devel qt6-qtbase-devel qt6-qtdeclarative-devel
      plasma-wayland-protocols-devel wayland-protocols-devel vulkan-headers
      qt6-qtwebsockets qt6-qtwebsockets-devel qt6-qttools ImageMagick cava
      rust cargo gcc gcc-c++ binutils pkgconf-pkg-config pipewire-devel pipewire
      python3-pyqt6
    )
    for pkg in "${packages[@]}"; do
      if [[ -z "$rpm_bin" ]] || ! "$rpm_bin" -q "$pkg" >/dev/null 2>&1; then
        missing+=("$pkg")
      fi
    done
  elif [[ "$pm_kind" == "apt" ]]; then
    pm_bin="$(trusted_binary apt-get)"
    dpkg_bin="$(trusted_binary dpkg-query || true)"
    packages=(
      cmake ninja-build extra-cmake-modules git patchelf python3 python3-venv
      kwin-dev qt6-base-dev qt6-declarative-dev
      plasma-wayland-protocols wayland-protocols libvulkan-dev
      qml6-module-qtwebsockets qt6-websockets-dev qdbus-qt6 qt6-tools-dev-tools
      imagemagick cava rustc cargo build-essential binutils pkg-config
      libpipewire-0.3-dev pipewire python3-pyqt6 python3-pyqt6.qtquick
    )
    for pkg in "${packages[@]}"; do
      if [[ -z "$dpkg_bin" ]] || ! "$dpkg_bin" -W -f='${Status}\n' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
        missing+=("$pkg")
      fi
    done
  fi

  if [[ ${#missing[@]} -eq 0 ]]; then
    echo "System dependencies already installed."
    return 0
  fi
  echo "Missing system dependencies: ${missing[*]}" >&2
  echo "Installing them with $pm_kind (the installer itself still only writes to ~/.local)..." >&2
  installer_event "stage packages"
  installer_event "packages ${missing[*]}"
  local pkg_name
  for pkg_name in "${missing[@]}"; do
    installer_event "package $pkg_name"
  done
  if [[ "$dry_run" == "1" || "$dry_run" == "--dry-run" ]]; then
    if [[ "$pm_kind" == "pacman" ]]; then
      echo "dry-run: would run: ${elevate[*]:-sudo} $pm_bin -S --needed --noconfirm ${missing[*]}"
    elif [[ "$pm_kind" == "dnf" ]]; then
      echo "dry-run: would run: ${elevate[*]:-sudo} $pm_bin install -y ${missing[*]}"
    else
      echo "dry-run: would run: ${elevate[*]:-sudo} $pm_bin update -qq && ${elevate[*]:-sudo} $pm_bin install -y ${missing[*]}"
    fi
    return 0
  fi
  if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    local helper
    if helper="$(elevation_command)"; then
      elevate=("$helper")
    else
      installer_error "Missing packages require authorization, but no pkexec, sudo or doas executable is available. Install a privilege helper or install the listed packages manually."
      return 1
    fi
  fi
  if [[ "$pm_kind" == "pacman" ]]; then
    if ! run_pacman_install "$pm_bin" "${elevate[0]:-}" "${missing[@]}"; then
      return 1
    fi
  elif [[ "$pm_kind" == "dnf" ]]; then
    if ! run_dnf_install "$pm_bin" "${elevate[0]:-}" "${missing[@]}"; then
      return 1
    fi
  else
    if ! run_apt_install "$pm_bin" "${elevate[0]:-}" "${missing[@]}"; then
      return 1
    fi
  fi
}
