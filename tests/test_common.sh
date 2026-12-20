#!/usr/bin/env bash
# Offline fixtures for KWin version and Qt WebSockets detection.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d /tmp/kwin-alpha-common-test.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
BIN="$TMP/bin"
mkdir -p "$BIN" "$TMP/home"

stub() {
  local name="$1" body="$2"
  printf '#!/bin/sh\n%s\n' "$body" > "$BIN/$name"
  chmod 755 "$BIN/$name"
}
version() {
  env HOME="$TMP/home" PATH="$BIN:/usr/bin:/bin" \
    KWIN_ALPHA_LIBDIRS="${KWIN_ALPHA_LIBDIRS:-}" \
    bash -c 'MOCK_BIN="$2"; source "$1/common.sh"; trusted_binary() { if [ "$1" = pacman ] && [ -x "$MOCK_BIN/pacman" ]; then printf "%s\n" "$MOCK_BIN/pacman"; return 0; fi; return 1; }; kwin_version' _ "$ROOT" "$BIN"
}
qt_websockets() {
  env HOME="$TMP/home" PATH="$BIN:/usr/bin:/bin" \
    KWIN_ALPHA_QML_DIRS="${KWIN_ALPHA_QML_DIRS:-}" \
    bash -c 'MOCK_BIN="$2"; source "$1/common.sh"; trusted_binary() { if [ "$1" = pacman ] && [ -x "$MOCK_BIN/pacman" ]; then printf "%s\n" "$MOCK_BIN/pacman"; return 0; fi; return 1; }; qt6_websockets_available' _ "$ROOT" "$BIN"
}
expect_version() {
  local want="$1" got
  got="$(version)"
  if [[ "$got" != "$want" ]]; then
    echo "expected KWin $want, got $got" >&2
    exit 1
  fi
}

# Pacman remains primary, with epoch and package revision removed.
stub pacman 'printf "kwin 1:6.8.4-2\n"'
stub kwin_wayland 'printf "kwin_wayland 6.1.0\n"'
expect_version 6.8.4

# Non-pacman systems can use the installed KWin binary.
stub pacman 'exit 1'
stub kwin_wayland 'printf "kwin_wayland 6.7.5\n"'
expect_version 6.7.5

# A versioned libkwin symlink works in an alternate library directory.
stub kwin_wayland 'exit 1'
mkdir -p "$TMP/lib"
touch "$TMP/lib/libkwin.so.6.6.3"
ln -s libkwin.so.6.6.3 "$TMP/lib/libkwin.so.6"
KWIN_ALPHA_LIBDIRS="$TMP/lib" expect_version 6.6.3

# ldconfig is a final fallback and resolves the actual versioned filename.
mkdir -p "$TMP/empty" "$TMP/ld"
touch "$TMP/ld/libkwin.so.6.5.2"
ln -s libkwin.so.6.5.2 "$TMP/ld/libkwin.so.6"
stub ldconfig "printf 'libkwin.so.6 (libc6,x86-64) => $TMP/ld/libkwin.so.6\n'"
KWIN_ALPHA_LIBDIRS="$TMP/empty" expect_version 6.5.2

# Missing or unsafe versions fail clearly instead of entering a path.
stub ldconfig 'exit 1'
if KWIN_ALPHA_LIBDIRS="$TMP/empty" version >/dev/null 2>"$TMP/error"; then
  echo "version detection unexpectedly succeeded" >&2
  exit 1
fi
grep -q 'cannot determine the KWin version' "$TMP/error"
if bash -c 'source "$1/common.sh"; normalize_kwin_version "../../etc/passwd"' _ "$ROOT"; then
  echo "unsafe version accepted" >&2
  exit 1
fi

# Arch package detection, pkg-config and QML-directory fallbacks.
stub pacman 'if [ "$1" = "-Q" ] && [ "$2" = "qt6-websockets" ]; then exit 0; fi; exit 1'
qt_websockets
stub pacman 'exit 1'
stub pkg-config 'exit 0'
qt_websockets
stub pkg-config 'exit 1'
mkdir -p "$TMP/qml/QtWebSockets"
KWIN_ALPHA_QML_DIRS="$TMP/qml" qt_websockets

echo "KWin version fallbacks, validation and Qt WebSockets detection OK"
