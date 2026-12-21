#!/usr/bin/env python3
"""Sakura Editorial installer window.

Runs before the project virtualenv exists. It never writes Plasma config.
The Install button starts install.sh; tests point that path at a fixture.
"""
from __future__ import annotations

import os
import sys
from pathlib import Path

if os.environ.get("ASCIIWAKE_INSTALLER_OFFSCREEN"):
    os.environ["QT_QPA_PLATFORM"] = "offscreen"

from PyQt6.QtCore import QProcess, Qt
from PyQt6.QtGui import QColor, QFont, QFontDatabase, QPalette
from PyQt6.QtWidgets import (
    QApplication, QFrame, QHBoxLayout, QLabel, QPushButton, QTextEdit,
    QVBoxLayout, QWidget,
)

from checks import EventTracker, LineBuffer, evaluate, installation_allowed, live_facts

PINK = "#fbe7ea"
CARD = "#fffafb"
INK = "#3d2730"
ACCENT = "#7a173a"
LINE = "#e7a3b4"


def repo_root() -> Path:
    env = os.environ.get("ASCIIWAKE_INSTALLER_ROOT")
    if env:
        return Path(env)
    return Path(__file__).resolve().parents[1]


def load_font(app: QApplication) -> str:
    font_file = repo_root() / "wallpaper/org.fj.asciiwake/contents/ui/fonts/KleeOne-Regular.ttf"
    if font_file.is_file():
        family = QFontDatabase.applicationFontFamilies(QFontDatabase.addApplicationFont(str(font_file)))
        if family:
            return family[0]
    return "Noto Sans"


class InstallerWindow(QWidget):
    def __init__(self, facts: dict | None = None, install_script: Path | None = None) -> None:
        super().__init__()
        self.setWindowTitle("ASCII Wake Installer")
        self.resize(920, 640)
        self.facts = facts if facts is not None else live_facts()
        self.install_script = install_script or (repo_root() / "install.sh")
        self.process: QProcess | None = None
        self.stage = "Waiting"
        self.events = EventTracker()
        self.out_lines = LineBuffer()
        self.err_lines = LineBuffer()
        self._build()
        self.apply_checks(evaluate(self.facts))

    def _build(self) -> None:
        self.setStyleSheet(
            f"QWidget {{ background: {PINK}; color: {INK}; }}"
            f"QFrame#card {{ background: {CARD}; border: 1px solid {LINE}; border-radius: 2px; }}"
            f"QPushButton {{ background: {CARD}; color: {INK}; border: 1px solid {LINE}; padding: 8px 16px; }}"
            f"QPushButton:disabled {{ color: #80656e; background: #f6e4e8; }}"
            f"QTextEdit {{ background: {CARD}; color: {INK}; border: 1px solid {LINE}; }}"
        )
        root = QHBoxLayout(self)
        root.setContentsMargins(0, 0, 0, 0)
        rail = QLabel("S\nA\nK\nU\nR\nA")
        rail.setAlignment(Qt.AlignmentFlag.AlignHCenter | Qt.AlignmentFlag.AlignVCenter)
        rail.setFixedWidth(42)
        rail.setStyleSheet(f"color: {ACCENT}; font-size: 11px; letter-spacing: 2px;")
        root.addWidget(rail)
        body = QVBoxLayout()
        body.setContentsMargins(28, 24, 28, 20)
        title = QLabel("ASCII WAKE")
        title.setStyleSheet(f"color: {ACCENT}; font-size: 28px; letter-spacing: 6px;")
        subtitle = QLabel("Installer")
        subtitle.setStyleSheet("font-size: 16px;")
        body.addWidget(title)
        body.addWidget(subtitle)
        self.card = QFrame()
        self.card.setObjectName("card")
        card_layout = QVBoxLayout(self.card)
        self.rows = QVBoxLayout()
        card_layout.addLayout(self.rows)
        body.addWidget(self.card)
        self.stage_label = QLabel("Waiting")
        self.stage_label.setStyleSheet(f"color: {ACCENT}; font-weight: 700;")
        body.addWidget(self.stage_label)
        self.log = QTextEdit()
        self.log.setReadOnly(True)
        self.log.setMinimumHeight(180)
        body.addWidget(self.log, 1)
        buttons = QHBoxLayout()
        self.install_button = QPushButton("Install")
        self.install_button.clicked.connect(self.start_install)
        self.retry_button = QPushButton("Check again")
        self.retry_button.clicked.connect(self.recheck)
        close = QPushButton("Close")
        close.clicked.connect(self.close)
        buttons.addWidget(self.install_button)
        buttons.addWidget(self.retry_button)
        buttons.addStretch(1)
        buttons.addWidget(close)
        body.addLayout(buttons)
        root.addLayout(body, 1)

    def apply_checks(self, rows) -> None:
        while self.rows.count():
            item = self.rows.takeAt(0)
            widget = item.widget()
            if widget is not None:
                widget.deleteLater()
        allowed = installation_allowed(rows)
        for row in rows:
            mark = "OK" if row.ok else ("BLOCKED" if row.blocking else "NOTE")
            color = "#2f6b45" if row.ok else ACCENT
            label = QLabel(f"{mark}  {row.title}\n{row.why}")
            label.setWordWrap(True)
            label.setStyleSheet(f"color: {color}; padding: 4px 0;")
            self.rows.addWidget(label)
        self.install_button.setEnabled(allowed and self.process is None)
        self.install_button.setText(
            "Reinstall / repair" if self.facts.get("installed") else "Install")
        if not allowed:
            self.stage = "Installation blocked"
            self.stage_label.setText(self.stage)
            self.log.append("Installation is disabled until every blocked requirement is fixed.")

    def recheck(self) -> None:
        if os.environ.get("ASCIIWAKE_CHECK_FACTS"):
            return
        self.facts = live_facts()
        self.apply_checks(evaluate(self.facts))

    def start_install(self) -> None:
        if not installation_allowed(evaluate(self.facts)):
            self.log.append("Refusing to start: a requirement is still blocked.")
            return
        script = self.install_script
        if not script.is_file():
            self.log.append(f"Installer script is missing: {script}")
            return
        self.install_button.setEnabled(False)
        self.stage_label.setText("Starting install.sh")
        self.process = QProcess(self)
        self.process.setProgram("/bin/bash")
        self.process.setArguments([str(script)])
        env = QProcessEnvironment_safe()
        self.process.setProcessEnvironment(env)
        self.process.readyReadStandardOutput.connect(self._read)
        self.process.readyReadStandardError.connect(self._read)
        self.process.finished.connect(self._finished)
        self.process.start()

    def _consume(self, raw: bytes, buffer: LineBuffer) -> None:
        for line in buffer.feed(raw.decode("utf-8", "replace")):
            self.events.apply(line)
            self.stage = self.events.stage
            self.stage_label.setText(self.stage[:180])
            self.log.append(line)

    def _read(self) -> None:
        if self.process is None:
            return
        self._consume(bytes(self.process.readAllStandardOutput()), self.out_lines)
        self._consume(bytes(self.process.readAllStandardError()), self.err_lines)

    def _finished(self, code: int, _status) -> None:
        self.process = None
        self.stage_label.setText(self.events.finish(code))
        if code != 0:
            self.install_button.setEnabled(installation_allowed(evaluate(self.facts)))


def QProcessEnvironment_safe():
    from PyQt6.QtCore import QProcessEnvironment
    env = QProcessEnvironment.systemEnvironment()
    env.insert("ASCIIWAKE_INSTALLER_UI", "1")
    return env


def main() -> int:
    app = QApplication(sys.argv)
    family = load_font(app)
    app.setFont(QFont(family, 11))
    palette = app.palette()
    palette.setColor(QPalette.ColorRole.Window, QColor(PINK))
    palette.setColor(QPalette.ColorRole.WindowText, QColor(INK))
    app.setPalette(palette)
    facts = None
    if os.environ.get("ASCIIWAKE_CHECK_FACTS"):
        import json
        facts = json.loads(os.environ["ASCIIWAKE_CHECK_FACTS"])
    script = os.environ.get("ASCIIWAKE_INSTALL_SH")
    window = InstallerWindow(facts, Path(script) if script else None)
    if os.environ.get("ASCIIWAKE_INSTALLER_OFFSCREEN"):
        window.show()
        app.processEvents()
        print("offscreen-ok", "allowed" if window.install_button.isEnabled() else "blocked")
        return 0
    window.show()
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())
