# shellcheck shell=bash
# Shared paths. Source this file, do not run it.
# The greeter loads libkwin and effect plugins from /usr. Nothing may land there.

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
  local ver="" raw="" candidate base dir
  if command -v pacman >/dev/null 2>&1; then
    raw="$(pacman -Q kwin 2>/dev/null | awk 'NR==1 {print $2; exit}' || true)"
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
  if command -v pacman >/dev/null 2>&1 && pacman -Q qt6-websockets >/dev/null 2>&1; then
    return 0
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

kwin_alpha_prefix() {
  realpath -m "${KWIN_ASCIIWAKE_PREFIX:-$HOME/.local}"
}

# Einzig erlaubtes Ziel. /usr und /usr/local sind kein Installationsort:
# /usr/lib/qt6/plugins sieht der Greeter, /usr/lib/libkwin.so.* auch.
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
  local dest="$1"
  case "$dest" in
    /usr|/usr/*|/usr/local|/usr/local/*)
      echo "Destination $dest is under /usr — refused (greeter)." >&2
      return 2
      ;;
  esac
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
    if command -v sudo >/dev/null 2>&1; then
      elevate=(sudo)
    elif command -v doas >/dev/null 2>&1; then
      elevate=(doas)
    else
      echo "cava is missing and neither sudo nor doas is available to install it" >&2
      return 1
    fi
  fi
  echo "cava is missing; installing it for music reactivity..." >&2
  if command -v pacman >/dev/null 2>&1; then
    if ! "${elevate[@]}" pacman -S --needed --noconfirm cava; then
      echo "could not install cava with pacman" >&2
      return 1
    fi
  elif command -v apt-get >/dev/null 2>&1; then
    if ! "${elevate[@]}" apt-get update -qq || ! "${elevate[@]}" apt-get install -y cava; then
      echo "could not install cava with apt-get" >&2
      return 1
    fi
  elif command -v dnf >/dev/null 2>&1; then
    if ! "${elevate[@]}" dnf install -y cava; then
      echo "could not install cava with dnf" >&2
      return 1
    fi
  elif command -v zypper >/dev/null 2>&1; then
    if ! "${elevate[@]}" zypper --non-interactive install cava; then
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
