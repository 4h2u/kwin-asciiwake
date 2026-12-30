#!/usr/bin/env python3
"""Unit tests for ASCII Wake wallpaper presets (always requiring image + settings)."""
from __future__ import annotations

import json
import os
import sys
import tempfile
import types
from pathlib import Path

# Minimal PyQt6 stubs so preset tests run cleanly in headless environments.
if "PyQt6" not in sys.modules:
    qt = types.ModuleType("PyQt6")
    qtcore = types.ModuleType("PyQt6.QtCore")
    qtgui = types.ModuleType("PyQt6.QtGui")
    qtquick = types.ModuleType("PyQt6.QtQuick")

    class _Sig:
        def __init__(self, *a, **kw): self.emits = 0
        def emit(self, *a, **kw): self.emits += 1

    class _QObject:
        def __init__(self, *a, **kw): pass

    class _QGuiApp:
        @staticmethod
        def setFont(f): pass

    class _QFont:
        def __init__(self, *a, **kw): pass

    class _QFontDB:
        @staticmethod
        def addApplicationFont(p): return -1
        @staticmethod
        def applicationFontFamilies(i): return []

    qtcore.QObject = _QObject
    qtcore.pyqtSignal = lambda *a, **kw: _Sig()
    qtcore.pyqtSlot = lambda *a, **kw: (lambda fn: fn)
    qtcore.pyqtProperty = lambda *a, **kw: property
    qtcore.QUrl = object
    qtcore.QSize = object
    qtcore.Qt = object
    qtgui.QGuiApplication = _QGuiApp
    qtgui.QFont = _QFont
    qtgui.QColor = object
    qtgui.QImage = object
    qtgui.QIcon = object
    qtgui.QFontDatabase = _QFontDB
    qtquick.QQuickView = object
    sys.modules["PyQt6"] = qt
    sys.modules["PyQt6.QtCore"] = qtcore
    sys.modules["PyQt6.QtGui"] = qtgui
    sys.modules["PyQt6.QtQuick"] = qtquick

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT))
import asciiwake_settings as aw


def main() -> int:
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        presets_dir = tmp_path / "presets"
        os.environ["AW_TEST_PRESETS_DIR"] = str(presets_dir)
        aw.HOME = tmp_path

        img = tmp_path / "sakura.png"
        img.write_bytes(b"\x89PNG\r\n\x1a\n")

        b = aw.Backend()
        assert b.listPresets() == []

        # 1. Preset without image must be rejected.
        no_img = dict(aw.DEFAULTS, Image="", Style=3)
        assert b.savePreset("No Image", json.dumps(no_img)) is False
        assert "image" in b.presetMessage().lower()

        # 2. Preset with missing image file must be rejected.
        missing_img = dict(aw.DEFAULTS, Image=str(tmp_path / "missing.png"))
        assert b.savePreset("Missing", json.dumps(missing_img)) is False
        assert "not found" in b.presetMessage().lower()

        # 3. Valid preset (image + settings) saves, lists, and loads cleanly.
        valid = dict(aw.DEFAULTS, Image=str(img), Style=3, LineArtEffect=2, Glow=True, Mouse=8)
        assert b.savePreset("Sakura Line Art", json.dumps(valid)) is True
        listed = b.listPresets()
        assert len(listed) == 1
        assert listed[0]["name"] == "Sakura Line Art"
        assert listed[0]["image"] == str(img)
        assert listed[0]["imageName"] == "sakura.png"
        assert listed[0]["exists"] is True

        loaded_raw = b.loadPreset("Sakura Line Art")
        assert loaded_raw
        loaded = json.loads(loaded_raw)
        assert loaded["Image"] == str(img)
        assert loaded["Style"] == 3
        assert loaded["LineArtEffect"] == 2
        assert loaded["Glow"] is True
        assert loaded["Mouse"] == 8

        # 4. Export + Import roundtrip works and enforces image presence.
        exported = tmp_path / "shared" / "sakura-export.json"
        assert b.exportPreset("Sakura Export", json.dumps(valid), str(exported)) is True
        assert exported.is_file()
        exp_data = json.loads(exported.read_text(encoding="utf-8"))
        assert exp_data["image"] == str(img)
        assert exp_data["settings"]["Image"] == str(img)

        bad_export = tmp_path / "bad.json"
        bad_export.write_text(json.dumps({"name": "Bad", "settings": {"Style": 2}}), encoding="utf-8")
        assert b.importPreset(str(bad_export)) == ""
        assert "image" in b.presetMessage().lower()

        imported_raw = b.importPreset(str(exported))
        assert imported_raw
        imported = json.loads(imported_raw)
        assert imported["name"] == "Sakura Export"
        assert imported["settings"]["Image"] == str(img)
        assert len(b.listPresets()) == 2

        # 5. Deleting preset removes it cleanly.
        assert b.deletePreset("Sakura Line Art") is True
        assert [p["name"] for p in b.listPresets()] == ["Sakura Export"]

        # 6. Video presets work when VideoEnabled is True with an existing video file.
        vid = tmp_path / "loop.mp4"
        vid.write_bytes(b"\x00\x00\x00\x18ftypmp42")
        vid_disabled = dict(aw.DEFAULTS, Image="", VideoEnabled=False, VideoLoop=str(vid), VideoLineSource=str(vid))
        assert b.savePreset("Video Off", json.dumps(vid_disabled)) is False
        vid_enabled = dict(aw.DEFAULTS, Image="", VideoEnabled=True, VideoLoop=str(vid), VideoLineSource=str(vid), Style=3)
        assert b.savePreset("Loop Video", json.dumps(vid_enabled)) is True
        vid_items = [p for p in b.listPresets() if p["name"] == "Loop Video"]
        assert len(vid_items) == 1 and vid_items[0]["mediaKind"] == "video" and vid_items[0]["imageName"] == "loop.mp4"
        loaded_vid = json.loads(b.loadPreset("Loop Video"))
        assert loaded_vid["VideoEnabled"] is True and loaded_vid["VideoLoop"] == str(vid)
        assert b.deletePreset("Loop Video") is True

        # 7. Deleting underlying image causes loadPreset to fail with clear error.
        img.unlink()
        assert b.loadPreset("Sakura Export") == ""
        assert "not found" in b.presetMessage().lower()

    qml = (ROOT / "org.fj.asciiwake/contents/ui/settings.qml").read_text(encoding="utf-8")
    for token in ('title: "Presets"', 'objectName: "PresetChoice"', 'objectName: "SavePresetButton"',
                  'objectName: "ExportPresetButton"', 'objectName: "ImportPresetButton"',
                  "presetExportDialog", "presetImportDialog"):
        assert token in qml, f"missing {token} in settings.qml"

    print("Wallpaper presets (image + settings validation, save/load/delete/export/import) OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
