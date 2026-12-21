#!/usr/bin/env python3
"""Installer requirement and event tests. No package install, no live config."""
from __future__ import annotations

import os
import subprocess
import sys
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
    env = os.environ.copy()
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
    test_shell_syntax()
    print("installer requirements, events, offscreen block and shell syntax OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
