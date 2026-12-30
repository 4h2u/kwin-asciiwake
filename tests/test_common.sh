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

# Non-runtime paths, hash, Wayland discovery and symlink containment.
bash -c '
source "$1/common.sh"
asciiwake_nonruntime_path tests/test_installer.py
asciiwake_nonruntime_path tools/mouse-fix/apply.sh
asciiwake_nonruntime_path .github/workflows/ci.yml
asciiwake_nonruntime_path README.md
if asciiwake_nonruntime_path patch.diff; then echo "patch.diff must stay runtime"; exit 1; fi
if asciiwake_nonruntime_path build.sh; then echo "build.sh must stay a lib input"; exit 1; fi
asciiwake_kwin_lib_input patch.diff
asciiwake_kwin_lib_input build.sh
if asciiwake_kwin_lib_input effect/src/click.cpp; then echo "effect source is not a lib input"; exit 1; fi
' _ "$ROOT"

home="$TMP/hashhome"
mkdir -p "$home/.local/lib/kwin-alpha" "$home/.local/share/kwin-alpha" "$home/.config"
printf 'LIB\n' > "$home/.local/lib/kwin-alpha/libkwin.so.1.2.3"
sha256sum "$home/.local/lib/kwin-alpha/libkwin.so.1.2.3" | awk '{print $1}' > "$home/.local/share/kwin-alpha/lib.sha256"
env HOME="$home" bash -c 'source "$1/common.sh"; kwin_alpha_lib_hash_ok 1.2.3 "$2/.local"' _ "$ROOT" "$home"
printf 'deadbeef\n' > "$home/.local/share/kwin-alpha/lib.sha256"
if env HOME="$home" bash -c 'source "$1/common.sh"; kwin_alpha_lib_hash_ok 1.2.3 "$2/.local"' _ "$ROOT" "$home"; then
  echo "bad hash was accepted" >&2
  exit 1
fi

run="$TMP/runtime"
mkdir -p "$run"
python3 - "$run/wayland-2" <<'PY'
import os, socket, sys
path = sys.argv[1]
try:
    os.remove(path)
except FileNotFoundError:
    pass
sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
sock.bind(path)
sock.listen(1)
sock.close()
PY
got="$(env HOME="$home" XDG_RUNTIME_DIR="$run" WAYLAND_DISPLAY= bash -c 'source "$1/common.sh"; kwin_alpha_wayland_session' _ "$ROOT")"
[[ "$got" == "$run wayland-2" ]] || { echo "wayland session got [$got]" >&2; exit 1; }

outside="$TMP/outside-secret"
mkdir -p "$outside"
printf 'keep\n' > "$outside/keep"
ln -sfn "$outside" "$TMP/escape"
ln -sfn /usr/lib "$TMP/usr-link"
if env HOME="$home" bash -c 'source "$1/common.sh"; refuse_dest "$2/usr-link/libkwin.so"' _ "$ROOT" "$TMP"; then
  echo "usr symlink was allowed" >&2
  exit 1
fi
if env HOME="$home" bash -c 'source "$1/common.sh"; refuse_dest "$2/escape/payload"' _ "$ROOT" "$TMP"; then
  echo "outside symlink was allowed" >&2
  exit 1
fi
[[ "$(cat "$outside/keep")" == "keep" ]]


# lib.inputs stamp must be identical for relative and absolute checkout paths.
STAMP_ROOT="$TMP/stamp-root"
mkdir -p "$STAMP_ROOT"
printf 'patch\n' > "$STAMP_ROOT/patch.diff"
printf 'build\n' > "$STAMP_ROOT/build.sh"
STAMP_REL=$(cd "$TMP" && source "$ROOT/common.sh" && kwin_alpha_lib_inputs_stamp stamp-root)
STAMP_ABS=$(source "$ROOT/common.sh" && kwin_alpha_lib_inputs_stamp "$STAMP_ROOT")
[ -n "$STAMP_REL" ] && [ "$STAMP_REL" = "$STAMP_ABS" ] || { echo "lib input stamp depends on path" >&2; exit 1; }

# A cmake cache from another source path must be removed before reconfigure.
env HOME="$TMP/home" bash -c '
source "$1/common.sh"
build="$2/stale-build"
src="$2/new-src"
mkdir -p "$build" "$src"
printf "CMAKE_HOME_DIRECTORY:INTERNAL=%s\n" "$2/old-src" > "$build/CMakeCache.txt"
printf "keep\n" > "$build/keep.txt"
kwin_alpha_reset_stale_build "$build" "$src"
if [[ -e "$build" ]]; then echo "stale cache was kept"; exit 1; fi
mkdir -p "$build"
printf "CMAKE_HOME_DIRECTORY:INTERNAL=%s\n" "$src" > "$build/CMakeCache.txt"
printf "keep\n" > "$build/keep.txt"
kwin_alpha_reset_stale_build "$build" "$src"
[[ "$(cat "$build/keep.txt")" == "keep" ]]
' _ "$ROOT" "$TMP"
# Fedora (dnf5/dnf) and Debian/Ubuntu/Neon (apt-get) dependency dry-run flows.
mkdir -p "$TMP/pm-bin"
printf '#!/bin/sh\necho DNF_CALLED "$*"\n' > "$TMP/pm-bin/dnf5"
printf '#!/bin/sh\n[ "$2" = "cava" ] && exit 1\nexit 0\n' > "$TMP/pm-bin/rpm"
printf '#!/bin/sh\necho APT_CALLED "$*"\n' > "$TMP/pm-bin/apt-get"
printf '#!/bin/sh\n[ "$3" = "cava" ] && exit 1\necho "install ok installed"\n' > "$TMP/pm-bin/dpkg-query"
printf '#!/bin/sh\nexit 0\n' > "$TMP/pm-bin/qdbus-qt6"
chmod 755 "$TMP/pm-bin"/*
DNF_OUT=$(bash -c 'PM_BIN="$2"; source "$1/common.sh"; trusted_binary() { case "$1" in dnf5|rpm) printf "%s\n" "$PM_BIN/$1";; *) return 1;; esac; }; ensure_system_dependencies --dry-run' _ "$ROOT" "$TMP/pm-bin" 2>/dev/null)
echo "$DNF_OUT" | grep -q 'dnf5 install -y cava' || { echo "dnf5 dry-run failed: $DNF_OUT" >&2; exit 1; }
APT_OUT=$(bash -c 'PM_BIN="$2"; source "$1/common.sh"; trusted_binary() { case "$1" in apt-get|dpkg-query) printf "%s\n" "$PM_BIN/$1";; *) return 1;; esac; }; ensure_system_dependencies --dry-run' _ "$ROOT" "$TMP/pm-bin" 2>/dev/null)
echo "$APT_OUT" | grep -q 'apt-get update -qq' || { echo "apt dry-run missing update: $APT_OUT" >&2; exit 1; }
echo "$APT_OUT" | grep -q 'apt-get install -y cava' || { echo "apt dry-run missing install: $APT_OUT" >&2; exit 1; }
QDBUS_OUT=$(env PATH="$TMP/pm-bin" /bin/bash -c 'source "$1/common.sh"; qdbus6_command' _ "$ROOT")
[[ "$QDBUS_OUT" == "$TMP/pm-bin/qdbus-qt6" ]] || { echo "qdbus6_command fallback failed: $QDBUS_OUT" >&2; exit 1; }

echo "KWin version fallbacks, validation, hash, Wayland, symlink, stale-cache and dnf5/apt/qdbus6 OK"
