#!/usr/bin/env python3
"""Standalone ASCII Wake settings window with a Plasma/bridge backend."""
from __future__ import annotations

import asyncio
import importlib.util
from importlib.machinery import SourceFileLoader
import hashlib
import json
import os
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path

from PyQt6.QtCore import QObject, pyqtSignal, pyqtSlot, QUrl, QSize, Qt
from PyQt6.QtCore import pyqtProperty
from PyQt6.QtGui import QGuiApplication, QFont, QFontDatabase, QColor, QImage, QIcon
from PyQt6.QtQuick import QQuickView

HOME = Path.home()
APPLET = Path(os.environ.get("AW_TEST_CONFIG", HOME / ".config/plasma-org.kde.plasma.desktop-appletsrc"))
TEST_SAVE = Path(os.environ.get("AW_TEST_SAVE", "")) if os.environ.get("AW_TEST_SAVE") else None
UI_CONFIG = Path(os.environ.get("AW_TEST_UI_CONFIG", "/tmp/asciiwake-settings-ui-test.json"
                                  if os.environ.get("AW_TEST_CONFIG") else
                                  str(HOME / ".config/asciiwake-settings.json")))
DEFAULTS = {
    'Image': '', 'VideoEnabled': False, 'VideoLoop': '', 'VideoGlyphIndex': '', 'VideoLineKey': '',
    'VideoLineSource': '', 'Columns': 84, 'Rows': 93, 'Radius': 13, 'PollMs': 16,
    'Smooth': 1, 'Fit': 1, 'AspectScale': 95, 'Conversion': 0, 'PartialStyle': 1,
    'PartialRects': 60, 'PartialReal': 30, 'PartialNonce': 25, 'Style': 2, 'GlyphSet': 1,
    'RandomGlyphs': True, 'EdgeThreshold': 3, 'EdgeColors': 8, 'LineBackground': '#ffffff', 'LineEdge': '#000000',
    'LineArtEffect': 1, 'SobelStrength': 1.77, 'SobelThreshold': 0.28, 'LineArtGlyphs': True, 'LineArtGlyphSet': 0,
    'Contrast': 0, 'Hue': 0, 'Saturation': 0, 'Brightness': 0, 'ImageTint': False,
    'ImageTintHue': 172, 'EffectHue': -1, 'ClickBurst': True, 'Glow': False, 'BlackAndWhite': False, 'Mouse': 4, 'BatteryRate': 100,
    'FluidStrength': 1.8, 'WaveStrength': 1.0, 'ScrambleSpeed': 1.85, 'GlitchStrength': 2.0,
    'MusicReactive': True, 'MusicOrigin': 6, 'MusicMode': 4, 'MusicColor': 3,
    'MusicPauseUnderWindows': True, 'MusicCapture': False,
    'MusicBlast': True, 'MusicBlastThreshold': 0.61, 'MusicBlastFlameGradient': 0.6,
    'MusicBlastBase': 0.12,
    'MusicSmooth': True,
    'MusicBlastFlameColor1': '#ff2e05',
    'MusicBlastFlameColor2': '#ffa82e',
    'MusicBlastFlameColor3': '#fff2c7',
    'MusicGradient': 2.0, 'MusicSensitivity': 1.0, 'MusicStrength': 1.0,
    'MusicColorSensitivity': 1.2, 'MusicVibrationSensitivity': 1.0,
    'MusicColorStrength': 1.5, 'MusicVibrationStrength': 2.0, 'MusicSmoothness': 0.15,
    'MusicDynamics': 0.5, 'MusicBassBoost': 2.2,
    'MusicSplitMigrated': False,
    'MusicVibrateSpeed': 1.0, 'MusicRepelSway': 1.0, 'MusicRepelFalloff': 1.0,
    'MusicRippleSpeed': 1.0, 'MusicRippleSpacing': 1.0,
    'MusicSwirlSpeed': 1.5, 'MusicSwirlRadial': 0.55,
    'MusicShakeSpeed': 1.0, 'MusicShakeBeat': 1.0,
    'MusicWaveSpeed': 1.0, 'MusicWaveSpacing': 1.0,
    'MusicMosaicSize': 8.0,
    'MusicColor1': '#ff3939', 'MusicColor2': '#0098ff',
    'MusicColor3': '#ff4086', 'MusicColor4': '#a433ff',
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
    seen = set()
    for wanted in groups:
        active = False
        for line in lines:
            if line.startswith("[") and line.endswith("]"):
                active = line == wanted
            elif active and "=" in line:
                key, value = line.split("=", 1)
                if key in DEFAULTS:
                    seen.add(key)
                    default = DEFAULTS[key]
                    if isinstance(default, bool):
                        result[key] = value.strip().lower() == "true"
                    elif isinstance(default, int):
                        try: result[key] = int(value.strip())
                        except ValueError: pass
                    elif isinstance(default, float):
                        try: result[key] = float(value.strip())
                        except ValueError: pass
                    else:
                        result[key] = value
        if groups:
            break
    # Legacy values survive without a one-time write or a hidden reset. Each
    # new key inherits only when absent; subsequent saves are fully independent.
    for legacy, modern in (("MusicSensitivity", "MusicColorSensitivity"),
                           ("MusicSensitivity", "MusicVibrationSensitivity"),
                           ("MusicStrength", "MusicColorStrength"),
                           ("MusicStrength", "MusicVibrationStrength")):
        if legacy in seen and modern not in seen:
            result[modern] = result[legacy]
    if any(key in seen for key in (
            "MusicColorSensitivity", "MusicVibrationSensitivity",
            "MusicColorStrength", "MusicVibrationStrength", "MusicSmoothness")):
        result["MusicSplitMigrated"] = True
    return result


ACCENT_FALLBACK = "#7a173a"


def read_ui_config() -> dict:
    try:
        data = json.loads(UI_CONFIG.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError, TypeError):
        return {}


def write_ui_config(updates: dict) -> None:
    data = read_ui_config()
    data.update(updates)
    UI_CONFIG.parent.mkdir(parents=True, exist_ok=True)
    temporary = UI_CONFIG.with_suffix(".tmp")
    temporary.write_text(json.dumps(data), encoding="utf-8")
    os.chmod(temporary, 0o600)
    temporary.replace(UI_CONFIG)
    os.chmod(UI_CONFIG, 0o600)


def accent_matches(current: dict, mode: str, color: str) -> bool:
    """True when the UI config already records this accent target."""
    return (str(current.get("accentMode") or "") == mode
            and normalized_accent(str(current.get("accentColor") or "")) == color)


def normalized_accent(value: str) -> str:
    text = str(value or "").strip()
    if len(text) == 7 and text.startswith("#"):
        text = text[1:]
    elif len(text) == 4 and text.startswith("#"):
        text = "".join(ch * 2 for ch in text[1:])
    if len(text) != 6:
        return ACCENT_FALLBACK
    try:
        int(text, 16)
    except ValueError:
        return ACCENT_FALLBACK
    return "#" + text.lower()


def accent_from_image(path: str) -> str:
    """Dominant saturated hue of the current wallpaper image."""
    if not path:
        return ACCENT_FALLBACK
    image = QImage(str(path))
    if image.isNull():
        return ACCENT_FALLBACK
    image = image.scaled(64, 64, Qt.AspectRatioMode.KeepAspectRatio,
                         Qt.TransformationMode.SmoothTransformation)
    buckets = {}
    for y in range(image.height()):
        for x in range(image.width()):
            c = image.pixelColor(x, y)
            if c.alpha() < 64:
                continue
            h, s, v, a = c.getHsv()
            if h < 0 or s < 38 or v < 30:
                continue
            bucket = h // 15
            weight = (s / 255.0) * (v / 255.0)
            entry = buckets.setdefault(bucket, [0.0, 0.0, 0.0, 0.0])
            entry[0] += h * weight
            entry[1] += s * weight
            entry[2] += v * weight
            entry[3] += weight
    if not buckets:
        return ACCENT_FALLBACK
    _, (h_sum, s_sum, v_sum, w_sum) = max(buckets.items(), key=lambda item: item[1][3])
    if w_sum <= 0:
        return ACCENT_FALLBACK
    h = int((h_sum / w_sum) % 360)
    s = max(135, min(225, int(s_sum / w_sum)))
    v = max(95, min(205, int(v_sum / w_sum)))
    color = QColor.fromHsv(h, s, v)
    return color.name() if color.isValid() else ACCENT_FALLBACK


def accent_preview(image: str = "") -> dict:
    cfg = read_config()
    path = image or str(cfg.get("Image") or "")
    color = accent_from_image(path)
    qcolor = QColor(color)
    valid_path = bool(path) and not QImage(str(path)).isNull()
    return {
        "hex": color if qcolor.isValid() else ACCENT_FALLBACK,
        "r": qcolor.red() if qcolor.isValid() else 122,
        "g": qcolor.green() if qcolor.isValid() else 23,
        "b": qcolor.blue() if qcolor.isValid() else 58,
        "source": Path(path).name if valid_path else "Sakura accent",
    }


def apply_kde_accent(color: str) -> bool:
    """Sets the Plasma system accent and turns wallpaper automation off."""
    qcolor = QColor(normalized_accent(color))
    if not qcolor.isValid():
        return False
    rgb = f"{qcolor.red()},{qcolor.green()},{qcolor.blue()}"
    # Write the persistent state first; plasma-apply-colorscheme applies the
    # color scheme and broadcasts the change to Plasma/KWin/apps. kwriteconfig6
    # alone only edits the file: existing palettes never update live.
    commands = [
        ["kwriteconfig6", "--file", "kdeglobals", "--group", "General", "--key", "AccentColor", rgb, "--notify"],
        ["kwriteconfig6", "--file", "kdeglobals", "--group", "General", "--key", "accentColorFromWallpaper", "false", "--notify"],
    ]
    try:
        for command in commands:
            subprocess.run(command, check=True, capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return False
    try:
        result = subprocess.run(["plasma-apply-colorscheme", "-a", color],
                                check=False, capture_output=True, text=True, timeout=15)
        if result.returncode != 0:
            return False
    except (OSError, subprocess.SubprocessError):
        return False
    return True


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


def update_log_path() -> Path:
    state = Path(os.environ.get("XDG_STATE_HOME", str(HOME / ".local/state")))
    directory = state / "asciiwake"
    directory.mkdir(parents=True, exist_ok=True)
    os.chmod(directory, 0o700)
    return directory / "update.log"


def append_update_log(path: Path, stream: str, text: str) -> None:
    flags = os.O_WRONLY | os.O_CREAT | os.O_APPEND
    if hasattr(os, "O_NOFOLLOW"):
        flags |= os.O_NOFOLLOW
    fd = os.open(path, flags, 0o600)
    os.fchmod(fd, 0o600)
    stamp = time.strftime("%Y-%m-%dT%H:%M:%S%z")
    with os.fdopen(fd, "a", encoding="utf-8") as handle:
        handle.write(f"[{stamp}] [{stream}] {text.rstrip()}\n")
        handle.flush()


class Backend(QObject):
    statusChanged = pyqtSignal(str)
    saved = pyqtSignal()
    fontChanged = pyqtSignal(str)
    updateAvailableChanged = pyqtSignal()
    updatePromptRequested = pyqtSignal()
    presetsChanged = pyqtSignal()
    reloadRequested = pyqtSignal()

    def __init__(self) -> None:
        super().__init__()
        self._status = ""
        self.test_mode = bool(os.environ.get("AW_TEST_CONFIG"))
        self.test_shot = os.environ.get("AW_TEST_SHOT", "")
        self.test_interactive = bool(os.environ.get("AW_TEST_INTERACTIVE"))
        self.qtest_mode = bool(os.environ.get("AW_QTEST"))
        self.test_tab = int(os.environ.get("AW_TEST_TAB", "0") or 0)
        self._window = None
        self._cpu_prev = None
        self._proc_prev = {}
        self._fonts = []
        self._accent_engine = None
        self._accent_engine_loaded = False
        self._accent_backup_done = False
        self._deskclear_message = ""
        self._outline_message = ""
        self._preset_message = ""
        self._update_lock = threading.Lock()
        self._update_check_running = False
        self._update_last_checked = 0.0
        self._update_available = False
        self._update_can_apply = False
        self._update_applied = False
        self._update_needs_plasma_fix = False
        self._update_summary = ""
        self._update_stage = ""
        self._update_progress = 0.0
        self._update_running = False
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
        if "Zen Kaku Gothic New" in available:
            self._font = "Zen Kaku Gothic New"
        elif "Noto Sans CJK JP" in available:
            self._font = "Noto Sans CJK JP"
        else:
            self._font = available[0] if available else "Noto Sans CJK JP"
        try:
            requested = json.loads(UI_CONFIG.read_text()).get("font", "")
            if requested:
                self._font = requested
        except (OSError, ValueError, TypeError):
            pass
        QGuiApplication.setFont(QFont(self._font))

    def _cpu_percent(self) -> float:
        try:
            fields = Path("/proc/stat").read_text().splitlines()[0].split()
            values = [int(v) for v in fields[1:]]
            idle = values[3] + (values[4] if len(values) > 4 else 0)
            total = sum(values)
            previous = self._cpu_prev
            self._cpu_prev = (total, idle)
            if previous is None or total <= previous[0]:
                return 0.0
            return max(0.0, min(100.0, 100.0 * (1.0 - (idle - previous[1]) / max(1, total - previous[0]))))
        except (OSError, ValueError, IndexError):
            return 0.0

    @staticmethod
    def _gpu_percent() -> int:
        values = []
        try:
            for path in Path("/sys/class/drm").glob("card*/device/gpu_busy_percent"):
                try:
                    values.append(int(path.read_text().strip()))
                except (OSError, ValueError):
                    pass
        except OSError:
            pass
        return max(values) if values else -1

    @staticmethod
    def _memory() -> tuple[float, float]:
        values = {}
        try:
            for line in Path("/proc/meminfo").read_text().splitlines():
                parts = line.split()
                if len(parts) >= 2:
                    values[parts[0].rstrip(":")] = int(parts[1])
        except (OSError, ValueError):
            return 0.0, 0.0
        total = values.get("MemTotal", 0)
        available = values.get("MemAvailable", 0)
        return max(0, total - available) / 1048576.0, total / 1048576.0

    def _process_stats(self) -> tuple[float, float, float, float]:
        """CPU % and RSS for the processes that actually render ASCII Wake."""
        rss = {"plasmashell": 0.0, "bridge": 0.0}
        ticks = {"plasmashell": 0, "bridge": 0}
        try:
            entries = list(Path("/proc").iterdir())
        except OSError:
            return 0.0, 0.0, 0.0, 0.0
        for entry in entries:
            if not entry.name.isdigit():
                continue
            try:
                comm = (entry / "comm").read_text().strip()
                cmdline = (entry / "cmdline").read_bytes().replace(b"\0", b" ").decode(errors="ignore")
                if comm == "plasmashell":
                    role = "plasmashell"
                elif "asciiwake_bridge.py" in cmdline:
                    role = "bridge"
                else:
                    continue
                stat = (entry / "stat").read_text().rsplit(")", 1)[1].split()
                ticks[role] += int(stat[11]) + int(stat[12])
                for line in (entry / "status").read_text().splitlines():
                    if line.startswith("VmRSS:"):
                        rss[role] += int(line.split()[1]) / 1024.0
                        break
            except (OSError, ValueError, IndexError):
                pass
        try:
            hz = os.sysconf("SC_CLK_TCK")
        except (ValueError, OSError):
            hz = 100
        now = time.monotonic()
        cpu = {}
        for role in ("plasmashell", "bridge"):
            previous = self._proc_prev.get(role)
            if previous and now > previous[1]:
                cpu[role] = max(0.0, 100.0 * ((ticks[role] - previous[0]) / hz) / (now - previous[1]))
            else:
                cpu[role] = 0.0
            self._proc_prev[role] = (ticks[role], now)
        return cpu["plasmashell"], rss["plasmashell"], cpu["bridge"], rss["bridge"]

    @pyqtSlot(result="QVariantMap")
    def perf(self) -> dict:
        used, total = self._memory()
        cpu_plasma, rss_plasma, cpu_bridge, rss_bridge = self._process_stats()
        return {
            "cpu": round(self._cpu_percent(), 1),
            "gpu": self._gpu_percent(),
            "ram": round(100.0 * used / max(1.0, total), 1),
            "ram_used": round(used, 1),
            "ram_total": round(total, 1),
            "cpu_plasma": round(cpu_plasma, 1),
            "cpu_bridge": round(cpu_bridge, 1),
            "rss_plasma": round(rss_plasma, 1),
            "rss_bridge": round(rss_bridge, 1),
        }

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

    @pyqtProperty(bool, notify=updateAvailableChanged)
    def updateAvailable(self) -> bool:
        return self._update_available

    @pyqtProperty(bool, notify=updateAvailableChanged)
    def updateCanApply(self) -> bool:
        return self._update_can_apply

    @pyqtProperty(str, notify=updateAvailableChanged)
    def updateSummary(self) -> str:
        return self._update_summary

    @pyqtProperty(str, notify=updateAvailableChanged)
    def updateStage(self) -> str:
        return self._update_stage

    @pyqtProperty(float, notify=updateAvailableChanged)
    def updateProgress(self) -> float:
        return self._update_progress

    @pyqtProperty(bool, notify=updateAvailableChanged)
    def updateRunning(self) -> bool:
        return self._update_running

    @pyqtProperty(bool, notify=updateAvailableChanged)
    def updateNeedsPlasmaFix(self) -> bool:
        return self._update_needs_plasma_fix

    def _emit_update_changed(self) -> None:
        try:
            self.updateAvailableChanged.emit()
        except RuntimeError:
            pass

    def _emit_update_prompt(self) -> None:
        try:
            self.updatePromptRequested.emit()
        except RuntimeError:
            pass

    def _set_update_state(self, available: bool, summary: str, can_apply: bool,
                          prompt: bool = False) -> None:
        changed = False
        with self._update_lock:
            if (self._update_available != available
                    or self._update_summary != summary
                    or self._update_can_apply != can_apply):
                self._update_available = available
                self._update_summary = summary
                self._update_can_apply = can_apply
                changed = True
        if changed:
            self._emit_update_changed()
        if prompt and available:
            self._emit_update_prompt()

    def _update_source(self) -> Path | None:
        marker = HOME / ".local/share/kwin-alpha/source"
        try:
            source = Path(marker.read_text(encoding="utf-8").strip())
        except OSError:
            source = None
        if source is not None and (source / "install.sh").is_file():
            return source
        repo = Path(__file__).resolve().parent.parent
        return repo if (repo / "install.sh").is_file() else None

    @staticmethod
    def _runtime_changes(source: Path, old: str, new: str, env: dict) -> bool:
        """True when old..new contains something other than documentation."""
        try:
            result = subprocess.run(
                ["git", "-C", str(source), "diff", "--name-only", old, new],
                capture_output=True, text=True, timeout=5, env=env)
        except (OSError, subprocess.SubprocessError):
            return True
        if result.returncode != 0:
            return True
        for path in result.stdout.splitlines():
            path = path.strip()
            if not path:
                continue
            if (path == "README.md" or path == "LICENSE"
                    or path == "PKGBUILD" or path == "kwin-asciiwake.install"
                    or path.endswith(".md") or path.startswith("docs/")
                    or path.startswith("tests/") or path.startswith("tools/")
                    or path.startswith(".github/")
                    or path in {".gitignore", ".gitattributes", ".mailmap"}):
                continue
            return True
        return False

    @pyqtSlot()
    def checkUpdates(self) -> None:
        if self.test_mode:
            return
        with self._update_lock:
            if self._update_check_running or self._update_running:
                return
            self._update_check_running = True
        threading.Thread(target=self._check_updates_worker, daemon=True).start()

    def _clear_stale_update_notice(self) -> None:
        with self._update_lock:
            if self._update_applied or not self._update_available:
                return
        self._set_update_state(False, "", False)

    def _check_updates_worker(self) -> None:
        try:
            source = self._update_source()
            if source is None:
                return
            env = os.environ.copy()
            env["GIT_TERMINAL_PROMPT"] = "0"
            try:
                if subprocess.run(
                        ["git", "-C", str(source), "rev-parse", "--is-inside-work-tree"],
                        capture_output=True, timeout=5, env=env).returncode != 0:
                    return
                head = subprocess.run(
                    ["git", "-C", str(source), "rev-parse", "HEAD"],
                    capture_output=True, text=True, timeout=5, env=env).stdout.strip()
                rev_file = HOME / ".local/share/kwin-alpha/rev"
                try:
                    base = rev_file.read_text(encoding="utf-8").strip() or head
                except OSError:
                    base = head
                # Checkout revision is the primary update trigger. Local commits
                # must show up even before they are pushed or fetched.
                valid_base = bool(base) and len(base) >= 7 and all(
                    c in "0123456789abcdef" for c in base.lower())
                if head and valid_base and head != base:
                    if self._runtime_changes(source, base, head, env):
                        self._set_update_state(
                            True,
                            (
                                f"The installed copy ({base[:7]}) does not match the current "
                                f"checkout ({head[:7]}). Do you want to update now? "
                                "Plasmashell may reload, while a KWin library update waits for "
                                "the next login."
                            ),
                            True,
                            prompt=True,
                        )
                        return
                if subprocess.run(
                        ["git", "-C", str(source), "fetch", "--quiet", "origin"],
                        capture_output=True, timeout=20, env=env).returncode != 0:
                    return
                upstream = subprocess.run(
                    ["git", "-C", str(source), "rev-parse", "--verify", "-q",
                     "@{u}"], capture_output=True, text=True, timeout=5, env=env).stdout.strip()
                if not upstream:
                    upstream = subprocess.run(
                        ["git", "-C", str(source), "rev-parse", "--verify", "-q",
                         "origin/main"], capture_output=True, text=True, timeout=5, env=env).stdout.strip()
            except (OSError, subprocess.SubprocessError):
                return
            if not upstream or upstream == base:
                self._clear_stale_update_notice()
                return
            contained = subprocess.run(
                ["git", "-C", str(source), "merge-base", "--is-ancestor", upstream, head],
                capture_output=True, timeout=5, env=env).returncode == 0
            if contained:
                self._clear_stale_update_notice()
                return
            fast_forward = subprocess.run(
                ["git", "-C", str(source), "merge-base", "--is-ancestor", head, upstream],
                capture_output=True, timeout=5, env=env).returncode == 0
            if not fast_forward:
                self._set_update_state(
                    True,
                    (
                        "Your local ASCII Wake checkout has diverged from upstream. "
                        "Merge or rebase it onto origin, then run kwin-asciiwake-update."
                    ),
                    False,
                    prompt=True,
                )
                return
            if not self._runtime_changes(source, base, upstream, env):
                self._clear_stale_update_notice()
                return
            self._set_update_state(
                True,
                (
                    "A newer upstream ASCII Wake revision is available. Do you want to update now? "
                    "Plasmashell may reload; a KWin library update waits for the next login."
                ),
                True,
                prompt=True,
            )
        finally:
            with self._update_lock:
                self._update_check_running = False
                self._update_last_checked = time.monotonic()

    def _advance_update_progress(self, line: str) -> None:
        low = line.lower()
        target_p = 0.0
        stage = ""
        if "applied " in low or "no runtime install" in low or "up to date" in low:
            target_p, stage = 0.95, "Finalizing update…"
        elif "plasmashell" in low or "restarting" in low or "files copied" in low:
            target_p, stage = 0.82, "Reloading services and Plasma…"
        elif "native audio" in low or "effect" in low or "outline" in low or "build" in low:
            target_p, stage = 0.62, "Updating wallpaper and modules…"
        elif "re-exec" in low or "venv" in low or "requirements" in low or "cava" in low:
            target_p, stage = 0.42, "Refreshing runtime dependencies…"
        elif "updating " in low or "fast-forward" in low or "file changed" in low or "files changed" in low:
            target_p, stage = 0.25, "Pulled latest changes…"
        if target_p <= 0.0:
            return
        changed = False
        with self._update_lock:
            if target_p > self._update_progress or (stage and stage != self._update_stage):
                self._update_progress = max(self._update_progress, target_p)
                if stage:
                    self._update_stage = stage
                changed = True
        if changed:
            self._emit_update_changed()

    def _watch_update(self, process, log_path: Path) -> None:
        try:
            if process.stdout is not None:
                for line in process.stdout:
                    append_update_log(log_path, "stdout", line)
                    self._advance_update_progress(line)
            code = process.wait()
            append_update_log(log_path, "exit", f"exit code {code}")
            if code == 0:
                rebuild_marker = HOME / ".local/share/kwin-alpha/lib.rebuild"
                try:
                    full_rebuild = rebuild_marker.read_text(encoding="utf-8").strip() == "full"
                except OSError:
                    full_rebuild = False
                with self._update_lock:
                    self._update_applied = True
                    self._update_needs_plasma_fix = False
                    self._update_can_apply = False
                    self._update_available = True
                    self._update_progress = 1.0
                    self._update_stage = "Done"
                    self._update_summary = (
                        "Update completed successfully. Log out and back in to load the updated KWin library."
                        if full_rebuild
                        else "Update completed successfully. KWin was not restarted by the updater."
                    )
            elif code == 42:
                with self._update_lock:
                    self._update_available = True
                    self._update_can_apply = True
                    self._update_needs_plasma_fix = True
                    self._update_progress = 0.0
                    self._update_stage = "Preflight failed"
                    self._update_summary = (
                        "Update stopped before modifying any files: plasmashell is running outside systemd "
                        "(plasma-plasmashell.service is inactive). Click 'Fix Plasma & Retry' to stop the "
                        f"manual plasmashell, start plasma-plasmashell.service, and retry. Log: {log_path}"
                    )
            else:
                with self._update_lock:
                    self._update_available = True
                    self._update_can_apply = True
                    self._update_needs_plasma_fix = False
                    self._update_progress = 0.0
                    self._update_stage = ""
                    self._update_summary = f"Update failed with exit {code}. See {log_path} for the actual output."
        except (OSError, subprocess.SubprocessError) as exc:
            with self._update_lock:
                self._update_available = True
                self._update_can_apply = True
                self._update_progress = 0.0
                self._update_stage = ""
                self._update_summary = f"Update output could not be read: {exc}. See {log_path}."
        finally:
            with self._update_lock:
                self._update_running = False
            self._emit_update_changed()

    @pyqtSlot(result=bool)
    def fixPlasmaAndRetryUpdate(self) -> bool:
        """Explicit user-confirmed recovery: stop manual plasmashell, start systemd service, retry update."""
        with self._update_lock:
            if self._update_running:
                return False
            self._update_running = True
            self._update_needs_plasma_fix = False
            self._update_progress = 0.05
            self._update_stage = "Restarting Plasma via systemd…"
            self._update_summary = "Stopping manual plasmashell and starting plasma-plasmashell.service…"
        self._emit_update_changed()

        def worker() -> None:
            log_path = update_log_path()
            try:
                append_update_log(log_path, "plasma-fix", "User confirmed manual plasmashell -> systemd recovery")
                subprocess.run(["pkill", "-u", str(os.getuid()), "-x", "plasmashell"],
                               capture_output=True, text=True, timeout=5, check=False)
                time.sleep(0.5)
                start = subprocess.run(["systemctl", "--user", "start", "plasma-plasmashell.service"],
                                       capture_output=True, text=True, timeout=20, check=False)
                append_update_log(log_path, "plasma-fix", f"systemctl start rc={start.returncode} {start.stderr.strip()}")
                active = False
                for _ in range(20):
                    chk = subprocess.run(["systemctl", "--user", "is-active", "--quiet", "plasma-plasmashell.service"],
                                         timeout=5, check=False)
                    if chk.returncode == 0:
                        active = True
                        break
                    time.sleep(0.25)
                if not active:
                    with self._update_lock:
                        self._update_running = False
                        self._update_needs_plasma_fix = True
                        self._update_progress = 0.0
                        self._update_stage = "Plasma restart failed"
                        self._update_summary = (
                            f"Could not start plasma-plasmashell.service via systemd. See {log_path}."
                        )
                    self._emit_update_changed()
                    return
                with self._update_lock:
                    self._update_running = False
                self.applyUpdate()
            except (OSError, subprocess.SubprocessError) as exc:
                with self._update_lock:
                    self._update_running = False
                    self._update_needs_plasma_fix = True
                    self._update_progress = 0.0
                    self._update_stage = "Plasma restart failed"
                    self._update_summary = f"Plasma recovery failed: {exc}. See {log_path}."
                self._emit_update_changed()

        threading.Thread(target=worker, daemon=True).start()
        return True

    @pyqtSlot(result=bool)
    def applyUpdate(self) -> bool:
        with self._update_lock:
            if self._update_running or not self._update_can_apply:
                return False
        candidates = [
            HOME / ".local/bin/kwin-asciiwake-update",
            Path("/usr/bin/kwin-asciiwake-update"),
        ]
        source = self._update_source()
        if source is not None:
            candidates.append(source / "update.sh")
        for candidate in candidates:
            if candidate.is_file() and os.access(candidate, os.X_OK):
                try:
                    # Initialize logging before spawning; otherwise a log error
                    # could leave an unobserved updater running.
                    log_path = update_log_path()
                    append_update_log(log_path, "process", f"Starting {candidate}")
                    cmd = [str(candidate)]
                    env = os.environ.copy()
                    systemd_run = shutil.which("systemd-run")
                    runtime_dir = env.get("XDG_RUNTIME_DIR", "")
                    if systemd_run and runtime_dir and (Path(runtime_dir) / "bus").exists():
                        env["ASCIIWAKE_UPDATE_SCOPED"] = "1"
                        cmd = [
                            systemd_run, "--user", "--scope", "--quiet", "--collect",
                            f"--unit=asciiwake-update-{int(time.time() * 1000)}",
                            "--", *cmd,
                        ]
                    process = subprocess.Popen(
                        cmd,
                        stdin=subprocess.DEVNULL,
                        stdout=subprocess.PIPE,
                        stderr=subprocess.STDOUT,
                        text=True,
                        start_new_session=True,
                        env=env,
                    )
                    with self._update_lock:
                        self._update_running = True
                        self._update_progress = 0.08
                        self._update_stage = "Starting updater…"
                        self._update_summary = f"Updating ASCII Wake… Output is logged to {log_path}"
                    self._emit_update_changed()
                    threading.Thread(
                        target=self._watch_update, args=(process, log_path), daemon=True).start()
                    return True
                except OSError:
                    return False
        return False

    @pyqtSlot(result="QVariantList")
    def fonts(self) -> list:
        return self._fonts

    @pyqtSlot(result=str)
    def font(self) -> str:
        return self._font

    @pyqtProperty(int, constant=True)
    def testTab(self) -> int:
        return self.test_tab

    @pyqtSlot()
    def startMove(self) -> None:
        window = self._window or QGuiApplication.focusWindow()
        if window is not None:
            window.startSystemMove()

    @pyqtSlot()
    def close(self) -> None:
        on_hide = getattr(self, "_on_hide_callback", None)
        if callable(on_hide):
            on_hide()
            return
        window = self._window or QGuiApplication.focusWindow()
        if window is not None:
            window.close()
        QGuiApplication.quit()

    def _installer_path(self) -> Path | None:
        candidates = [
            HOME / ".local/bin/asciiwake-installer",
            Path("/usr/bin/kwin-asciiwake-installer"),
        ]
        source = HOME / ".local/share/kwin-alpha/source"
        try:
            root = Path(source.read_text(encoding="utf-8").strip())
        except OSError:
            root = None
        if root is not None:
            candidates.append(root / "asciiwake-installer")
        candidates.append(Path(__file__).resolve().parent.parent / "asciiwake-installer")
        for candidate in candidates:
            if candidate.is_file() and os.access(candidate, os.X_OK):
                return candidate
        return None

    @pyqtSlot(result=bool)
    def openInstaller(self) -> bool:
        path = self._installer_path()
        if path is None:
            return False
        try:
            subprocess.Popen(
                [str(path)],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            return True
        except OSError:
            return False

    def _apply_font_to_window(self, family: str) -> None:
        if self._window is None:
            return
        try:
            items = self._window.findChildren(QObject)
        except Exception:
            return
        for item in items:
            try:
                font = item.property("font")
                if isinstance(font, QFont):
                    font.setFamily(family)
                    item.setProperty("font", font)
            except Exception:
                pass

    @pyqtSlot(str)
    def setFont(self, family: str) -> None:
        self._font = family
        QGuiApplication.setFont(QFont(family))
        self._apply_font_to_window(family)
        write_ui_config({"font": family})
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

    @pyqtSlot(result=str)
    def accentMode(self) -> str:
        mode = str(read_ui_config().get("accentMode", "off") or "off")
        return mode if mode in ("off", "auto", "manual") else "off"

    @pyqtSlot(result=str)
    def accentColor(self) -> str:
        return normalized_accent(str(read_ui_config().get("accentColor", ACCENT_FALLBACK)))
        # Note: normalized_accent falls back on malformed values.

    @pyqtSlot(str, result="QVariantMap")
    def wallpaperAccent(self, image: str) -> dict:
        return accent_preview(image)

    @staticmethod
    def _local_media_path(value: str) -> Path:
        text = str(value or "").strip()
        if not text:
            return Path("")
        if text.startswith("file://"):
            local = QUrl(text).toLocalFile()
            if local:
                return Path(local)
        return Path(text).expanduser()

    def video_preview(self, path: Path) -> Path | None:
        """Extract and cache one representative frame for a video preview."""
        try:
            info = path.stat()
        except OSError:
            return None
        cache = Path(os.environ.get("XDG_CACHE_HOME", str(HOME / ".cache"))) / "asciiwake-preview"
        cache.mkdir(mode=0o700, parents=True, exist_ok=True)
        os.chmod(cache, 0o700)
        key = hashlib.sha1(str(path.resolve()).encode("utf-8")).hexdigest()[:16]
        output = cache / f"{key}-{info.st_mtime_ns}-{info.st_size}.jpg"
        if output.is_file() and output.stat().st_size > 0:
            return output
        ffmpeg = shutil.which("ffmpeg")
        if not ffmpeg:
            return None
        temp = output.with_suffix(".tmp.jpg")
        for seek in ("0.5", "0"):
            try:
                temp.unlink(missing_ok=True)
            except OSError:
                pass
            try:
                subprocess.run(
                    [ffmpeg, "-v", "error", "-ss", seek, "-i", str(path),
                     "-frames:v", "1", "-vf",
                     "scale=480:-2:force_original_aspect_ratio=decrease",
                     "-q:v", "3", "-y", str(temp)],
                    capture_output=True, timeout=10, check=False)
            except (OSError, subprocess.SubprocessError):
                continue
            if temp.is_file() and temp.stat().st_size > 0:
                try:
                    temp.replace(output)
                except OSError:
                    return None
                # keep the preview cache small
                try:
                    files = sorted(cache.glob("*.jpg"), key=lambda item: item.stat().st_mtime, reverse=True)
                    for old in files[20:]:
                        old.unlink(missing_ok=True)
                except OSError:
                    pass
                return output
        try:
            temp.unlink(missing_ok=True)
        except OSError:
            pass
        return None

    @pyqtSlot(str, bool, result=str)
    def thumbnailUrl(self, path: str, video: bool) -> str:
        media = self._local_media_path(path)
        if not media.is_file():
            return ""
        if video:
            preview = self.video_preview(media)
            return preview.resolve().as_uri() if preview is not None else ""
        return media.resolve().as_uri()

    def accent_engine(self):
        """Loads the optional Darkwater/accent engine module if it is present."""
        if self._accent_engine_loaded:
            return self._accent_engine
        self._accent_engine_loaded = True
        path = HOME / ".local/bin/darkwater"
        if not path.is_file():
            return None
        try:
            loader = SourceFileLoader("asciiwake_accent_engine", str(path))
            spec = importlib.util.spec_from_loader(loader.name, loader)
            module = importlib.util.module_from_spec(spec)
            loader.exec_module(module)
            self._accent_engine = module
        except Exception:
            self._accent_engine = None
        return self._accent_engine

    def apply_accent_engine(self, color: str) -> bool:
        """Tries every Darkwater surface; missing targets are skipped."""
        engine = self.accent_engine()
        if engine is None:
            return False
        try:
            rgb = engine.parse_color(color)
            palette = engine.palette(rgb)
            if not self._accent_backup_done:
                try:
                    engine.backup(HOME)
                except Exception:
                    pass
                self._accent_backup_done = True
            try:
                engine.write_files(HOME, palette)
            except Exception:
                # A single unavailable surface must not abort the rest; the
                # engine itself skips missing templates, but be defensive.
                pass
            accent = engine.hx(palette["accent"])
            try:
                engine.live_reload(HOME, accent)
            except (Exception, SystemExit):
                return False
            return True
        except (Exception, SystemExit):
            return False

    @staticmethod
    def deskclear_path():
        candidates = [HOME / ".local/bin/deskclear"]
        found = shutil.which("deskclear")
        if found:
            candidates.append(Path(found))
        for path in candidates:
            if path.is_file() and os.access(path, os.X_OK):
                return path
        return None

    @pyqtSlot(result=bool)
    def deskClearAvailable(self) -> bool:
        return self.deskclear_path() is not None

    @pyqtSlot(result=bool)
    def deskClearHidden(self) -> bool:
        path = self.deskclear_path()
        if path is None:
            return False
        try:
            result = subprocess.run([str(path), "status"], capture_output=True,
                                    text=True, timeout=5, check=False)
            return result.returncode == 0 and result.stdout.strip().lower() == "hidden"
        except (OSError, subprocess.SubprocessError):
            return False

    @pyqtSlot(result=bool)
    def toggleDeskClear(self) -> bool:
        path = self.deskclear_path()
        if path is None:
            self._deskclear_message = "Desk Clear tool is not installed"
            return False
        try:
            result = subprocess.run([str(path), "toggle"], capture_output=True,
                                    text=True, timeout=120, check=False)
            output = (result.stdout or result.stderr or "").strip()
            hidden = self.deskClearHidden()
            self._deskclear_message = (f"Desktop icons {'hidden' if hidden else 'shown'}"
                                       if result.returncode == 0 else (output or "Desk Clear failed"))
            return result.returncode == 0
        except (OSError, subprocess.SubprocessError) as exc:
            self._deskclear_message = f"Desk Clear failed: {exc}"
            return False

    @pyqtSlot(result=str)
    def deskClearMessage(self) -> str:
        return self._deskclear_message

    @staticmethod
    def _qdbus6_bin() -> str:
        for name in ("qdbus6", "qdbus-qt6"):
            found = shutil.which(name)
            if found:
                return found
        if os.access("/usr/lib/qt6/bin/qdbus", os.X_OK):
            return "/usr/lib/qt6/bin/qdbus"
        return "qdbus6"

    @staticmethod
    def outline_plugin_path():
        return HOME / ".local/lib/qt6/plugins/kwin/effects/plugins/winborder43.so"

    def outline_loaded(self):
        try:
            result = subprocess.run([self._qdbus6_bin(), "org.kde.KWin", "/Effects",
                                     "org.kde.kwin.Effects.loadedEffects"],
                                    capture_output=True, text=True, timeout=5, check=False)
            if result.returncode == 0:
                return "winborder43" in result.stdout.split()
        except (OSError, subprocess.SubprocessError):
            pass
        return None

    @pyqtSlot(result=bool)
    def outlineAvailable(self) -> bool:
        return self.outline_plugin_path().is_file()

    @pyqtSlot(result=bool)
    def outlineEnabled(self) -> bool:
        loaded = self.outline_loaded()
        if loaded is not None:
            return loaded
        try:
            result = subprocess.run(["kreadconfig6", "--file", "kwinrc", "--group", "Plugins",
                                     "--key", "winborder43Enabled"],
                                    capture_output=True, text=True, timeout=5, check=False)
            return result.returncode == 0 and result.stdout.strip().lower() == "true"
        except (OSError, subprocess.SubprocessError):
            return False

    @pyqtSlot(result=bool)
    def toggleOutline(self) -> bool:
        if not self.outlineAvailable():
            self._outline_message = "Outline effect is not installed"
            return False
        target = not self.outlineEnabled()
        try:
            subprocess.run(["kwriteconfig6", "--file", "kwinrc", "--group", "Plugins",
                            "--key", "winborder43Enabled", "true" if target else "false", "--notify"],
                           capture_output=True, text=True, timeout=5, check=False)
            method = "loadEffect" if target else "unloadEffect"
            result = subprocess.run([self._qdbus6_bin(), "org.kde.KWin", "/Effects",
                                     "org.kde.kwin.Effects." + method, "winborder43"],
                                    capture_output=True, text=True, timeout=5, check=False)
            # KWin may auto-load/unload on the config change; loadEffect then
            # returns false because the effect is already in the requested
            # state. Verify the actual loaded state instead of the return text.
            if result.returncode != 0 or self.outlineEnabled() != target:
                self._outline_message = "Outline effect could not be " + ("enabled" if target else "disabled")
                return False
            self._outline_message = "Window outline " + ("enabled" if target else "disabled")
            return True
        except (OSError, subprocess.SubprocessError) as exc:
            self._outline_message = f"Outline toggle failed: {exc}"
            return False

    @pyqtSlot(result=str)
    def outlineMessage(self) -> str:
        return self._outline_message

    @pyqtSlot(str, str, result=bool)
    def applyAccent(self, mode: str, color: str) -> bool:
        if mode not in ("off", "auto", "manual"):
            mode = "off"
        if mode == "off":
            write_ui_config({"accentMode": "off"})
            return True
        target = normalized_accent(color) if mode == "manual" else accent_preview("")["hex"]
        if self.test_mode:
            write_ui_config({"accentMode": mode, "accentColor": target})
            return True
        if accent_matches(read_ui_config(), mode, target):
            return True
        if not self.test_mode:
            applied = self.apply_accent_engine(target)
            if not applied:
                applied = apply_kde_accent(target)
            if not applied:
                self._status = "System accent could not be applied"
                self.statusChanged.emit(self._status)
                return False
        write_ui_config({"accentMode": mode, "accentColor": target})
        return True

    @staticmethod
    def _recent_video_path(values: dict) -> str:
        return str(values.get("VideoLineSource") or values.get("VideoLoop") or "")

    @staticmethod
    def _clean_recent_entries(entries, current: str) -> list:
        if not isinstance(entries, list):
            return []
        clean = []
        seen = set()
        for entry in entries:
            if not isinstance(entry, dict):
                continue
            path = str(entry.get("path") or "")
            if not path or path == current or path in seen:
                continue
            clean.append(entry)
            seen.add(path)
            if len(clean) >= 6:
                break
        return clean

    def _normalize_recent(self, key: str, current: str) -> None:
        entries = read_ui_config().get(key, [])
        write_ui_config({key: self._clean_recent_entries(entries, current)})

    def _record_recent(self, key: str, path: str, snapshot: dict) -> None:
        if not path:
            return
        recents = read_ui_config().get(key, [])
        if not isinstance(recents, list):
            recents = []
        recents = [entry for entry in recents
                   if isinstance(entry, dict) and entry.get("path") != path]
        recents.insert(0, {"path": path, "settings": snapshot})
        write_ui_config({key: recents[:7]})

    @pyqtSlot(result="QVariantList")
    def recentImages(self) -> list:
        entries = read_ui_config().get("recentImages", [])
        return self._clean_recent_entries(entries, str(read_config().get("Image") or ""))

    @pyqtSlot(result="QVariantList")
    def recentVideos(self) -> list:
        entries = read_ui_config().get("recentVideos", [])
        return self._clean_recent_entries(entries, self._recent_video_path(read_config()))

    @pyqtSlot(str, result=bool)
    def save(self, text: str) -> bool:
        try:
            values = json.loads(text)
            if not isinstance(values, dict):
                raise ValueError("config is not an object")
            values = {key: values.get(key, default) for key, default in DEFAULTS.items()}
            values["MusicSplitMigrated"] = True
            old = read_config()
            snapshot = {key: old.get(key, DEFAULTS[key]) for key in DEFAULTS}
            old_image = str(old.get("Image") or "")
            if old_image and old_image != str(values.get("Image") or ""):
                self._record_recent("recentImages", old_image, snapshot)
            old_video = self._recent_video_path(old)
            if old_video and old_video != self._recent_video_path(values):
                self._record_recent("recentVideos", old_video, snapshot)
            self._normalize_recent("recentImages", str(values.get("Image") or ""))
            self._normalize_recent("recentVideos", self._recent_video_path(values))
            if TEST_SAVE:
                TEST_SAVE.write_text(json.dumps(values, sort_keys=True), encoding="utf-8")
            else:
                subprocess.run([self._qdbus6_bin(), "org.kde.plasmashell", "/PlasmaShell",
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

    @staticmethod
    def _presets_dir() -> Path:
        override = os.environ.get("AW_TEST_PRESETS_DIR", "").strip()
        return Path(override) if override else (HOME / ".config/asciiwake-presets")

    @staticmethod
    def _preset_slug(name: str) -> str:
        clean = "".join(ch if (ch.isalnum() or ch in "-_") else "-" for ch in name.strip().lower())
        clean = "-".join(part for part in clean.split("-") if part)[:64]
        return clean or "preset"

    @staticmethod
    def _validate_preset(name: str, raw_settings: dict,
                         require_existing_media: bool = True) -> dict:
        clean_name = str(name or "").strip()
        if not clean_name:
            raise ValueError("Enter a preset name first")
        if not isinstance(raw_settings, dict):
            raise ValueError("Preset settings must be an object")
        video_enabled = bool(raw_settings.get("VideoEnabled"))
        image = str(raw_settings.get("Image") or "").strip()
        video = str(raw_settings.get("VideoLineSource") or raw_settings.get("VideoLoop") or "").strip()
        if video_enabled:
            if not video:
                raise ValueError("Video preset requires a video file with video loop enabled")
            if require_existing_media and not Path(video).is_file():
                raise ValueError(f"Video file not found: {Path(video).name}")
            media = video
            media_kind = "video"
        else:
            if not image:
                raise ValueError("Preset must include an image (or enable video loop with a video)")
            if require_existing_media and not Path(image).is_file():
                raise ValueError(f"Image file not found: {Path(image).name}")
            media = image
            media_kind = "image"
        settings = {key: raw_settings.get(key, default) for key, default in DEFAULTS.items()}
        settings["Image"] = image
        if video_enabled:
            settings["VideoEnabled"] = True
            if not str(settings.get("VideoLineSource") or "").strip():
                settings["VideoLineSource"] = video
            if not str(settings.get("VideoLoop") or "").strip():
                settings["VideoLoop"] = video
        return {
            "version": 1,
            "name": clean_name,
            "mediaKind": media_kind,
            "media": media,
            "image": image,
            "video": video if video_enabled else "",
            "settings": settings,
        }

    def _find_preset_file(self, name: str) -> Path | None:
        target = str(name or "").strip()
        if not target:
            return None
        directory = self._presets_dir()
        if not directory.is_dir():
            return None
        for path in sorted(directory.glob("*.json")):
            try:
                data = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, json.JSONDecodeError):
                continue
            if isinstance(data, dict) and str(data.get("name") or "").strip() == target:
                return path
        candidate = directory / f"{self._preset_slug(target)}.json"
        return candidate if candidate.is_file() else None

    @pyqtSlot(result=str)
    def presetMessage(self) -> str:
        return self._preset_message

    @pyqtSlot(result="QVariantList")
    def listPresets(self) -> list:
        directory = self._presets_dir()
        if not directory.is_dir():
            return []
        items = []
        for path in sorted(directory.glob("*.json")):
            try:
                data = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, json.JSONDecodeError):
                continue
            if not isinstance(data, dict):
                continue
            raw_settings = data.get("settings")
            if not isinstance(raw_settings, dict):
                continue
            video_enabled = bool(raw_settings.get("VideoEnabled"))
            if video_enabled:
                media = str(data.get("video") or raw_settings.get("VideoLineSource")
                            or raw_settings.get("VideoLoop") or "").strip()
                media_kind = "video"
            else:
                media = str(data.get("image") or raw_settings.get("Image") or "").strip()
                media_kind = "image"
            name = str(data.get("name") or path.stem).strip()
            if not name or not media:
                continue
            items.append({
                "name": name,
                "mediaKind": media_kind,
                "media": media,
                "image": media,
                "imageName": Path(media).name,
                "exists": Path(media).is_file(),
            })
        items.sort(key=lambda item: item["name"].lower())
        return items

    @pyqtSlot(str, str, result=bool)
    def savePreset(self, name: str, settings_json: str) -> bool:
        try:
            raw = json.loads(settings_json)
            payload = self._validate_preset(name, raw, require_existing_media=True)
            directory = self._presets_dir()
            directory.mkdir(parents=True, exist_ok=True)
            existing = self._find_preset_file(payload["name"])
            target = existing if existing is not None else (directory / f"{self._preset_slug(payload['name'])}.json")
            target.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8")
            self._preset_message = f"Saved preset '{payload['name']}'"
            self.presetsChanged.emit()
            return True
        except Exception as exc:
            self._preset_message = str(exc)[:240]
            return False

    @pyqtSlot(str, result=str)
    def loadPreset(self, name: str) -> str:
        try:
            path = self._find_preset_file(name)
            if path is None:
                raise ValueError(f"Preset '{name}' not found")
            data = json.loads(path.read_text(encoding="utf-8"))
            raw_settings = data.get("settings") if isinstance(data, dict) else None
            if isinstance(data, dict) and isinstance(raw_settings, dict):
                raw_settings = dict(raw_settings)
                if not raw_settings.get("Image") and data.get("image"):
                    raw_settings["Image"] = data["image"]
                if raw_settings.get("VideoEnabled") and not (raw_settings.get("VideoLineSource") or raw_settings.get("VideoLoop")) and data.get("video"):
                    raw_settings["VideoLineSource"] = data["video"]
                    raw_settings["VideoLoop"] = data["video"]
            payload = self._validate_preset(str(data.get("name") or name), raw_settings, require_existing_media=True)
            self._preset_message = f"Loaded preset '{payload['name']}'"
            return json.dumps(payload["settings"])
        except Exception as exc:
            self._preset_message = str(exc)[:240]
            return ""

    @pyqtSlot(str, result=bool)
    def deletePreset(self, name: str) -> bool:
        try:
            path = self._find_preset_file(name)
            if path is None:
                self._preset_message = f"Preset '{name}' not found"
                return False
            path.unlink()
            self._preset_message = f"Deleted preset '{name}'"
            self.presetsChanged.emit()
            return True
        except OSError as exc:
            self._preset_message = str(exc)[:240]
            return False

    @pyqtSlot(str, str, str, result=bool)
    def exportPreset(self, name: str, settings_json: str, dest_path: str) -> bool:
        try:
            dest = str(dest_path or "").strip()
            if not dest:
                raise ValueError("Choose a destination file")
            raw = json.loads(settings_json)
            fallback_name = Path(dest).stem or "ASCII Wake Preset"
            payload = self._validate_preset(name or fallback_name, raw, require_existing_media=True)
            target = Path(dest)
            if target.suffix.lower() != ".json":
                target = target.with_suffix(".json")
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8")
            self._preset_message = f"Exported '{payload['name']}' to {target.name}"
            return True
        except Exception as exc:
            self._preset_message = str(exc)[:240]
            return False

    @pyqtSlot(str, result=str)
    def importPreset(self, src_path: str) -> str:
        try:
            src = Path(str(src_path or "").strip())
            if not src.is_file():
                raise ValueError("Preset file not found")
            data = json.loads(src.read_text(encoding="utf-8"))
            if not isinstance(data, dict):
                raise ValueError("Invalid preset file")
            if isinstance(data.get("settings"), dict):
                raw_settings = dict(data["settings"])
                if not raw_settings.get("Image") and data.get("image"):
                    raw_settings["Image"] = data["image"]
                if raw_settings.get("VideoEnabled") and not (raw_settings.get("VideoLineSource") or raw_settings.get("VideoLoop")) and data.get("video"):
                    raw_settings["VideoLineSource"] = data["video"]
                    raw_settings["VideoLoop"] = data["video"]
                name = str(data.get("name") or src.stem).strip()
            else:
                raw_settings = data
                name = src.stem
            payload = self._validate_preset(name, raw_settings, require_existing_media=True)
            directory = self._presets_dir()
            directory.mkdir(parents=True, exist_ok=True)
            target = directory / f"{self._preset_slug(payload['name'])}.json"
            target.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8")
            self._preset_message = f"Imported preset '{payload['name']}'"
            self.presetsChanged.emit()
            return json.dumps({"name": payload["name"], "settings": payload["settings"]})
        except Exception as exc:
            self._preset_message = str(exc)[:240]
            return ""


def main() -> int:
    os.environ["QT_QUICK_CONTROLS_STYLE"] = "Basic"
    os.environ["QT_QUICK_CONTROLS_BASIC_THEME"] = "Light"
    from PyQt6.QtQuickControls2 import QQuickStyle
    from PyQt6.QtGui import QColor, QPalette
    from PyQt6.QtCore import QEvent, QLockFile, QTimer
    from PyQt6.QtNetwork import QLocalServer, QLocalSocket

    class _ResidentCloseFilter(QObject):
        def __init__(self, on_hide):
            super().__init__()
            self._on_hide = on_hide

        def eventFilter(self, obj, event):
            if event.type() == QEvent.Type.Close:
                event.ignore()
                self._on_hide()
                return True
            return False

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
    single_instance = not bool(os.environ.get("AW_TEST_CONFIG"))
    quit_ms = int(os.environ.get("AW_TEST_QUIT_MS", "0"))
    shot = os.environ.get("AW_TEST_SHOT")
    idle_ms = int(os.environ.get("AW_SETTINGS_IDLE_MS", "120000"))
    resident_enabled = single_instance and not quit_ms and not shot and idle_ms > 0
    server_name = f"asciiwake-settings-{os.getuid()}"
    server = None
    instance_lock = None
    raise_target = {"view": None, "backend": None, "idle_timer": None}
    if single_instance:
        def notify_existing() -> bool:
            probe = QLocalSocket()
            probe.connectToServer(server_name)
            if not probe.waitForConnected(120):
                probe.abort()
                return False
            probe.write(b"raise")
            probe.flush()
            probe.waitForBytesWritten(120)
            probe.disconnectFromServer()
            return True

        if notify_existing():
            return 0
        lock_path = Path(os.environ.get("XDG_RUNTIME_DIR", str(HOME / ".cache"))) / f"asciiwake-settings-{os.getuid()}.lock"
        instance_lock = QLockFile(str(lock_path))
        instance_lock.setStaleLockTime(2000)
        if not instance_lock.tryLock(100):
            # Another launcher owns the lock and may still be loading QML.
            for _ in range(6):
                if notify_existing():
                    return 0
                time.sleep(0.07)
            # Safely remove only a genuinely stale lock (never steals a live PID).
            instance_lock.removeStaleLockFile()
            if not instance_lock.tryLock(50):
                if notify_existing():
                    return 0
                print(f"asciiwake-settings: could not acquire single-instance lock {lock_path}", file=sys.stderr)
                return 1
        server = QLocalServer()
        if not server.listen(server_name):
            QLocalServer.removeServer(server_name)
            server.listen(server_name)
        def raise_existing() -> None:
            while server.hasPendingConnections():
                connection = server.nextPendingConnection()
                try:
                    connection.readAll()
                except Exception:
                    pass
                idle_timer = raise_target["idle_timer"]
                if idle_timer is not None and idle_timer.isActive():
                    idle_timer.stop()
                b = raise_target["backend"]
                stamps = raise_target.get("stamps")
                stamp_paths = raise_target.get("stamp_paths")
                if stamps is not None and stamp_paths is not None:
                    current_stamps = []
                    for p in stamp_paths:
                        try:
                            st = p.stat()
                            current_stamps.append((st.st_mtime_ns, st.st_size))
                        except OSError:
                            current_stamps.append(None)
                    if current_stamps != stamps:
                        connection.disconnectFromServer()
                        server.close()
                        QLocalServer.removeServer(server_name)
                        if instance_lock is not None:
                            instance_lock.unlock()
                        try:
                            subprocess.Popen(
                                [sys.executable, str(Path(__file__).resolve()), *sys.argv[1:]],
                                stdin=subprocess.DEVNULL,
                                start_new_session=True,
                            )
                        except OSError:
                            pass
                        app.quit()
                        return
                if b is not None:
                    b.reloadRequested.emit()
                    b.checkUpdates()
                target = raise_target["view"]
                if target is not None:
                    target.showNormal()
                    target.show()
                    target.raise_()
                    target.requestActivate()
                    QTimer.singleShot(30, target.requestActivate)
                connection.disconnectFromServer()
        server.newConnection.connect(raise_existing)
    backend = Backend()
    backend.test_shot = ""
    view = QQuickView()
    icon_path = HOME / ".local/share/icons/hicolor/256x256/apps/asciiwake-settings.png"
    if icon_path.is_file():
        try:
            view.setIcon(QIcon(str(icon_path)))
        except Exception:
            pass
    view.setFlags(Qt.WindowType.FramelessWindowHint | Qt.WindowType.Window)
    view.setColor(QColor("#fbe7ea"))
    backend._window = view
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
    view.raise_()
    view.requestActivate()
    QTimer.singleShot(50, view.requestActivate)
    raise_target["view"] = view
    raise_target["backend"] = backend
    stamp_paths = [Path(__file__).resolve(), qml.resolve(), HOME / ".local/share/kwin-alpha/rev"]
    startup_stamps = []
    for p in stamp_paths:
        try:
            st = p.stat()
            startup_stamps.append((st.st_mtime_ns, st.st_size))
        except OSError:
            startup_stamps.append(None)
    raise_target["stamp_paths"] = stamp_paths
    raise_target["stamps"] = startup_stamps
    close_filter = None
    if resident_enabled:
        app.setQuitOnLastWindowClosed(False)
        idle_timer = QTimer()
        idle_timer.setSingleShot(True)
        idle_timer.setInterval(idle_ms)
        idle_timer.timeout.connect(app.quit)
        raise_target["idle_timer"] = idle_timer

        def hide_to_resident() -> None:
            if backend._update_applied:
                app.quit()
                return
            view.hide()
            idle_timer.start()

        backend._on_hide_callback = hide_to_resident
        close_filter = _ResidentCloseFilter(hide_to_resident)
        view.installEventFilter(close_filter)
    if quit_ms:
        QTimer.singleShot(quit_ms, app.quit)
    if shot:
        def capture() -> None:
            view.grabWindow().save(shot)
            app.quit()
        QTimer.singleShot(1600, capture)
    try:
        result = app.exec()
    finally:
        if server is not None:
            server.close()
            QLocalServer.removeServer(server_name)
        if instance_lock is not None:
            instance_lock.unlock()
    return result


if __name__ == "__main__":
    raise SystemExit(main())
