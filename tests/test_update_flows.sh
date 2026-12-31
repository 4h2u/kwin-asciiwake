#!/usr/bin/env bash
# Real updater/installer fixtures. HOME and systemctl stay inside this temp tree.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d /tmp/kwin-alpha-update-flows.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
BIN="$TMP/bin"
mkdir -p "$BIN"
stub() {
  printf '#!/bin/sh\n%s\n' "$2" > "$BIN/$1"
  chmod 755 "$BIN/$1"
}
stub systemctl 'printf "%s\n" "$*" >> "$AW_TEST_LOG/systemctl"'
stub notify-send 'printf "%s\n" "$*" >> "$AW_TEST_LOG/notify"; exit 0'
stub kwriteconfig6 'printf "%s\n" "$*" >> "$AW_TEST_LOG/kwrite"; exit 0'
stub qdbus6 'exit 0'
stub sudo 'echo elevation >&2; exit 99'
stub pkexec 'echo elevation >&2; exit 99'
stub doas 'echo elevation >&2; exit 99'

fail() {
  echo "FAIL $*" >&2
  if [[ -n "${AW_TEST_LOG:-}" && -d "$AW_TEST_LOG" ]]; then
    echo "--- out ---" >&2
    cat "$AW_TEST_LOG/out" >&2 || true
    echo "--- err ---" >&2
    cat "$AW_TEST_LOG/err" >&2 || true
    echo "--- systemctl ---" >&2
    cat "$AW_TEST_LOG/systemctl" >&2 || true
  fi
  exit 1
}

new_repo() {
  local name="$1"
  local repo="$TMP/$name"
  local origin="$TMP/$name.git"
  rm -rf "$repo" "$origin"
  mkdir -p "$repo"
  git init -q --bare "$origin"
  git -C "$repo" init -q
  git -C "$repo" config user.email audit@example.invalid
  git -C "$repo" config user.name audit
  cp "$ROOT/update.sh" "$ROOT/common.sh" "$repo/"
  printf 'patch-base\n' > "$repo/patch.diff"
  printf 'build-base\n' > "$repo/build.sh"
  cat > "$repo/install.sh" <<'EOF'
#!/usr/bin/env bash
echo "install-args:$*" >> "$AW_TEST_LOG/install"
mkdir -p "$HOME/.local/share/kwin-alpha"
src="$(cat "$HOME/.local/share/kwin-alpha/source" 2>/dev/null || true)"
if [[ -n "$src" ]] && git -C "$src" rev-parse HEAD >/dev/null 2>&1; then
  git -C "$src" rev-parse HEAD > "$HOME/.local/share/kwin-alpha/rev"
fi
if [[ "${1:-}" == "--rebuild" ]]; then
  printf 'full\n' > "$HOME/.local/share/kwin-alpha/lib.rebuild"
  echo "ASCIIWAKE_RESULT lib=full"
else
  printf 'effect-only\n' > "$HOME/.local/share/kwin-alpha/lib.rebuild"
  echo "ASCIIWAKE_RESULT lib=effect-only"
fi
exit 0
EOF
  chmod 755 "$repo/install.sh"
  git -C "$repo" add -A
  git -C "$repo" commit -qm base
  git -C "$repo" remote add origin "$origin"
  git -C "$repo" push -q origin HEAD:main
  git -C "$repo" branch -M main
  git -C "$repo" branch -u origin/main >/dev/null
  git -C "$repo" rev-parse HEAD
}

prepare_home() {
  local home="$1" repo="$2" rev="$3" mode="${4:-matched}"
  rm -rf "$home"
  mkdir -p "$home/.local/share/kwin-alpha" "$AW_TEST_LOG"
  printf '%s\n' "$repo" > "$home/.local/share/kwin-alpha/source"
  printf '%s\n' "$rev" > "$home/.local/share/kwin-alpha/rev"
  if [[ "$mode" != "fresh" ]]; then
    local ver
    ver="$(env HOME="$home" bash -c 'source "$1/common.sh"; kwin_version' _ "$ROOT")"
    printf '%s\n' "$ver" > "$home/.local/share/kwin-alpha/version"
    mkdir -p "$home/.local/lib/kwin-alpha"
    printf 'OLD-LIB\n' > "$home/.local/lib/kwin-alpha/libkwin.so.$ver"
    if [[ "$mode" == "bad-hash" ]]; then
      printf 'deadbeef\n' > "$home/.local/share/kwin-alpha/lib.sha256"
    else
      sha256sum "$home/.local/lib/kwin-alpha/libkwin.so.$ver" | awk '{print $1}' > "$home/.local/share/kwin-alpha/lib.sha256"
    fi
  fi
}

run_update() {
  local home="$1" repo="$2"
  shift 2
  env HOME="$home" \
    XDG_RUNTIME_DIR="$home/run" \
    XDG_STATE_HOME="$home/.local/state" \
    PATH="$BIN:/usr/bin:/bin" \
    AW_TEST_LOG="$AW_TEST_LOG" \
    GIT_TERMINAL_PROMPT=0 \
    "$repo/update.sh" "$@"
}

# --- patch.diff must request a library rebuild and must not claim effect-only ---
AW_TEST_LOG="$TMP/log-patch"
repo="$TMP/patch"
rev="$(new_repo patch)"
home="$TMP/home-patch"
prepare_home "$home" "$repo" "$rev"
git -C "$repo" checkout -q -B remote-work
printf 'alpha-bugfix\n' >> "$repo/patch.diff"
git -C "$repo" add patch.diff
git -C "$repo" commit -qm 'fix patch'
git -C "$repo" push -q origin HEAD:main
git -C "$repo" checkout -q -B main "$rev"
git -C "$repo" branch -u origin/main
run_update "$home" "$repo" > "$AW_TEST_LOG/out" 2> "$AW_TEST_LOG/err"
grep -q 'install-args:--rebuild' "$AW_TEST_LOG/install" || fail "patch.diff did not pass --rebuild"
grep -q 'library updated' "$AW_TEST_LOG/notify" || fail "full rebuild was not announced"
grep -q alpha-bugfix "$repo/patch.diff" || fail "patch.diff was not pulled"
[[ "$(cat "$home/.local/share/kwin-alpha/rev")" == "$(git -C "$repo" rev-parse HEAD)" ]] || fail "rev not advanced after rebuild handoff"

# --- tests-only must not rebuild or notify a library update ---
AW_TEST_LOG="$TMP/log-tests"
repo="$TMP/tests"
rev="$(new_repo tests)"
home="$TMP/home-tests"
prepare_home "$home" "$repo" "$rev"
git -C "$repo" checkout -q -B remote-work
mkdir -p "$repo/tests"
printf 'def test_only():\n    assert True\n' > "$repo/tests/test_only.py"
git -C "$repo" add tests/test_only.py
git -C "$repo" commit -qm 'tests only'
git -C "$repo" push -q origin HEAD:main
git -C "$repo" checkout -q -B main "$rev"
git -C "$repo" branch -u origin/main
run_update "$home" "$repo" --check > "$AW_TEST_LOG/check.out"
if [[ -s "$AW_TEST_LOG/notify" ]]; then fail "tests-only check notified"; fi
run_update "$home" "$repo" > "$AW_TEST_LOG/out" 2> "$AW_TEST_LOG/err"
[[ ! -e "$AW_TEST_LOG/install" ]] || fail "tests-only called install.sh"
grep -q 'no runtime install' "$AW_TEST_LOG/out" || fail "tests-only message: $(cat "$AW_TEST_LOG/out")"
[[ "$(cat "$home/.local/share/kwin-alpha/rev")" == "$(git -C "$repo" rev-parse HEAD)" ]] || fail "tests-only rev"

# --- docs-only apply pulls and does not say the tree was already current ---
AW_TEST_LOG="$TMP/log-docs"
repo="$TMP/docs"
rev="$(new_repo docs)"
home="$TMP/home-docs"
prepare_home "$home" "$repo" "$rev"
git -C "$repo" checkout -q -B remote-work
printf 'docs\n' >> "$repo/README.md"
git -C "$repo" add README.md
git -C "$repo" commit -qm docs
docs_rev="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" push -q origin HEAD:main
git -C "$repo" checkout -q -B main "$rev"
git -C "$repo" branch -u origin/main
run_update "$home" "$repo" --check > "$AW_TEST_LOG/check.out"
if [[ -s "$AW_TEST_LOG/notify" ]]; then fail "docs-only check notified"; fi
run_update "$home" "$repo" > "$AW_TEST_LOG/out"
[[ "$(git -C "$repo" rev-parse HEAD)" == "$docs_rev" ]] || fail "docs-only was not pulled"
grep -q 'no runtime install' "$AW_TEST_LOG/out" || fail "docs-only claimed up to date: $(cat "$AW_TEST_LOG/out")"
if grep -q 'up to date' "$AW_TEST_LOG/out"; then fail "docs-only used the up-to-date line"; fi

# --- diverged apply fails before pull and does not advance rev ---
AW_TEST_LOG="$TMP/log-div"
repo="$TMP/div"
rev="$(new_repo div)"
home="$TMP/home-div"
prepare_home "$home" "$repo" "$rev"
printf 'local\n' > "$repo/local.txt"
git -C "$repo" add local.txt
git -C "$repo" commit -qm local
git -C "$repo" checkout -q -B remote-work "$rev"
printf 'remote\n' > "$repo/remote.txt"
git -C "$repo" add remote.txt
git -C "$repo" commit -qm remote
git -C "$repo" push -q origin HEAD:main
git -C "$repo" checkout -q main
set +e
run_update "$home" "$repo" --check > "$AW_TEST_LOG/check.out" 2> "$AW_TEST_LOG/check.err"
check_rc=$?
set -e
[[ "$check_rc" -eq 0 ]] || fail "diverged check rc $check_rc"
grep -q diverged "$AW_TEST_LOG/check.out" || fail "diverged check text"
if grep -q 'ASCII Wake update:' "$AW_TEST_LOG/check.out"; then fail "diverged used the normal update notice"; fi
set +e
run_update "$home" "$repo" > "$AW_TEST_LOG/out" 2> "$AW_TEST_LOG/err"
div_rc=$?
set -e
[[ "$div_rc" -eq 2 ]] || fail "diverged apply rc $div_rc ($(cat "$AW_TEST_LOG/err"))"
grep -q diverged "$AW_TEST_LOG/err" || fail "diverged apply text"
[[ "$(cat "$home/.local/share/kwin-alpha/rev")" == "$rev" ]] || fail "diverged advanced rev"
[[ ! -e "$AW_TEST_LOG/install" ]] || fail "diverged called install.sh"

# --- hash mismatch is visible and forces --rebuild, without a KWin desktop notice ---
AW_TEST_LOG="$TMP/log-hash"
repo="$TMP/hash"
rev="$(new_repo hash)"
home="$TMP/home-hash"
prepare_home "$home" "$repo" "$rev" bad-hash
run_update "$home" "$repo" --check > "$AW_TEST_LOG/check.out"
grep -q 'library hash mismatch' "$AW_TEST_LOG/check.out" || fail "hash check silent: $(cat "$AW_TEST_LOG/check.out")"
if grep -q 'KWin update' "$AW_TEST_LOG/check.out"; then fail "hash check notified KWin"; fi
if [[ -s "$AW_TEST_LOG/notify" ]]; then fail "hash check sent a desktop notice"; fi
run_update "$home" "$repo" > "$AW_TEST_LOG/out" 2> "$AW_TEST_LOG/err"
grep -q 'install-args:--rebuild' "$AW_TEST_LOG/install" || fail "hash mismatch did not rebuild"

# --- pull re-executes the new updater body ---
AW_TEST_LOG="$TMP/log-reexec"
repo="$TMP/reexec"
rev="$(new_repo reexec)"
home="$TMP/home-reexec"
prepare_home "$home" "$repo" "$rev"
git -C "$repo" checkout -q -B remote-work
python3 - "$repo/update.sh" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text()
needle = "set -euo pipefail\n"
insert = needle + "print('REEXEC_SENTINEL', flush=True)\n" if False else needle
# The sentinel must be shell, executed only by the post-pull file.
text = text.replace(needle, needle + "echo REEXEC_SENTINEL\n", 1)
path.write_text(text)
PY
printf 'reexec-patch\n' >> "$repo/patch.diff"
git -C "$repo" add update.sh patch.diff
git -C "$repo" commit -qm 'updater and patch'
git -C "$repo" push -q origin HEAD:main
git -C "$repo" checkout -q -B main "$rev"
git -C "$repo" branch -u origin/main
if grep -q REEXEC_SENTINEL "$repo/update.sh"; then fail "base update.sh already has the sentinel"; fi
run_update "$home" "$repo" > "$AW_TEST_LOG/out" 2> "$AW_TEST_LOG/err"
grep -q REEXEC_SENTINEL "$AW_TEST_LOG/out" || fail "new updater body did not run: $(cat "$AW_TEST_LOG/out") $(cat "$AW_TEST_LOG/err")"
grep -q 're-exec update.sh after pull' "$AW_TEST_LOG/out" || fail "re-exec was not announced"
grep -q 'install-args:--rebuild' "$AW_TEST_LOG/install" || fail "re-exec did not rebuild for patch.diff"
grep -q REEXEC_SENTINEL "$repo/update.sh" || fail "pull did not land"

# --- re-exec without rev marker must still diff against pre-pull HEAD ---
AW_TEST_LOG="$TMP/log-reexec-norev"
repo="$TMP/reexec-norev"
rev="$(new_repo reexec-norev)"
home="$TMP/home-reexec-norev"
prepare_home "$home" "$repo" "$rev"
rm -f "$home/.local/share/kwin-alpha/rev"
git -C "$repo" checkout -q -B remote-work
python3 - "$repo/update.sh" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text()
needle = "set -euo pipefail\n"
text = text.replace(needle, needle + "echo REEXEC_NOREV_SENTINEL\n", 1)
path.write_text(text)
PY
printf 'reexec-norev-patch\n' >> "$repo/patch.diff"
git -C "$repo" add update.sh patch.diff
git -C "$repo" commit -qm 'updater and patch without rev'
git -C "$repo" push -q origin HEAD:main
git -C "$repo" checkout -q -B main "$rev"
git -C "$repo" branch -u origin/main
run_update "$home" "$repo" > "$AW_TEST_LOG/out" 2> "$AW_TEST_LOG/err"
grep -q REEXEC_NOREV_SENTINEL "$AW_TEST_LOG/out" || fail "re-exec without rev did not run new updater"
grep -q 'install-args:--rebuild' "$AW_TEST_LOG/install" || fail "re-exec without rev dropped patch.diff"

# --- branch without upstream tracking still fast-forwards from origin/main ---
AW_TEST_LOG="$TMP/log-untracked"
repo="$TMP/untracked"
rev="$(new_repo untracked)"
home="$TMP/home-untracked"
prepare_home "$home" "$repo" "$rev"
git -C "$repo" checkout -q -B remote-work
printf 'untracked-patch\n' >> "$repo/patch.diff"
git -C "$repo" add patch.diff
git -C "$repo" commit -qm 'untracked upstream patch'
git -C "$repo" push -q origin HEAD:main
git -C "$repo" checkout -q -B main "$rev"
git -C "$repo" branch --unset-upstream
run_update "$home" "$repo" > "$AW_TEST_LOG/out" 2> "$AW_TEST_LOG/err"
grep -q 'install-args:--rebuild' "$AW_TEST_LOG/install" || fail "untracked branch did not apply origin/main update"

# --- source fallback finds a complete tree and records it ---
AW_TEST_LOG="$TMP/log-source"
home="$TMP/home-source"
fallback="$TMP/fallback-tree"
mkdir -p "$home/.local/share/kwin-alpha" "$fallback" "$AW_TEST_LOG"
printf '/tmp/kwin-alpha-missing-source\n' > "$home/.local/share/kwin-alpha/source"
cp "$ROOT/common.sh" "$fallback/common.sh"
printf '#!/bin/sh\necho FALLBACK_INSTALL\n' > "$fallback/install.sh"
chmod 755 "$fallback/install.sh"
cp "$ROOT/update.sh" "$TMP/loose-update.sh"
chmod 755 "$TMP/loose-update.sh"
out="$(env HOME="$home" PATH="$BIN:/usr/bin:/bin" AW_TEST_LOG="$AW_TEST_LOG" \
  ASCIIWAKE_SOURCE_FALLBACK="$fallback" GIT_TERMINAL_PROMPT=0 \
  "$TMP/loose-update.sh")"
grep -q FALLBACK_INSTALL <<< "$out" || fail "source fallback did not run install.sh: $out"
[[ "$(cat "$home/.local/share/kwin-alpha/source")" == "$fallback" ]] || fail "source marker was not repaired"

# --- late plasmashell failure restores the previous wallpaper, including glyphcells ---
AW_TEST_LOG="$TMP/log-rollback"
repo="$TMP/rollback"
mkdir -p "$repo/wallpaper/org.fj.asciiwake/contents/ui" "$repo/wallpaper/native" \
  "$repo/outline" "$repo/installer" "$repo/deskclear" "$repo/accent/templates"
cp "$ROOT/update.sh" "$ROOT/common.sh" "$repo/"
printf '#!/bin/sh\necho unexpected-install\nexit 1\n' > "$repo/install.sh"
chmod 755 "$repo/install.sh"
printf 'fixture\n' > "$repo/requirements.txt"
printf '#!/bin/sh\nexit 0\n' > "$repo/wallpaper/native/build.sh"
printf '#!/bin/sh\nexit 0\n' > "$repo/outline/build.sh"
printf '#!/bin/sh\necho installer\n' > "$repo/asciiwake-installer"
printf '#!/bin/sh\necho settings\n' > "$repo/wallpaper/asciiwake_settings.py"
printf '#!/bin/sh\necho desk\n' > "$repo/deskclear/deskclear"
printf '#!/bin/sh\necho akzent\n' > "$repo/accent/akzent"
printf '#!/bin/sh\necho dark\n' > "$repo/accent/darkwater"
printf '#!/bin/sh\necho load\n' > "$repo/wallpaper/asciiwake-load-script.sh"
printf '[Desktop Entry]\nType=Application\n' > "$repo/wallpaper/asciiwake-settings.desktop"
printf '[Desktop Entry]\nType=Application\n' > "$repo/installer/asciiwake-installer.desktop"
printf '[Desktop Entry]\nType=Application\n' > "$repo/deskclear/deskclear.desktop"
printf '[Desktop Entry]\nType=Application\n' > "$repo/accent/akzent.desktop"
printf 'icon\n' > "$repo/wallpaper/asciiwake-settings-icon.png"
printf 'script\n' > "$repo/wallpaper/asciiwake-bridge.js"
chmod 755 "$repo/wallpaper/native/build.sh" "$repo/outline/build.sh" \
  "$repo/asciiwake-installer" "$repo/wallpaper/asciiwake_settings.py" \
  "$repo/deskclear/deskclear" "$repo/accent/akzent" "$repo/accent/darkwater" \
  "$repo/wallpaper/asciiwake-load-script.sh"
printf 'contextualActions\nold-source\n' > "$repo/wallpaper/org.fj.asciiwake/contents/ui/main.qml"
# install_bridge_modules walks the manifest. Empty readable files are enough here.
python3 - "$ROOT/common.sh" "$repo/wallpaper" <<'PY'
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text()
mods = text.split("ASCIIWAKE_BRIDGE_MODULES=(", 1)[1].split(")", 1)[0].split()
dest = pathlib.Path(sys.argv[2])
dest.mkdir(parents=True, exist_ok=True)
for name in mods:
    (dest / name).write_text("# fixture\n")
PY
git -C "$repo" init -q
git -C "$repo" config user.email audit@example.invalid
git -C "$repo" config user.name audit
git -C "$repo" add -A
git -C "$repo" commit -qm base
origin="$TMP/rollback.git"
git init -q --bare "$origin"
git -C "$repo" remote add origin "$origin"
git -C "$repo" push -q origin HEAD:main
git -C "$repo" branch -M main
git -C "$repo" branch -u origin/main
base="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" checkout -q -B remote-work
printf 'contextualActions\nnewer\n' > "$repo/wallpaper/org.fj.asciiwake/contents/ui/main.qml"
git -C "$repo" add wallpaper/org.fj.asciiwake/contents/ui/main.qml
git -C "$repo" commit -qm wall
git -C "$repo" push -q origin HEAD:main
git -C "$repo" checkout -q -B main "$base"
git -C "$repo" branch -u origin/main
home="$TMP/home-rollback"
prepare_home "$home" "$repo" "$base"
mkdir -p "$home/.local/share/kwin-alpha/venv/bin"
printf '#!/bin/sh\nexit 0\n' > "$home/.local/share/kwin-alpha/venv/bin/python"
chmod 755 "$home/.local/share/kwin-alpha/venv/bin/python"
live="$home/.local/share/plasma/wallpapers/org.fj.asciiwake"
mkdir -p "$live/contents/ui" "$home/run"
printf 'old-main\n' > "$live/contents/ui/main.qml"
printf 'generated-grid\n' > "$live/contents/ui/glyphcells.js"
python3 - "$home/run/wayland-0" <<'PY'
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
# Fail only the plasmashell active check, after the restart was attempted.
cat > "$BIN/systemctl" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$AW_TEST_LOG/systemctl"
case "$*" in
  *is-active*plasma-plasmashell*) exit 3 ;;
esac
exit 0
EOF
chmod 755 "$BIN/systemctl"
set +e
ASCIIWAKE_SKIP_PLASMA_PREFLIGHT=1 run_update "$home" "$repo" > "$AW_TEST_LOG/out" 2> "$AW_TEST_LOG/err"
roll_rc=$?
set -e
[[ "$roll_rc" -ne 0 ]] || fail "plasma failure was treated as success"
[[ "$(cat "$live/contents/ui/main.qml")" == "old-main" ]] || fail "wallpaper was not restored: $(cat "$live/contents/ui/main.qml")"
[[ "$(cat "$live/contents/ui/glyphcells.js")" == "generated-grid" ]] || fail "glyphcells lost during rollback"
[[ "$(cat "$home/.local/share/kwin-alpha/rev")" == "$base" ]] || fail "rollback advanced rev"
grep -q 'restored previous wallpaper' "$AW_TEST_LOG/err" || fail "rollback was not announced"

# --- install.sh itself refuses to treat a changed patch.diff as effect-only ---
AW_TEST_LOG="$TMP/log-install"
inst="$TMP/install-tree"
mkdir -p "$inst/outline" "$inst/wallpaper/native" "$inst/systemd" "$AW_TEST_LOG"
cp "$ROOT/install.sh" "$ROOT/common.sh" "$ROOT/verify.sh" "$ROOT/check-update.sh" "$ROOT/update.sh" "$ROOT/kwin-alpha-launch" "$inst/"
cp "$ROOT/systemd/kwin-alpha-check.timer" "$inst/systemd/"
printf 'fixture\n' > "$inst/requirements.txt"
printf 'old-patch\n' > "$inst/patch.diff"
cat > "$inst/build.sh" <<'EOF'
#!/bin/sh
echo "build:${1:-full}" >> "$AW_TEST_LOG/build"
exit 1
EOF
chmod 755 "$inst/build.sh"
home="$TMP/home-install"
ver="$(env HOME="$home" bash -c 'source "$1/common.sh"; kwin_version' _ "$ROOT")"
mkdir -p "$home/.local/lib/kwin-alpha" "$home/.local/share/kwin-alpha/venv/bin"
printf 'OLD-LIB\n' > "$home/.local/lib/kwin-alpha/libkwin.so.$ver"
sha256sum "$home/.local/lib/kwin-alpha/libkwin.so.$ver" | awk '{print $1}' > "$home/.local/share/kwin-alpha/lib.sha256"
printf '%s\n' "$ver" > "$home/.local/share/kwin-alpha/version"
stamp="$(env HOME="$home" bash -c 'source "$1/common.sh"; kwin_alpha_lib_inputs_stamp "$2"' _ "$ROOT" "$inst")"
printf '%s\n' "$stamp" > "$home/.local/share/kwin-alpha/lib.inputs"
printf '#!/bin/sh\nexit 0\n' > "$home/.local/share/kwin-alpha/venv/bin/python"
chmod 755 "$home/.local/share/kwin-alpha/venv/bin/python"
set +e
env HOME="$home" PATH="$BIN:/usr/bin:/bin" AW_TEST_LOG="$AW_TEST_LOG" \
  "$inst/install.sh" --skip-deps > "$AW_TEST_LOG/match.out" 2> "$AW_TEST_LOG/match.err"
set -e
grep -q 'build:--effect-only' "$AW_TEST_LOG/build" || fail "matching inputs did not stay effect-only: $(cat "$AW_TEST_LOG/build" 2>/dev/null || true) $(cat "$AW_TEST_LOG/match.err")"
printf 'new-patch\n' > "$inst/patch.diff"
: > "$AW_TEST_LOG/build"
set +e
env HOME="$home" PATH="$BIN:/usr/bin:/bin" AW_TEST_LOG="$AW_TEST_LOG" \
  "$inst/install.sh" --skip-deps > "$AW_TEST_LOG/changed.out" 2> "$AW_TEST_LOG/changed.err"
set -e
grep -q 'build:full' "$AW_TEST_LOG/build" || fail "changed patch.diff stayed effect-only: $(cat "$AW_TEST_LOG/build" 2>/dev/null || true)"
if grep -q 'build:--effect-only' "$AW_TEST_LOG/build"; then fail "changed patch.diff used effect-only"; fi

# --- uninstall removes disabled plugin leftovers and refuses to follow an escape ---
AW_TEST_LOG="$TMP/log-uninstall"
home="$TMP/home-uninstall"
mkdir -p "$home/.local/lib/qt6/plugins/kwin/effects/plugins" "$home/.config/systemd/user" "$AW_TEST_LOG"
printf 'old\n' > "$home/.local/lib/qt6/plugins/kwin/effects/plugins/asciiwake.so.disabled-20260101"
printf 'click\n' > "$home/.local/lib/qt6/plugins/kwin/effects/plugins/asciiwakeclick.so"
secret="$TMP/uninstall-secret"
mkdir -p "$secret"
printf 'keep\n' > "$secret/keep"
ln -sfn "$secret" "$home/.local/lib/qt6/plugins/kwin/effects/plugins/escape"
env HOME="$home" PATH="$BIN:/usr/bin:/bin" AW_TEST_LOG="$AW_TEST_LOG" \
  "$ROOT/uninstall.sh" > "$AW_TEST_LOG/out"
[[ ! -e "$home/.local/lib/qt6/plugins/kwin/effects/plugins/asciiwake.so.disabled-20260101" ]] || fail "disabled plugin remained"
[[ "$(cat "$secret/keep")" == "keep" ]] || fail "uninstall followed an unrelated symlink"
# The escape symlink itself is not in the removal list, so it may remain. The secret must.
[[ -f "$secret/keep" ]] || fail "secret file disappeared"

echo "update flow regressions OK"
