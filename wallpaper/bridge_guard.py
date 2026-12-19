"""Local-bridge limits that do not depend on DBus or a running wallpaper.

Browsers always send an Origin header. Qt Quick's WebSocket does not, unless
an application sets one. Rejecting any Origin therefore stops a web page on
this machine from opening the loopback socket, without a token that QML cannot
attach as a header. A same-user process that omits Origin can still connect;
that is the documented boundary, not a browser bypass.
"""
from __future__ import annotations

import os
import signal
import subprocess
from pathlib import Path

MAX_CLIENTS = 8
MAX_CONVERT_PENDING = 2
MAX_VIDEO_PENDING = 1
MAX_MESSAGES_PER_SECOND = 30
MAX_IMAGE_SIDE = 16000
MAX_IMAGE_PIXELS = 24_000_000
FFPROBE_TIMEOUT = 20
FFMPEG_TIMEOUT = 180


def origin_rejected(headers) -> str:
    """Return a refusal reason, or "" when the handshake may continue."""
    try:
        origin = headers.get("Origin")
    except Exception:
        origin = None
    if origin is None or origin == "":
        return ""
    return "browser origin refused"


def state_dir() -> Path:
    base = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local" / "state")
    path = Path(base) / "asciiwake"
    path.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(path, 0o700)
    return path


def state_file() -> Path:
    return state_dir() / "state.json"


def refuse_special(path: Path) -> None:
    if path.is_symlink() or (path.exists() and not path.is_file()):
        raise OSError(f"refusing non-regular path: {path}")


def write_private_json(path: Path, text: str) -> None:
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(path.parent, 0o700)
    refuse_special(path)
    temporary = path.with_name(path.name + ".tmp")
    refuse_special(temporary)
    temporary.write_text(text, encoding="utf-8")
    os.chmod(temporary, 0o600)
    os.replace(temporary, path)
    os.chmod(path, 0o600)


def open_rgb(path, image_module):
    """Open a user image and refuse decompression bombs and huge frames."""
    image_module.MAX_IMAGE_PIXELS = MAX_IMAGE_PIXELS
    with image_module.open(path) as img:
        img.load()
        width, height = img.size
        if width > MAX_IMAGE_SIDE or height > MAX_IMAGE_SIDE or width * height > MAX_IMAGE_PIXELS:
            raise ValueError(f"image too large: {width}x{height}")
        return img.convert("RGB")


def run_group(cmd: list[str], timeout: float, **kwargs):
    """Run a converter in its own process group and kill the group on timeout."""
    proc = subprocess.Popen(cmd, start_new_session=True, **kwargs)
    try:
        out, err = proc.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        proc.wait(timeout=2)
        raise
    return subprocess.CompletedProcess(cmd, proc.returncode, out, err)


class RateGate:
    def __init__(self, limit: int = MAX_MESSAGES_PER_SECOND) -> None:
        self.limit = limit
        self.hits: list[float] = []

    def allow(self, now: float) -> bool:
        self.hits = [stamp for stamp in self.hits if now - stamp < 1.0]
        if len(self.hits) >= self.limit:
            return False
        self.hits.append(now)
        return True
