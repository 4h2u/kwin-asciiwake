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
    echo "Python requirements file is missing or unreadable: $requirements" >&2
    return 1
  fi
  if [[ -x "$vpy" ]] && "$vpy" -c 'import dbus_next, websockets, PIL, numpy' >/dev/null 2>&1; then
    return 0
  fi
  if [[ ! -x "$vpy" ]]; then
    installer_event "stage python-venv"
    echo "Creating user-local Python environment: $pyenv" >&2
    if ! python3 -m venv --system-site-packages "$pyenv"; then
      echo "cannot create venv; install python (with venv/ensurepip)" >&2
      return 1
    fi
  fi
  installer_event "stage python-packages"
  echo "Installing Python dependencies into $pyenv (pip)" >&2
  if ! "$vpy" -m pip install --disable-pip-version-check --quiet -r "$requirements"; then
    echo "could not install dbus-next websockets pillow numpy into $pyenv" >&2
    return 1
  fi
  if ! "$vpy" -c 'import dbus_next, websockets, PIL, numpy' >/dev/null 2>&1; then
    echo "Python environment is still missing dbus_next, websockets, PIL, or numpy" >&2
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
    local dirs="${KWIN_ALPHA_LIBDIRS:-/usr/lib:/usr/lib64:/usr/local/lib}"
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
  local pacman_bin
  if pacman_bin="$(trusted_binary pacman)"; then
    if "$pacman_bin" -Q qt6-websockets >/dev/null 2>&1; then
      return 0
    fi
  fi
  if command -v pkg-config >/dev/null 2>&1 && pkg-config --exists Qt6WebSockets >/dev/null 2>&1; then
    return 0
  fi
  local qml_dirs="${KWIN_ALPHA_QML_DIRS:-/usr/lib/qt6/qml:/usr/lib64/qt6/qml:/usr/local/lib/qt6/qml}"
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

refuse_dest() {
  local dest="$1" canon
  canon="$(realpath -m "$dest" 2>/dev/null || true)"
  case "$dest" in
    /usr|/usr/*|/usr/local|/usr/local/*)
      echo "Destination $dest is under /usr — refused (greeter)." >&2
      return 2
      ;;
  esac
  case "$canon" in
    /usr|/usr/*|/usr/local|/usr/local/*)
      echo "Destination $dest resolves to $canon under /usr — refused (greeter)." >&2
      return 2
      ;;
  esac
}

# Replace the wallpaper atomically. The live tree remains untouched until the
# staged tree is complete and validated. Existing generated UI assets survive.
replace_wallpaper() {
  local source="$1" dest="$2" icon="${3:-}"
  local parent stage backup=""
  parent="$(dirname "$dest")"
  mkdir -p "$parent"
  stage="$(mktemp -d "$parent/.asciiwake-new.XXXXXX")"
  if ! cp -a "$source/." "$stage/"; then
    rm -rf "$stage"
    return 1
  fi
  if [[ -d "$dest/contents/ui" ]]; then
    mkdir -p "$stage/contents/ui"
    cp -an "$dest/contents/ui/." "$stage/contents/ui/" 2>/dev/null || true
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
      rm -rf "$stage"
      return 1
    fi
  fi
  if ! mv "$stage" "$dest"; then
    if [[ -n "$backup" && -e "$backup" ]]; then
      mv "$backup" "$dest" || true
    fi
    rm -rf "$stage"
    return 1
  fi
  if [[ -n "$backup" ]]; then
    rm -rf "$backup"
  fi
}

# Music reactivity reads the system output monitor through Cava. Install the
# package when it is missing; the user-local install still refuses root and
# only the system package manager may touch system paths.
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
      echo "cava is missing and neither sudo nor doas is available to install it" >&2
      return 1
    fi
  fi
  echo "cava is missing; installing it for music reactivity..." >&2
  local pm
  if pm="$(trusted_binary pacman)"; then
    if ! "${elevate[@]}" "$pm" -S --needed --noconfirm cava; then
      echo "could not install cava with pacman" >&2
      return 1
    fi
  elif pm="$(trusted_binary apt-get)"; then
    if ! "${elevate[@]}" "$pm" update -qq || ! "${elevate[@]}" "$pm" install -y cava; then
      echo "could not install cava with apt-get" >&2
      return 1
    fi
  elif pm="$(trusted_binary dnf)"; then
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
    echo "cava is missing and no supported package manager was found; install cava manually" >&2
    return 1
  fi
  if ! command -v cava >/dev/null 2>&1; then
    echo "cava is still not available after installation" >&2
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

# Install all system packages needed for the KWin build, wallpaper runtime and
# the native PipeWire helper. The project itself still stays under ~/.local;
# only the distro package manager touches /usr. Arch/EndeavourOS (pacman) are
# the tested target; other package managers keep the manual instructions.
ensure_system_dependencies() {
  local dry_run="${1:-0}"
  local pacman_bin
  if ! pacman_bin="$(trusted_binary pacman)"; then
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
    command -v qdbus6 >/dev/null 2>&1 || missing+=(qdbus6)
    if ! qt6_websockets_available; then missing+=(Qt6WebSockets); fi
    if ! command -v cava >/dev/null 2>&1; then missing+=(cava); fi
    if [[ ${#missing[@]} -gt 0 ]]; then
      echo "Automatic dependency install is implemented for pacman (Arch/EndeavourOS)." >&2
      echo "Missing system dependencies: ${missing[*]}" >&2
      echo "Install CMake, Ninja, extra-cmake-modules, Git, patchelf, Python 3, Rust, C compiler," >&2
      echo "PipeWire headers, Qt6 WebSockets, Qt6 tools (qdbus6), ImageMagick and Cava" >&2
      echo "with your package manager, then rerun install.sh." >&2
      return 1
    fi
    return 0
  fi

  local -a packages=(
    cmake ninja extra-cmake-modules git patchelf python
    plasma-wayland-protocols wayland-protocols vulkan-headers
    qt6-websockets qt6-tools imagemagick cava
    rust gcc binutils pkgconf libpipewire pipewire
    python-pyqt6
  )
  local -a missing=()
  local -a elevate=()
  local pkg
  for pkg in "${packages[@]}"; do
    if ! "$pacman_bin" -Q "$pkg" >/dev/null 2>&1; then
      missing+=("$pkg")
    fi
  done
  if [[ ${#missing[@]} -eq 0 ]]; then
    echo "System dependencies already installed."
    return 0
  fi
  echo "Missing system dependencies: ${missing[*]}" >&2
  echo "Installing them with pacman (the installer itself still only writes to ~/.local)..." >&2
  installer_event "stage packages"
  installer_event "packages ${missing[*]}"
  local pkg_name
  for pkg_name in "${missing[@]}"; do
    installer_event "package $pkg_name"
  done
  if [[ "$dry_run" == "1" || "$dry_run" == "--dry-run" ]]; then
    echo "dry-run: would run: ${elevate[*]:-sudo} $pacman_bin -S --needed --noconfirm ${missing[*]}"
    return 0
  fi
  if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    local helper
    if helper="$(elevation_command)"; then
      elevate=("$helper")
    else
      echo "missing packages and neither sudo nor doas is available; install them manually" >&2
      return 1
    fi
  fi
  local pacman_log
  pacman_log="$(mktemp "${TMPDIR:-/tmp}/asciiwake-pacman.XXXXXX")"
  if ! "${elevate[@]}" "$pacman_bin" -S --needed --noconfirm "${missing[@]}" 2>&1 | tee "$pacman_log"; then
    if grep -Eq 'breaks dependency|unresolvable package conflicts|partial upgrade|failed to prepare transaction' "$pacman_log"; then
      installer_event "fail pacman: pending system upgrades"
      echo "ERROR: The system package state is outdated or in a partial-upgrade state." >&2
      echo "The installer will not force an incomplete system upgrade." >&2
      echo "Run: sudo pacman -Syu (resolve conflicts if asked), then retry." >&2
    else
      installer_event "fail pacman"
      echo "could not install the missing system packages with pacman" >&2
    fi
    rm -f "$pacman_log"
    return 1
  fi
  rm -f "$pacman_log"
}
