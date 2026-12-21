#!/usr/bin/env python3
"""Installer requirement and event tests. No package install, no live config."""
from __future__ import annotations

import os
import json
import subprocess
import sys
import stat
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "installer"))
import subprocess
import tempfile

from checks import (  # noqa: E402
    EventTracker, LineBuffer, detect_kwin_version, evaluate,
    installation_allowed, live_facts, normalize_kwin_version, parse_event,
    trusted_binary,
)


def facts(**overrides):
    base = {
        "root": False, "kwin": "6.5.2", "pacman": True, "sudo": True, "doas": False,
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
assert len(w.checks) == 9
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


def test_resize_system_and_manual_fallback() -> None:
    code = """
from PyQt6.QtCore import QPoint, Qt
from PyQt6.QtTest import QTest
w.show(); app.processEvents()
g = w.resize_grip
class Handle:
    edges = None
    def startSystemResize(self, edges):
        self.edges = edges
        return True
handle = Handle()
w.windowHandle = lambda: handle
QTest.mousePress(g, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, QPoint(20, 20))
assert g._system_resize
assert handle.edges == (Qt.Edge.RightEdge | Qt.Edge.BottomEdge)
QTest.mouseRelease(g, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, QPoint(20, 20))
assert not g._system_resize
class NoSystem:
    def startSystemResize(self, edges):
        return False
w.windowHandle = lambda: NoSystem()
before = w.width()
QTest.mousePress(g, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, QPoint(20, 20))
QTest.mouseMove(g, QPoint(100, 100))
assert w.width() > before
QTest.mouseRelease(g, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, QPoint(100, 100))
print("system resize and manual fallback OK")
"""
    done = run_wizard(code, facts(), "/tmp/asciiwake-resize-fixture-not-run")
    assert done.returncode == 0, done.stderr + done.stdout
    assert "system resize" in done.stdout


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


def main() -> int:
    test_ready()
    test_root_blocks()
    test_missing_kwin_blocks()
    test_unsupported_distro_blocks_with_manual_list()
    test_missing_elevation_blocks_only_when_packages_missing()
    test_events()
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
    test_resize_system_and_manual_fallback()
    test_shell_syntax()
    print("installer requirements, wizard navigation/process/retry and shell syntax OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
