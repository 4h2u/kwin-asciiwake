#!/usr/bin/env bash
# Build and install the Accent Outline KWin effect into the user-local prefix.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../common.sh
source "$ROOT/../common.sh"
PREFIX="$(kwin_alpha_prefix)"
BUILD="$PREFIX/share/kwin-alpha/outline-build"
PLUGIN_DIR="$PREFIX/lib/qt6/plugins/kwin/effects/plugins"
refuse_dest "$BUILD"
refuse_dest "$PLUGIN_DIR/winborder43.so"
rm -rf "$BUILD"
cmake -S "$ROOT" -B "$BUILD" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF >/dev/null
ninja -C "$BUILD"
install -Dm755 "$BUILD/winborder43.so" "$PLUGIN_DIR/winborder43.so"
echo "OK: Accent Outline KWin effect installed"
