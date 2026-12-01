#!/usr/bin/env python3
"""Cursor bridge and ASCII converter for the wallpaper plugin.

The KWin script calls org.fj.AsciiWake.SetCursor(x, y). That arrives on the
plugin websocket. {"convert": "<image>", "contrast", "hue", "saturation"}
writes base.png and glyphcells.js, then restarts plasmashell once. An empty
path uses the last org.kde.image wallpaper. Contrast, hue, and saturation
come from grade.py. All three at 0 leave the file unchanged.
"""
from __future__ import annotations

import ast
import re
import asyncio
import hashlib
import json
import os
import subprocess
import sys
import time
from pathlib import Path

def read_cells(path: Path) -> dict:
    text = path.read_text(encoding="utf-8")
    cols = int(re.search(r"^var cols = (\d+);", text, re.M).group(1))
    rows = int(re.search(r"^var rows = (\d+);", text, re.M).group(1))
    chars = ast.literal_eval(re.search(r"^var chars = (.+);$", text, re.M).group(1))
    colors = json.loads(re.search(r"^var colors = (\[.*\]);$", text, re.M).group(1))
    return {"cols": cols, "rows": rows, "chars": chars, "colors": colors, "reload": time.time()}

import websockets
from dbus_next.aio import MessageBus
from dbus_next.service import ServiceInterface, method

NAME = "org.fj.AsciiWake"
PATH = "/org/fj/AsciiWake"
WS_PORT = 8765
HERE = Path(__file__).resolve().parent
PLUGIN = Path.home() / ".local/share/plasma/wallpapers/org.fj.asciiwake/contents/ui"
STATE = Path("/tmp/asciiwake-state.json")
APPLETS = Path.home() / ".config/plasma-org.kde.plasma.desktop-appletsrc"
COLS, ROWS, LIFT = 300, 101, 0.35
CLIENTS: set = set()
CONVERT_LOCK = asyncio.Lock()
POLL_MIN, POLL_MAX, POLL_DEFAULT = 16, 33, 16
POLL_MS = POLL_DEFAULT
_LAST_CURSOR = 0.0


def clamp_poll(value) -> int:
    """0 or 1 ms would spin the timer. Above the cap it only gets slower."""
    try:
        n = int(value)
    except (TypeError, ValueError):
        return POLL_DEFAULT
    return max(POLL_MIN, min(POLL_MAX, n))

def clamp_grade(value, lo: int, hi: int) -> int:
    try:
        n = int(value)
    except (TypeError, ValueError):
        return 0
    return max(lo, min(hi, n))

def clamp_cols(value) -> int:
    """Long side of the cell grid. Above 300 the pointer loop gets dense."""
    try:
        n = int(value)
    except (TypeError, ValueError):
        return 300
    return max(80, min(300, n))


def note_poll(value) -> int:
    global POLL_MS
    POLL_MS = clamp_poll(value)
    return POLL_MS


def cursor_due() -> bool:
    # 8 ms floor. POLL_MS must not drop samples; the two 16 ms clocks alias.
    global _LAST_CURSOR
    now = time.monotonic()
    if (now - _LAST_CURSOR) * 1000 < 8:
        return False
    _LAST_CURSOR = now
    return True


def runtime_env() -> dict[str, str]:
    env = dict(os.environ)
    uid = os.getuid()
    run = f"/run/user/{uid}"
    env.setdefault("XDG_RUNTIME_DIR", run)
    env.setdefault("DBUS_SESSION_BUS_ADDRESS", f"unix:path={run}/bus")
    if not env.get("WAYLAND_DISPLAY"):
        for name in ("wayland-0", "wayland-1"):
            if os.path.exists(f"{run}/{name}"):
                env["WAYLAND_DISPLAY"] = name
                break
    return env


async def broadcast(payload: dict) -> None:
    text = json.dumps(payload)
    for ws in list(CLIENTS):
        try:
            await ws.send(text)
        except Exception:
            CLIENTS.discard(ws)


class Cursor(ServiceInterface):
    def __init__(self) -> None:
        super().__init__(NAME)

    @method()
    def SetCursor(self, x: "i", y: "i") -> "s":
        if cursor_due():
            asyncio.get_running_loop().create_task(broadcast({"x": int(x), "y": int(y)}))
        return ""

    @method()
    def Ping(self) -> "s":
        return "pong"

    @method()
    def SetClick(self, x: "i", y: "i") -> "s":
        asyncio.get_running_loop().create_task(broadcast({
            "click": True, "x": int(x), "y": int(y)}))
        return ""

    @method()
    def Note(self, text: "s") -> "s":
        print(f"asciiwake-script: {text}", flush=True)
        return ""


def current_wallpaper() -> str:
    try:
        text = APPLETS.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""
    section = ""
    own = ""
    kde = ""
    for line in text.splitlines():
        if line.startswith("[") and line.endswith("]"):
            section = line
            continue
        if not line.startswith("Image="):
            continue
        value = line.split("=", 1)[1].strip()
        if not value:
            continue
        if "org.fj.asciiwake" in section:
            own = value
        elif "org.kde.image" in section:
            kde = value
    return own or kde


def resolve_image(image: str) -> str:
    if not image:
        return ""
    if image.startswith("file://"):
        image = image[7:]
    p = Path(image)
    candidates = [p, p.parent / "wallpaper" / p.name]
    for cand in candidates:
        if cand.is_file():
            return str(cand)
    return image


def state_hash(image: str, contrast: int = 0, hue: int = 0, saturation: int = 0, cols: int = 300) -> str:
    try:
        mtime = int(Path(image).stat().st_mtime)
    except OSError:
        mtime = 0
    cols = clamp_cols(cols)
    base = f"{image}:{mtime}:{cols}:fit"
    if contrast or hue or saturation:
        base += f":{contrast}:{hue}:{saturation}"
    return hashlib.sha256(base.encode()).hexdigest()


def convert_blocking(image: str, contrast: int = 0, hue: int = 0, saturation: int = 0, cols: int = 300) -> tuple[bool, str]:
    image = resolve_image(image)
    contrast = clamp_grade(contrast, -100, 100)
    hue = clamp_grade(hue, -180, 180)
    saturation = clamp_grade(saturation, -100, 100)
    if not image:
        return False, "Choose an image first."
    src = Path(image)
    if not src.is_file():
        return False, f"image missing: {image}"
    digest = state_hash(image, contrast, hue, saturation, clamp_cols(cols))
    try:
        if STATE.is_file() and json.loads(STATE.read_text()).get("hash") == digest:
            return True, "unveraendert"
    except Exception:
        pass
    work = src
    if contrast or hue or saturation:
        graded = PLUGIN / ".graded.png"
        done = subprocess.run(
            [sys.executable, str(HERE / "grade.py"), str(src), str(graded),
             "--contrast", str(contrast), "--hue", str(hue),
             "--saturation", str(saturation)],
            capture_output=True, text=True, timeout=180,
        )
        if done.returncode != 0:
            err = (done.stderr or done.stdout or "fehlgeschlagen")[-300:]
            return False, f"grade.py: {err}"
        work = graded
    png = PLUGIN / "base.png"
    cells = PLUGIN / "glyphcells.js"
    py = sys.executable
    common = ["--cols", str(clamp_cols(cols)), "--rows", str(ROWS), "--lift", str(LIFT)]
    for script, out, extra in (
        (HERE / "glyph_png.py", png, ["--width", "1920", "--height", "1080"]),
        (HERE / "glyph_cells.py", cells, []),
    ):
        done = subprocess.run(
            [py, str(script), str(work), *common, *extra, "--out", str(out)],
            capture_output=True, text=True, timeout=180,
        )
        if done.returncode != 0:
            err = (done.stderr or done.stdout or "fehlgeschlagen")[-300:]
            return False, f"{script.name}: {err}"
    STATE.write_text(json.dumps({
        "hash": digest, "image": image,
        "contrast": contrast, "hue": hue, "saturation": saturation,
        "cols": clamp_cols(cols),
    }), encoding="utf-8")
    return True, "konvertiert"


def restart_plasmashell() -> None:
    env = runtime_env()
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


async def handle_convert(ws, requested: str, contrast: int = 0, hue: int = 0, saturation: int = 0, cols: int = 300) -> None:
    async with CONVERT_LOCK:
        image = requested.strip()
        if image.startswith("file://"):
            image = image[7:]
        if not image:
            image = current_wallpaper()
        if image.startswith("file://"):
            image = image[7:]
        await broadcast({"converting": True, "image": image})
        ok, message = await asyncio.get_running_loop().run_in_executor(
            None, convert_blocking, image, contrast, hue, saturation, cols)
        payload = {"converted": ok, "message": message, "image": image}
        if ok and message == "konvertiert":
            try:
                payload.update(read_cells(PLUGIN / "glyphcells.js"))
            except Exception as exc:
                print(f"asciiwake-bridge: reload parse failed: {exc}", flush=True)
                payload["restart"] = True
        await broadcast(payload)
        if not ok:
            subprocess.Popen(
                ["notify-send", "-a", "ASCII Wake", "Wallpaper was not rebuilt", message],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
        if payload.get("restart"):
            await asyncio.sleep(0.4)
            restart_plasmashell()

async def ws_handler(ws) -> None:
    CLIENTS.add(ws)
    try:
        async for raw in ws:
            try:
                data = json.loads(raw)
            except Exception:
                continue
            if "pollMs" in data:
                note_poll(data.get("pollMs"))
            if "convert" in data:
                asyncio.get_running_loop().create_task(handle_convert(
                    ws, str(data.get("convert") or ""),
                    clamp_grade(data.get("contrast"), -100, 100),
                    clamp_grade(data.get("hue"), -180, 180),
                    clamp_grade(data.get("saturation"), -100, 100),
                    clamp_cols(data.get("cols", 300))))
    except Exception:
        pass
    finally:
        CLIENTS.discard(ws)



async def main() -> None:
    bus = await MessageBus().connect()
    bus.export(PATH, Cursor())
    await bus.request_name(NAME)
    print(f"asciiwake-bridge: {NAME} + ws://127.0.0.1:{WS_PORT}", flush=True)
    async with websockets.serve(ws_handler, "127.0.0.1", WS_PORT, max_size=4_000_000):
        await asyncio.Future()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        sys.exit(0)
