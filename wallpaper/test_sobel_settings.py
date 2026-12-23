#!/usr/bin/env python3
"""Isolated Sobel settings defaults and float-parser regression tests."""
from __future__ import annotations

import os
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import asciiwake_settings as aw_settings
from asciiwake_settings import DEFAULTS, accent_matches, read_config, write_ui_config


def main() -> int:
    assert DEFAULTS["Style"] == 2
    assert DEFAULTS["Mouse"] == 4
    assert DEFAULTS["GlyphSet"] == 1
    assert DEFAULTS["RandomGlyphs"] is True
    assert DEFAULTS["Rows"] == 93
    assert DEFAULTS["Columns"] == 84
    assert DEFAULTS["PartialStyle"] == 1
    assert DEFAULTS["PartialRects"] == 60
    assert DEFAULTS["PartialReal"] == 30
    assert DEFAULTS["PartialNonce"] == 25
    assert DEFAULTS["Smooth"] == 1
    assert DEFAULTS["Fit"] == 1
    assert DEFAULTS["AspectScale"] == 95
    assert DEFAULTS["BatteryRate"] == 100
    assert DEFAULTS["Glow"] is False
    assert DEFAULTS["BlackAndWhite"] is False
    assert DEFAULTS["Radius"] == 13
    assert DEFAULTS["LineArtEffect"] == 1
    assert DEFAULTS["SobelStrength"] == 1.77
    assert DEFAULTS["SobelThreshold"] == 0.28
    assert DEFAULTS["ImageTint"] is False
    assert DEFAULTS["ImageTintHue"] == 172
    assert DEFAULTS["LineArtGlyphs"] is True
    assert DEFAULTS["LineArtGlyphSet"] == 0
    assert DEFAULTS["FluidStrength"] == 1.8
    assert DEFAULTS["WaveStrength"] == 1.0
    assert DEFAULTS["ScrambleSpeed"] == 1.85
    assert DEFAULTS["GlitchStrength"] == 2.0
    assert DEFAULTS["MusicReactive"] is True
    assert DEFAULTS["MusicPauseUnderWindows"] is True
    assert DEFAULTS["MusicCapture"] is False
    assert DEFAULTS["MusicBlast"] is True
    assert DEFAULTS["MusicBlastThreshold"] == 0.61
    assert DEFAULTS["MusicBlastFlameGradient"] == 0.6
    assert DEFAULTS["MusicBlastBase"] == 0.12
    assert DEFAULTS["MusicSmooth"] is True
    assert DEFAULTS["MusicBlastFlameColor1"] == "#ff2e05"
    assert DEFAULTS["MusicBlastFlameColor2"] == "#ffa82e"
    assert DEFAULTS["MusicBlastFlameColor3"] == "#fff2c7"
    assert DEFAULTS["MusicOrigin"] == 6
    assert DEFAULTS["MusicMode"] == 4
    assert DEFAULTS["MusicColor"] == 3
    assert DEFAULTS["MusicGradient"] == 2.0
    assert DEFAULTS["MusicSensitivity"] == 1.0
    assert DEFAULTS["MusicStrength"] == 1.0
    assert DEFAULTS["MusicColorSensitivity"] == 1.2
    assert DEFAULTS["MusicVibrationSensitivity"] == 1.0
    assert DEFAULTS["MusicColorStrength"] == 1.5
    assert DEFAULTS["MusicVibrationStrength"] == 2.0
    assert DEFAULTS["MusicSmoothness"] == 0.15
    assert DEFAULTS["MusicSplitMigrated"] is False
    assert DEFAULTS["MusicDynamics"] == 0.5
    assert DEFAULTS["MusicBassBoost"] == 2.2
    assert DEFAULTS["MusicMosaicSize"] == 8.0
    assert DEFAULTS["MusicSwirlRadial"] == 0.55
    for key in ("MusicVibrateSpeed", "MusicRepelSway", "MusicRepelFalloff",
                "MusicRippleSpeed", "MusicRippleSpacing",
                "MusicShakeSpeed", "MusicShakeBeat",
                "MusicWaveSpeed", "MusicWaveSpacing"):
        assert DEFAULTS[key] == 1.0, key
    assert DEFAULTS["MusicSwirlSpeed"] == 1.5
    assert DEFAULTS["MusicColor1"] == "#ff3939"
    assert DEFAULTS["MusicColor2"] == "#0098ff"
    assert DEFAULTS["MusicColor3"] == "#ff4086"
    assert DEFAULTS["MusicColor4"] == "#a433ff"
    with tempfile.TemporaryDirectory() as tmp:
        config = Path(tmp) / "appletsrc"
        config.write_text(
            "[Containments][1][Wallpaper][org.fj.asciiwake][General]\n"
            "LineArtEffect=1\nSobelStrength=3.3\nSobelThreshold=0.26\n"
            "EdgeThreshold=7\nLineArtGlyphs=false\nLineArtGlyphSet=2\nFluidStrength=2.25\n"
            "WaveStrength=1.8\nScrambleSpeed=2.0\nGlitchStrength=1.5\n"
            "MusicReactive=true\nMusicOrigin=3\nMusicMode=1\nMusicColor=2\nMusicGradient=1.5\n"
            "MusicSensitivity=2.0\nMusicStrength=1.25\n"
            "MusicColor1=#112233\nMusicColor2=#445566\n"
            "MusicColor3=#778899\nMusicColor4=#abcdef\n", encoding="utf-8")
        saved = read_config(config)
        assert saved["BlackAndWhite"] is False
        assert saved["LineArtEffect"] == 1
        assert saved["SobelStrength"] == 3.3
        assert saved["SobelThreshold"] == 0.26
        assert saved["EdgeThreshold"] == 7
        assert saved["LineArtGlyphs"] is False
        assert saved["LineArtGlyphSet"] == 2
        assert saved["FluidStrength"] == 2.25
        assert saved["WaveStrength"] == 1.8
        assert saved["ScrambleSpeed"] == 2.0
        assert saved["GlitchStrength"] == 1.5
        assert saved["MusicReactive"] is True
        assert saved["MusicOrigin"] == 3
        assert saved["MusicMode"] == 1
        assert saved["MusicColor"] == 2
        assert saved["MusicGradient"] == 1.5
        assert saved["MusicSensitivity"] == 2.0
        assert saved["MusicStrength"] == 1.25
        assert saved["MusicColorSensitivity"] == 2.0
        assert saved["MusicVibrationSensitivity"] == 2.0
        assert saved["MusicColorStrength"] == 1.25
        assert saved["MusicVibrationStrength"] == 1.25
        assert saved["MusicSmoothness"] == 0.15
        assert saved["MusicSplitMigrated"] is False

        config.write_text(
            "[Containments][1][Wallpaper][org.fj.asciiwake][General]\n"
            "MusicSensitivity=0.55\nMusicStrength=1.35\n"
            "MusicColorSensitivity=0.75\nMusicVibrationSensitivity=1.5\n"
            "MusicColorStrength=0.8\nMusicVibrationStrength=1.8\n"
            "MusicSmoothness=0.65\n", encoding="utf-8")
        split = read_config(config)
        assert split["MusicColorSensitivity"] == 0.75
        assert split["MusicVibrationSensitivity"] == 1.5
        assert split["MusicColorStrength"] == 0.8
        assert split["MusicVibrationStrength"] == 1.8
        assert split["MusicSmoothness"] == 0.65
        assert split["MusicSplitMigrated"] is True
        assert saved["MusicColor1"] == "#112233"
        assert saved["MusicColor2"] == "#445566"
        assert saved["MusicColor3"] == "#778899"
        assert saved["MusicColor4"] == "#abcdef"

        config.write_text(
            "[Containments][1][Wallpaper][org.fj.asciiwake][General]\n"
            "BlackAndWhite=true\nImage=/tmp/preserved.png\n", encoding="utf-8")
        enabled = read_config(config)
        assert enabled["BlackAndWhite"] is True
        assert enabled["Image"] == "/tmp/preserved.png"
        script = aw_settings._plasma_script(enabled)
        assert 'd.writeConfig("BlackAndWhite",true);' in script
        assert 'd.writeConfig("Image","/tmp/preserved.png");' in script

    assert accent_matches({"accentMode": "manual", "accentColor": "#42FFE0"},
                          "manual", "#42ffe0")
    assert not accent_matches({"accentMode": "manual", "accentColor": "#42ffe0"},
                              "manual", "#123456")
    assert not accent_matches({"accentMode": "auto", "accentColor": "#42ffe0"},
                              "manual", "#42ffe0")
    assert not accent_matches({}, "manual", "#42ffe0")

    # Direct applyAccent check without constructing a QObject (no QApplication
    # in this test): unchanged accent must not touch the engine or rewrite UI
    # config; a changed color applies exactly once.
    class FakeSignal:
        def emit(self, message):
            pass

    class FakeBackend:
        test_mode = False
        _status = ""
        statusChanged = FakeSignal()

        def __init__(self):
            self.calls = []

        def apply_accent_engine(self, color):
            self.calls.append(color)
            return True

    with tempfile.TemporaryDirectory() as tmp:
        old_ui = aw_settings.UI_CONFIG
        old_write = aw_settings.write_ui_config
        old_kde = aw_settings.apply_kde_accent
        writes = []
        try:
            aw_settings.UI_CONFIG = Path(tmp) / "ui.json"
            def capture_write(updates):
                writes.append(dict(updates))
                old_write(updates)
            aw_settings.write_ui_config = capture_write
            aw_settings.apply_kde_accent = lambda color: True
            fake = FakeBackend()
            old_write({"accentMode": "manual", "accentColor": "#42ffe0"})
            writes.clear()
            assert aw_settings.Backend.applyAccent(fake, "manual", "#42ffe0") is True
            assert fake.calls == [] and writes == [], "unchanged accent must be a no-op"
            assert aw_settings.Backend.applyAccent(fake, "manual", "#123456") is True
            assert fake.calls == ["#123456"] and len(writes) == 1
            fake.calls.clear(); writes.clear()
            assert aw_settings.Backend.applyAccent(fake, "manual", "#123456") is True
            assert fake.calls == [] and writes == [], "same accent must stay a no-op"
        finally:
            aw_settings.UI_CONFIG = old_ui
            aw_settings.write_ui_config = old_write
            aw_settings.apply_kde_accent = old_kde
    with tempfile.TemporaryDirectory() as tmp:
        old_ui = aw_settings.UI_CONFIG
        try:
            aw_settings.UI_CONFIG = Path(tmp) / "asciiwake-settings.json"
            parent = aw_settings.UI_CONFIG.parent
            os.chmod(parent, 0o755)
            write_ui_config({"accentMode": "off"})
            assert (parent.stat().st_mode & 0o777) == 0o755, "must not chmod a shared parent"
            assert (aw_settings.UI_CONFIG.stat().st_mode & 0o777) == 0o600
        finally:
            aw_settings.UI_CONFIG = old_ui
    print("Sobel settings defaults, float parsing and accent idempotence OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
