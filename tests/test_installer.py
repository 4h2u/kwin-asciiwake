#!/usr/bin/env python3
"""Installer requirement and event tests. No package install, no live config."""
from __future__ import annotations

import os
import json
import subprocess
import sys
import stat
import shutil
import ast
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "installer"))
import subprocess
import tempfile

from checks import (  # noqa: E402
    EventTracker, LineBuffer, detect_kwin_version, detect_plasma_version, evaluate,
    diagnose_failure, installation_allowed, live_facts, normalize_kwin_version, parse_event,
    trusted_binary,
)


def facts(**overrides):
    base = {
        "root": False, "plasma": "6.5.2", "kwin": "6.5.2", "pacman": True, "sudo": True, "doas": False,
        "python": True, "pyqt": True, "network": True, "missing_packages": [],
    }
    base.update(overrides)
    return base


def test_ready() -> None:
    rows = evaluate(facts())
    assert installation_allowed(rows)
    assert any(row.key == "installed" and not row.ok for row in rows)
    installed_rows = evaluate(facts(installed=True))
    assert any(row.key == "installed" and row.ok for row in installed_rows)
    assert installation_allowed(installed_rows)


def test_root_blocks() -> None:
    rows = evaluate(facts(root=True))
    assert not installation_allowed(rows)
    assert any(row.key == "root" and not row.ok and "home" in row.why for row in rows)


def test_missing_kwin_blocks() -> None:
    rows = evaluate(facts(kwin=""))
    assert not installation_allowed(rows)
    assert any(row.key == "kwin" and "Plasma 6" in row.title for row in rows)


def test_missing_plasma_blocks() -> None:
    rows = evaluate(facts(plasma=""))
    assert not installation_allowed(rows)
    blocked = next(row for row in rows if row.key == "plasma")
    assert not blocked.ok and blocked.blocking
    assert "plasmashell" in blocked.why


def test_unsupported_distro_blocks_with_manual_list() -> None:
    rows = evaluate(facts(pacman=False))
    assert not installation_allowed(rows)
    blocked = next(row for row in rows if row.key == "pacman")
    assert "pacman" in blocked.why
    assert "Cava" in blocked.why and "PyQt6" in blocked.why


def test_missing_elevation_blocks_only_when_packages_missing() -> None:
    ready = evaluate(facts(sudo=False, doas=False, missing_packages=[]))
    assert installation_allowed(ready)
    blocked = evaluate(facts(sudo=False, doas=False, missing_packages=["cava"]))
    assert not installation_allowed(blocked)


def test_events() -> None:
    assert parse_event("hello") is None
    assert parse_event("EVENT stage packages") == ("stage", "packages")
    assert parse_event("EVENT package cmake") == ("package", "cmake")
    assert parse_event("EVENT fail pacman refused") == ("fail", "pacman refused")


def test_failure_diagnostics_are_actionable_and_safe() -> None:
    incomplete = EventTracker()
    assert "without its final success event" in incomplete.finish(0)
    incomplete.apply("EVENT done")
    assert incomplete.finish(0).startswith("Finished")
    cases = {
        "sudo: a terminal is required to read the password": "./install.sh in a terminal",
        "Error authenticating: dismissed": "Polkit",
        "installing x breaks dependency required by y": "pacman -Syu",
        "unable to lock database": "Close other package managers",
        "Could not resolve host": "network",
        "Permission denied": "source-file readability",
        "No space left on device": "disk is full",
    }
    for output, expected in cases.items():
        tracker = EventTracker()
        tracker.last_error = output
        message = tracker.finish(1)
        assert expected in message, (output, message)
        assert "Fix this, then retry" in message
    tracker = EventTracker()
    tracker.apply("EVENT error Package installation was not authorized. Approve Polkit, then retry.")
    assert "Approve Polkit" in tracker.finish(126)
    secret = "hunter2-secret-token"
    tracker.last_error = f"unknown failure password={secret}"
    assert secret not in tracker.finish(1)
    assert diagnose_failure("unrecognized output") == ""


def test_pacman_and_privilege_failure_fixtures() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        pacman = root / "pacman"
        helper = root / "pkexec"
        helper.write_text("#!/usr/bin/env bash\nprintf 'Error authenticating: dismissed\\n' >&2\nexit 126\n")
        helper.chmod(0o755)
        pacman.write_text("#!/usr/bin/env bash\nexit 99\n")
        pacman.chmod(0o755)
        command = f"source {ROOT / 'common.sh'}; run_pacman_install {pacman} {helper} cava"
        done = subprocess.run(["bash", "-c", command], env={**os.environ, "ASCIIWAKE_INSTALLER_UI": "1"},
                              capture_output=True, text=True)
        assert done.returncode != 0
        assert "EVENT error Package installation was not authorized" in done.stdout
        assert "Polkit" in done.stdout
        pacman.write_text("#!/usr/bin/env bash\nprintf 'installing x breaks dependency required by y\\n' >&2\nexit 1\n")
        helper.write_text("#!/usr/bin/env bash\nexec \"$@\"\n")
        done = subprocess.run(["bash", "-c", command], env={**os.environ, "ASCIIWAKE_INSTALLER_UI": "1"},
                              capture_output=True, text=True)
        assert "EVENT error The system has pending or conflicting package upgrades" in done.stdout
        assert "sudo pacman -Syu" in done.stdout
    print("pacman/pkexec fixtures emit actionable structured errors OK")


def test_wizard_main_message_contains_failure_detail() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        script = Path(tmp, "fixture.sh")
        script.write_text(
            "printf 'Error authenticating: dismissed\\n' >&2\n"
            "echo 'EVENT error Package installation was not authorized. Approve Polkit and retry.'\n"
            "exit 126\n")
        code = """
from PyQt6.QtCore import QTimer
w.go_next(); w.go_next(); w.start_install()
w.process.finished.connect(lambda *_: QTimer.singleShot(50, app.quit))
QTimer.singleShot(10000, app.quit)
app.exec()
assert w.pages.currentIndex() == 3
assert "Approve Polkit" in w.stage_label.text()
assert "Fix this, then retry" in w.stage_label.text()
assert "Approve Polkit" in w.logger.path.read_text()
print("wizard main label and persistent log contain actionable error OK")
"""
        done = run_wizard(code, facts(missing_packages=["cava"]), str(script))
    assert done.returncode == 0, done.stderr + done.stdout
    assert "wizard main label" in done.stdout


def test_offscreen_blocks_install() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        env = os.environ.copy()
        env["XDG_STATE_HOME"] = str(Path(tmp, "state"))
        env["ASCIIWAKE_INSTALLER_OFFSCREEN"] = "1"
        env["QT_QPA_PLATFORM"] = "offscreen"
        env["ASCIIWAKE_CHECK_FACTS"] = (
            '{"root": false, "kwin": "", "pacman": false, "sudo": false, "doas": false, '
            '"python": true, "pyqt": true, "network": false, "missing_packages": ["cava"]}'
        )
        env["ASCIIWAKE_INSTALL_SH"] = "/tmp/asciiwake-installer-must-not-run"
        done = subprocess.run(
            [sys.executable, str(ROOT / "installer/window.py")],
            cwd=ROOT, env=env, capture_output=True, text=True, timeout=30,
        )
        assert done.returncode == 0, done.stderr
        assert "blocked" in done.stdout
        assert not Path("/tmp/asciiwake-installer-must-not-run").exists()
        log = Path(tmp, "state/asciiwake/installer.log")
        assert "Installation blocked" in log.read_text(encoding="utf-8")


def run_wizard(code: str, fact_data: dict, script: str) -> subprocess.CompletedProcess:
    env = os.environ.copy()
    env["ASCIIWAKE_INSTALLER_OFFSCREEN"] = "1"
    env["QT_QPA_PLATFORM"] = "offscreen"
    env["ASCIIWAKE_CHECK_FACTS"] = json.dumps(fact_data)
    env["ASCIIWAKE_INSTALL_SH"] = script
    env["XDG_STATE_HOME"] = str(Path(script).resolve().parent / "state")
    probe = (
        "import sys\n"
        f"sys.path.insert(0, {str(ROOT / 'installer')!r})\n"
        "from PyQt6.QtWidgets import QApplication\n"
        "from window import InstallerWindow\n"
        "import json, os\n"
        "from pathlib import Path\n"
        "app = QApplication([])\n"
        "w = InstallerWindow(json.loads(os.environ['ASCIIWAKE_CHECK_FACTS']), Path(os.environ['ASCIIWAKE_INSTALL_SH']))\n"
        + code
    )
    return subprocess.run(
        [sys.executable, "-c", probe], cwd=ROOT, env=env,
        capture_output=True, text=True, timeout=30)


def test_wizard_navigation_and_installed_label() -> None:
    code = """
assert w.pages.count() == 5
assert len(w.step_frames) == 5
assert w.pages.currentIndex() == 0
assert w.install_button.isHidden()
assert all("border-radius" not in marker.styleSheet() for marker in w.step_markers)
assert all("Need help?" not in button.text() for button in w.findChildren(type(w.back_button)))
assert w.step_frames[0].fill_animation.duration() == 170
assert w.next_button.fill_animation.duration() == 170
assert w.progress_bar.value() == 0
w.go_next()
assert w.pages.currentIndex() == 1
assert len(w.checks) == 10
assert "no installation running" in w.progress_label.text()
w.go_next()
assert w.pages.currentIndex() == 2
assert w.install_button.text() == "Reinstall / repair"
assert w.install_button.isEnabled()
assert "cava" in w.package_list.toPlainText()
assert w.progress_bar.value() == 0
import time
w.install_started = time.monotonic() - 60
w.events.apply("EVENT stage packages")
w.process = object()
w.update_progress()
w.process = None
assert w.progress_bar.value() == 20
assert "min remaining" in w.progress_label.text()
w.go_back()
assert w.pages.currentIndex() == 1
print("wizard navigation and reinstall label OK")
"""
    done = run_wizard(code, facts(installed=True, missing_packages=["cava"]), "/tmp/not-run")
    assert done.returncode == 0, done.stderr
    assert "wizard navigation" in done.stdout


def test_wizard_success_process() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        script = Path(tmp, "fixture.sh")
        script.write_text(
            "echo 'EVENT stage packages'\n"
            "echo 'EVENT package cava'\n"
            "printf 'fixture stderr tail' >&2\n"
            "echo 'EVENT done'\nexit 0\n", encoding="utf-8")
        code = """
from PyQt6.QtCore import QTimer
import stat
w.go_next(); w.go_next()
w.start_install()
assert w.pages.currentIndex() == 3
w.process.finished.connect(lambda *_: QTimer.singleShot(50, app.quit))
QTimer.singleShot(10000, app.quit)
app.exec()
print("success-state", w.pages.currentIndex(), w.stage_label.text(), w.log.toPlainText())
assert w.pages.currentIndex() == 4
assert "Finished" in w.stage_label.text()
assert w.progress_bar.value() == 100
assert "no remaining time" in w.progress_label.text()
assert not w.logout_button.isHidden()
assert w.logout_button.text() == "Log out now"
assert "Why log out?" in w.logout_note.text()
assert "would close your open applications" in w.logout_note.text()
assert w.logout_prompt_command()[-1] == "promptLogout"
w.view_log()
copy_button = next(b for b in w.log_dialog.findChildren(type(w.back_button)) if b.text() == "Copy full log")
copy_button.click()
assert "fixture stderr tail" in app.clipboard().text()
assert "[stderr]" in app.clipboard().text()
assert w.logger.path.is_file()
assert stat.S_IMODE(w.logger.path.stat().st_mode) == 0o600
assert stat.S_IMODE(w.logger.path.parent.stat().st_mode) == 0o700
print("wizard success and finish page OK")
"""
        done = run_wizard(code, facts(), str(script))
    assert done.returncode == 0, done.stderr + done.stdout
    assert "wizard success" in done.stdout


def test_wizard_blocked_progress() -> None:
    code = """
w.go_next()
assert w.progress_bar.value() == 0
assert "Blocked" in w.progress_label.text()
w.go_next()
assert not w.install_button.isEnabled()
print("blocked progress and disabled install OK")
"""
    done = run_wizard(code, facts(kwin="", pacman=False, missing_packages=["cava"]), "/tmp/not-run")
    assert done.returncode == 0, done.stderr + done.stdout
    assert "blocked progress" in done.stdout


def test_wizard_failure_and_retry() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        script = Path(tmp, "fixture.sh")
        script.write_text("echo 'EVENT fail pacman'\nexit 2\n", encoding="utf-8")
        code = f"""
from PyQt6.QtCore import QTimer
from pathlib import Path
w.go_next(); w.go_next()
w.start_install()
def first(*_):
    assert w.pages.currentIndex() == 3
    assert not w.retry_button.isHidden()
    assert "exit 2" in w.stage_label.text()
    assert "retry available" in w.progress_label.text()
    Path({str(script)!r}).write_text("echo 'EVENT done'\\nexit 0\\n")
    w.retry_install()
    w.process.finished.connect(lambda *_: QTimer.singleShot(50, app.quit))
w.process.finished.connect(first)
QTimer.singleShot(10000, app.quit)
app.exec()
assert w.pages.currentIndex() == 4
persistent = w.logger.path.read_text(encoding="utf-8")
assert "Failed (exit 2)" in persistent and "Finished" in persistent
assert persistent.count("Starting /bin/bash") == 2
print("wizard failure, exit code and retry OK")
"""
        done = run_wizard(code, facts(), str(script))
    assert done.returncode == 0, done.stderr
    assert "wizard failure" in done.stdout


def test_wizard_plain_failure_still_has_retry() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        script = Path(tmp, "fixture.sh")
        script.write_text("exit 7\n", encoding="utf-8")
        code = """
from PyQt6.QtCore import QTimer
w.go_next(); w.go_next()
w.start_install()
w.process.finished.connect(lambda *_: QTimer.singleShot(50, app.quit))
QTimer.singleShot(10000, app.quit)
app.exec()
assert w.pages.currentIndex() == 3
assert not w.retry_button.isHidden()
assert "exit 7" in w.stage_label.text()
assert "Check the log" in w.stage_label.text()
print("plain failure exposes retry OK")
"""
        done = run_wizard(code, facts(), str(script))
    assert done.returncode == 0, done.stderr + done.stdout
    assert "plain failure" in done.stdout


def test_close_terminates_process_group() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        script = Path(tmp, "fixture.sh")
        script.write_text("sleep 30\n", encoding="utf-8")
        code = """
from PyQt6.QtCore import QTimer
import os
w.show(); app.processEvents()
w.start_install()
pid = w.process.processId()
QTimer.singleShot(100, w.close)
QTimer.singleShot(600, app.quit)
app.exec()
try:
    os.kill(pid, 0)
except ProcessLookupError:
    pass
else:
    raise AssertionError("installer process survived close")
try:
    os.killpg(pid, 0)
except ProcessLookupError:
    pass
else:
    raise AssertionError("installer process group survived close")
assert "Cancelled by user" in w.logger.path.read_text()
print("close drains and kills the complete process group OK")
"""
        done = run_wizard(code, facts(), str(script))
    assert done.returncode == 0, done.stderr + done.stdout
    assert "process group" in done.stdout


def test_wallpaper_copy_failure_keeps_live_tree() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        source = root / "source"
        dest = root / "live"
        source.mkdir(); dest.mkdir()
        (source / "contents/ui").mkdir(parents=True)
        (source / "contents/ui/main.qml").write_text("contextualActions\n")
        (dest / "keep.txt").write_text("old")
        fake = root / "bin"; fake.mkdir()
        (fake / "cp").write_text("#!/usr/bin/env bash\nexit 1\n")
        (fake / "cp").chmod(0o755)
        command = (
            f"source {ROOT / 'common.sh'}; "
            f"replace_wallpaper {source} {dest}")
        env = os.environ.copy(); env["PATH"] = f"{fake}:{env['PATH']}"
        done = subprocess.run(["bash", "-c", command], env=env, capture_output=True)
        assert done.returncode != 0
        assert (dest / "keep.txt").read_text() == "old"
        assert not list(root.glob(".asciiwake-new.*"))
    print("wallpaper staging failure preserves the live tree OK")


def test_wallpaper_update_preserves_generated_glyphcells() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        source = root / "source"; dest = root / "live"
        (source / "contents/ui").mkdir(parents=True)
        (dest / "contents/ui").mkdir(parents=True)
        (source / "contents/ui/main.qml").write_text("contextualActions\n")
        (source / "contents/ui/glyphcells.js").write_text("fallback\n")
        (dest / "contents/ui/glyphcells.js").write_text("generated\n")
        (dest / "contents/ui/main.qml").write_text("old\n")
        command = (
            f"source {ROOT / 'common.sh'}; "
            f"replace_wallpaper {source} {dest}")
        done = subprocess.run(["bash", "-c", command], capture_output=True, text=True)
        assert done.returncode == 0, done.stderr
        assert (dest / "contents/ui/glyphcells.js").read_text() == "generated\n"
        assert "contextualActions" in (dest / "contents/ui/main.qml").read_text()
    fallback = ROOT / "wallpaper/org.fj.asciiwake/contents/ui/glyphcells.js"
    assert fallback.is_file() and "var cols" in fallback.read_text(encoding="utf-8")
    print("wallpaper update preserves generated glyphcells.js and ships fallback OK")


def test_markers_services_and_out_of_tree_build() -> None:
    build = (ROOT / "build.sh").read_text()
    install = (ROOT / "install.sh").read_text()
    verify = (ROOT / "verify.sh").read_text()
    assert 'echo "$VER" > "$MARK"' not in build
    assert 'cmake -S "$SRC" -B "$BUILD"' in build
    assert '-DCMAKE_DISABLE_FIND_PACKAGE_Git=TRUE' in build
    assert 'KDE Plasma desktop (plasmashell) was not found' in install
    assert 'systemctl --user restart plasma-plasmashell.service' in install
    assert 'systemctl --user is-active --quiet plasma-plasmashell.service' in install
    update = (ROOT / 'update.sh').read_text()
    assert 'systemctl --user is-active --quiet plasma-plasmashell.service' in update
    assert 'install_bridge_modules "$ROOT/wallpaper" "$BRIDGE"' in install
    assert 'ASCIIWAKE_PENDING_MARKER' in verify
    assert 'ASCIIWAKE_PENDING_MARKER=1 "$ROOT/verify.sh"' in install
    verify_at = install.index('if ! ASCIIWAKE_PENDING_MARKER=1 "$ROOT/verify.sh"')
    version_at = install.index('printf \'%s\\n\' "$VER" > "$PREFIX/share/kwin-alpha/version"')
    restart_at = install.index('systemctl --user enable asciiwake-bridge.service')
    assert verify_at < restart_at < version_at
    print("markers/services follow verification and KWin builds out of tree OK")


def local_python_modules() -> set[str]:
    """Resolve imports between shipped wallpaper modules, including functions."""
    source = ROOT / "wallpaper"
    modules = {path.stem for path in source.glob("*.py") if not path.name.startswith("test_")}
    required = {"asciiwake_bridge", "bridge_guard"}
    pending = ["asciiwake_bridge", "glyph_cells", "glyph_png", "glyph_atlas", "video_convert", "grade"]
    while pending:
        name = pending.pop()
        tree = ast.parse((source / f"{name}.py").read_text(encoding="utf-8"))
        for node in ast.walk(tree):
            imported = []
            if isinstance(node, ast.Import):
                imported = [entry.name.split(".")[0] for entry in node.names]
            elif isinstance(node, ast.ImportFrom) and node.module:
                imported = [node.module.split(".")[0]]
            for entry in imported:
                if entry in modules and entry not in required:
                    required.add(entry)
                    pending.append(entry)
    return required


def test_runtime_payload_manifest_and_package() -> None:
    # Parse the shell array without sourcing or executing the shell script.
    manifest = set((ROOT / "common.sh").read_text().split(
        "ASCIIWAKE_BRIDGE_MODULES=(", 1)[1].split(")", 1)[0].split())
    expected = {f"{name}.py" for name in local_python_modules()}
    expected |= {"glyph_cells.py", "glyph_png.py", "glyph_atlas.py", "video_convert.py", "grade.py"}
    assert manifest == expected, (manifest, expected)
    for name in ("install.sh", "update.sh"):
        text = (ROOT / name).read_text()
        assert "install_bridge_modules " in text
        assert "ensure_bridge_python_env " in text
    package = (ROOT / "PKGBUILD").read_text()
    for name in expected | {"asciiwake_settings.py", "asciiwake-bridge.js", "asciiwake-load-script.sh"}:
        assert f'wallpaper/{name}"' in package, name
    for name in ("requirements.txt", "wallpaper/native"):
        assert name in package
    assert "|requirements.txt|" in (ROOT / "update.sh").read_text()
    print("shared runtime payload covers import graph, helpers and package OK")


def test_verify_detects_missing_runtime_files() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        home = Path(tmp)
        prefix = home / ".local"
        share = prefix / "share/kwin-alpha"
        bridge = share / "bridge"
        wall = prefix / "share/plasma/wallpapers/org.fj.asciiwake"
        for directory in (bridge, wall, prefix / "bin", home / ".config/systemd/user"):
            directory.mkdir(parents=True, exist_ok=True)
        shutil.copytree(ROOT / "wallpaper/org.fj.asciiwake", wall, dirs_exist_ok=True)
        for module in (ROOT / "common.sh").read_text().split(
                "ASCIIWAKE_BRIDGE_MODULES=(", 1)[1].split(")", 1)[0].split():
            shutil.copy(ROOT / "wallpaper" / module, bridge / module)
        (bridge / "asciiwake-capture").write_text("fixture")
        (bridge / "asciiwake-capture").chmod(0o755)
        for name in ("kwin-alpha-launch", "asciiwake-installer", "asciiwake-settings",
                     "asciiwake-load-script.sh", "kwin-asciiwake-update", "deskclear", "akzent", "darkwater"):
            (prefix / "bin" / name).write_text("fixture")
            (prefix / "bin" / name).chmod(0o755)
        (share / "update.sh").write_text("fixture"); (share / "update.sh").chmod(0o755)
        (share / "check-update.sh").write_text("fixture"); (share / "check-update.sh").chmod(0o755)
        (share / "common.sh").write_text("fixture")
        for path in (home / ".local/share/applications", home / ".local/share/kwin/scripts",
                     home / ".local/share/icons/hicolor/256x256/apps"):
            path.mkdir(parents=True, exist_ok=True)
        for name in ("asciiwake-settings.desktop", "asciiwake-installer.desktop", "deskclear.desktop", "akzent.desktop"):
            (home / ".local/share/applications" / name).write_text("Exec=asciiwake-settings\n")
        (home / ".local/share/kwin/scripts/asciiwake-bridge.js").write_text("fixture")
        (home / ".local/share/icons/hicolor/256x256/apps/asciiwake-settings.png").write_text("fixture")
        vpy = share / "venv/bin/python"
        vpy.parent.mkdir(parents=True)
        vpy.write_text("#!/usr/bin/env bash\nexit 0\n"); vpy.chmod(0o755)
        env = os.environ.copy(); env["HOME"] = str(home)
        done = subprocess.run([str(ROOT / "verify.sh")], env=env, capture_output=True, text=True)
        assert done.returncode != 0
        assert "Bridge modules" in done.stdout and "installed bridge and converter imports" in done.stdout
        (wall / "contents/ui/shaders/recolor.vert.qsb").unlink()
        done = subprocess.run([str(ROOT / "verify.sh")], env=env, capture_output=True, text=True)
        assert "wallpaper resource missing or unreadable: contents/ui/shaders/recolor.vert.qsb" in done.stdout
        (bridge / "glyph_fit.py").unlink()
        done = subprocess.run([str(ROOT / "verify.sh")], env=env, capture_output=True, text=True)
        assert "bridge module missing or unreadable: glyph_fit.py" in done.stdout
    print("verify rejects missing shader and imported bridge module OK")


def test_shared_python_env_helper_under_nounset() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        requirements = root / "requirements.txt"
        requirements.write_text("fixture\n")
        vpy = root / "venv/bin/python"
        vpy.parent.mkdir(parents=True)
        vpy.write_text("#!/usr/bin/env bash\nexit 0\n")
        vpy.chmod(0o755)
        command = (
            f"source {ROOT / 'common.sh'}; "
            f"ensure_bridge_python_env {requirements} {root / 'venv'}")
        done = subprocess.run(["bash", "-euo", "pipefail", "-c", command],
                              capture_output=True, text=True)
        assert done.returncode == 0, done.stderr
    print("shared Python environment helper is safe with set -u OK")


def test_settings_failed_update_is_logged_and_visible() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        updater = root / "home/.local/bin/kwin-asciiwake-update"
        updater.parent.mkdir(parents=True)
        updater.write_text("#!/usr/bin/env bash\necho 'fixture update failed' >&2\nexit 3\n")
        updater.chmod(0o755)
        code = f"""
import sys, time
sys.path.insert(0, {str(ROOT)!r})
from PyQt6.QtWidgets import QApplication
from wallpaper.asciiwake_settings import Backend
app = QApplication([])
b = Backend()
# applyUpdate is only allowed while an update is available/can apply.
b._set_update_state(True, "fixture update available", True)
assert b.applyUpdate()
for _ in range(100):
    if "Update failed with exit 3" in b.updateSummary:
        break
    time.sleep(.05)
assert "Update failed with exit 3" in b.updateSummary
assert not b.updateRunning
log = b.updateSummary.split("See ", 1)[1].split(" for", 1)[0]
text = open(log).read()
assert "fixture update failed" in text and "exit code 3" in text
print("failed updater exposes status and persistent output OK")
"""
        env = os.environ.copy()
        env["HOME"] = str(root / "home")
        env["XDG_STATE_HOME"] = str(root / "state")
        env["AW_TEST_CONFIG"] = str(root / "appletsrc")
        env["QT_QPA_PLATFORM"] = "offscreen"
        done = subprocess.run([sys.executable, "-c", code], cwd=ROOT, env=env,
                              capture_output=True, text=True, timeout=30)
    assert done.returncode == 0, done.stderr + done.stdout
    assert "failed updater" in done.stdout


def test_update_ancestry_cases() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        origin = root / "origin.git"
        seed = root / "seed"
        source = root / "source"
        home = root / "home"
        fake = root / "bin"
        fake.mkdir()
        (fake / "notify-send").write_text("#!/usr/bin/env bash\nexit 0\n")
        (fake / "notify-send").chmod(0o755)

        def git(*args, cwd=None):
            return subprocess.run(["git", *args], cwd=cwd, check=True,
                                  capture_output=True, text=True).stdout.strip()

        def commit(path: Path, name: str) -> None:
            git("config", "user.email", "audit@example.invalid", cwd=path)
            git("config", "user.name", "audit", cwd=path)
            git("add", ".", cwd=path)
            git("commit", "-qm", name, cwd=path)

        git("init", "-q", "--bare", str(origin))
        subprocess.run(["git", "clone", "-q", str(origin), str(seed)], check=True)
        for name in ("install.sh", "common.sh", "update.sh"):
            shutil.copy(ROOT / name, seed / name)
        commit(seed, "initial")
        git("push", "-q", "origin", "HEAD:main", cwd=seed)
        subprocess.run(["git", "clone", "-q", "-b", "main", str(origin), str(source)], check=True)
        initial = git("rev-parse", "HEAD", cwd=source)
        current = subprocess.check_output(
            ["bash", "-c", f"source {ROOT / 'common.sh'}; kwin_version"], text=True).strip()

        def check(rev: str) -> str:
            state = home / ".local/share/kwin-alpha"
            state.mkdir(parents=True, exist_ok=True)
            (state / "source").write_text(str(source))
            (state / "rev").write_text(rev)
            (state / "version").write_text(current)
            env = os.environ.copy()
            env["HOME"] = str(home)
            env["PATH"] = f"{fake}:{env['PATH']}"
            done = subprocess.run([str(source / "update.sh"), "--check"], env=env,
                                  capture_output=True, text=True, timeout=30)
            assert done.returncode == 0, done.stderr
            return done.stdout

        assert "ASCII Wake update" not in check(initial), "up-to-date must be quiet"
        (source / "local.txt").write_text("ahead")
        commit(source, "local ahead")
        ahead = git("rev-parse", "HEAD", cwd=source)
        assert "ASCII Wake update" not in check(ahead), "local ahead is not an upstream update"
        (seed / "README.md").write_text("documentation only\n")
        commit(seed, "documentation only")
        git("push", "-q", "origin", "HEAD:main", cwd=seed)
        assert "ASCII Wake update" not in check(initial), "docs-only remote commit must stay quiet"
        git("reset", "--hard", initial, cwd=source)
        (seed / "remote.txt").write_text("behind")
        commit(seed, "remote ahead")
        git("push", "-q", "origin", "HEAD:main", cwd=seed)
        assert "ASCII Wake update" in check(initial), "remote behind must notify"
        (source / "local.txt").write_text("diverged")
        commit(source, "diverged local")
        diverged = git("rev-parse", "HEAD", cwd=source)
        diverged_out = check(diverged)
        assert "diverged" in diverged_out, diverged_out
        assert "ASCII Wake update" not in diverged_out
    print("update ancestry handles up-to-date, ahead, behind and diverged OK")


def test_no_kwin_desktop_notifications() -> None:
    update = (ROOT / "update.sh").read_text()
    check = (ROOT / "check-update.sh").read_text()
    launcher = (ROOT / "kwin-alpha-launch").read_text()
    assert 'notify "KWin' not in update
    assert "KWin update" not in update
    assert "notify-send" not in check
    assert "KWin update" not in check
    assert "notify-send" not in launcher
    assert 'notify "ASCII Wake update"' in update
    print("no KWin desktop notifications; ASCII Wake update notices remain OK")


def test_settings_runtime_change_filter() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        repo = root / "repo"
        repo.mkdir()
        def git(*args):
            return subprocess.run(["git", *args], cwd=repo, check=True,
                                  capture_output=True, text=True).stdout.strip()
        git("init", "-q")
        git("config", "user.email", "audit@example.invalid")
        git("config", "user.name", "audit")
        (repo / "README.md").write_text("docs\n")
        (repo / "runtime.sh").write_text("one\n")
        git("add", ".")
        git("commit", "-qm", "initial")
        initial = git("rev-parse", "HEAD")
        (repo / "README.md").write_text("more docs\n")
        git("add", "README.md")
        git("commit", "-qm", "docs")
        docs = git("rev-parse", "HEAD")
        (repo / "runtime.sh").write_text("two\n")
        git("add", "runtime.sh")
        git("commit", "-qm", "runtime")
        runtime = git("rev-parse", "HEAD")
        (repo / "tests").mkdir()
        (repo / "tests/test_only.py").write_text("assert True\n")
        git("add", "tests/test_only.py")
        git("commit", "-qm", "tests only")
        tests_only = git("rev-parse", "HEAD")
        code = f"""
import os, sys
sys.path.insert(0, {str(ROOT / 'wallpaper')!r})
from asciiwake_settings import Backend
source = __import__('pathlib').Path({str(repo)!r})
env = os.environ.copy()
assert not Backend._runtime_changes(source, {initial!r}, {docs!r}, env)
assert Backend._runtime_changes(source, {docs!r}, {runtime!r}, env)
assert not Backend._runtime_changes(source, {runtime!r}, {tests_only!r}, env)
print('runtime filter OK')
"""
        done = subprocess.run([sys.executable, "-c", code], cwd=ROOT,
                              capture_output=True, text=True, timeout=30)
    assert done.returncode == 0, done.stderr + done.stdout
    assert "runtime filter" in done.stdout


def test_resize_manual_drag() -> None:
    code = """
from PyQt6.QtCore import QPoint, Qt
from PyQt6.QtTest import QTest
w.show(); app.processEvents()
g = w.resize_grip
before = (w.width(), w.height())
QTest.mousePress(g, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, QPoint(20, 20))
QTest.mouseMove(g, QPoint(100, 100))
assert w.width() > before[0] and w.height() > before[1]
QTest.mouseRelease(g, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, QPoint(100, 100))
print("manual resize grip OK")
"""
    done = run_wizard(code, facts(), "/tmp/asciiwake-resize-fixture-not-run")
    assert done.returncode == 0, done.stderr + done.stdout
    assert "manual resize" in done.stdout


def completed(cmd, code, out=""):
    return subprocess.CompletedProcess(cmd, code, out, "")


def test_kwin_from_trusted_pacman() -> None:
    calls = []

    def trusted(name):
        return "/usr/bin/pacman" if name == "pacman" else ""

    def run(cmd, timeout=2):
        calls.append(cmd)
        if cmd[:3] == ["/usr/bin/pacman", "-Q", "kwin"]:
            return completed(cmd, 0, "kwin 1:6.4.5-2\n")
        return completed(cmd, 1)

    version = detect_kwin_version(env={}, trusted=trusted, run=run, libdirs="")
    assert version == "6.4.5"
    assert calls[0][0] == "/usr/bin/pacman"
    assert normalize_kwin_version("6.5.2-1") == "6.5.2"
    assert normalize_kwin_version("not-a-version") == ""


def test_kwin_override_and_lib_fallback() -> None:
    def boom(cmd, timeout=2):
        raise AssertionError(cmd)

    assert detect_kwin_version(
        env={"ASCIIWAKE_KWIN_VERSION": "6.5.2-1"}, trusted=lambda name: "",
        run=boom) == "6.5.2"
    with tempfile.TemporaryDirectory() as tmp:
        Path(tmp, "libkwin.so.6.3.1").write_text("", encoding="utf-8")

        def miss(cmd, timeout=2):
            return completed(cmd, 1)

        found = detect_kwin_version(
            env={}, trusted=lambda name: "", run=miss, libdirs=tmp)
    assert found == "6.3.1"
    assert trusted_binary("not-a-real-pacman-binary") == ""


def test_missing_package_query() -> None:
    def trusted(name):
        return "/usr/bin/pacman" if name == "pacman" else ("/usr/bin/sudo" if name == "sudo" else "")

    def run(cmd, timeout=2):
        package = cmd[-1]
        if package == "kwin":
            return completed(cmd, 0, "kwin 6.5.2-1\n")
        if package in ("cava", "python-pyqt6"):
            return completed(cmd, 1)
        return completed(cmd, 0, f"{package} 1-1\n")

    facts = live_facts(env={}, trusted=trusted, run=run, network=True, pyqt=True)
    assert facts["kwin"] == "6.5.2"
    assert facts["pacman"] is True
    assert facts["missing_packages"] == ["cava", "python-pyqt6"]
    rows = evaluate(facts)
    packages = next(row for row in rows if row.key == "packages")
    assert "cava" in packages.why and "python-pyqt6" in packages.why


def test_event_accumulation_and_partial_chunks() -> None:
    buffer = LineBuffer()
    tracker = EventTracker()
    assert buffer.feed("EVENT pack") == []
    first = buffer.feed("age cmake\nEVENT package ca")
    assert first == ["EVENT package cmake"]
    for line in first:
        tracker.apply(line)
    for line in buffer.feed("va\nEVENT fail pacman\n"):
        tracker.apply(line)
    assert tracker.packages == ["cmake", "cava"]
    assert tracker.packages_label() == "Installing 2 packages: cmake, cava"
    assert tracker.failed == "pacman"
    assert tracker.finish(1).startswith("Failed (exit 1) during pacman")
    buffer.feed("unterminated")
    assert buffer.finish() == "unterminated"


def test_shell_syntax() -> None:
    for name in ("install.sh", "common.sh", "update.sh", "asciiwake-installer"):
        subprocess.run(["bash", "-n", str(ROOT / name)], check=True)


def test_tracked_files_are_readable_by_other_users() -> None:
    tracked = subprocess.check_output(["git", "ls-files"], cwd=ROOT, text=True).splitlines()
    unreadable = [name for name in tracked if (ROOT / name).exists()
                  and stat.S_IMODE((ROOT / name).stat().st_mode) & 0o044 != 0o044]
    assert not unreadable, unreadable
    print("all tracked files remain readable through 9p/other-user mounts OK")


def test_update_regression_flows() -> None:
    done = subprocess.run(
        ["bash", str(ROOT / "tests/test_update_flows.sh")],
        cwd=ROOT, capture_output=True, text=True, timeout=180)
    assert done.returncode == 0, done.stdout + done.stderr
    assert "update flow regressions OK" in done.stdout


def main() -> int:
    test_ready()
    test_root_blocks()
    test_missing_kwin_blocks()
    test_missing_plasma_blocks()
    test_unsupported_distro_blocks_with_manual_list()
    test_missing_elevation_blocks_only_when_packages_missing()
    test_events()
    test_failure_diagnostics_are_actionable_and_safe()
    test_pacman_and_privilege_failure_fixtures()
    test_wizard_main_message_contains_failure_detail()
    test_kwin_from_trusted_pacman()
    test_kwin_override_and_lib_fallback()
    test_missing_package_query()
    test_event_accumulation_and_partial_chunks()
    test_offscreen_blocks_install()
    test_wizard_navigation_and_installed_label()
    test_wizard_success_process()
    test_wizard_blocked_progress()
    test_wizard_failure_and_retry()
    test_wizard_plain_failure_still_has_retry()
    test_close_terminates_process_group()
    test_wallpaper_copy_failure_keeps_live_tree()
    test_wallpaper_update_preserves_generated_glyphcells()
    test_markers_services_and_out_of_tree_build()
    test_runtime_payload_manifest_and_package()
    test_verify_detects_missing_runtime_files()
    test_shared_python_env_helper_under_nounset()
    test_settings_failed_update_is_logged_and_visible()
    test_update_ancestry_cases()
    test_no_kwin_desktop_notifications()
    test_settings_runtime_change_filter()
    test_resize_manual_drag()
    test_shell_syntax()
    test_tracked_files_are_readable_by_other_users()
    test_update_regression_flows()
    print("installer requirements, wizard navigation/process/retry and shell syntax OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
