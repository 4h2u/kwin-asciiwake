#!/usr/bin/env bash
# Build the optional native PipeWire capture helper. User-local only; no /usr.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:-$HERE/asciiwake-capture}"
FEATURES="${OUT}.features"
command -v rustc >/dev/null 2>&1 || { echo "rustc missing" >&2; exit 1; }
command -v cc >/dev/null 2>&1 || { echo "cc missing" >&2; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cc -O2 -fPIC -c $(pkg-config --cflags libpipewire-0.3) -o "$TMP/helper.o" "$HERE/helper.c"
ar rcs "$TMP/libawhelper.a" "$TMP/helper.o"
PW_LIBDIR="$(pkg-config --variable=libdir libpipewire-0.3)"
rustc -O "$HERE/main.rs" -L "$TMP" -l static=awhelper -L "$PW_LIBDIR" -l pipewire-0.3 -o "$TMP/asciiwake-capture"
install -Dm755 "$TMP/asciiwake-capture" "$OUT"
printf '2\n' > "$FEATURES"
chmod 644 "$FEATURES"
