# shellcheck shell=bash
# Gemeinsame Pfade. Nur sourcen, nicht ausführen.
# Der Greeter lädt libkwin und Effekt-Plugins aus /usr. Dort darf nichts hin.

kwin_version() {
  local ver=""
  if command -v pacman >/dev/null 2>&1; then
    ver="$(pacman -Q kwin 2>/dev/null | awk '{print $2}' | sed 's/-[^-]*$//' || true)"
  fi
  if [[ -z "$ver" && -L /usr/lib/libkwin.so.6 ]]; then
    ver="$(basename "$(readlink /usr/lib/libkwin.so.6)" | sed 's/^libkwin\.so\.//')"
  fi
  if [[ -z "$ver" ]]; then
    echo "kwin-Version nicht erkennbar (pacman -Q kwin oder /usr/lib/libkwin.so.6)" >&2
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
    echo "Prefix $have abgelehnt. Nur $want." >&2
    echo "Nicht /usr und nicht /usr/local: der Greeter bleibt sonst schwarz." >&2
    return 2
  fi
}

refuse_dest() {
  local dest="$1"
  case "$dest" in
    /usr|/usr/*|/usr/local|/usr/local/*)
      echo "Ziel $dest liegt unter /usr — abgelehnt (Greeter)." >&2
      return 2
      ;;
  esac
}
