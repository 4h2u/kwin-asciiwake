#!/usr/bin/env python3
"""Sakura Editorial wizard installer.

Runs before the project virtualenv exists. It never writes Plasma config.
Only the Install/Reinstall button on the Packages page starts install.sh.
"""
from __future__ import annotations

import os
import shutil
import signal
import sys
import time
from datetime import datetime
from pathlib import Path

if os.environ.get("ASCIIWAKE_INSTALLER_OFFSCREEN"):
    os.environ["QT_QPA_PLATFORM"] = "offscreen"

from PyQt6.QtCore import QEasingCurve, QProcess, QPropertyAnimation, QTimer, QSize, Qt, QUrl, pyqtProperty
from PyQt6.QtGui import QColor, QDesktopServices, QFont, QFontDatabase, QIcon, QPainter, QPainterPath, QPalette, QPixmap
from PyQt6.QtWidgets import (
    QApplication, QDialog, QFrame, QHBoxLayout, QLabel, QProgressBar, QPushButton,
    QScrollArea, QStackedWidget, QTextEdit, QVBoxLayout, QWidget,
)

from checks import EventTracker, LineBuffer, evaluate, installation_allowed, live_facts

PINK = "#fbe7ea"
CARD = "#fffafb"
INK = "#3d2730"
ACCENT = "#7a173a"
LINE = "#e7a3b4"
MUTED = "#80656e"
STEPS = ("Welcome", "Requirements", "Packages", "Installing", "Finish")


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


class InstallLog:
    """Append-only user-local log; no environment or credential dumps."""
    def __init__(self) -> None:
        state = Path(os.environ.get("XDG_STATE_HOME", str(Path.home() / ".local/state")))
        self.directory = state / "asciiwake"
        self.path = self.directory / "installer.log"
        self.handle = None
        self.error = ""
        try:
            self.directory.mkdir(parents=True, exist_ok=True)
            os.chmod(self.directory, 0o700)
            flags = os.O_WRONLY | os.O_CREAT | os.O_APPEND
            if hasattr(os, "O_NOFOLLOW"):
                flags |= os.O_NOFOLLOW
            fd = os.open(self.path, flags, 0o600)
            os.fchmod(fd, 0o600)
            self.handle = os.fdopen(fd, "a", encoding="utf-8")
        except OSError as exc:
            self.error = str(exc)

    @staticmethod
    def stamp() -> str:
        return datetime.now().astimezone().isoformat(timespec="milliseconds")

    def write(self, stream: str, text: str) -> str:
        line = f"[{self.stamp()}] [{stream}] {text.rstrip()}"
        if self.handle is not None:
            try:
                self.handle.write(line + "\n")
                self.handle.flush()
            except OSError as exc:
                self.error = str(exc)
        return line

    def close(self) -> None:
        if self.handle is not None:
            self.handle.close()
            self.handle = None


class FillAnimation:
    """Shared 170 ms horizontal fill, matching the Sakura settings cards."""
    def init_fill(self) -> None:
        self._fill = 0.0
        self.fill_animation = QPropertyAnimation(self, b"fill", self)
        self.fill_animation.setDuration(170)
        self.fill_animation.setEasingCurve(QEasingCurve.Type.OutCubic)

    @pyqtProperty(float)
    def fill(self) -> float:
        return self._fill

    @fill.setter
    def fill(self, value: float) -> None:
        self._fill = value
        self.update()

    def animate_fill(self, target: float) -> None:
        self.fill_animation.stop()
        self.fill_animation.setStartValue(self._fill)
        self.fill_animation.setEndValue(target)
        self.fill_animation.start()


class AnimatedStep(QFrame, FillAnimation):
    def __init__(self, number: int, name: str) -> None:
        super().__init__()
        self.init_fill()
        self._fill_color = QColor(ACCENT)
        self.marker = QLabel(str(number))
        self.marker.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.marker.setFixedWidth(24)
        self.label = QLabel(name)
        self.label.setWordWrap(True)
        row = QHBoxLayout(self)
        row.setContentsMargins(10, 7, 8, 7)
        row.setSpacing(10)
        row.addWidget(self.marker)
        row.addWidget(self.label, 1)
        self._current = False
        self.fill_animation.valueChanged.connect(lambda _value: self._sync_text())

    def set_state(self, current: bool, completed: bool) -> None:
        self._current = current
        self._fill_color = QColor(ACCENT if current else LINE)
        self._sync_text()
        self.animate_fill(1.0 if current or completed else 0.0)

    def _sync_text(self) -> None:
        text_color = "white" if self._current and self._fill > 0.40 else INK
        self.label.setStyleSheet(f"color: {text_color}; font-weight: {'700' if self._current else '400'};")
        self.marker.setStyleSheet(f"color: {text_color};")

    def paintEvent(self, event) -> None:
        super().paintEvent(event)
        if self._fill > 0.0:
            painter = QPainter(self)
            painter.fillRect(0, 0, int(self.width() * self._fill), self.height(), self._fill_color)


class AnimatedButton(QPushButton, FillAnimation):
    def __init__(self, text: str, primary: bool = False, borderless: bool = False) -> None:
        super().__init__(text)
        self.init_fill()
        self.primary = primary
        self.borderless = borderless
        self._hover = False
        self.setCursor(Qt.CursorShape.PointingHandCursor)

    def enterEvent(self, event) -> None:
        if self.isEnabled():
            self._hover = True
            self.animate_fill(1.0)
        super().enterEvent(event)

    def leaveEvent(self, event) -> None:
        self._hover = False
        self.animate_fill(0.0)
        super().leaveEvent(event)

    def mousePressEvent(self, event) -> None:
        if self.isEnabled():
            self.animate_fill(1.0)
        super().mousePressEvent(event)

    def paintEvent(self, event) -> None:
        painter = QPainter(self)
        disabled = not self.isEnabled()
        base = "#d7aab8" if disabled and self.primary else ("#f6e4e8" if disabled else (ACCENT if self.primary else CARD))
        painter.fillRect(self.rect(), QColor(base))
        if self._fill > 0.0 and not disabled:
            painter.fillRect(0, 0, int(self.width() * self._fill), self.height(), QColor("#a54a69" if self.primary else ACCENT))
        if not self.borderless:
            painter.setPen(QColor(LINE))
            painter.drawRect(self.rect().adjusted(0, 0, -1, -1))
        text_color = "#fff7f9" if self.primary or (self._fill > 0.40 and not disabled) else (MUTED if disabled else INK)
        if self.borderless:
            # Center the actual glyph ink, not the font line box.
            path = QPainterPath()
            path.addText(0, 0, self.font(), self.text())
            bounds = path.boundingRect()
            painter.save()
            painter.translate(
                (self.width() - bounds.width()) / 2 - bounds.x(),
                (self.height() - bounds.height()) / 2 - bounds.y())
            painter.fillPath(path, QColor(text_color))
            painter.restore()
        else:
            painter.setPen(QColor(text_color))
            painter.drawText(self.rect(), Qt.AlignmentFlag.AlignCenter, self.text())


class TitleBar(QFrame):
    """Sakura title bar: draggable, with the cat mark and a custom close button."""

    def __init__(self, window: "InstallerWindow") -> None:
        super().__init__(window)
        self.setObjectName("titlebar")
        self.setFixedHeight(82)
        row = QHBoxLayout(self)
        row.setContentsMargins(20, 8, 12, 8)
        row.setSpacing(12)
        cat_path = repo_root() / "wallpaper/org.fj.asciiwake/contents/ui/sakura-cat.webp"
        if not cat_path.is_file():
            cat_path = repo_root() / "wallpaper/asciiwake-settings-icon.png"
        cat = QLabel()
        pixmap = QPixmap(str(cat_path))
        if not pixmap.isNull():
            cat.setPixmap(pixmap.scaled(
                58, 58, Qt.AspectRatioMode.KeepAspectRatio,
                Qt.TransformationMode.SmoothTransformation))
        row.addWidget(cat)
        row.addStretch(1)
        titles = QVBoxLayout()
        titles.setSpacing(1)
        title = QLabel("ASCII WAKE")
        title.setAlignment(Qt.AlignmentFlag.AlignCenter)
        title.setStyleSheet(f"color: {ACCENT}; font-size: 20px; font-weight: 700; letter-spacing: 5px;")
        subtitle = QLabel("Sakura Editorial · user-local installer")
        subtitle.setAlignment(Qt.AlignmentFlag.AlignCenter)
        subtitle.setStyleSheet(f"color: {MUTED}; font-size: 11px; letter-spacing: 1px;")
        titles.addWidget(title)
        titles.addWidget(subtitle)
        row.addLayout(titles)
        row.addStretch(1)
        close = AnimatedButton("×", borderless=True)
        close.setObjectName("windowCloseButton")
        close.setFixedSize(48, 48)
        close_font = close.font()
        close_font.setPointSize(26)
        close.setFont(close_font)
        close.clicked.connect(window.close)
        row.addWidget(close, 0, Qt.AlignmentFlag.AlignTop)

    def mousePressEvent(self, event) -> None:
        if event.button() == Qt.MouseButton.LeftButton:
            handle = self.window().windowHandle()
            if handle is not None:
                handle.startSystemMove()
        super().mousePressEvent(event)


class ResizeHandle(QWidget):
    """Transparent edge/corner handle with manual resize and proper cursor."""

    def __init__(self, window: "InstallerWindow", edges, draw_grip: bool = False) -> None:
        super().__init__(window)
        self._edges = edges
        self._draw_grip = draw_grip
        horizontal = bool(edges & (Qt.Edge.LeftEdge | Qt.Edge.RightEdge))
        vertical = bool(edges & (Qt.Edge.TopEdge | Qt.Edge.BottomEdge))
        if horizontal and vertical:
            diagonal = bool(
                (edges & Qt.Edge.LeftEdge and edges & Qt.Edge.TopEdge)
                or (edges & Qt.Edge.RightEdge and edges & Qt.Edge.BottomEdge))
            self.setCursor(Qt.CursorShape.SizeFDiagCursor if diagonal
                           else Qt.CursorShape.SizeBDiagCursor)
        elif horizontal:
            self.setCursor(Qt.CursorShape.SizeHorCursor)
        else:
            self.setCursor(Qt.CursorShape.SizeVerCursor)
        self.setToolTip("Resize window")
        self.setStyleSheet("background: transparent;")
        self._drag_start = None
        self._size_start = None
        self._pos_start = None

    def mousePressEvent(self, event) -> None:
        if event.button() == Qt.MouseButton.LeftButton:
            self._drag_start = event.globalPosition().toPoint()
            self._size_start = self.window().size()
            self._pos_start = self.window().pos()
            self.grabMouse()
            event.accept()
            return
        super().mousePressEvent(event)

    def mouseMoveEvent(self, event) -> None:
        if self._drag_start is not None and event.buttons() & Qt.MouseButton.LeftButton:
            delta = event.globalPosition().toPoint() - self._drag_start
            minimum = self.window().minimumSize()
            x, y = self._pos_start.x(), self._pos_start.y()
            width, height = self._size_start.width(), self._size_start.height()
            if self._edges & Qt.Edge.RightEdge:
                width += delta.x()
            if self._edges & Qt.Edge.LeftEdge:
                width -= delta.x()
                x += delta.x()
            if self._edges & Qt.Edge.BottomEdge:
                height += delta.y()
            if self._edges & Qt.Edge.TopEdge:
                height -= delta.y()
                y += delta.y()
            if width < minimum.width():
                if self._edges & Qt.Edge.LeftEdge:
                    x = self._pos_start.x() + self._size_start.width() - minimum.width()
                width = minimum.width()
            if height < minimum.height():
                if self._edges & Qt.Edge.TopEdge:
                    y = self._pos_start.y() + self._size_start.height() - minimum.height()
                height = minimum.height()
            self.window().setGeometry(x, y, width, height)
            event.accept()
            return
        super().mouseMoveEvent(event)

    def mouseReleaseEvent(self, event) -> None:
        self._drag_start = None
        self._size_start = None
        self._pos_start = None
        self.releaseMouse()
        event.accept()
        super().mouseReleaseEvent(event)

    def paintEvent(self, event) -> None:
        if not self._draw_grip:
            return
        painter = QPainter(self)
        painter.setRenderHint(QPainter.RenderHint.Antialiasing)
        painter.setPen(QColor(ACCENT))
        for offset in (5, 10, 15):
            painter.drawLine(
                self.width() - offset, self.height() - 2,
                self.width() - 2, self.height() - offset)


class InstallerWindow(QWidget):
    def __init__(self, facts: dict | None = None, install_script: Path | None = None) -> None:
        super().__init__()
        self.setWindowTitle("ASCII Wake Installer")
        self.setWindowFlags(Qt.WindowType.FramelessWindowHint | Qt.WindowType.Window)
        icon_path = repo_root() / "wallpaper/asciiwake-settings-icon.png"
        if icon_path.is_file():
            self.setWindowIcon(QIcon(str(icon_path)))
        self.setMinimumSize(820, 620)
        self.resize(1040, 760)
        self.facts = facts if facts is not None else live_facts()
        self.install_script = install_script or (repo_root() / "install.sh")
        self.process: QProcess | None = None
        self.stage = "Waiting"
        self.events = EventTracker()
        self.out_lines = LineBuffer()
        self.err_lines = LineBuffer()
        self.checks = []
        self.allowed = False
        self.install_failed = False
        self.install_started: float | None = None
        self.progress_value = 0
        self._cancelled = False
        self.logger = InstallLog()
        self.log_dialog = None
        self.logger.write(
            "app",
            f"Installer started; source={repo_root()}; "
            f"Plasma={self.facts.get('plasma') or 'unknown'}; "
            f"KWin={self.facts.get('kwin') or 'unknown'}")
        self._build()
        self.apply_checks(evaluate(self.facts))
        self.show_page(0)

    def _build(self) -> None:
        self.setStyleSheet(
            f"QWidget {{ background: {CARD}; color: {INK}; }}"
            "QLabel { background: transparent; }"
            f"QFrame#titlebar {{ background: {CARD}; border-bottom: 1px solid {LINE}; }}"
            f"QFrame#rail {{ background: {PINK}; }}"
            f"QFrame#hero {{ background: {PINK}; border: 1px solid {LINE}; border-radius: 3px; }}"
            f"QFrame#check {{ background: {CARD}; border-bottom: 1px solid {PINK}; }}"
            f"QPushButton {{ background: {CARD}; color: {INK}; border: 1px solid {LINE}; padding: 9px 18px; }}"
            f"QPushButton:hover {{ border-color: {ACCENT}; }}"
            f"QPushButton:disabled {{ color: {MUTED}; background: #f6e4e8; }}"
            f"QPushButton#primary {{ background: {ACCENT}; color: white; border-color: {ACCENT}; font-weight: 700; }}"
            f"QPushButton#primary:disabled {{ background: #d7aab8; color: #fff7f9; }}"
            "QPushButton#link { border: none; padding: 5px 0; text-align: left; color: "
            f"{ACCENT}; background: transparent; }}"
            f"QTextEdit {{ background: {CARD}; color: {INK}; border: 1px solid {LINE}; }}"
            f"QScrollArea {{ border: none; background: {CARD}; }}"
            "QScrollBar:vertical { background: #f7e4e9; width: 10px; margin: 0; border: none; border-radius: 5px; }"
            "QScrollBar::handle:vertical { background: #d4a2b1; min-height: 30px; border-radius: 5px; }"
            "QScrollBar::handle:vertical:hover { background: #7a173a; }"
            "QScrollBar::add-line:vertical, QScrollBar::sub-line:vertical { height: 0; }"
            "QScrollBar::add-page:vertical, QScrollBar::sub-page:vertical { background: none; }"
            "QScrollBar:horizontal { background: #f7e4e9; height: 10px; margin: 0; border: none; border-radius: 5px; }"
            "QScrollBar::handle:horizontal { background: #d4a2b1; min-width: 30px; border-radius: 5px; }"
            "QScrollBar::handle:horizontal:hover { background: #7a173a; }"
            "QScrollBar::add-line:horizontal, QScrollBar::sub-line:horizontal { width: 0; }"
            "QScrollBar::add-page:horizontal, QScrollBar::sub-page:horizontal { background: none; }"
        )
        outer = QVBoxLayout(self)
        outer.setContentsMargins(0, 0, 0, 0)
        outer.setSpacing(0)
        self.titlebar = TitleBar(self)
        outer.addWidget(self.titlebar)
        content = QHBoxLayout()
        content.setContentsMargins(0, 0, 0, 0)
        content.setSpacing(0)

        self.rail = QFrame()
        self.rail.setObjectName("rail")
        self.rail.setFixedWidth(238)
        rail_layout = QVBoxLayout(self.rail)
        rail_layout.setContentsMargins(26, 24, 22, 24)
        rail_layout.setSpacing(13)
        self.step_frames = []
        self.step_markers = []
        self.step_labels = []
        for index, name in enumerate(STEPS):
            frame = AnimatedStep(index + 1, name)
            marker = frame.marker
            label = frame.label
            rail_layout.addWidget(frame)
            self.step_frames.append(frame)
            self.step_markers.append(marker)
            self.step_labels.append(label)
        rail_layout.addStretch(1)
        content.addWidget(self.rail)

        body = QVBoxLayout()
        body.setContentsMargins(30, 24, 30, 22)
        body.setSpacing(13)
        icon_path = repo_root() / "wallpaper/asciiwake-settings-icon.png"

        hero = QFrame()
        hero.setObjectName("hero")
        hero_layout = QHBoxLayout(hero)
        hero_layout.setContentsMargins(22, 13, 22, 13)
        hero_text = QLabel("A desktop with a pulse.\nGlyphs, colour and music — safely installed in your home.")
        hero_text.setStyleSheet(f"color: {ACCENT}; font-size: 15px;")
        hero_text.setWordWrap(True)
        hero_layout.addWidget(hero_text, 1)
        if icon_path.is_file():
            hero_icon = QLabel()
            hero_icon.setPixmap(QPixmap(str(icon_path)).scaled(
                82, 82, Qt.AspectRatioMode.KeepAspectRatio,
                Qt.TransformationMode.SmoothTransformation))
            hero_layout.addWidget(hero_icon)
        body.addWidget(hero)

        self.pages = QStackedWidget()
        self.pages.setObjectName("wizardPages")
        body.addWidget(self.pages, 1)
        self._welcome_page()
        self._requirements_page()
        self._packages_page()
        self._installing_page()
        self._finish_page()

        navigation = QHBoxLayout()
        navigation.setSpacing(10)
        self.back_button = AnimatedButton("Back")
        self.back_button.clicked.connect(self.go_back)
        self.next_button = AnimatedButton("Continue", primary=True)
        self.next_button.clicked.connect(self.go_next)
        self.install_button = AnimatedButton("Install", primary=True)
        self.install_button.clicked.connect(self.start_install)
        self.retry_button = AnimatedButton("Retry")
        self.retry_button.clicked.connect(self.retry_install)
        self.logout_button = AnimatedButton("Log out now", primary=True)
        self.logout_button.clicked.connect(self.request_logout)
        self.logout_button.setToolTip(
            "Opens the normal KDE logout dialog. Save your work before confirming.")
        self.close_button = AnimatedButton("Close")
        self.close_button.clicked.connect(self.close)
        navigation.addWidget(self.back_button)
        navigation.addStretch(1)
        navigation.addWidget(self.retry_button)
        navigation.addWidget(self.next_button)
        navigation.addWidget(self.install_button)
        navigation.addWidget(self.logout_button)
        navigation.addWidget(self.close_button)
        body.addLayout(navigation)
        log_actions = QHBoxLayout()
        self.log_path_label = QLabel()
        self.log_path_label.setWordWrap(True)
        self.log_path_label.setStyleSheet(f"color: {MUTED};")
        log_actions.addWidget(self.log_path_label, 1)
        self.view_log_button = AnimatedButton("View log")
        self.view_log_button.clicked.connect(self.view_log)
        log_actions.addWidget(self.view_log_button)
        body.addLayout(log_actions)
        self.progress_label = QLabel()
        self.progress_label.setWordWrap(True)
        self.progress_label.setStyleSheet(f"color: {MUTED};")
        self.progress_bar = QProgressBar()
        self.progress_bar.setRange(0, 100)
        self.progress_bar.setValue(0)
        self.progress_bar.setTextVisible(False)
        self.progress_bar.setFixedHeight(16)
        self.progress_bar.setStyleSheet(
            f"QProgressBar {{ background: {PINK}; border: 1px solid {LINE}; border-radius: 2px; }}"
            f"QProgressBar::chunk {{ background: {ACCENT}; }}")
        body.addWidget(self.progress_label)
        body.addWidget(self.progress_bar)
        self._build_resize_handles()
        self.eta_timer = QTimer(self)
        self.eta_timer.setInterval(500)
        self.eta_timer.timeout.connect(self.update_progress)
        content.addLayout(body, 1)
        outer.addLayout(content, 1)
        self.update_log_path()

    def _build_resize_handles(self) -> None:
        self.resize_handles = []
        specs = (
            ("left", Qt.Edge.LeftEdge, False),
            ("right", Qt.Edge.RightEdge, False),
            ("top", Qt.Edge.TopEdge, False),
            ("bottom", Qt.Edge.BottomEdge, False),
            ("top-left", Qt.Edge.TopEdge | Qt.Edge.LeftEdge, False),
            ("top-right", Qt.Edge.TopEdge | Qt.Edge.RightEdge, False),
            ("bottom-left", Qt.Edge.BottomEdge | Qt.Edge.LeftEdge, False),
            ("bottom-right", Qt.Edge.BottomEdge | Qt.Edge.RightEdge, True),
        )
        for name, edges, grip in specs:
            handle = ResizeHandle(self, edges, draw_grip=grip)
            handle.setObjectName(f"resize-{name}")
            self.resize_handles.append((name, handle))
            handle.raise_()
        self.resize_grip = dict(self.resize_handles)["bottom-right"]
        self._position_resize_handles()

    def _position_resize_handles(self) -> None:
        handles = getattr(self, "resize_handles", None)
        if not handles:
            return
        width, height = self.width(), self.height()
        thickness, corner, grip = 7, 12, 28
        geometry = {
            "left": (0, corner, thickness, max(1, height - 2 * corner)),
            "right": (width - thickness, corner, thickness, max(1, height - 2 * corner)),
            "top": (corner, 0, max(1, width - 2 * corner), thickness),
            "bottom": (corner, height - thickness, max(1, width - 2 * corner), thickness),
            "top-left": (0, 0, corner, corner),
            "top-right": (width - corner, 0, corner, corner),
            "bottom-left": (0, height - corner, corner, corner),
            "bottom-right": (width - grip, height - grip, grip, grip),
        }
        for name, handle in handles:
            x, y, w, h = geometry[name]
            handle.setGeometry(x, y, max(1, w), max(1, h))
            handle.raise_()

    def resizeEvent(self, event) -> None:
        super().resizeEvent(event)
        self._position_resize_handles()

    def _page(self, title: str, description: str) -> tuple[QWidget, QVBoxLayout]:
        page = QWidget()
        layout = QVBoxLayout(page)
        layout.setContentsMargins(2, 5, 2, 2)
        layout.setSpacing(10)
        heading = QLabel(title)
        heading.setStyleSheet("font-size: 24px; font-weight: 700;")
        heading.setWordWrap(True)
        layout.addWidget(heading)
        text = QLabel(description)
        text.setWordWrap(True)
        text.setStyleSheet(f"color: {MUTED};")
        layout.addWidget(text)
        self.pages.addWidget(page)
        return page, layout

    def _welcome_page(self) -> None:
        installed = bool(self.facts.get("installed"))
        description = (
            "An existing installation was found. Reinstall / repair keeps your current settings."
            if installed else
            "Welcome. This wizard checks your system, explains any missing packages and only then lets you install."
        )
        _, layout = self._page("Welcome to ASCII Wake", description)
        note = QLabel(
            "The project stays under ~/.local. Nothing changes until you choose Install on the Packages page. "
            "KWin is not restarted automatically."
        )
        note.setWordWrap(True)
        note.setStyleSheet(f"color: {ACCENT}; padding: 18px 0;")
        layout.addWidget(note)
        layout.addStretch(1)

    def _requirements_page(self) -> None:
        _, layout = self._page(
            "Requirements",
            "Read-only checks for KDE Plasma, KWin, privileges, Python, network, packages and an existing installation. "
            "Blocked items explain what must be fixed before installation.",
        )
        scroll = QScrollArea()
        scroll.setWidgetResizable(True)
        holder = QWidget()
        self.rows = QVBoxLayout(holder)
        self.rows.setContentsMargins(0, 0, 0, 0)
        self.rows.setSpacing(0)
        scroll.setWidget(holder)
        layout.addWidget(scroll, 1)
        self.recheck_button = QPushButton("Check again")
        self.recheck_button.clicked.connect(self.recheck)
        layout.addWidget(self.recheck_button, 0, Qt.AlignmentFlag.AlignLeft)

    def _packages_page(self) -> None:
        _, layout = self._page(
            "Packages",
            "Missing system packages are installed by the trusted system package manager. "
            "Project files still remain in your home directory.",
        )
        self.package_note = QLabel()
        self.package_note.setWordWrap(True)
        self.package_note.setStyleSheet(f"color: {ACCENT};")
        layout.addWidget(self.package_note)
        self.package_list = QTextEdit()
        self.package_list.setReadOnly(True)
        self.package_list.setPlaceholderText("No missing packages.")
        layout.addWidget(self.package_list, 1)
        safety = QLabel(
            "Install starts install.sh as your user. Only the package manager may elevate for system packages. "
            "No project artifacts are installed to /usr."
        )
        safety.setWordWrap(True)
        layout.addWidget(safety)

    def _installing_page(self) -> None:
        _, layout = self._page(
            "Installing",
            "The current stage, package list and package-manager output appear here. "
            "If something fails, the exit code and stage remain visible and you can retry.",
        )
        self.stage_label = QLabel("Waiting")
        self.stage_label.setWordWrap(True)
        self.stage_label.setStyleSheet(f"color: {ACCENT}; font-weight: 700;")
        layout.addWidget(self.stage_label)
        self.install_packages = QLabel()
        self.install_packages.setWordWrap(True)
        layout.addWidget(self.install_packages)
        self.log = QTextEdit()
        self.log.setReadOnly(True)
        layout.addWidget(self.log, 1)

    def _finish_page(self) -> None:
        _, layout = self._page(
            "Finished",
            "ASCII Wake was installed without restarting KWin. Log out and back in to load the patched compositor.",
        )
        done = QLabel("Your settings are preserved. You can close this wizard.")
        done.setStyleSheet(f"color: {ACCENT}; font-size: 16px;")
        done.setWordWrap(True)
        layout.addWidget(done)
        self.logout_note = QLabel(
            "Why log out? The installer does not restart KWin itself, because restarting the "
            "Wayland compositor would close your open applications. The patched libkwin is "
            "only loaded when KWin starts a new session. Save your work, then use "
            "\"Log out now\"; the normal KDE logout dialog lets you review open windows "
            "before confirming."
        )
        self.logout_note.setWordWrap(True)
        self.logout_note.setStyleSheet(f"color: {MUTED};")
        layout.addWidget(self.logout_note)
        layout.addStretch(1)

    def show_page(self, index: int) -> None:
        index = max(0, min(len(STEPS) - 1, index))
        self.pages.setCurrentIndex(index)
        for i, frame in enumerate(self.step_frames):
            current = i == index
            completed = i < index
            frame.set_state(current, completed)
        running = self.process is not None
        self.back_button.setVisible(index in (1, 2) and not running)
        self.back_button.setEnabled(not running)
        self.next_button.setVisible(index < 2)
        self.next_button.setEnabled(not running)
        self.install_button.setVisible(index == 2 and not running)
        self.install_button.setEnabled(self.allowed and not running)
        self.retry_button.setVisible(index == 3 and not running and self.install_failed)
        self.logout_button.setVisible(index == 4 and not running)
        self.close_button.setVisible(index == 4 or (index == 3 and not running))
        self.close_button.setText("Finish" if index == 4 else "Cancel")
        if index == 2:
            self.install_button.setText(
                "Reinstall / repair" if self.facts.get("installed") else "Install")
        self.update_progress()

    def logout_prompt_command(self) -> list[str] | None:
        for name in ("qdbus6", "qdbus"):
            binary = shutil.which(name)
            if binary:
                return [binary, "org.kde.LogoutPrompt", "/LogoutPrompt", "promptLogout"]
        return None

    def request_logout(self) -> None:
        command = self.logout_prompt_command()
        started = False
        if command:
            try:
                started, _pid = QProcess.startDetached(command[0], command[1:])
            except (OSError, RuntimeError):
                started = False
        if started:
            self.record("logout", "Opened the KDE logout prompt")
            self.stage_label.setText("KDE logout prompt opened. Save your open work and log out to load the patched KWin.")
        else:
            self.record("logout", "Could not open the KDE logout prompt")
            self.stage_label.setText(
                "Could not open the KDE logout prompt. Use the Application Launcher → Log Out instead.")

    def go_next(self) -> None:
        current = self.pages.currentIndex()
        if current < 2 and self.process is None:
            self.show_page(current + 1)

    def go_back(self) -> None:
        current = self.pages.currentIndex()
        if current in (1, 2) and self.process is None:
            self.show_page(current - 1)

    def update_log_path(self) -> None:
        if self.logger.error:
            self.log_path_label.setText(f"Logging unavailable: {self.logger.error}")
        else:
            self.log_path_label.setText(f"Log: {self.logger.path}")

    def record(self, stream: str, text: str) -> None:
        line = self.logger.write(stream, text)
        self.log.append(line)
        self.update_log_path()

    def view_log(self) -> None:
        dialog = QDialog(self)
        dialog.setWindowTitle("ASCII Wake installer log")
        dialog.setStyleSheet(self.styleSheet())
        dialog.resize(850, 560)
        layout = QVBoxLayout(dialog)
        path = QLabel(str(self.logger.path))
        path.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)
        path.setWordWrap(True)
        layout.addWidget(path)
        text = QTextEdit()
        text.setReadOnly(True)
        try:
            text.setPlainText(self.logger.path.read_text(encoding="utf-8"))
        except OSError as exc:
            text.setPlainText(f"Log is not readable: {exc}")
        layout.addWidget(text, 1)
        buttons = QHBoxLayout()
        copy = AnimatedButton("Copy full log")
        copy.clicked.connect(lambda: QApplication.clipboard().setText(text.toPlainText()))
        open_button = AnimatedButton("Open log file")
        open_button.clicked.connect(
            lambda: QDesktopServices.openUrl(QUrl.fromLocalFile(str(self.logger.path))))
        close = AnimatedButton("Close")
        close.clicked.connect(dialog.close)
        buttons.addWidget(copy)
        buttons.addWidget(open_button)
        buttons.addStretch(1)
        buttons.addWidget(close)
        layout.addLayout(buttons)
        self.log_dialog = dialog
        dialog.show()

    def closeEvent(self, event) -> None:
        if self.process is not None:
            self._cancelled = True
            pid = self.process.processId()
            self.record("exit", "Cancelled by user; stopping the installer process group")
            try:
                if Path("/usr/bin/setsid").is_file() and pid > 0:
                    os.killpg(pid, signal.SIGTERM)
                else:
                    self.process.terminate()
            except (OSError, ProcessLookupError):
                pass
            if not self.process.waitForFinished(1200):
                try:
                    if Path("/usr/bin/setsid").is_file() and pid > 0:
                        os.killpg(pid, signal.SIGKILL)
                    else:
                        self.process.kill()
                except (OSError, ProcessLookupError):
                    pass
                self.process.waitForFinished(1200)
            self._read()
            self._flush_pending()
            self.process = None
            self.eta_timer.stop()
        self.logger.close()
        super().closeEvent(event)

    def stage_progress(self) -> int:
        """Approximate stage weights; no download-byte claims."""
        text = (self.events.stage or self.stage).lower()
        if "finish" in text or "done" in text:
            return 100
        if "effect" in text or "outline" in text:
            return 85
        if "kwin" in text or "build" in text:
            return 60
        if "python" in text or "venv" in text:
            return 35
        if "package" in text or "pacman" in text:
            return 20
        return 5 if self.process is not None else self.progress_value

    def update_progress(self) -> None:
        page = self.pages.currentIndex()
        if page == 4:
            self.progress_value = 100
            self.progress_label.setText("Finished · 100% · no remaining time")
        elif self.install_failed:
            self.progress_label.setText(
                f"{self.stage_label.text()} · {self.progress_value}% · retry available")
        elif self.process is not None:
            self.progress_value = max(self.progress_value, self.stage_progress())
            elapsed = max(0.0, time.monotonic() - (self.install_started or time.monotonic()))
            if self.progress_value <= 5:
                eta = "Estimating…"
            else:
                remaining = max(0.0, elapsed * (100.0 / self.progress_value - 1.0))
                if remaining < 60:
                    eta = f"about {max(1, round(remaining))} sec remaining"
                else:
                    eta = f"about {max(1, round(remaining / 60))} min remaining"
            action = self.events.packages_label() if self.events.packages else self.events.stage
            self.progress_label.setText(f"{action} · {self.progress_value}% · {eta}")
        else:
            self.progress_value = 0
            if not self.allowed and page == 1:
                text = "Blocked — fix the listed requirements · 0% · no installation running"
            elif page == 2:
                text = "Ready to install · 0% · no installation running"
            else:
                text = "Ready — review the requirements · 0% · no installation running"
            self.progress_label.setText(text)
        self.progress_bar.setValue(self.progress_value)

    def apply_checks(self, rows) -> None:
        while self.rows.count():
            item = self.rows.takeAt(0)
            widget = item.widget()
            if widget is not None:
                widget.deleteLater()
        self.checks = rows
        self.allowed = installation_allowed(rows)
        self.logger.write("requirements", "Installation allowed" if self.allowed else "Installation blocked")
        for row in rows:
            if not row.ok:
                self.logger.write("blocked" if row.blocking else "note", f"{row.title}: {row.why}")
        for row in rows:
            mark = "OK" if row.ok else ("BLOCKED" if row.blocking else "NOTE")
            color = "#2f6b45" if row.ok else (ACCENT if row.blocking else MUTED)
            label = QLabel(f"{mark}  {row.title}\n{row.why}")
            label.setWordWrap(True)
            label.setStyleSheet(f"color: {color}; padding: 9px 2px;")
            self.rows.addWidget(label)
        missing = list(self.facts.get("missing_packages") or [])
        if missing:
            self.package_note.setText(
                "These packages will be installed before the user-local build. They provide the compiler, "
                "KWin build headers, Qt WebSockets/tools, image conversion, Cava and native PipeWire capture.")
            self.package_list.setPlainText("\n".join(missing))
        else:
            self.package_note.setText("All required packages are already installed; no package installation is needed.")
            self.package_list.setPlainText("No missing packages.")
        self.install_button.setText(
            "Reinstall / repair" if self.facts.get("installed") else "Install")
        self.install_button.setEnabled(self.allowed and self.process is None)
        if self.pages.currentIndex() >= 0:
            self.show_page(self.pages.currentIndex())

    def recheck(self) -> None:
        if os.environ.get("ASCIIWAKE_CHECK_FACTS"):
            return
        self.facts = live_facts()
        self.apply_checks(evaluate(self.facts))

    def retry_install(self) -> None:
        if self.process is not None:
            return
        self.recheck()
        self.start_install()

    def start_install(self) -> None:
        if not installation_allowed(evaluate(self.facts)):
            self.record("blocked", "Refusing to start: a requirement is still blocked.")
            self.show_page(1)
            return
        script = self.install_script
        if not script.is_file() or not os.access(script, os.R_OK):
            self.install_failed = True
            self.stage_label.setText(
                f"Cannot start: installer script is missing or unreadable: {script}. "
                "Restore the checkout/package and its read permissions, then retry.")
            self.record("error", self.stage_label.text())
            self.show_page(3)
            return
        self.allowed = True
        self.install_failed = False
        self.install_started = time.monotonic()
        self.progress_value = 2
        self.stage = "Starting install.sh"
        self.stage_label.setText(self.stage)
        self.record("process", f"Starting /bin/bash {script}")
        self.install_packages.setText(
            "Packages: " + ", ".join(list(self.facts.get("missing_packages") or []))
            if self.facts.get("missing_packages") else "No missing packages.")
        self.process = QProcess(self)
        if Path("/usr/bin/setsid").is_file():
            # Own process group: close can stop pacman/ninja children too.
            self.process.setProgram("/usr/bin/setsid")
            self.process.setArguments(["/bin/bash", str(script)])
        else:
            self.process.setProgram("/bin/bash")
            self.process.setArguments([str(script)])
        self.process.setProcessEnvironment(QProcessEnvironment_safe())
        self.process.readyReadStandardOutput.connect(self._read)
        self.process.readyReadStandardError.connect(self._read)
        self.process.finished.connect(self._finished)
        self.process.errorOccurred.connect(self._process_error)
        self.show_page(3)
        self.eta_timer.start()
        self.process.start()

    def _consume(self, raw: bytes, buffer: LineBuffer, stream: str) -> None:
        for line in buffer.feed(raw.decode("utf-8", "replace")):
            if stream == "stderr":
                self.events.last_error = line
            self.events.apply(line)
            self.stage = self.events.stage
            self.stage_label.setText(self.stage[:180])
            self.record(stream, line)
            if self.events.packages:
                self.install_packages.setText(self.events.packages_label())
            self.update_progress()

    def _read(self) -> None:
        if self.process is None:
            return
        self._consume(bytes(self.process.readAllStandardOutput()), self.out_lines, "stdout")
        self._consume(bytes(self.process.readAllStandardError()), self.err_lines, "stderr")

    def _flush_pending(self) -> None:
        for buffer, stream in ((self.out_lines, "stdout"), (self.err_lines, "stderr")):
            pending = buffer.finish()
            if pending:
                self._consume((pending + "\n").encode(), buffer, stream)

    def _process_error(self, error) -> None:
        self.record("process", f"Process error: {error}")
        self.install_failed = True
        self.process = None
        self.eta_timer.stop()
        self.stage_label.setText(
            "Could not start install.sh. Check that /bin/bash and the selected installer are available, then retry.")
        self.show_page(3)

    def _finished(self, code: int, _status) -> None:
        self._flush_pending()
        self.process = None
        self.eta_timer.stop()
        message = ("Cancelled by user; installer process group stopped."
                   if self._cancelled else self.events.finish(code))
        if code != 0:
            message += " Check the log for the failing command, package-manager output and free disk space; fix that error, then retry."
        self.logger.write("exit", message)
        self.stage_label.setText(message)
        if code == 0 and self.events.done:
            self.install_failed = False
            self.events.failed = ""
            self.show_page(4)
        else:
            self.install_failed = True
            self.install_button.setEnabled(installation_allowed(evaluate(self.facts)))
            self.show_page(3)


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
