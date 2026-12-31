#!/usr/bin/env python3
"""Regression tests for update.sh plasma preflight (exit 42), Backend exit-42 UX, and stale-resident rev stamps."""
from __future__ import annotations

import os
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE))


def test_update_sh_preflight_blocks_before_mutation() -> None:
    """When plasma-plasmashell.service is inactive, update.sh exits 42 with zero file mutation."""
    import shutil
    with tempfile.TemporaryDirectory() as td_str:
        td = Path(td_str)
        # Clean mini git checkout so update.sh's dirty-tree guard passes even in a dirty worktree
        repo = td / "repo"
        repo.mkdir()
        for name in ("update.sh", "common.sh", "install.sh"):
            shutil.copy2(ROOT / name, repo / name)
        (repo / "wallpaper").mkdir()
        (repo / "wallpaper" / "dummy.txt").write_text("v1\n", encoding="utf-8")
        subprocess.run(["git", "init", "-q", "-b", "main"], cwd=repo, check=True)
        subprocess.run(["git", "config", "user.email", "test@local"], cwd=repo, check=True)
        subprocess.run(["git", "config", "user.name", "Test"], cwd=repo, check=True)
        subprocess.run(["git", "add", "."], cwd=repo, check=True)
        subprocess.run(["git", "commit", "-q", "-m", "v1"], cwd=repo, check=True)
        rev1 = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=repo, text=True).strip()
        (repo / "wallpaper" / "dummy.txt").write_text("v2\n", encoding="utf-8")
        subprocess.run(["git", "commit", "-q", "-am", "v2"], cwd=repo, check=True)
        origin = td / "origin.git"
        subprocess.run(["git", "clone", "--bare", "-q", str(repo), str(origin)], check=True)
        subprocess.run(["git", "remote", "add", "origin", str(origin)], cwd=repo, check=True)
        subprocess.run(["git", "fetch", "-q", "origin"], cwd=repo, check=True)
        subprocess.run(["git", "branch", "-u", "origin/main", "main"], cwd=repo, check=True)

        fake_home = td / "home"
        share = fake_home / ".local/share/kwin-alpha"
        share.mkdir(parents=True)
        (share / "source").write_text(str(repo) + "\n", encoding="utf-8")
        (share / "rev").write_text(rev1 + "\n", encoding="utf-8")
        sentinel = fake_home / ".local/bin/asciiwake-settings"
        sentinel.parent.mkdir(parents=True)
        sentinel.write_text("SENTINEL_UNTOUCHED\n", encoding="utf-8")

        fake_bin = td / "bin"
        fake_bin.mkdir()
        # Mock systemctl: plasma-plasmashell.service is inactive (exit 3)
        sc = fake_bin / "systemctl"
        sc.write_text("#!/usr/bin/env bash\nexit 3\n", encoding="utf-8")
        sc.chmod(sc.stat().st_mode | stat.S_IXUSR)
        # Mock pgrep: report a manual plasmashell PID
        pg = fake_bin / "pgrep"
        pg.write_text("#!/usr/bin/env bash\necho 42424\nexit 0\n", encoding="utf-8")
        pg.chmod(pg.stat().st_mode | stat.S_IXUSR)

        env = os.environ.copy()
        env["HOME"] = str(fake_home)
        env["PATH"] = f"{fake_bin}:{env.get('PATH', '')}"
        env["ASCIIWAKE_UPDATE_SCOPED"] = "1"
        done = subprocess.run(
            ["bash", str(repo / "update.sh")],
            env=env, capture_output=True, text=True, timeout=15, check=False)
        assert done.returncode == 42, f"expected exit 42, got {done.returncode}: {done.stderr}"
        assert "ASCIIWAKE_PREFLIGHT_PLASMA_MANUAL" in done.stderr
        assert "No files were modified" in done.stderr
        assert sentinel.read_text(encoding="utf-8") == "SENTINEL_UNTOUCHED\n"


def test_backend_watch_update_exit_42_and_qml_wiring() -> None:
    """Backend._watch_update sets updateNeedsPlasmaFix on exit 42 and clears it on exit 0."""
    os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
    from PyQt6.QtGui import QGuiApplication
    import asciiwake_settings as aw

    _app = QGuiApplication.instance() or QGuiApplication([])

    class FakeProc:
        def __init__(self, rc: int, lines: list[str]):
            self.stdout = lines
            self._rc = rc
        def wait(self) -> int:
            return self._rc

    b = aw.Backend()
    with tempfile.TemporaryDirectory() as td_str:
        log_path = Path(td_str) / "update.log"
        b._watch_update(FakeProc(42, ["ASCIIWAKE_PREFLIGHT_PLASMA_MANUAL\n"]), log_path)
        assert b.updateNeedsPlasmaFix is True
        assert b.updateCanApply is True
        assert "Fix Plasma & Retry" in b.updateSummary
        assert str(log_path) in b.updateSummary

        b._watch_update(FakeProc(0, ["ASCII Wake updated\n"]), log_path)
        assert b.updateNeedsPlasmaFix is False
        assert b.updateCanApply is False

    qml = (HERE / "org.fj.asciiwake/contents/ui/settings.qml").read_text(encoding="utf-8")
    assert "FixPlasmaRetryButton" in qml
    assert "backend.fixPlasmaAndRetryUpdate()" in qml
    settings_py = (HERE / "asciiwake_settings.py").read_text(encoding="utf-8")
    assert 'HOME / ".local/share/kwin-alpha/rev"' in settings_py


if __name__ == "__main__":
    test_update_sh_preflight_blocks_before_mutation()
    test_backend_watch_update_exit_42_and_qml_wiring()
    print("Update preflight (exit 42, zero mutation), Backend exit-42 UX, and rev-stamp wiring OK")
