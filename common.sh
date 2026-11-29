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
