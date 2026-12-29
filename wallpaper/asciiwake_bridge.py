#!/usr/bin/env python3
"""KWin cursor bridge and ASCII converter for the asciiwake wallpaper.

- The KWin script calls org.fj.AsciiWake.SetCursor(x, y) and the bridge
  forwards it to WebSocket clients.
- QML sends {"convert": "<image>", "contrast", "hue", "saturation", "brightness"}
  to grade.py, then base.png and glyphcells.js. plasmashell restarts once.
  All four sliders at 0 leave the file unchanged. An empty path uses the
  current org.kde.image wallpaper.
"""
from __future__ import annotations

import ast
from bisect import bisect_left, insort
from collections import deque
import re
import signal as pysignal
import asyncio
import hashlib
import json
import math
import os
import shutil
import struct
import subprocess
import tempfile
import sys
import time
from pathlib import Path

from glyph_sets import GlyphSetError, get_glyph_set, clamp_glyph_set, normalize_color
from bridge_guard import (
    MAX_CLIENTS, MAX_CONVERT_PENDING, MAX_VIDEO_PENDING, RateGate,
    origin_rejected, state_file, write_private_json,
)

def read_cells(path: Path) -> dict:
    text = path.read_text(encoding="utf-8")
    # The reload token must describe content, not wall time. Otherwise an
    # unchanged conversion clears/reloads every QML texture and flickers.
    digest = hashlib.sha256(text.encode("utf-8"))
    for name in (
        "cell-color.png", "static-lut.png", "edge-atlas.png", "density-atlas.png",
        "glyph-index.png", "cell-occupancy.png", "cell-tile-reach.png",
    ):
        asset = PLUGIN / name
        if asset.is_file():
            digest.update(name.encode("utf-8"))
            digest.update(asset.read_bytes())
    cols = int(re.search(r"^var cols = (\d+);", text, re.M).group(1))
    rows = int(re.search(r"^var rows = (\d+);", text, re.M).group(1))
    chars = ast.literal_eval(re.search(r"^var chars = (.+);$", text, re.M).group(1))
    colors = json.loads(re.search(r"^var colors = (\[.*\]);$", text, re.M).group(1))
    out = {
        "cols": cols, "rows": rows, "chars": chars, "colors": colors,
        "reload": digest.hexdigest()[:16], "glyphSet": 0,
        "fontFamily": "DejaVu Sans Mono", "fontWeight": "bold",
        "fontScale": 1.2, "levels": 10, "ramp": " .:-=+*#%@",
        "randomGlyphs": False, "randomSeed": 0,
        "lineBackground": "#ffffff", "lineEdge": "#000000",
        "occupancyUseful": False,
        "tileUseful": False,
    }
    style = re.search(r"^var style = (\d+);", text, re.M)
    count = re.search(r"^var glyphCount = (\d+);", text, re.M)
    out["style"] = int(style.group(1)) if style else 0
    out["glyphCount"] = int(count.group(1)) if count else 0
    glyph_set = re.search(r"^var glyphSet = (\d+);", text, re.M)
    levels = re.search(r"^var levels = (\d+);", text, re.M)
    scale = re.search(r"^var fontScale = ([0-9.]+);", text, re.M)
    out["glyphSet"] = int(glyph_set.group(1)) if glyph_set else 0
    out["levels"] = int(levels.group(1)) if levels else 10
    out["fontScale"] = float(scale.group(1)) if scale else 1.2
    random_glyphs = re.search(r"^var randomGlyphs = true;", text, re.M)
    random_seed = re.search(r"^var randomSeed = (\d+);", text, re.M)
    out["randomGlyphs"] = bool(random_glyphs)
    out["occupancyUseful"] = re.search(r"^var occupancyUseful = true;", text, re.M) is not None
    out["tileUseful"] = re.search(r"^var tileUseful = true;", text, re.M) is not None
    # Older conversion caches predate cell-occupancy.png. Regenerate the tiny
    # static mask from cell-color.png once so music/static culling works
    # without a full image rebuild.
    occupancy_path = path.with_name("cell-occupancy.png")
    color_path = path.with_name("cell-color.png")
    if color_path.is_file():
        try:
            from PIL import Image
            image = Image.open(color_path).convert("RGB")
            pixels = list(image.getdata())
            has_black = any(r == 0 and g == 0 and b == 0 for r, g, b in pixels)
            if has_black and not occupancy_path.is_file():
                mask = Image.new("L", image.size)
                mask.putdata([255 if (r or g or b) else 0 for r, g, b in pixels])
                mask.save(occupancy_path)
            out["occupancyUseful"] = has_black and occupancy_path.is_file()
        except Exception as exc:
            print(f"asciiwake-bridge: occupancy fallback failed: {exc}", flush=True)
            out["occupancyUseful"] = False
    elif not occupancy_path.is_file():
        out["occupancyUseful"] = False
    if out.get("occupancyUseful") and color_path.is_file():
        tile_path = path.with_name("cell-tiles.png")
        reach_path = path.with_name("cell-tile-reach.png")
        if not tile_path.is_file() or not reach_path.is_file():
            try:
                from PIL import Image
                image = Image.open(color_path).convert("RGB")
                cols, rows = image.size
                tile_cols = (cols + 3) // 4
                tile_rows = (rows + 3) // 4
                tiles = bytearray(tile_cols * tile_rows)
                raw_rgb = image.tobytes()
                stride = cols * 3
                for y in range(rows):
                    ty_base = (y // 4) * tile_cols
                    row_off = y * stride
                    for x in range(cols):
                        p = row_off + x * 3
                        if raw_rgb[p] or raw_rgb[p + 1] or raw_rgb[p + 2]:
                            tiles[ty_base + (x // 4)] = 255
                if not tile_path.is_file():
                    mask = Image.new("L", (tile_cols, tile_rows))
                    mask.putdata(tiles)
                    mask.save(tile_path)
                if not reach_path.is_file():
                    packed = bytearray(tile_cols * tile_rows * 4)
                    for ty in range(tile_rows):
                        for tx in range(tile_cols):
                            near = 0
                            for yy in range(max(0, ty - 1), min(tile_rows, ty + 2)):
                                for xx in range(max(0, tx - 1), min(tile_cols, tx + 2)):
                                    near |= tiles[yy * tile_cols + xx]
                            offset = (ty * tile_cols + tx) * 4
                            packed[offset] = tiles[ty * tile_cols + tx]
                            packed[offset + 1] = near
                            packed[offset + 2] = near
                            packed[offset + 3] = 255
                    reach = Image.frombytes("RGBA", (tile_cols, tile_rows), bytes(packed))
                    reach.save(reach_path)
            except Exception as exc:
                print(f"asciiwake-bridge: tile occupancy fallback failed: {exc}", flush=True)
    out["randomSeed"] = int(random_seed.group(1)) if random_seed else 0
    for key, var, default in (("lineBackground", "lineBackground", "#ffffff"),
                              ("lineEdge", "lineEdge", "#000000")):
        match = re.search(rf"^var {var} = (.+);$", text, re.M)
        out[key] = normalize_color(ast.literal_eval(match.group(1)) if match else default, default)
    for key, var in (("fontFamily", "fontFamily"),
                     ("fontWeight", "fontWeight"), ("ramp", "ramp")):
        match = re.search(rf"^var {var} = (.+);$", text, re.M)
        if match:
            out[key] = ast.literal_eval(match.group(1))
    return out

import websockets
from dbus_next import Message
from dbus_next.aio import MessageBus
from dbus_next.service import ServiceInterface, method, signal

NAME = "org.fj.AsciiWake"
PATH = "/org/fj/AsciiWake"
WS_PORT = 8765
HOME = Path.home()


def gui_env() -> dict[str, str]:
    """Environment for launching GUI helpers from the systemd bridge service."""
    env = os.environ.copy()
    wanted = ("DISPLAY", "WAYLAND_DISPLAY", "XAUTHORITY", "XDG_RUNTIME_DIR",
              "DBUS_SESSION_BUS_ADDRESS")
    missing = [key for key in wanted if not env.get(key)]
    if missing:
        try:
            result = subprocess.run(["systemctl", "--user", "show-environment"],
                                    capture_output=True, text=True, timeout=5, check=False)
            for line in result.stdout.splitlines():
                if "=" not in line:
                    continue
                key, value = line.split("=", 1)
                if key in wanted and not env.get(key):
                    env[key] = value
        except (OSError, subprocess.SubprocessError):
            pass
    return env
TOOLS = Path(__file__).resolve().parent
PLUGIN = Path(os.environ.get("AW_PLUGIN",
    HOME / ".local/share/plasma/wallpapers/org.fj.asciiwake/contents/ui"))
ROOT = Path(os.environ.get("AW_ROOT", TOOLS.parent))
VENV = Path(os.environ.get("AW_VENV", ROOT / "venv/bin/python"))
if not VENV.is_file():
    VENV = Path(sys.executable)
def state_path() -> Path:
    override = os.environ.get("AW_STATE")
    return Path(override) if override else state_file()

def conversion_assets_present() -> bool:
    """A matching state hash is only valid while the generated files exist."""
    return all((PLUGIN / name).is_file() for name in (
        "base.png", "glyphcells.js", "glyph-index.png", "partial.png", "partial.json",
        "cell-color.png", "cell-occupancy.png", "static-lut.png",
    ))

APPLETS = Path(os.environ.get("AW_APPLETS",
    HOME / ".config/plasma-org.kde.plasma.desktop-appletsrc"))
COLS, ROWS, LIFT = 300, 101, 0.35
CLIENTS: set = set()
MOTION_CLIENTS: set = set()
PERF_WATCHERS: set = set()
CONVERT_LOCK = asyncio.Lock()
VIDEO_LOCK = asyncio.Lock()
CONVERT_PENDING = 0
VIDEO_PENDING = 0
VIDEO_GENERATION = 0
VIDEO_ACTIVE_KEY = ""


def load_video_cache(key: str) -> dict | None:
    """Read the persistent video sidecar only if source and outputs still match."""
    if not key:
        return None
    try:
        data = json.loads((PLUGIN / "video-cache.json").read_text())
        source = Path(data["source"])
        stat = source.stat()
        if (data.get("key") != key
                or int(data["mtime_ns"]) != stat.st_mtime_ns
                or int(data["size"]) != stat.st_size):
            return None
        if not Path(data["loop"]).is_file():
            return None
        if not data.get("direct", False) and not Path(data["index"]).is_file():
            return None
        return data
    except (OSError, KeyError, ValueError, TypeError, json.JSONDecodeError):
        return None


def save_video_cache(key: str, source: Path, loop: Path, index: Path | None,
                     direct: bool = False) -> dict:
    stat = source.stat()
    data = {"key": key, "source": str(source), "mtime_ns": stat.st_mtime_ns,
            "size": stat.st_size, "loop": str(loop),
            "index": str(index) if index else "", "direct": direct}
    target = PLUGIN / "video-cache.json"
    temporary = PLUGIN / "video-cache.json.tmp"
    temporary.write_text(json.dumps(data, sort_keys=True), encoding="utf-8")
    temporary.replace(target)
    return data


def cache_video_payload(data: dict) -> dict:
    return {"videoCache": True, "videoReady": data["loop"],
            "videoGlyphIndex": data["index"], "videoLineKey": data["key"],
            "videoDirect": data.get("direct", False), "source": data["source"]}


def prune_video_files(loop: Path, index: Path, mask: Path,
                      direct: Path | None = None) -> None:
    for pattern, current in (("video-loop-*.webp", loop),
                             ("video-line-index-*.webp", index),
                             ("video-line-direct-*.webp", direct),
                             ("video-mask-*.png", mask)):
        files = sorted(PLUGIN.glob(pattern), key=lambda p: p.stat().st_mtime, reverse=True)
        kept_previous = False
        for old in files:
            if old == current:
                continue
            # Keep at most one previous fallback beside the current hash.
            if not kept_previous:
                kept_previous = True
                continue
            old.unlink(missing_ok=True)
POLL_MIN, POLL_MAX, POLL_DEFAULT = 16, 33, 16
POLL_MS = POLL_DEFAULT
# Newest convert request seen. A request that was overtaken while it waited
# for the lock is dropped, so an Apply burst converts the final state once.
LATEST_CONVERT = 0
COVERED = False
_LAST_CURSOR = 0.0
ON_BATTERY: bool | None = None
PAUSED: bool | None = None
COVERING: bool = False
BATTERY_POLL_S = 5.0


async def read_on_battery(bus: MessageBus) -> bool | None:
    """UPower's OnBattery flag, or None when UPower is absent."""
    try:
        reply = await asyncio.wait_for(bus.call(Message(
            destination="org.freedesktop.UPower",
            path="/org/freedesktop/UPower",
            interface="org.freedesktop.DBus.Properties",
            member="Get",
            signature="ss",
            body=["org.freedesktop.UPower", "OnBattery"])), timeout=3)
        if reply.message_type.name == "ERROR" or not reply.body:
            return None
        return bool(reply.body[0].value)
    except Exception:
        return None


async def battery_loop(bus: MessageBus) -> None:
    global ON_BATTERY
    while True:
        value = await read_on_battery(bus)
        if value is not None and value != ON_BATTERY:
            ON_BATTERY = value
            print(f"asciiwake-bridge: on_battery={value}", flush=True)
            await broadcast({"battery": value})
        await asyncio.sleep(BATTERY_POLL_S)


def clamp_poll(value) -> int:
    try:
        n = int(value)
    except (TypeError, ValueError):
        return POLL_DEFAULT
    return max(POLL_MIN, min(POLL_MAX, n))


def note_poll(value) -> int:
    global POLL_MS
    POLL_MS = clamp_poll(value)
    return POLL_MS


def cursor_due() -> bool:
    # KWin samples at 8 ms; forward at the configured Sample ms interval.
    global _LAST_CURSOR
    now = time.monotonic()
    if (now - _LAST_CURSOR) * 1000 < POLL_MS:
        return False
    _LAST_CURSOR = now
    return True


async def broadcast(payload: dict, domain: str = "") -> None:
    targets = (MUSIC_CLIENTS if domain == "music" else
               MOTION_CLIENTS if domain == "motion" else CLIENTS)
    if not targets:
        return
    text = json.dumps(payload)
    for ws in list(targets):
        try:
            await ws.send(text)
        except Exception:
            CLIENTS.discard(ws)


class AudioAnalyzer:
    """Small PCM/Cava analyser with adaptive onset detection."""

    def __init__(self, sample_rate: int = 16000) -> None:
        import numpy as np
        self.np = np
        self.sample_rate = sample_rate
        self.window = np.hanning(512).astype(np.float32)
        hz = np.fft.rfftfreq(512, 1.0 / self.sample_rate)

        def _band_slice(lo: float, hi: float) -> slice:
            idx = np.flatnonzero((hz >= lo) & (hz < hi))
            return slice(int(idx[0]), int(idx[-1]) + 1) if idx.size else slice(0, 0)

        self._band_low = _band_slice(35, 220)
        self._band_mid = _band_slice(220, 2000)
        self._band_high = _band_slice(2000, 7000)
        self.previous_low = 0.0
        # Bounded ring-like storage avoids shifting 48 floats on every Cava
        # update. sorted_history maintains an O(log n) rolling median.
        self.history = deque(maxlen=48)
        self.sorted_history: list[float] = []
        self.flux_history = deque(maxlen=48)
        self.sorted_flux = []
        self.previous_bars = np.zeros(32, dtype=np.float32)
        self.log_bars = np.zeros(32, dtype=np.float32)
        self.bar_delta = np.zeros(32, dtype=np.float32)
        self.previous_flux = 0.0
        self.have_bars = False
        self.bar_count = 0
        self.last_beat = 0.0
        self.voice = 0.0
        self.voice_confidence = 0.0
        self.voice_active = False
        self.transient = 0.0
        self.onset_confidence = 0.0
        self.last_feature_time = 0.0

    @staticmethod
    def _smooth(value: float, target: float, attack: float, release: float) -> float:
        return value + (target - value) * (attack if target > value else release)

    def _feature_result(self, result: dict, features=None, now: float = 0.0) -> dict:
        """Add voice/transient envelopes without changing legacy level fields.

        Native descriptors are heuristic proxies, not source-separated stems.
        Cava has no PCM/stereo data, so its confidence intentionally stays low.
        """
        if features is None:
            # Cava fallback: keep a conservative display proxy, but do not
            # replace the historical mid-band fire behavior without PCM.
            total = max(1e-6, result["low"] + result["mid"] + result["high"])
            band = result["mid"] / total
            raw_voice = max(0.0, min(1.0, (band - 0.25) * 1.8))
            confidence = 0.25 * raw_voice
            self.voice = self._smooth(self.voice, raw_voice, 0.42, 0.12)
            self.voice_confidence = self._smooth(
                self.voice_confidence, confidence, 0.38, 0.10)
            if self.voice_active:
                self.voice_active = self.voice_confidence >= 0.20
            else:
                self.voice_active = self.voice_confidence >= 0.32
            result.update(voice=self.voice, voiceConfidence=self.voice_confidence,
                          voiceActive=self.voice_active, voiceNative=False,
                          brightness=max(0.0, min(1.0, (result["high"] + 0.5 * result["mid"]) / total)),
                          tonal=0.0)
            return result
        else:
            band, brightness, flatness, harmonic, zcr, mid = features[:6]
            tonal = max(0.0, min(1.0, (0.65 - flatness) / 0.50))
            speech_zcr = max(0.0, min(1.0, 1.0 - abs(zcr - 0.075) / 0.12))
            center = max(0.0, min(1.0, (mid - 0.35) / 0.60))
            band_score = max(0.0, min(1.0, (band - 0.12) / 0.60))
            # Flatness separates a narrow instrument tone from the broader
            # spectrum of speech; both very tonal and very noisy input score
            # low. Native flatness is much smaller than the old synthetic
            # fixtures, so use a permissive lower edge and cap noisy input.
            flat_score = (max(0.0, min(1.0, flatness / 0.015))
                          * max(0.0, min(1.0, (0.85 - flatness) / 0.65)))
            formant = max(0.0, min(1.0, 1.0 - abs(harmonic - 0.48) / 0.48))
            raw_voice = max(0.0, min(1.0,
                0.30 * band_score + 0.35 * flat_score + 0.15 * speech_zcr
                + 0.10 * formant + 0.10 * center))
            confidence = max(0.0, min(1.0,
                raw_voice * (0.25 + 0.75 * flat_score)
                * (0.75 + 0.25 * center) * (0.20 + 0.80 * formant)))
        self.voice = self._smooth(self.voice, raw_voice, 0.42, 0.12)
        self.voice_confidence = self._smooth(
            self.voice_confidence, confidence, 0.38, 0.10)
        # Two-state hysteresis avoids voice-gated effects flickering at threshold.
        if self.voice_active:
            self.voice_active = self.voice_confidence >= 0.20
        else:
            self.voice_active = self.voice_confidence >= 0.32
        flux = float(features[6]) if features is not None and len(features) > 6 else 0.0
        onset = max(0.0, min(1.0, flux / 0.65))
        self.transient = self._smooth(self.transient, onset, 0.70, 0.16)
        self.onset_confidence = max(onset, self.transient * 0.75)
        result.update(voice=self.voice, voiceConfidence=self.voice_confidence,
                      voiceActive=self.voice_active, voiceNative=True,
                      transient=self.transient,
                      onsetConfidence=self.onset_confidence,
                      brightness=max(0.0, min(1.0, float(brightness))),
                      tonal=tonal)
        return result

    def process(self, raw: bytes, now: float | None = None) -> dict:
        np = self.np
        if len(raw) != 512 * 2:
            return {"level": 0.0, "low": 0.0, "mid": 0.0, "high": 0.0, "beat": False}
        samples = np.frombuffer(raw, dtype="<i2").astype(np.float32) * (1.0 / 32768.0)
        if samples.size != 512 or not np.isfinite(samples).all():
            return {"level": 0.0, "low": 0.0, "mid": 0.0, "high": 0.0, "beat": False}
        now = time.monotonic() if now is None else float(now)
        level = math.sqrt(float(np.dot(samples, samples)) * (1.0 / 512.0))
        spec = np.fft.rfft(samples * self.window)
        power = spec.real * spec.real + spec.imag * spec.imag

        def band(sl: slice) -> float:
            selected = power[sl]
            # Hann window coherent gain is 0.5, so normalize by N * 0.25 = 128.
            return math.sqrt(float(selected.mean())) * (1.0 / 128.0) if selected.size else 0.0

        low = band(self._band_low)
        # Low-band onset over a rolling 1.5 s noise floor. A sustained tone
        # produces one beat; a later separated kick can retrigger it.
        sh = self.sorted_history
        n = len(sh)
        if n == 0:
            baseline = 0.0
        elif n & 1:
            baseline = sh[n >> 1]
        else:
            baseline = 0.5 * (sh[(n >> 1) - 1] + sh[n >> 1])
        onset = low - self.previous_low
        beat = (now - self.last_beat >= 0.24 and low >= 0.012
                and low >= max(0.012, baseline * 1.55)
                and onset >= max(0.006, baseline * 0.35))
        if beat:
            self.last_beat = now
        self.previous_low = low
        if len(self.history) == 48:
            old = self.history[0]
            sh.pop(bisect_left(sh, old))
        self.history.append(low)
        insort(sh, low)
        return {
            "level": min(1.0, level * 3.0), "low": min(1.0, low),
            "mid": min(1.0, band(self._band_mid)),
            "high": min(1.0, band(self._band_high)), "beat": beat,
            "levelRaw": min(1.0, level),
        }

    def process_bars(self, values, now: float | None = None, features=None,
                     scale: float = 96.0) -> dict:
        """Analyze Cava's raw ASCII bars (32 bars, 0..96) or pre-scaled floats."""
        np = self.np
        try:
            bars = np.fromiter(values, dtype=np.float32)
            if scale != 1.0:
                bars /= scale
        except (TypeError, ValueError):
            bars = np.zeros(32, dtype=np.float32)
        if bars.size < 8 or not np.isfinite(bars).all():
            return {"level": 0.0, "low": 0.0, "mid": 0.0, "high": 0.0, "beat": False}
        np.clip(bars, 0.0, 1.0, out=bars)
        n = max(8, min(32, bars.size))
        bars = bars[:n]
        low_end = max(1, n // 4)
        mid_end = max(low_end + 1, (n * 5) // 8)
        b_low = bars[:low_end]
        b_mid = bars[low_end:mid_end]
        b_high = bars[mid_end:]
        sq_low = float(np.dot(b_low, b_low))
        sq_mid = float(np.dot(b_mid, b_mid))
        sq_high = float(np.dot(b_high, b_high)) if b_high.size else 0.0
        # Visual bass keeps transient impact that a pure RMS average hides.
        # Beat detection below still uses the unmodified raw Cava bars.
        low = 0.80 * float(np.max(b_low)) + 0.20 * math.sqrt(sq_low / b_low.size)
        mid = math.sqrt(sq_mid / b_mid.size)
        high = math.sqrt(sq_high / b_high.size) if b_high.size else 0.0
        full_rms = math.sqrt((sq_low + sq_mid + sq_high) / n)
        now = time.monotonic() if now is None else float(now)
        # Log-compressed half-wave spectral flux catches a kick buried under
        # sustained bass without treating every RMS wobble as an onset. Reuse
        # arrays; Cava supplies 32 bars, but tolerate smaller test/legacy data.
        if self.have_bars and self.bar_count == n:
            np.log1p(bars, out=self.log_bars[:n])
            np.subtract(self.log_bars[:n], self.previous_bars[:n], out=self.bar_delta[:n])
            np.maximum(self.bar_delta[:mid_end], 0.0, out=self.bar_delta[:mid_end])
            flux = float(np.sum(self.bar_delta[:mid_end]))
        else:
            np.log1p(bars, out=self.log_bars[:n])
            flux = 0.0
        self.previous_bars[:n] = self.log_bars[:n]
        self.bar_count = n
        self.have_bars = True
        if self.sorted_flux:
            mid_index = len(self.sorted_flux) // 2
            flux_baseline = (self.sorted_flux[mid_index] if len(self.sorted_flux) % 2
                             else (self.sorted_flux[mid_index - 1] + self.sorted_flux[mid_index]) * 0.5)
        else:
            flux_baseline = 0.0
        # The conservative absolute floor rejects slow bass swells; the median
        # adapts to persistent loudness/Cava AGC. Constants still need live A/B.
        beat = (now - self.last_beat >= 0.24
                and flux >= max(0.10, flux_baseline * 1.6)
                and flux > self.previous_flux)
        if beat:
            self.last_beat = now
        self.previous_flux = flux
        if len(self.flux_history) == self.flux_history.maxlen:
            old = self.flux_history[0]
            old_index = bisect_left(self.sorted_flux, old)
            if old_index < len(self.sorted_flux) and self.sorted_flux[old_index] == old:
                self.sorted_flux.pop(old_index)
        insort(self.sorted_flux, flux)
        self.flux_history.append(flux)
        result = {
            "level": min(1.0, full_rms * 2.0), "low": low,
            "mid": mid, "high": high, "beat": beat,
            "levelRaw": min(1.0, full_rms),
        }
        if features is not None:
            features = (*features[:6], features[6] if len(features) > 6 else flux)
        return self._feature_result(result, features, now)


MUSIC_CLIENTS: set = set()
MUSIC_NATIVE_CLIENTS: set = set()
AUDIO_TASK = None
AUDIO_PROCESS = None
AUDIO_BEAT = 0
AUDIO_RATE = 16000
AUDIO_FRAME = 512
NATIVE_FRAME_BYTES = 140
NATIVE_FEATURE_FRAME_BYTES = 168
CAPTURE_BIN = TOOLS / "asciiwake-capture"
AUDIO_ZERO = {"level": 0.0, "low": 0.0, "mid": 0.0, "high": 0.0,
              "levelRaw": 0.0, "voice": 0.0, "voiceConfidence": 0.0,
              "voiceActive": False, "voiceNative": False,
              "transient": 0.0, "onsetConfidence": 0.0,
              "brightness": 0.0, "tonal": 0.0,
              "beat": 0, "pulse": False}


def audio_emit_allowed(now: float, last_emit: float, pending_pulse: bool,
                       interval: float = 0.045) -> bool:
    """Beats bypass the analog emit throttle; levels remain rate-limited."""
    return bool(pending_pulse) or now - last_emit >= interval


def audio_should_run(music_clients, paused: bool, covered: bool = False) -> bool:
    """Whether Cava should be running.

    `covered` is cursor-over-window, not wallpaper occlusion. Music under a
    window must keep working, so it does not gate audio. True surface
    occlusion is not available from KWin; wallpaper_occluded() is the hook.
    """
    del covered
    return bool(music_clients) and not bool(paused)


def wallpaper_occluded() -> None:
    """HOOK: no reliable signal that the wallpaper surface is fully hidden.

    Do not substitute COVERED. Return None until KWin reports visibility.
    """
    return None


def audio_relevant() -> bool:
    return audio_should_run(MUSIC_CLIENTS, bool(PAUSED), bool(COVERED))


def apply_music_interest(ws, enabled: bool) -> bool:
    """Add or drop one music client. True only when membership changed."""
    had = ws in MUSIC_CLIENTS
    if enabled:
        MUSIC_CLIENTS.add(ws)
    else:
        MUSIC_CLIENTS.discard(ws)
    return had != (ws in MUSIC_CLIENTS)


def parse_native_capture_frame(raw: bytes):
    """Parse legacy 140-byte or extended 168-byte native-helper frames.

    Extension: seven f32 values voice-band ratio, brightness, flatness,
    spectral concentration, zero-crossing rate, stereo mid ratio and flux.
    """
    if len(raw) not in (NATIVE_FRAME_BYTES, NATIVE_FEATURE_FRAME_BYTES):
        return None
    bars = struct.unpack_from("<32f", raw, 0)
    features = struct.unpack_from("<7f", raw, 140) if len(raw) == NATIVE_FEATURE_FRAME_BYTES else ()
    if not all(math.isfinite(value) for value in (*bars, *features)):
        return None
    beat = bool(struct.unpack_from("<I", raw, 128)[0])
    clean = [min(1.0, max(0.0, value)) for value in bars]
    if features:
        clamped = tuple(min(1.0, max(0.0, value)) for value in features[:6])
        flux = max(0.0, features[6]) if len(features) > 6 else 0.0
        return clean, beat, (*clamped, flux)
    return clean, beat, None


def native_capture_extended(capture_bin=None) -> bool:
    binary = Path(capture_bin) if capture_bin is not None else CAPTURE_BIN
    marker = Path(str(binary) + ".features")
    try:
        return marker.read_text(encoding="utf-8").strip() == "2"
    except OSError:
        return False


def native_capture_requested() -> bool:
    """Use the optional helper only when requested and installed/executable."""
    return (bool(MUSIC_NATIVE_CLIENTS)
            and CAPTURE_BIN.is_file()
            and os.access(CAPTURE_BIN, os.X_OK))


def apply_native_capture_interest(ws, enabled: bool) -> bool:
    had = ws in MUSIC_NATIVE_CLIENTS
    if enabled:
        MUSIC_NATIVE_CLIENTS.add(ws)
    else:
        MUSIC_NATIVE_CLIENTS.discard(ws)
    return had != (ws in MUSIC_NATIVE_CLIENTS)


def client_report() -> dict:
    return {
        "musicClients": len(MUSIC_CLIENTS),
        "occlusion": wallpaper_occluded(),
    }


async def default_sink_monitor() -> str:
    """Resolve the current output's monitor, never a microphone source."""
    process = None
    try:
        process = await asyncio.create_subprocess_exec(
            "pactl", "get-default-sink", stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.DEVNULL)
        stdout, _ = await asyncio.wait_for(process.communicate(), timeout=2)
        sink = stdout.decode(errors="replace").strip()
        if process.returncode == 0 and sink:
            return sink if sink.endswith(".monitor") else sink + ".monitor"
    except (OSError, asyncio.TimeoutError):
        await stop_audio_process(process)
    return ""


def cava_config(monitor: str) -> str:
    return f"""[general]
framerate=30
bars=32
autosens=1
lower_cutoff_freq=50
higher_cutoff_freq=10000
sleep_timer=5
sensitivity=100
[input]
method=pulse
source={monitor}
sample_rate=48000
sample_bits=16
channels=2
autoconnect=2
remix=1
virtual=1
[output]
channels=mono
mono_option=average
reverse=0
method=raw
raw_target=/dev/stdout
data_format=ascii
ascii_max_range=96
waveform=0
[smoothing]
noise_reduction=77
monstercat=0
waves=0
"""


async def stop_audio_process(process) -> None:
    if process is None:
        return
    if process.returncode is None:
        try:
            process.terminate()
        except ProcessLookupError:
            pass
    try:
        await asyncio.wait_for(process.wait(), timeout=1)
    except asyncio.TimeoutError:
        try:
            process.kill()
        except ProcessLookupError:
            pass
        await process.wait()


def audio_needs_restart() -> bool:
    """True when a client still wants audio but the monitor task is gone."""
    if not audio_relevant():
        return False
    task = AUDIO_TASK
    return task is None or task.done()


def nudge_audio() -> bool:
    """Restart a dead monitor only. A running Cava task is left alone."""
    if not audio_needs_restart():
        return False
    refresh_audio()
    return True


def refresh_audio() -> None:
    """Start one monitor task only for enabled, visible, unpaused clients."""
    global AUDIO_TASK, AUDIO_PROCESS
    if audio_relevant():
        if AUDIO_TASK is None or AUDIO_TASK.done():
            AUDIO_TASK = asyncio.get_running_loop().create_task(audio_loop())
    else:
        if AUDIO_TASK is not None and not AUDIO_TASK.done():
            AUDIO_TASK.cancel()
        if AUDIO_PROCESS is not None and AUDIO_PROCESS.returncode is None:
            try:
                AUDIO_PROCESS.terminate()
            except ProcessLookupError:
                pass


def restart_audio() -> None:
    """Restart the capture task after switching the optional backend."""
    if AUDIO_TASK is not None and not AUDIO_TASK.done():
        AUDIO_TASK.cancel()
    refresh_audio()


async def audio_loop() -> None:
    global AUDIO_PROCESS, AUDIO_TASK, AUDIO_BEAT
    process = None
    try:
        analyzer = AudioAnalyzer(AUDIO_RATE)
        last_emit = 0.0
        pending_pulse = False
        last_native_pulse = 0.0
        config_path = None
        use_native = native_capture_requested()
        # The build writes a marker next to the helper. Never guess a frame size
        # from the next frame's floats: a legacy 140-byte helper would be
        # desynchronized by consuming its next bars.
        native_extended = native_capture_extended()

        async def read_native_frame(stream):
            size = NATIVE_FEATURE_FRAME_BYTES if native_extended else NATIVE_FRAME_BYTES
            return await asyncio.wait_for(stream.readexactly(size), timeout=2)

        async def publish(result: dict, beat: bool) -> None:
            nonlocal last_emit, pending_pulse
            global AUDIO_BEAT
            pending_pulse = bool(beat) or pending_pulse
            now = time.monotonic()
            if not audio_emit_allowed(now, last_emit, pending_pulse):
                return
            last_emit = now
            pulse = pending_pulse
            pending_pulse = False
            if pulse:
                AUDIO_BEAT += 1
            result["beat"] = AUDIO_BEAT
            result["pulse"] = pulse
            await broadcast({"audio": result}, "music")

        while audio_relevant():
            if use_native:
                try:
                    process = await asyncio.create_subprocess_exec(
                        str(CAPTURE_BIN),
                        stdout=asyncio.subprocess.PIPE,
                        stderr=asyncio.subprocess.DEVNULL)
                    AUDIO_PROCESS = process
                    while audio_relevant() and process.returncode is None:
                        raw = await read_native_frame(process.stdout)
                        parsed = parse_native_capture_frame(raw)
                        if parsed is None:
                            continue
                        bars, beat, features = parsed
                        result = analyzer.process_bars(
                            bars, features=features, scale=1.0)
                        # The Rust fast-onset helper catches sharp transients,
                        # while the analyzer's spectral-flux detector catches
                        # dense/continuous hardtekk patterns the helper misses.
                        # Keep both so fast beats do not disappear.
                        analyzer_beat = bool(result.pop("beat", False))
                        pulse = bool(beat or analyzer_beat)
                        if pulse:
                            pulse_now = time.monotonic()
                            if pulse_now - last_native_pulse < 0.12:
                                pulse = False
                            else:
                                last_native_pulse = pulse_now
                        await publish(result, pulse)
                except (OSError, asyncio.TimeoutError, asyncio.IncompleteReadError,
                        ValueError):
                    await broadcast({"audio": dict(AUDIO_ZERO)}, "music")
                finally:
                    await stop_audio_process(process)
                    AUDIO_PROCESS = None
                    process = None
                if not audio_relevant():
                    break
                # A missing/crashed helper falls back to Cava for this task.
                use_native = False
                continue

            monitor = await default_sink_monitor()
            if not monitor or not shutil.which("cava"):
                await broadcast({"audio": dict(AUDIO_ZERO)}, "music")
                await asyncio.sleep(2)
                continue
            try:
                handle = tempfile.NamedTemporaryFile("w", suffix=".conf", delete=False)
                config_path = handle.name
                with handle:
                    handle.write(cava_config(monitor))
                process = await asyncio.create_subprocess_exec(
                    "cava", "-p", config_path,
                    stdout=asyncio.subprocess.PIPE,
                    stderr=asyncio.subprocess.DEVNULL)
                AUDIO_PROCESS = process
                while audio_relevant() and process.returncode is None:
                    line = await asyncio.wait_for(process.stdout.readline(), timeout=2)
                    if not line:
                        break
                    text = line.decode(errors="replace").strip()
                    bars = [part for part in text.split(";") if part.strip()]
                    if len(bars) < 8:
                        continue
                    result = analyzer.process_bars(bars)
                    beat = bool(result.pop("beat"))
                    await publish(result, beat)
            except (OSError, asyncio.TimeoutError, ValueError):
                await broadcast({"audio": dict(AUDIO_ZERO)}, "music")
            finally:
                await stop_audio_process(process)
                AUDIO_PROCESS = None
                process = None
                if config_path:
                    try:
                        Path(config_path).unlink(missing_ok=True)
                    except OSError:
                        pass
                    config_path = None
            if audio_relevant():
                await asyncio.sleep(1)
    except asyncio.CancelledError:
        raise
    except Exception:
        # Audio is optional: missing numpy/PulseAudio must not stop the bridge.
        pass
    finally:
        await stop_audio_process(process)
        AUDIO_PROCESS = None
        AUDIO_TASK = None
        await broadcast({"audio": dict(AUDIO_ZERO)}, "music")
        # A rapid off/on toggle can call refresh_audio() while the cancelled
        # task is still unwinding. Restart once it has actually finished.
        if audio_relevant():
            refresh_audio()


class Cursor(ServiceInterface):
    def __init__(self) -> None:
        super().__init__(NAME)

    @signal()
    def Cursor(self, x: "i", y: "i") -> "ii":
        return [int(x), int(y)]

    @signal()
    def Click(self, x: "i", y: "i") -> "ii":
        return [int(x), int(y)]

    @method()
    def SetCursor(self, x: "i", y: "i") -> "s":
        if cursor_due():
            self.Cursor(int(x), int(y))
            asyncio.get_running_loop().create_task(broadcast({"x": int(x), "y": int(y)}, "motion"))
        return ""

    @method()
    def Ping(self) -> "s":
        return "pong"

    @signal()
    def Paused(self, paused: "b") -> "b":
        return bool(paused)

    @method()
    def SetPaused(self, paused: "b") -> "s":
        global PAUSED
        value = bool(paused)
        if value == PAUSED:
            return ""
        PAUSED = value
        self.Paused(value)
        asyncio.get_running_loop().create_task(broadcast({"paused": value}))
        refresh_audio()
        print(f"asciiwake-bridge: paused={value}", flush=True)
        return ""

    @method()
    def SetClick(self, x: "i", y: "i") -> "s":
        self.Click(int(x), int(y))
        asyncio.get_running_loop().create_task(broadcast({
            "click": True, "x": int(x), "y": int(y)}, "motion"))
        return ""

    @method()
    def SetCovered(self, covered: "b") -> "s":
        global COVERED
        value = bool(covered)
        if value == COVERED:
            return ""
        COVERED = value
        # Cursor-over-window only. Do not start or stop Cava from this.
        print(f"asciiwake-bridge: covered={value} occlusion={wallpaper_occluded()}", flush=True)
        asyncio.get_running_loop().create_task(broadcast({"covered": value}))
        return ""

    @method()
    def SetCovering(self, covering: "b") -> "s":
        global COVERING
        value = bool(covering)
        if value == COVERING:
            return ""
        COVERING = value
        # Music-only covering pause. Do not touch pointer coverage or video.
        asyncio.get_running_loop().create_task(broadcast({"covering": value}))
        return ""

    @method()
    def ToggleMicMute(self) -> "s":
        """Toggle the default PipeWire source from the KWin mic-mute shortcut."""
        try:
            subprocess.run(
                ["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                timeout=2, check=False)
        except (OSError, subprocess.SubprocessError):
            pass
        return ""

    @method()
    def Note(self, text: "s") -> "s":
        print(f"asciiwake-script: {text}", flush=True)
        return ""


def current_wallpaper() -> str:
    """Last org.kde.image wallpaper from the Plasma config."""
    try:
        text = APPLETS.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""
    section = ""
    found = ""
    for line in text.splitlines():
        if line.startswith("[") and line.endswith("]"):
            section = line
        elif line.startswith("Image=") and "org.kde.image" in section:
            found = line.split("=", 1)[1].strip()
    return found


def resolve_image(image: str) -> str:
    """The configured file can be stale; search the wallpaper directory."""
    if not image:
        return ""
    if image.startswith("file://"):
        image = image[7:]
    p = Path(image)
    candidates = [p,
                  p.parent / "wallpaper" / p.name,
                  Path.home() / "Schreibtisch/wallpaper" / p.name]
    for cand in candidates:
        if cand.is_file():
            return str(cand)
    # Do not guess another image when the configured file disappeared: that
    # silently replaces the wallpaper with whatever happens to be newest in
    # the picture folder. Keep the missing path so the converter reports it.
    return image


def clamp_grade(value, lo: int, hi: int) -> int:
    try:
        n = int(value)
    except (TypeError, ValueError):
        return 0
    return max(lo, min(hi, n))

def clamp_cols(value) -> int:
    try:
        n = int(value)
    except (TypeError, ValueError):
        return 300
    return max(24, min(300, n))


def clamp_rows(value) -> int:
    try:
        n = int(value)
    except (TypeError, ValueError):
        return 0
    return max(0, min(300, n))


def clamp_pixel(value) -> int:
    try:
        n = int(value)
    except (TypeError, ValueError):
        return 0
    return 0 if n <= 0 else max(64, min(8192, n))


def clamp_style(value) -> int:
    try:
        n = int(value)
    except (TypeError, ValueError):
        return 0
    return n if n in (0, 1, 2, 3) else 0


def clamp_random_glyphs(value, style: int = 0) -> bool:
    enabled = value is True or str(value).lower() == "true" or str(value) == "1"
    return enabled and clamp_style(style) in (0, 2)


def clamp_partial_style(value) -> int:
    try:
        n = int(value)
    except (TypeError, ValueError):
        return 0
    return n if 0 <= n < 18 else 0


def clamp_edge_threshold(value) -> int:
    try:
        n = int(value)
    except (TypeError, ValueError):
        return 3
    return max(1, min(12, n))


def clamp_edge_colors(value) -> int:
    try:
        n = int(value)
    except (TypeError, ValueError):
        return 8
    return max(2, min(8, n))


def clamp_line_art_effect(value) -> int:
    try:
        index = int(value)
    except (TypeError, ValueError, OverflowError):
        return 0
    return index if index in (0, 1, 2) else 0


def clamp_sobel_strength(value) -> float:
    try:
        strength = float(value)
    except (TypeError, ValueError, OverflowError):
        return 1.2
    return max(0.0, min(4.0, strength)) if math.isfinite(strength) else 1.2


def clamp_sobel_threshold(value) -> float:
    try:
        threshold = float(value)
    except (TypeError, ValueError, OverflowError):
        return 0.12
    return max(0.0, min(1.0, threshold)) if math.isfinite(threshold) else 0.12


def clamp_line_art_glyphs(value) -> bool:
    if value is None:
        return True
    if isinstance(value, str):
        return value.strip().lower() not in ("false", "0", "off", "no")
    return bool(value)


def clamp_line_art_glyph_set(value) -> int:
    try:
        index = int(value)
    except (TypeError, ValueError, OverflowError):
        return 0
    return index if 0 <= index <= 5 else 0


def state_hash(image: str, contrast: int = 0, hue: int = 0, saturation: int = 0,
               brightness: int = 0, cols: int = 300, rects: int = 18, real: int = 50,
               nonce: int = 0, style: int = 0, rows: int = 0,
               edge_threshold: int = 3, edge_colors: int = 8,
                 partial_style: int = 0, glyph_set: int = 0,
                  random_glyphs: bool = False, pixel_width: int = 0,
                  pixel_height: int = 0, line_background: str = "#ffffff",
                  line_edge: str = "#000000", line_art_effect: int = 0,
                  sobel_strength: float = 1.2, sobel_threshold: float = 0.12,
                  line_art_glyphs: bool = True,
                  line_art_glyph_set: int = 0) -> str:
    try:
        mtime = int(Path(image).stat().st_mtime)
    except OSError:
        mtime = 0
    cols = clamp_cols(cols)
    style = clamp_style(style)
    partial_style = clamp_partial_style(partial_style)
    glyph_set = clamp_glyph_set(glyph_set)
    base = f"{image}:{mtime}:{cols}:rows:{clamp_rows(rows)}:fit:{rects}:{real}:{nonce}"
    # Style 0 keeps the old hash so an unchanged shaded image is not rebuilt.
    # Edge sliders are part of the hash only when an edge style is selected.
    if style:
        base += (
            f":style:{style}:et:{clamp_edge_threshold(edge_threshold)}"
            f":ec:{clamp_edge_colors(edge_colors)}"
        )
    # Keep the pre-PartialStyle hash unchanged for the default mosaic.
    if partial_style:
        base += f":partial-style:{partial_style}"
    # Preserve the pre-GlyphSet hash for the default ASCII ramp.
    if glyph_set:
        base += f":glyph-set:{glyph_set}"
    if clamp_random_glyphs(random_glyphs, style):
        base += ":random-glyphs:1"
    pixel_width, pixel_height = clamp_pixel(pixel_width), clamp_pixel(pixel_height)
    if pixel_width and pixel_height:
        base += f":pixels:{pixel_width}x{pixel_height}"
    if style == 3:
        base += f":line:{normalize_color(line_background, '#ffffff')}:{normalize_color(line_edge, '#000000')}"
        effect = clamp_line_art_effect(line_art_effect)
        if effect == 1:
            base += (f":sobel:{clamp_sobel_strength(sobel_strength):.6g}"
                     f":{clamp_sobel_threshold(sobel_threshold):.6g}")
        elif effect == 2:
            base += (f":scharr:{clamp_sobel_strength(sobel_strength):.6g}"
                     f":{clamp_sobel_threshold(sobel_threshold):.6g}")
        if not clamp_line_art_glyphs(line_art_glyphs):
            base += ":direct"
        elif clamp_line_art_glyph_set(line_art_glyph_set):
            base += f":lgs:{clamp_line_art_glyph_set(line_art_glyph_set)}"
    if contrast or hue or saturation or brightness:
        base += f":{contrast}:{hue}:{saturation}"
        if brightness:
            base += f":{brightness}"
    return hashlib.sha256(base.encode()).hexdigest()


def convert_blocking(image: str, contrast: int = 0, hue: int = 0, saturation: int = 0,
                     brightness: int = 0, cols: int = 300, rects: int = 18, real: int = 50,
                     nonce: int = 0, style: int = 0, rows: int = 0,
                     edge_threshold: int = 3,
                     edge_colors: int = 8,
                      partial_style: int = 0, glyph_set: int = 0,
                       random_glyphs: bool = False, pixel_width: int = 0,
                       pixel_height: int = 0, line_background: str = "#ffffff",
                       line_edge: str = "#000000", line_art_effect: int = 0,
                       sobel_strength: float = 1.2,
                       sobel_threshold: float = 0.12,
                       line_art_glyphs: bool = True,
                       line_art_glyph_set: int = 0) -> tuple[bool, str]:
    image = resolve_image(image)
    contrast = clamp_grade(contrast, -100, 100)
    hue = clamp_grade(hue, -180, 180)
    saturation = clamp_grade(saturation, -100, 100)
    brightness = clamp_grade(brightness, -100, 100)
    style = clamp_style(style)
    partial_style = clamp_partial_style(partial_style)
    glyph_set = clamp_glyph_set(glyph_set)
    random_glyphs = clamp_random_glyphs(random_glyphs, style)
    line_background = normalize_color(line_background, "#ffffff")
    line_edge = normalize_color(line_edge, "#000000")
    line_art_effect = clamp_line_art_effect(line_art_effect)
    sobel_strength = clamp_sobel_strength(sobel_strength)
    sobel_threshold = clamp_sobel_threshold(sobel_threshold)
    line_art_glyphs = clamp_line_art_glyphs(line_art_glyphs)
    line_art_glyph_set = (clamp_line_art_glyph_set(line_art_glyph_set)
                          if line_art_glyphs else 0)
    pixel_width, pixel_height = clamp_pixel(pixel_width), clamp_pixel(pixel_height)
    try:
        get_glyph_set(glyph_set)
    except GlyphSetError as exc:
        return False, str(exc)
    edge_threshold = clamp_edge_threshold(edge_threshold)
    edge_colors = clamp_edge_colors(edge_colors)
    if not image:
        return False, "no image"
    src = Path(image)
    if not src.is_file():
        return False, f"Image missing: {image}"
    digest = state_hash(image, contrast, hue, saturation, brightness, cols, rects, real, nonce,
                        style, rows, edge_threshold, edge_colors, partial_style, glyph_set,
                        random_glyphs, pixel_width, pixel_height, line_background, line_edge,
                        line_art_effect, sobel_strength, sobel_threshold, line_art_glyphs,
                        line_art_glyph_set)
    try:
        state = state_path()
        if state.is_file() and not state.is_symlink() and json.loads(state.read_text()).get("hash") == digest:
            if conversion_assets_present():
                return True, "unchanged"
            print("asciiwake-bridge: generated assets missing, rebuilding", flush=True)
    except Exception:
        pass
    work = src
    if contrast or hue or saturation or brightness:
        graded = PLUGIN / ".graded.png"
        done = subprocess.run(
            [str(VENV), str(TOOLS / "grade.py"), str(src), str(graded),
             "--contrast", str(contrast), "--hue", str(hue),
             "--saturation", str(saturation), "--brightness", str(brightness)],
            capture_output=True, text=True, timeout=180,
        )
        if done.returncode != 0:
            return False, f"grade.py: {(done.stderr or done.stdout or 'failed')[-300:]}"
        work = graded
    png = PLUGIN / "base.png"
    partial = PLUGIN / "partial.png"
    cells = PLUGIN / "glyphcells.js"
    common = ["--cols", str(clamp_cols(cols)), "--rows", str(clamp_rows(rows)), "--lift", str(LIFT)]
    common += ["--glyph-set", str(glyph_set)]
    if random_glyphs:
        common += ["--random-glyphs"]
    if style == 3:
        common += ["--line-background", line_background, "--line-edge", line_edge]
        common += ["--line-art-effect", str(line_art_effect),
                   "--sobel-strength", str(sobel_strength),
                   "--sobel-threshold", str(sobel_threshold),
                   "--line-art-glyphs" if line_art_glyphs else "--no-line-art-glyphs",
                   "--line-art-glyph-set", str(line_art_glyph_set)]
    atlas_args = [str(VENV), str(TOOLS / "glyph_atlas.py"),
                  "--glyph-set", str(glyph_set), "--out", str(PLUGIN / "density-atlas.png")]
    if random_glyphs:
        atlas_args += ["--random-glyphs"]
    atlas = subprocess.run(
        atlas_args,
        capture_output=True, text=True, timeout=180,
    )
    if atlas.returncode != 0:
        return False, f"glyph_atlas.py: {(atlas.stderr or atlas.stdout or 'failed')[-300:]}"
    for script, out in ((TOOLS / "glyph_png.py", png),
                        (TOOLS / "glyph_cells.py", cells)):
        args = [str(VENV), str(script), str(work), *common]
        if script.name == "glyph_png.py":
            # The mosaic layout must survive reboots and unrelated rebuilds.
            # PartialNonce is persisted in the wallpaper config and only
            # changes when the user presses "New random layout".
            partial_seed = int(hashlib.sha256(
                f"asciiwake-partial:{int(nonce)}".encode()).hexdigest()[:8], 16)
            args += ["--width", str(pixel_width or 1920),
                     "--height", str(pixel_height),
                     "--partial-out", str(partial),
                     "--partial-rects", str(rects),
                     "--partial-real-prob", str(real / 100.0),
                     "--partial-seed", str(partial_seed),
                     "--partial-style", str(partial_style)]
        if style:
            args += ["--style", str(style),
                     "--edge-threshold", str(edge_threshold),
                     "--edge-colors", str(edge_colors)]
        args += ["--out", str(out)]
        done = subprocess.run(args, capture_output=True, text=True, timeout=180)
        if done.returncode != 0:
            return False, f"{script.name}: {done.stderr[-300:]}"
    # Eindeutiger Name pro Layout: umgeht den QML-Image-Cache ohne Neustart.
    unique = PLUGIN / f"partial-{digest[:12]}.png"
    try:
        unique.write_bytes(partial.read_bytes())
        mask_src = partial.with_suffix(".json")
        if mask_src.is_file():
            (PLUGIN / f"partial-{digest[:12]}.json").write_bytes(mask_src.read_bytes())
        for pattern in ("partial-*.png", "partial-*.jpg"):
            old = sorted(PLUGIN.glob(pattern),
                         key=lambda q: q.stat().st_mtime, reverse=True)
            for stale in old[6:]:
                stale.unlink(missing_ok=True)
    except Exception as exc:
        print(f"asciiwake-bridge: partial copy failed: {exc}", flush=True)
    write_private_json(state_path(), json.dumps({
        "hash": digest, "image": image,
        "contrast": contrast, "hue": hue, "saturation": saturation, "brightness": brightness, "cols": clamp_cols(cols),
    }))
    return True, "konvertiert"


def restart_plasmashell() -> None:
    env = dict(os.environ)
    env["XDG_RUNTIME_DIR"] = "/run/user/1000"
    env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=/run/user/1000/bus"
    env["WAYLAND_DISPLAY"] = "wayland-1"
    subprocess.run(["systemctl", "--user", "stop", "plasma-plasmashell.service"], env=env, capture_output=True, text=True)
    subprocess.run(["pkill", "-x", "plasmashell"], env=env)
    for _ in range(25):
        if subprocess.run(["pgrep", "-x", "plasmashell"], capture_output=True).returncode != 0:
            break
        time.sleep(0.2)
    else:
        subprocess.run(["pkill", "-9", "-x", "plasmashell"], env=env)
        time.sleep(0.3)
    subprocess.run(["systemctl", "--user", "reset-failed", "plasma-plasmashell.service"], env=env, capture_output=True)
    done = subprocess.run(
        ["systemctl", "--user", "start", "plasma-plasmashell.service"],
        env=env, capture_output=True, text=True,
    )
    alive = subprocess.run(["pgrep", "-n", "-x", "plasmashell"], capture_output=True, text=True)
    err = (done.stderr or done.stdout or "").strip()
    print(f"asciiwake-bridge: plasmashell start {done.returncode} pid={alive.stdout.strip()} {err[-200:]}", flush=True)


async def tracked_convert(*args, **kwargs) -> None:
    global CONVERT_PENDING
    CONVERT_PENDING += 1
    try:
        await handle_convert(*args, **kwargs)
    finally:
        CONVERT_PENDING -= 1


async def tracked_video(*args, **kwargs) -> None:
    global VIDEO_PENDING
    VIDEO_PENDING += 1
    try:
        await handle_video_convert(*args, **kwargs)
    finally:
        VIDEO_PENDING -= 1


async def handle_convert(ws, requested: str, contrast: int = 0, hue: int = 0,
                         saturation: int = 0, brightness: int = 0, cols: int = 300,
                         rects: int = 18, real: int = 50, nonce: int = 0,
                         style: int = 0, rows: int = 0, seq: int = 0,
                         edge_threshold: int = 3,
                         edge_colors: int = 8,
                          partial_style: int = 0, glyph_set: int = 0,
                           random_glyphs: bool = False, pixel_width: int = 0,
                           pixel_height: int = 0, line_background: str = "#ffffff",
                           line_edge: str = "#000000", line_art_effect: int = 0,
                           sobel_strength: float = 1.2,
                           sobel_threshold: float = 0.12,
                           line_art_glyphs: bool = True,
                           line_art_glyph_set: int = 0) -> None:
    global LATEST_CONVERT
    global VIDEO_GENERATION, VIDEO_ACTIVE_KEY
    # Static Apply has priority over an expensive video conversion.
    VIDEO_GENERATION += 1
    VIDEO_ACTIVE_KEY = ""
    if seq:
        LATEST_CONVERT = seq
    await broadcast({"converting": True, "image": requested, "seq": seq})
    async with CONVERT_LOCK:
        # A newer Apply overtook this one while it waited.
        if seq and seq != LATEST_CONVERT:
            print(f"asciiwake-bridge: convert seq={seq} superseded by {LATEST_CONVERT}", flush=True)
            await broadcast({"converted": False, "superseded": True, "seq": seq})
            return
        image = requested.strip()
        if image.startswith("file://"):
            image = image[7:]
        if not image:
            image = current_wallpaper()
        if image.startswith("file://"):
            image = image[7:]
        await broadcast({"converting": True, "image": image})
        ok, message = await asyncio.get_running_loop().run_in_executor(
            None, convert_blocking, image, contrast, hue, saturation, brightness, cols,
            rects, real, nonce, style, rows, edge_threshold, edge_colors,
            partial_style, glyph_set, random_glyphs, pixel_width, pixel_height,
            line_background, line_edge, line_art_effect, sobel_strength, sobel_threshold,
            line_art_glyphs, line_art_glyph_set)
        # A newer request arrived while this one ran. Its files are on disk,
        # but showing them would flash an intermediate state; the newer run
        # overwrites them right after.
        if seq and seq != LATEST_CONVERT:
            print(f"asciiwake-bridge: convert seq={seq} finished late, dropped", flush=True)
            return
        payload = {"converted": ok, "message": message, "image": image, "seq": seq}
        if ok:
            try:
                h = ""
                state = state_path()
                if state.is_file() and not state.is_symlink():
                    h = json.loads(state.read_text()).get("hash", "")[:12]
                if h and (PLUGIN / f"partial-{h}.png").is_file():
                    payload["partial"] = f"partial-{h}.png"
                    mask = PLUGIN / f"partial-{h}.json"
                    if mask.is_file():
                        payload["mask"] = json.loads(mask.read_text()).get("rects", [])
            except Exception:
                pass
            try:
                payload.update(read_cells(PLUGIN / "glyphcells.js"))
            except Exception as exc:
                print(f"asciiwake-bridge: reload parse failed: {exc}", flush=True)
        await broadcast(payload)
        print(f"asciiwake-bridge: convert ok={ok} msg={message!r} cols={cols} reload={bool(payload.get('chars'))}", flush=True)


async def handle_video_convert(ws, requested: str, cols: int = 300,
                                 rows: int = 169, fps: int = 15,
                                 duration: float = 10.0, style: int = 0,
                                 edge_threshold: int = 3, edge_colors: int = 8,
                                 line_key: str = "", line_art_effect: int = 0,
                                 sobel_strength: float = 1.2,
                                 sobel_threshold: float = 0.12,
                                 line_art_glyphs: bool = True,
                                 line_background: str = "#ffffff",
                                 line_edge: str = "#000000",
                                 line_art_glyph_set: int = 0) -> None:
    global VIDEO_GENERATION, VIDEO_ACTIVE_KEY
    if line_key and line_key == VIDEO_ACTIVE_KEY:
        return
    VIDEO_ACTIVE_KEY = line_key
    VIDEO_GENERATION += 1
    generation = VIDEO_GENERATION
    async with VIDEO_LOCK:
        source = requested.strip()
        if source.startswith("file://"):
            source = source[7:]
        source_path = Path(source)
        script = TOOLS / "video_convert.py"
        if not script.is_file():
            script = Path(__file__).resolve().parent / "video_convert.py"
        cached = load_video_cache(line_key)
        if cached is not None:
            await broadcast(cache_video_payload(cached))
            return
        stat = source_path.stat()
        fingerprint = f"{line_key}:{stat.st_mtime_ns}:{stat.st_size}:av4"
        stamp = hashlib.sha256(fingerprint.encode()).hexdigest()[:16]
        out = PLUGIN / f"video-loop-{stamp}.webp"
        await broadcast({"videoConverting": True, "source": source})
        if not source_path.is_file() or not script.is_file():
            if line_key:
                VIDEO_ACTIVE_KEY = ""
            await broadcast({"videoConverted": False,
                             "message": "Video or video_convert.py missing",
                             "source": source})
            return
        cmd = [sys.executable, str(script), str(source_path),
               "--out", str(out), "--cols", str(max(32, min(600, cols))),
               "--rows", str(max(0, min(400, rows))),
               "--fps", str(max(1, min(30, fps))),
               "--duration", str(max(1.0, min(120.0, duration)))]
        line_out = PLUGIN / f"video-line-index-{stamp}.webp"
        direct = clamp_style(style) == 3 and not clamp_line_art_glyphs(line_art_glyphs)
        direct_out = PLUGIN / f"video-line-direct-{stamp}.webp"
        if clamp_style(style) == 3:
            cmd[0] = str(VENV)
            cmd += ["--line-art", "--edge-threshold", str(clamp_edge_threshold(edge_threshold)),
                    "--edge-colors", str(clamp_edge_colors(edge_colors)),
                    "--line-art-effect", str(clamp_line_art_effect(line_art_effect)),
                    "--sobel-strength", str(clamp_sobel_strength(sobel_strength)),
                    "--sobel-threshold", str(clamp_sobel_threshold(sobel_threshold))]
            if direct:
                cmd += ["--no-line-art-glyphs", "--line-direct-out", str(direct_out),
                        "--line-background", normalize_color(line_background, "#ffffff"),
                        "--line-edge", normalize_color(line_edge, "#000000")]
            else:
                cmd += ["--line-art-glyphs", "--line-index-out", str(line_out),
                        "--line-art-glyph-set", str(clamp_line_art_glyph_set(line_art_glyph_set))]
        process = await asyncio.create_subprocess_exec(
            *cmd, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE,
            start_new_session=True)
        communicating = asyncio.create_task(process.communicate())
        while not communicating.done():
            if generation != VIDEO_GENERATION:
                try:
                    os.killpg(process.pid, pysignal.SIGTERM)
                except ProcessLookupError:
                    pass
                await communicating
                await broadcast({"videoConverted": False,
                                 "superseded": True,
                                 "source": source,
                                 "message": "Cancelled"})
                return
            await asyncio.sleep(0.1)
        stdout, stderr = await communicating
        done = subprocess.CompletedProcess(cmd, process.returncode,
                                           stdout.decode(errors="replace"),
                                           stderr.decode(errors="replace"))
        if generation != VIDEO_GENERATION:
            return
        ok = done.returncode == 0 and out.is_file()
        if direct:
            ok = ok and direct_out.is_file()
        elif clamp_style(style) == 3:
            ok = ok and line_out.is_file()
        if line_key:
            VIDEO_ACTIVE_KEY = ""
        mask_out = PLUGIN / f"video-mask-{stamp}.png"
        active_loop = direct_out if direct else out
        if ok:
            if line_key:
                save_video_cache(line_key, source_path, active_loop,
                                 None if direct else line_out, direct)
            neutral = PLUGIN / "video-mask-neutral.png"
            if neutral.is_file():
                mask_out.write_bytes(neutral.read_bytes())
            frame = PLUGIN / ".video-frame.png"
            frame.unlink(missing_ok=True)
            if mask_out.is_file():
                (PLUGIN / "video-mask.png").write_bytes(mask_out.read_bytes())
            prune_video_files(out, line_out, mask_out, direct_out)
        await broadcast({"videoConverted": ok,
                         "videoReady": str(active_loop) if ok else "",
                          "videoMask": str(mask_out) if ok and mask_out.is_file() else "",
                         "videoGlyphIndex": str(line_out) if ok and clamp_style(style) == 3 and not direct else "",
                         "videoDirect": direct,
                         "videoLineKey": line_key if ok else "",
                         "source": source,
                         "message": (done.stderr or done.stdout or "")[-300:]})
        print(f"asciiwake-bridge: video convert ok={ok} out={out}", flush=True)


async def guard_request(connection, request):
    """Refuse a browser handshake before any client state or cache is touched."""
    reason = origin_rejected(request.headers)
    if not reason and len(CLIENTS) >= MAX_CLIENTS:
        reason = "too many clients"
    if reason:
        return connection.respond(403, reason)
    return None


async def ws_handler(ws) -> None:
    if len(CLIENTS) >= MAX_CLIENTS:
        await ws.close(1008, "too many clients")
        return
    CLIENTS.add(ws)
    gate = RateGate()
    try:
        mask = json.loads((PLUGIN / "partial.json").read_text()).get("rects", [])
        await ws.send(json.dumps({"partial": "partial.png", "mask": mask}))
    except Exception:
        pass
    # Send the full runtime state, not only true values: after a QML or
    # bridge restart the client starts at its defaults and must be corrected
    # even when the state is false or was skipped while disconnected.
    if ON_BATTERY is not None:
        await ws.send(json.dumps({"battery": ON_BATTERY}))
    await ws.send(json.dumps({"covered": COVERED, "paused": bool(PAUSED),
                              "covering": COVERING}))
    try:
        # Only this style-agnostic cache key is persisted; the dialog's legacy
        # config value is not read here. QML sends its current key on Apply.
        cached = json.loads((PLUGIN / "video-cache.json").read_text())
        cached = load_video_cache(str(cached.get("key", "")))
        if cached is not None:
            await ws.send(json.dumps(cache_video_payload(cached)))
    except (OSError, ValueError, TypeError, json.JSONDecodeError):
        pass
    try:
        async for raw in ws:
            if not gate.allow(time.monotonic()):
                continue
            try:
                data = json.loads(raw)
            except Exception:
                continue
            if "pollMs" in data:
                note_poll(data.get("pollMs"))
                MOTION_CLIENTS.add(ws)
            if "musicReactive" in data:
                changed = apply_music_interest(ws, data.get("musicReactive") is True)
                # Unchanged interest must not restart a healthy Cava, but a
                # dead task with the same client still needs one recovery nudge.
                if changed:
                    refresh_audio()
                    count = len(MUSIC_CLIENTS)
                    if count > 1:
                        print(f"asciiwake-bridge: music_clients={count} "
                              "(extra screen or hidden instance)", flush=True)
                    await broadcast(client_report())
                elif audio_needs_restart():
                    nudge_audio()
            if "musicCapture" in data:
                changed = apply_native_capture_interest(
                    ws, data.get("musicCapture") is True)
                if changed:
                    restart_audio()
            if "perfWatch" in data:
                if data.get("perfWatch"):
                    PERF_WATCHERS.add(ws)
                else:
                    PERF_WATCHERS.discard(ws)
                await broadcast({"perfWatch": bool(PERF_WATCHERS)})
            if "perf" in data:
                await broadcast({"perf": data.get("perf") or {}})
            if "openSettings" in data:
                app = HOME / ".local/bin/asciiwake-settings"
                if not app.is_file():
                    app = TOOLS / "asciiwake_settings.py"
                env = gui_env()
                cmd = [str(app)]
                systemd_run = shutil.which("systemd-run")
                runtime_dir = env.get("XDG_RUNTIME_DIR", "")
                if systemd_run and runtime_dir and (Path(runtime_dir) / "bus").exists():
                    cmd = [systemd_run, "--user", "--scope", "--quiet", "--collect",
                           f"--unit=asciiwake-settings-{int(time.time() * 1000)}",
                           "--", *cmd]
                subprocess.Popen(cmd, cwd=HOME, stdin=subprocess.DEVNULL,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                 start_new_session=True, env=env)
            if "openVpaint" in data:
                app = HOME / ".local/bin/vpaint"
                if not app.is_file():
                    app = HOME / ".local/lib/vpaint/vpaint"
                if app.is_file():
                    subprocess.Popen([str(app)], cwd=HOME, stdin=subprocess.DEVNULL,
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                     start_new_session=True, env=gui_env())
            if "videoConvert" in data:
                if VIDEO_PENDING >= MAX_VIDEO_PENDING:
                    await ws.send(json.dumps({"videoConverted": False,
                                              "message": "video conversion busy"}))
                    continue
                asyncio.get_running_loop().create_task(tracked_video(
                    ws, str(data.get("videoConvert") or ""),
                    int(data.get("cols", 300)), int(data.get("rows", 169)),
                    int(data.get("fps", 15)), float(data.get("duration", 10)),
                    clamp_style(data.get("style", 0)),
                    clamp_edge_threshold(data.get("edgeThreshold", 3)),
                    clamp_edge_colors(data.get("edgeColors", 8)),
                    str(data.get("videoLineKey", "")),
                    clamp_line_art_effect(data.get("lineArtEffect", 0)),
                    clamp_sobel_strength(data.get("sobelStrength", 1.2)),
                    clamp_sobel_threshold(data.get("sobelThreshold", 0.12)),
                    clamp_line_art_glyphs(data.get("lineArtGlyphs", True)),
                    normalize_color(data.get("lineBackground"), "#ffffff"),
                    normalize_color(data.get("lineEdge"), "#000000"),
                    clamp_line_art_glyph_set(data.get("lineArtGlyphSet", 0))))
            if "convert" in data:
                seq = int(data.get("seq", 0) or 0)
                if CONVERT_PENDING >= MAX_CONVERT_PENDING and seq <= LATEST_CONVERT:
                    await ws.send(json.dumps({
                        "converted": False, "superseded": True, "seq": seq,
                        "message": "conversion busy"}))
                    continue
                asyncio.get_running_loop().create_task(tracked_convert(
                    ws, str(data.get("convert") or ""),
                    clamp_grade(data.get("contrast"), -100, 100),
                    clamp_grade(data.get("hue"), -180, 180),
                    clamp_grade(data.get("saturation"), -100, 100),
                    clamp_grade(data.get("brightness"), -100, 100),
                    clamp_cols(data.get("cols", 300)),
                    max(2, min(60, int(data.get("rects", 18)))),
                    max(0, min(100, int(data.get("real", 50)))),
                    int(data.get("nonce", 0)),
                    clamp_style(data.get("style", 0)),
                    clamp_rows(data.get("rows", 0)),
                    int(data.get("seq", 0) or 0),
                    clamp_edge_threshold(data.get("edgeThreshold", 3)),
                    clamp_edge_colors(data.get("edgeColors", 8)),
                    clamp_partial_style(data.get("partialStyle", 0)),
                    clamp_glyph_set(data.get("glyphSet", 0)),
                    clamp_random_glyphs(data.get("randomGlyphs", False),
                                        data.get("style", 0)),
                    clamp_pixel(data.get("pixelWidth", 0)),
                    clamp_pixel(data.get("pixelHeight", 0)),
                    normalize_color(data.get("lineBackground"), "#ffffff"),
                    normalize_color(data.get("lineEdge"), "#000000"),
                    clamp_line_art_effect(data.get("lineArtEffect", 0)),
                    clamp_sobel_strength(data.get("sobelStrength", 1.2)),
                    clamp_sobel_threshold(data.get("sobelThreshold", 0.12)),
                    clamp_line_art_glyphs(data.get("lineArtGlyphs", True)),
                    clamp_line_art_glyph_set(data.get("lineArtGlyphSet", 0))))
    except Exception:
        pass
    finally:
        if ws in PERF_WATCHERS:
            PERF_WATCHERS.discard(ws)
            if not PERF_WATCHERS:
                try:
                    await broadcast({"perfWatch": False})
                except Exception:
                    pass
        CLIENTS.discard(ws)
        MOTION_CLIENTS.discard(ws)
        was_music = ws in MUSIC_CLIENTS
        MUSIC_CLIENTS.discard(ws)
        was_native = ws in MUSIC_NATIVE_CLIENTS
        MUSIC_NATIVE_CLIENTS.discard(ws)
        if was_music:
            refresh_audio()
            try:
                await broadcast(client_report())
            except Exception:
                pass
        if was_native:
            restart_audio()



async def audio_watch() -> None:
    """Recover a dead Cava task without waiting for a new client poll.

    Identical pushPoll payloads are dropped, so a fatal exit cannot rely on
    the next steady-state poll. A healthy task makes nudge_audio a no-op.
    """
    while True:
        await asyncio.sleep(5)
        try:
            nudge_audio()
        except Exception:
            pass


async def main() -> None:
    bus = await MessageBus().connect()
    try:
        system_bus = await MessageBus(
            bus_address=os.environ.get("DBUS_SYSTEM_BUS_ADDRESS",
                                       "unix:path=/var/run/dbus/system_bus_socket")).connect()
    except Exception:
        system_bus = None
    bus.export(PATH, Cursor())
    await bus.request_name(NAME)
    print(f"asciiwake-bridge: {NAME} + ws://127.0.0.1:{WS_PORT}", flush=True)
    if system_bus is not None:
        asyncio.get_running_loop().create_task(battery_loop(system_bus))
    asyncio.get_running_loop().create_task(audio_watch())
    async with websockets.serve(
            ws_handler, "127.0.0.1", WS_PORT, max_size=1_000_000,
            process_request=guard_request):
        await asyncio.Future()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        sys.exit(0)
