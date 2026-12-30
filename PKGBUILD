# Maintainer: local
# Does not build kwin into the package and does not replace it.
# provides/conflicts with kwin would be the black screen: the greeter loads
# libkwin and effect plugins from /usr. The build happens later, as the user,
# into ~/.local (kwin-asciiwake-install).
pkgname=kwin-asciiwake
pkgver=1.0.0
pkgrel=1
pkgdesc='User-local KWin alpha patch and ASCII wake installer (does not replace kwin)'
arch=('any')
url='https://github.com/4h2u/kwin-asciiwake'
license=('AGPL-3.0-or-later')
depends=('kwin' 'bash' 'cmake' 'ninja' 'extra-cmake-modules' 'git' 'patchelf'
         'python' 'plasma-wayland-protocols' 'wayland-protocols' 'vulkan-headers'
         'qt6-websockets' 'qt6-tools' 'imagemagick' 'cava'
         'rust' 'gcc' 'binutils' 'pkgconf' 'libpipewire' 'pipewire'
         'python-pyqt6')
optdepends=('noto-fonts-cjk: Kanji, Katakana and Hiragana glyph sets')
provides=()
conflicts=()
install=kwin-asciiwake.install

package() {
  local dest="$pkgdir/usr/share/kwin-asciiwake"
  install -d "$dest/effect" "$dest/systemd" "$pkgdir/usr/bin"
  local f
  for f in common.sh build.sh install.sh uninstall.sh verify.sh check-update.sh update.sh kwin-alpha-launch asciiwake-installer patch.diff requirements.txt; do
    install -Dm755 "$startdir/$f" "$dest/$f"
  done
  chmod 644 "$dest/common.sh" "$dest/patch.diff" "$dest/requirements.txt"
  cp -a "$startdir/effect/CMakeLists.txt" "$startdir/effect/metadata.json" "$dest/effect/"
  cp -a "$startdir/effect/src" "$dest/effect/src"
  cp -a "$startdir/effect/package" "$dest/effect/package"
  cp -a "$startdir/systemd/." "$dest/systemd/"
  mkdir -p "$dest/wallpaper"
  cp -a "$startdir/wallpaper/asciiwake_bridge.py" "$startdir/wallpaper/bridge_guard.py" "$startdir/wallpaper/glyph_cells.py" "$startdir/wallpaper/glyph_png.py" "$startdir/wallpaper/glyph_atlas.py" "$startdir/wallpaper/glyph_edges.py" "$startdir/wallpaper/glyph_fit.py" "$startdir/wallpaper/glyph_sets.py" "$startdir/wallpaper/glyph_random.py" "$startdir/wallpaper/video_convert.py" "$startdir/wallpaper/asciiwake_settings.py" "$startdir/wallpaper/asciiwake-settings.desktop" "$startdir/wallpaper/grade.py" "$startdir/wallpaper/asciiwake-bridge.js" "$startdir/wallpaper/asciiwake-load-script.sh" "$startdir/wallpaper/asciiwake-settings-icon.png" "$dest/wallpaper/"
  cp -a "$startdir/wallpaper/native" "$dest/wallpaper/native"
  cp -a "$startdir/wallpaper/org.fj.asciiwake" "$dest/wallpaper/"
  cp -a "$startdir/deskclear" "$dest/deskclear"
  cp -a "$startdir/accent" "$dest/accent"
  cp -a "$startdir/installer" "$dest/installer"
  cp -a "$startdir/outline" "$dest/outline"
  rm -rf "$dest/effect/build"

  cat > "$pkgdir/usr/bin/kwin-asciiwake-install" <<'EOF'
#!/usr/bin/env bash
exec /usr/share/kwin-asciiwake/install.sh "$@"
EOF
  cat > "$pkgdir/usr/bin/kwin-asciiwake-uninstall" <<'EOF'
#!/usr/bin/env bash
exec /usr/share/kwin-asciiwake/uninstall.sh "$@"
EOF
  cat > "$pkgdir/usr/bin/kwin-asciiwake-update" <<'EOF'
#!/usr/bin/env bash
exec /usr/share/kwin-asciiwake/update.sh "$@"
EOF
  cat > "$pkgdir/usr/bin/kwin-asciiwake-installer" <<'EOF'
#!/usr/bin/env bash
exec /usr/share/kwin-asciiwake/asciiwake-installer "$@"
EOF
  chmod 755 "$pkgdir/usr/bin/kwin-asciiwake-install" "$pkgdir/usr/bin/kwin-asciiwake-uninstall" "$pkgdir/usr/bin/kwin-asciiwake-update" "$pkgdir/usr/bin/kwin-asciiwake-installer"
  install -Dm644 "$startdir/installer/asciiwake-installer.desktop" "$pkgdir/usr/share/applications/kwin-asciiwake-installer.desktop"
  sed -i 's/^Exec=asciiwake-installer$/Exec=kwin-asciiwake-installer/' "$pkgdir/usr/share/applications/kwin-asciiwake-installer.desktop"

  if find "$pkgdir" \( -name 'libkwin.so*' -o -name 'asciiwake*.so' -o -path '*/qt6/plugins/*' \) | grep -q .; then
    echo "Package would contain libkwin or an effect plugin — refused." >&2
    exit 1
  fi
}
