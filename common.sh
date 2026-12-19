# shellcheck shell=bash
# Shared paths. Source this file, do not run it.
# The greeter loads libkwin and effect plugins from /usr. Nothing may land there.

kwin_version() {
  local ver=""
  if command -v pacman >/dev/null 2>&1; then
    ver="$(pacman -Q kwin 2>/dev/null | awk '{print $2}' | sed 's/-[^-]*$//' || true)"
  fi
  if [[ -z "$ver" && -L /usr/lib/libkwin.so.6 ]]; then
    ver="$(basename "$(readlink /usr/lib/libkwin.so.6)" | sed 's/^libkwin\.so\.//')"
  fi
  if [[ -z "$ver" ]]; then
    echo "cannot read the kwin version (pacman -Q kwin or /usr/lib/libkwin.so.6)" >&2
    return 1
  fi
  printf '%s\n' "$ver"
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
