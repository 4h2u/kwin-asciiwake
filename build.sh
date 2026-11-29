#!/usr/bin/env bash
# Build patched libkwin and the ASCII effect, all under ~/.local.
# Never into /usr. The greeter loads plugins from /usr/lib and would stay black.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=common.sh
source "$ROOT/common.sh"

EFFECT_ONLY=0
if [[ "${1:-}" == "--effect-only" ]]; then
  EFFECT_ONLY=1
elif [[ -n "${1:-}" ]]; then
  echo "unknown: $1" >&2
  exit 2
fi

if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
  echo "not as root." >&2
  exit 2
fi

PREFIX="$(kwin_alpha_prefix)"
refuse_prefix "$PREFIX"
VER="$(kwin_version)"
SRC="$ROOT/src-$VER"
LIBDIR="$PREFIX/lib/kwin-alpha"
MARK="$PREFIX/share/kwin-alpha/version"
PLUGIN_DIR="$PREFIX/lib/qt6/plugins/kwin/effects/plugins"
echo "KWin $VER"

refuse_dest "$LIBDIR/libkwin.so.$VER"
refuse_dest "$PLUGIN_DIR/asciiwake2.so"

if [[ "$EFFECT_ONLY" -eq 0 ]]; then
  if [[ ! -d "$SRC" ]]; then
    git clone --depth 1 --branch "v$VER" https://invent.kde.org/plasma/kwin.git "$SRC"
  fi
  cd "$SRC"
  git checkout -- src/effect/quickeffect.cpp 2>/dev/null || true
  git apply "$ROOT/patch.diff"

  cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_TESTING=OFF >/dev/null
  ninja -C build kwin
  ninja -C build kwin_wayland || echo "WARN: kwin_wayland missing, launcher uses LD_LIBRARY_PATH"

  LIB="$(find build -name "libkwin.so.$VER" -type f | head -1)"
  [[ -n "$LIB" ]] || { echo "libkwin not found"; exit 1; }
  mkdir -p "$LIBDIR/bin" "$(dirname "$MARK")"
  install -m755 "$LIB" "$LIBDIR/libkwin.so.$VER"
  ln -sfn "libkwin.so.$VER" "$LIBDIR/libkwin.so.6"
  echo "$VER" > "$MARK"

  BIN="$(find build -name kwin_wayland -type f -executable | head -1)"
  if [[ -n "$BIN" ]]; then
    install -m755 "$BIN" "$LIBDIR/bin/kwin_wayland"
    patchelf --set-rpath "$LIBDIR" "$LIBDIR/bin/kwin_wayland"
  fi
else
  [[ -f "$LIBDIR/libkwin.so.$VER" ]] || { echo "libkwin missing, a full build.sh is required"; exit 1; }
fi

# Build outside the source tree. The tree may only be read
# (9p share, package file). A touch there aborts the installer.
EFFECT_BUILD="$PREFIX/share/kwin-alpha/effect-build"
refuse_dest "$EFFECT_BUILD"
rm -rf "$EFFECT_BUILD"
cmake -S "$ROOT/effect" -B "$EFFECT_BUILD" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" >/dev/null
ninja -C "$EFFECT_BUILD"
install -Dm644 "$EFFECT_BUILD/asciiwake2.so" "$PLUGIN_DIR/asciiwake2.so"
if ! grep -q -a -F 'asciiwake2' "$PLUGIN_DIR/asciiwake2.so"; then
  echo "embedded plugin id asciiwake2 missing" >&2
  exit 1
fi
mkdir -p "$PREFIX/share/kwin/effects/asciiwake/contents/ui"
cp "$ROOT/effect/package/contents/ui/Main.qml" "$PREFIX/share/kwin/effects/asciiwake/contents/ui/Main.qml"
cp "$ROOT/effect/package/contents/ui/glyphcells.js" "$PREFIX/share/kwin/effects/asciiwake/contents/ui/glyphcells.js"
sha256sum "$LIBDIR/libkwin.so.$VER" | awk '{print $1}' > "$PREFIX/share/kwin-alpha/lib.sha256"

echo "OK: libkwin $VER + effect installed"
