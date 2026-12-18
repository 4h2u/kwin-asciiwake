#!/usr/bin/env python3
"""Standalone ASCII Wake settings window with a Plasma/bridge backend."""
from __future__ import annotations

import asyncio
import json
import os
import subprocess
import sys
from pathlib import Path

from PyQt6.QtCore import QObject, pyqtSignal, pyqtSlot, QUrl, QSize
from PyQt6.QtCore import pyqtProperty
from PyQt6.QtGui import QGuiApplication, QFont, QFontDatabase
from PyQt6.QtQuick import QQuickView

HOME = Path.home()
APPLET = Path(os.environ.get("AW_TEST_CONFIG", HOME / ".config/plasma-org.kde.plasma.desktop-appletsrc"))
TEST_SAVE = Path(os.environ.get("AW_TEST_SAVE", "")) if os.environ.get("AW_TEST_SAVE") else None
UI_CONFIG = Path(os.environ.get("AW_TEST_UI_CONFIG", "/tmp/asciiwake-settings-ui-test.json"
                                  if os.environ.get("AW_TEST_CONFIG") else
                                  str(HOME / ".config/asciiwake-settings.json")))
DEFAULTS = {
    "Image": "", "VideoEnabled": False, "VideoLoop": "", "VideoGlyphIndex": "",
    "VideoLineKey": "", "VideoLineSource": "", "Columns": 300, "Rows": 0,
    "Radius": 24, "PollMs": 16, "Smooth": 0, "Fit": 0, "AspectScale": 100,
    "Conversion": 0, "PartialStyle": 0, "PartialRects": 18, "PartialReal": 50,
    "PartialNonce": 0, "Style": 0, "GlyphSet": 0, "RandomGlyphs": False,
    "EdgeThreshold": 3, "EdgeColors": 8, "LineBackground": "#ffffff", "LineEdge": "#000000",
    "Contrast": 0, "Hue": 0, "Saturation": 0, "Brightness": 0,
    "ImageTint": False, "ImageTintHue": 200, "EffectHue": -1,
    "ClickBurst": True, "Mouse": 7, "BatteryRate": 50,
}


def read_config(path: Path = APPLET) -> dict:
    """Read all ASCII Wake groups; the first desktop supplies the form defaults."""
    groups = []
    current = None
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError:
        return dict(DEFAULTS)
    for line in lines:
        if line.startswith("[") and line.endswith("]"):
            current = line
            if "wallpaper" in line.lower() and "org.fj.asciiwake" in line:
                groups.append(line)
        elif current and "=" in line:
            pass
    result = dict(DEFAULTS)
    for wanted in groups:
        active = False
        for line in lines:
            if line.startswith("[") and line.endswith("]"):
                active = line == wanted
            elif active and "=" in line:
                key, value = line.split("=", 1)
                if key in DEFAULTS:
                    default = DEFAULTS[key]
                    if isinstance(default, bool):
                        result[key] = value.strip().lower() == "true"
                    elif isinstance(default, int):
                        try: result[key] = int(value.strip())
                        except ValueError: pass
                    else:
                        result[key] = value
        if groups:
            break
    return result


def _plasma_script(values: dict) -> str:
    assignments = []
    for key in sorted(DEFAULTS):
        value = values.get(key, DEFAULTS[key])
        if isinstance(value, str):
            value = value.removeprefix("file://")
        assignments.append("d.writeConfig(" + json.dumps(key) + "," + json.dumps(value) + ");")
    return (
        "var ds=desktops();for(var i=0;i<ds.length;++i){var d=ds[i];"
        "d.currentConfigGroup=['Wallpaper'];"
        "if(String(d.wallpaperPlugin)!=='org.fj.asciiwake')continue;"
        "d.currentConfigGroup=['Wallpaper','org.fj.asciiwake','General'];"
        + "".join(assignments) + "}"
    )


def send_config_push() -> None:
    import websockets
    async def push():
        async with websockets.connect("ws://127.0.0.1:8765") as ws:
            await ws.send(json.dumps({"configPush": True}))
    asyncio.run(push())


class Backend(QObject):
    statusChanged = pyqtSignal(str)
    saved = pyqtSignal()
    fontChanged = pyqtSignal(str)

    def __init__(self) -> None:
        super().__init__()
        self._status = ""
        self.test_mode = bool(os.environ.get("AW_TEST_CONFIG"))
        self.test_shot = os.environ.get("AW_TEST_SHOT", "")
        self.test_interactive = bool(os.environ.get("AW_TEST_INTERACTIVE"))
        self.qtest_mode = bool(os.environ.get("AW_QTEST"))
        self._fonts = []
        font_dir = HOME / ".local/share/plasma/wallpapers/org.fj.asciiwake/contents/ui/fonts"
        if not font_dir.is_dir():
            font_dir = Path(__file__).resolve().parent / "org.fj.asciiwake/contents/ui/fonts"
        for path in sorted(font_dir.glob("*.ttf")):
            font_id = QFontDatabase.addApplicationFont(str(path))
            for family in QFontDatabase.applicationFontFamilies(font_id):
                self._fonts.append({"name": family, "family": family})
        self._fonts += [
            {"name": "Noto Sans JP (system)", "family": "Noto Sans CJK JP"},
            {"name": "Noto Serif JP (system)", "family": "Noto Serif CJK JP"},
        ]
        available = [entry["family"] for entry in self._fonts]
        self._font = "Shippori Mincho" if "Shippori Mincho" in available else "Noto Sans CJK JP"
        try:
            requested = json.loads(UI_CONFIG.read_text()).get("font", "")
            if requested:
                self._font = requested
        except (OSError, ValueError, TypeError):
            pass
        QGuiApplication.setFont(QFont(self._font))

    @pyqtProperty(bool, constant=True)
    def testMode(self) -> bool:
        return self.test_mode

    @pyqtProperty(str, constant=True)
    def testShot(self) -> str:
        return self.test_shot

    @pyqtProperty(bool, constant=True)
    def qtestMode(self) -> bool:
        return self.qtest_mode

    @pyqtProperty(bool, constant=True)
    def testInteractive(self) -> bool:
        return self.test_interactive

    @pyqtSlot(result="QVariantList")
    def fonts(self) -> list:
        return self._fonts

    @pyqtSlot(result=str)
    def font(self) -> str:
        return self._font

    @pyqtSlot(str)
    def setFont(self, family: str) -> None:
        self._font = family
        QGuiApplication.setFont(QFont(family))
        UI_CONFIG.parent.mkdir(parents=True, exist_ok=True)
        temporary = UI_CONFIG.with_suffix(".tmp")
        temporary.write_text(json.dumps({"font": family}), encoding="utf-8")
        temporary.replace(UI_CONFIG)
        self.fontChanged.emit(family)

    @pyqtSlot(str)
    def recordTestResult(self, text: str) -> None:
        print("QML interactive result", text, flush=True)
        path = os.environ.get("AW_TEST_RESULT")
        if path:
            Path(path).write_text(text, encoding="utf-8")
        try:
            data = json.loads(text)
            if data.get("error"):
                QGuiApplication.instance().exit(2)
        except (TypeError, json.JSONDecodeError):
            QGuiApplication.instance().exit(2)

    @pyqtSlot(result=str)
    def readSaved(self) -> str:
        return TEST_SAVE.read_text(encoding="utf-8") if TEST_SAVE else "{}"

    @pyqtSlot(result="QVariantMap")
    def config(self) -> dict:
        return read_config()

    @pyqtSlot(str, result=bool)
    def save(self, text: str) -> bool:
        try:
            values = json.loads(text)
            if not isinstance(values, dict):
                raise ValueError("config is not an object")
            values = {key: values.get(key, default) for key, default in DEFAULTS.items()}
            if TEST_SAVE:
                TEST_SAVE.write_text(json.dumps(values, sort_keys=True), encoding="utf-8")
            else:
                subprocess.run(["qdbus6", "org.kde.plasmashell", "/PlasmaShell",
                                "org.kde.PlasmaShell.evaluateScript", _plasma_script(values)],
                               check=True, capture_output=True, text=True, timeout=5)
                try:
                    send_config_push()
                except Exception:
                    # The write is persistent; QML also re-reads on reconnect.
                    pass
            self._status = "Applied"
            self.statusChanged.emit(self._status)
            self.saved.emit()
            return True
        except Exception as exc:
            self._status = str(exc)[:240]
            self.statusChanged.emit(self._status)
            return False


def main() -> int:
    os.environ["QT_QUICK_CONTROLS_STYLE"] = "Basic"
    os.environ["QT_QUICK_CONTROLS_BASIC_THEME"] = "Light"
    from PyQt6.QtQuickControls2 import QQuickStyle
    from PyQt6.QtGui import QColor, QPalette
    QQuickStyle.setStyle("Basic")
    app = QGuiApplication(sys.argv)
    app.setApplicationName("ASCII Wake Settings")
    app.setOrganizationName("ASCII Wake")
    palette = QPalette()
    roles = {
        QPalette.ColorRole.Window: "#f7f9fb", QPalette.ColorRole.WindowText: "#26343c",
        QPalette.ColorRole.Base: "#ffffff", QPalette.ColorRole.AlternateBase: "#f5f7fa",
        QPalette.ColorRole.Text: "#26343c", QPalette.ColorRole.Button: "#f5f7fa",
        QPalette.ColorRole.ButtonText: "#26343c", QPalette.ColorRole.Highlight: "#e23b2f",
        QPalette.ColorRole.HighlightedText: "#ffffff", QPalette.ColorRole.PlaceholderText: "#687780",
    }
    for role, color in roles.items():
        palette.setColor(role, QColor(color))
    app.setPalette(palette)
    backend = Backend()
    backend.test_shot = ""
    view = QQuickView()
    view.rootContext().setContextProperty("backend", backend)
    default_qml = HOME / ".local/share/plasma/wallpapers/org.fj.asciiwake/contents/ui/settings.qml"
    qml = Path(os.environ.get("AW_SETTINGS_QML", default_qml))
    if not qml.is_file():
        qml = Path(__file__).resolve().parent / "org.fj.asciiwake/contents/ui/settings.qml"
    view.setTitle("ASCII Wake Settings")
    view.setResizeMode(QQuickView.ResizeMode.SizeRootObjectToView)
    view.resize(1040, 760)
    view.setMinimumSize(QSize(1040, 760))
    view.setMaximumSize(QSize(1040, 760))
    view.setSource(QUrl.fromLocalFile(str(qml)))
    if not view.rootObject():
        for error in view.errors():
            print(error.toString(), file=sys.stderr)
        return 2
    view.show()
    from PyQt6.QtCore import QTimer
    quit_ms = int(os.environ.get("AW_TEST_QUIT_MS", "0"))
    if quit_ms:
        QTimer.singleShot(quit_ms, app.quit)
    shot = os.environ.get("AW_TEST_SHOT")
    if shot:
        def capture() -> None:
            view.grabWindow().save(shot)
            app.quit()
        QTimer.singleShot(1600, capture)
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())
