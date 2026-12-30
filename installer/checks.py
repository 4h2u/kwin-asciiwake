"""Requirement checks for the installer window.

The live probe only reads commands and package queries. It never installs
packages and never writes Plasma configuration. Tests inject a facts dict.
"""
from __future__ import annotations

import glob
import json
import os
import re
import shutil
import stat
import subprocess
from dataclasses import asdict, dataclass
from pathlib import Path

# Same package sets as common.sh. The project itself is never installed to /usr.
PACMAN_PACKAGES = (
    "cmake", "ninja", "extra-cmake-modules", "git", "patchelf", "python",
    "plasma-wayland-protocols", "wayland-protocols", "vulkan-headers",
    "qt6-websockets", "qt6-tools", "imagemagick", "cava",
    "rust", "gcc", "binutils", "pkgconf", "libpipewire", "pipewire",
    "python-pyqt6",
)

DNF_PACKAGES = (
    "cmake", "ninja-build", "extra-cmake-modules", "git", "patchelf", "python3",
    "kwin-devel", "qt6-qtbase-devel", "qt6-qtdeclarative-devel",
    "plasma-wayland-protocols-devel", "wayland-protocols-devel", "vulkan-headers",
    "qt6-qtwebsockets", "qt6-qtwebsockets-devel", "qt6-qttools", "ImageMagick", "cava",
    "rust", "cargo", "gcc", "gcc-c++", "binutils", "pkgconf-pkg-config",
    "pipewire-devel", "pipewire", "python3-pyqt6",
)

APT_PACKAGES = (
    "cmake", "ninja-build", "extra-cmake-modules", "git", "patchelf",
    "python3", "python3-venv",
    "kwin-dev", "qt6-base-dev", "qt6-declarative-dev",
    "plasma-wayland-protocols", "wayland-protocols", "libvulkan-dev",
    "qml6-module-qtwebsockets", "qt6-websockets-dev", "qdbus-qt6", "qt6-tools-dev-tools",
    "imagemagick", "cava", "rustc", "cargo", "build-essential", "binutils",
    "pkg-config", "libpipewire-0.3-dev", "pipewire",
    "python3-pyqt6", "python3-pyqt6.qtquick",
)

MANUAL_PACKAGES = (
    "CMake", "Ninja", "extra-cmake-modules", "Git", "patchelf", "Python 3",
    "Rust", "a C compiler", "PipeWire headers", "Qt6 WebSockets",
    "Qt6 tools (qdbus6)", "ImageMagick", "Cava", "PyQt6",
)


@dataclass(frozen=True)
class Check:
    key: str
    title: str
    ok: bool
    blocking: bool
    why: str
    detail: str = ""


def _active_pm(facts: dict) -> str:
    explicit = str(facts.get("package_manager") or "").strip().lower()
    if explicit in ("pacman", "dnf", "apt"):
        return explicit
    if facts.get("pacman"):
        return "pacman"
    if facts.get("dnf"):
        return "dnf"
    if facts.get("apt"):
        return "apt"
    return ""


def evaluate(facts: dict) -> list[Check]:
    """Turn a facts snapshot into user-facing requirement rows."""
    rows: list[Check] = []
    root = bool(facts.get("root"))
    rows.append(Check(
        "root", "Not running as root", not root, True,
        "The patch belongs in your home directory, not in /usr." if root
        else "The installer will only write under ~/.local.",
    ))
    kwin = str(facts.get("kwin") or "")
    rows.append(Check(
        "kwin", "Plasma 6 / KWin", bool(kwin), True,
        f"Detected KWin {kwin}." if kwin
        else "KWin was not found. Install Plasma 6 / KWin, then open this window again.",
    ))
    plasma = facts.get("plasma")
    plasma_ok = plasma is None or bool(plasma)
    rows.append(Check(
        "plasma", "KDE Plasma desktop", plasma_ok, True,
        "KDE Plasma desktop was not queried in this test fixture." if plasma is None
        else (f"Detected KDE Plasma desktop ({plasma})." if plasma_ok
              else "The Plasma desktop shell (plasmashell) was not found. "
                   "Install KDE Plasma 6, then open this window again."),
    ))
    pm = _active_pm(facts)
    has_pm = bool(pm)
    missing = list(facts.get("missing_packages") or [])
    rows.append(Check(
        "pacman", "Package manager", has_pm, True,
        f"{pm} can install the missing system packages. Project files still stay in ~/.local."
        if has_pm else
        "Automatic install is implemented for pacman (Arch/EndeavourOS), dnf (Fedora) "
        "and apt (Debian/Ubuntu/KDE Neon). This window will not start an install. "
        "Install these by hand, then run install.sh: "
        + ", ".join(MANUAL_PACKAGES) + ".",
    ))
    pkexec = bool(facts.get("pkexec"))
    elevate = bool(facts.get("sudo") or facts.get("doas") or pkexec)
    needs_elevation = has_pm and bool(missing) and not root
    rows.append(Check(
        "elevate", "Privilege helper", elevate or not needs_elevation, needs_elevation and not elevate,
        ("Polkit (pkexec) is available for GUI authorization; sudo/doas remains available for CLI installs."
         if pkexec else "sudo or doas is available for the system packages.") if elevate
        else ("No system packages are missing, so no elevation is needed." if not needs_elevation
              else "Missing packages need pkexec/Polkit for the GUI or sudo/doas for the CLI. None is available."),
    ))
    rows.append(Check(
        "python", "Python 3", bool(facts.get("python")), True,
        "Python 3 is available for the bridge and the converters." if facts.get("python")
        else "Python 3 is missing. The wallpaper bridge cannot run.",
    ))
    pyqt_pkg = "python-pyqt6" if pm == "pacman" else "python3-pyqt6"
    rows.append(Check(
        "pyqt", "PyQt6", bool(facts.get("pyqt")), False,
        "PyQt6 is available, so this window can run before the project virtualenv exists."
        if facts.get("pyqt") else
        f"PyQt6 is missing. Install {pyqt_pkg}, or use install.sh from a terminal.",
    ))
    online = facts.get("network")
    rows.append(Check(
        "network", "Network", online is not False, False,
        "A network path is reachable. The first KWin build needs it." if online
        else "No network was detected. A first build that must download the KWin tag will fail. "
             "A later install from a cache can still work.",
    ))
    if missing and has_pm:
        rows.append(Check(
            "packages", "Missing system packages", False, False,
            f"These will be installed with {pm} before the user-local build: " + ", ".join(missing),
            detail=" ".join(missing),
        ))
    else:
        rows.append(Check(
            "packages", "System packages", True, False,
            f"No missing {pm} packages were reported." if has_pm
            else "Package presence was not queried because no supported package manager is available.",
        ))
    installed = bool(facts.get("installed"))
    rows.append(Check(
        "installed", "Existing installation", installed, False,
        "ASCII Wake is already installed under ~/.local. Install will repair or update it; "
        "your current settings are kept." if installed
        else "No existing ASCII Wake installation was found. Install will create it under ~/.local.",
    ))
    return rows


def installation_allowed(rows: list[Check]) -> bool:
    return all(row.ok or not row.blocking for row in rows)


def parse_event(line: str) -> tuple[str, str] | None:
    text = line.strip()
    if not text.startswith("EVENT "):
        return None
    rest = text[6:]
    kind, _, detail = rest.partition(" ")
    return kind, detail


class LineBuffer:
    """Keep a partial QProcess chunk until a newline arrives."""

    def __init__(self) -> None:
        self.pending = ""

    def feed(self, chunk: str) -> list[str]:
        self.pending += chunk
        lines: list[str] = []
        while "\n" in self.pending:
            line, self.pending = self.pending.split("\n", 1)
            lines.append(line)
        return lines

    def finish(self) -> str:
        """Return a final unterminated line instead of dropping it on exit."""
        pending, self.pending = self.pending, ""
        return pending


class EventTracker:
    """Accumulate package events so the stage is not just the last name."""

    def __init__(self) -> None:
        self.packages: list[str] = []
        self.stage = "Waiting"
        self.failed = ""
        self.failure_detail = ""
        self.last_error = ""
        self.done = False

    def apply(self, line: str) -> None:
        event = parse_event(line)
        if event is None:
            return
        kind, detail = event
        if kind == "error":
            # Structured diagnostics are curated; never copy arbitrary output
            # or environment values into the main wizard message.
            self.failure_detail = detail or "The installer reported an unspecified error."
            self.stage = self.failure_detail
        elif kind in ("package", "packages"):
            for name in detail.split():
                if name and name not in self.packages:
                    self.packages.append(name)
            self.stage = self.packages_label()
        elif kind == "fail":
            self.failed = detail or "unknown"
            self.stage = f"Failed during {self.failed}"
        elif kind == "stage":
            self.stage = detail or "working"
        elif kind == "done":
            self.done = True
            self.stage = "Finished"
        else:
            self.stage = f"{kind}: {detail}".strip(": ")

    def packages_label(self) -> str:
        count = len(self.packages)
        noun = "package" if count == 1 else "packages"
        return f"Installing {count} {noun}: {', '.join(self.packages)}"

    def finish(self, code: int) -> str:
        if code == 0 and self.done:
            return "Finished. Log out and back in for the patched KWin. KWin was not restarted."
        if code == 0:
            return ("Installer exited without its final success event. Do not assume the installation is active; "
                    "check the log and service status, then retry.")
        if self.failure_detail:
            return f"Installation failed (exit {code}): {self.failure_detail} Fix this, then retry. Full output is in the log below."
        where = self.failed or self.stage or "unknown stage"
        hint = diagnose_failure(self.last_error)
        if hint:
            return f"Installation failed (exit {code}): {hint} Fix this, then retry. Full output is in the log below."
        return (
            f"Failed (exit {code}) during {where}. "
            "Open the log for the failing command, fix that error, then retry."
        )


def diagnose_failure(text: str) -> str:
    """Map known command failures to safe, actionable user-facing advice."""
    value = (text or "").lower()
    if not value:
        return ""
    if any(token in value for token in (
            "a terminal is required to read the password", "no password was supplied")):
        return ("The privilege helper cannot ask for a password without a terminal. "
                "Run ./install.sh in a terminal, or use the GUI with pkexec/Polkit installed.")
    if any(token in value for token in (
            "error authenticating", "authentication failed", "authentication is required",
            "dismissed", "cancelled", "canceled", "incorrect password", "not authorized")):
        return ("Package installation was not authorized. In the GUI, approve the Polkit dialog "
                "and enter the correct password; in a terminal, run ./install.sh so sudo can prompt.")
    if any(token in value for token in (
            "breaks dependency", "unresolvable package conflicts", "partial upgrade",
            "failed to prepare transaction")):
        return ("The system has pending or conflicting package upgrades. Run sudo pacman -Syu, "
                "resolve any conflicts, then retry; the installer will not force a partial upgrade.")
    if any(token in value for token in (
            "unable to lock database", "failed to init transaction", "lock file",
            "could not get lock", "dpkg frontend lock", "holding the yum lock")):
        return "The package database is locked. Close other package managers, then retry."
    if any(token in value for token in (
            "could not resolve host", "failed retrieving file", "connection timed out",
            "temporary failure in name resolution", "network is unreachable")):
        return "Packages or sources could not be downloaded. Check the network and mirror status, then retry."
    if any(token in value for token in (
            "permission denied", "read-only file system", "operation not permitted")):
        return ("A required file could not be read or written. Check source-file readability and "
                "write access to ~/.local; the 9p/source tree itself may remain read-only.")
    if "no space left on device" in value:
        return "The disk is full. Free space in the home directory and temporary directory, then retry."
    if "modulenotfounderror" in value or "importerror" in value:
        return "A required Python module is missing. Reinstall the Python dependencies and check the bridge log."
    return ""


def normalize_kwin_version(raw: str) -> str:
    """Drop a Debian epoch and an Arch package revision. Empty if not a version."""
    text = (raw or "").strip()
    if not text:
        return ""
    text = text.split(":", 1)[-1]
    text = text.split("-", 1)[0]
    if re.fullmatch(r"\d+(?:\.\d+){1,3}", text):
        return text
    return ""


def trusted_binary(name: str) -> str:
    """Root-owned regular executable under the system bin dirs. Never PATH."""
    for directory in ("/usr/bin", "/usr/sbin", "/bin", "/sbin"):
        path = os.path.join(directory, name)
        try:
            info = os.lstat(path)
        except OSError:
            continue
        if stat.S_ISLNK(info.st_mode) or not stat.S_ISREG(info.st_mode):
            continue
        if info.st_uid != 0 or (info.st_mode & 0o022):
            continue
        if not os.access(path, os.X_OK):
            continue
        return path
    return ""


def _run(cmd: list[str], timeout: float = 2):
    return subprocess.run(
        cmd, capture_output=True, text=True, timeout=timeout, check=False,
    )


def detect_kwin_version(env=None, trusted=None, run=None, libdirs=None) -> str:
    """Read-only KWin version, same order as common.sh, without ldconfig."""
    env = os.environ if env is None else env
    if "ASCIIWAKE_KWIN_VERSION" in env:
        return normalize_kwin_version(env["ASCIIWAKE_KWIN_VERSION"])
    trusted = trusted_binary if trusted is None else trusted
    run = _run if run is None else run
    pacman = trusted("pacman")
    if pacman:
        version = _version_from_command(run, [pacman, "-Q", "kwin"])
        if version:
            return version
    wayland = trusted("kwin_wayland") or shutil.which("kwin_wayland") or ""
    if wayland:
        version = _version_from_command(run, [wayland, "--version"])
        if version:
            return version
    raw_dirs = libdirs if libdirs is not None else env.get(
        "KWIN_ALPHA_LIBDIRS",
        "/usr/lib:/usr/lib64:/usr/local/lib:/usr/lib/x86_64-linux-gnu:/usr/lib/aarch64-linux-gnu",
    )
    for directory in str(raw_dirs).split(":"):
        if not directory:
            continue
        for candidate in sorted(glob.glob(os.path.join(directory, "libkwin.so.6*"))):
            try:
                base = os.path.basename(os.path.realpath(candidate))
            except OSError:
                continue
            version = normalize_kwin_version(base.removeprefix("libkwin.so."))
            if version:
                return version
    return ""


def detect_plasma_version(env=None, trusted=None, run=None) -> str:
    """Read-only Plasma desktop presence/version; empty when not installed."""
    env = os.environ if env is None else env
    if "ASCIIWAKE_PLASMA_VERSION" in env:
        raw = env["ASCIIWAKE_PLASMA_VERSION"]
        return normalize_kwin_version(raw) or raw
    trusted = trusted_binary if trusted is None else trusted
    run = _run if run is None else run
    pacman = trusted("pacman")
    if pacman:
        version = _version_from_command(run, [pacman, "-Q", "plasma-workspace"])
        if version:
            return version
    shell = trusted("plasmashell") or shutil.which("plasmashell") or ""
    if shell:
        version = _version_from_command(run, [shell, "--version"])
        return version or "present"
    return ""


def _version_from_command(run, cmd: list[str]) -> str:
    try:
        done = run(cmd, timeout=2)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    if getattr(done, "returncode", 1) != 0:
        return ""
    lines = (getattr(done, "stdout", "") or "").splitlines()
    if not lines:
        return ""
    parts = lines[0].split()
    raw = parts[1] if len(parts) > 1 else parts[0]
    return normalize_kwin_version(raw)


def detect_package_manager(trusted=None) -> tuple[str, str]:
    """Return (kind, binary) for pacman, dnf, or apt, or ('', '') if none found."""
    trusted = trusted_binary if trusted is None else trusted
    for kind, binaries in (("pacman", ("pacman",)), ("dnf", ("dnf5", "dnf-3", "dnf")), ("apt", ("apt-get",))):
        for binary in binaries:
            path = trusted(binary)
            if path:
                return kind, path
    return "", ""


def query_missing_packages(pm_bin: str, packages=PACMAN_PACKAGES, run=None,
                           pm_kind: str = "pacman", query_bin: str = "") -> list[str]:
    """Read-only package presence check for pacman, dnf (rpm), or apt (dpkg-query)."""
    if not pm_bin:
        return []
    run = _run if run is None else run
    missing: list[str] = []
    if pm_kind == "dnf":
        rpm = query_bin or trusted_binary("rpm")
        if not rpm:
            return list(packages)
        for package in packages:
            try:
                done = run([rpm, "-q", package], timeout=2)
            except (OSError, subprocess.TimeoutExpired):
                missing.append(package)
                continue
            if getattr(done, "returncode", 1) != 0:
                missing.append(package)
        return missing
    if pm_kind == "apt":
        dpkg = query_bin or trusted_binary("dpkg-query")
        if not dpkg:
            return list(packages)
        for package in packages:
            try:
                done = run([dpkg, "-W", "-f=${Status}\n", package], timeout=2)
            except (OSError, subprocess.TimeoutExpired):
                missing.append(package)
                continue
            if getattr(done, "returncode", 1) != 0 or "install ok installed" not in (getattr(done, "stdout", "") or ""):
                missing.append(package)
        return missing
    for package in packages:
        try:
            done = run([pm_bin, "-Q", package], timeout=2)
        except (OSError, subprocess.TimeoutExpired):
            missing.append(package)
            continue
        if getattr(done, "returncode", 1) != 0:
            missing.append(package)
    return missing


def live_facts(env=None, trusted=None, run=None, libdirs=None,
               network=None, pyqt=None) -> dict:
    """Read-only snapshot. Never installs and never writes configuration."""
    env = os.environ if env is None else env
    trusted = trusted_binary if trusted is None else trusted
    pm_kind, pm_bin = detect_package_manager(trusted)
    if pm_kind == "pacman":
        missing = query_missing_packages(pm_bin, PACMAN_PACKAGES, run=run, pm_kind="pacman")
    elif pm_kind == "dnf":
        missing = query_missing_packages(pm_bin, DNF_PACKAGES, run=run, pm_kind="dnf",
                                         query_bin=trusted("rpm"))
    elif pm_kind == "apt":
        missing = query_missing_packages(pm_bin, APT_PACKAGES, run=run, pm_kind="apt",
                                         query_bin=trusted("dpkg-query"))
    else:
        missing = []
    return {
        "root": os.geteuid() == 0,
        "kwin": detect_kwin_version(env, trusted, run, libdirs),
        "plasma": detect_plasma_version(env, trusted, run),
        "pacman": pm_kind == "pacman",
        "dnf": pm_kind == "dnf",
        "apt": pm_kind == "apt",
        "package_manager": pm_kind,
        "sudo": bool(trusted("sudo")),
        "doas": bool(trusted("doas")),
        "pkexec": bool(trusted("pkexec")),
        "python": shutil.which("python3") is not None,
        "pyqt": _pyqt_importable() if pyqt is None else bool(pyqt),
        "network": _network_open() if network is None else bool(network),
        "missing_packages": missing,
        "installed": installation_present(
            Path(env.get("HOME", str(Path.home()))) if env else None),
    }


def installation_present(root=None) -> bool:
    """True when the user-local library marker and wallpaper plugin exist."""
    home = Path(root) if root is not None else Path.home()
    return (
        (home / ".local/share/kwin-alpha/lib.sha256").is_file()
        and (home / ".local/share/plasma/wallpapers/org.fj.asciiwake/metadata.json").is_file()
        and (home / ".local/bin/kwin-alpha-launch").is_file()
    )


def _pyqt_importable() -> bool:
    try:
        import PyQt6.QtWidgets  # noqa: F401
    except Exception:
        return False
    return True


def _network_open() -> bool:
    import socket
    try:
        with socket.create_connection(("github.com", 443), timeout=1.5):
            return True
    except OSError:
        return False


def main() -> int:
    facts = live_facts()
    if os.environ.get("ASCIIWAKE_CHECK_FACTS"):
        facts.update(json.loads(os.environ["ASCIIWAKE_CHECK_FACTS"]))
    rows = evaluate(facts)
    print(json.dumps({
        "allowed": installation_allowed(rows),
        "checks": [asdict(row) for row in rows],
    }, indent=2))
    return 0 if installation_allowed(rows) else 1


if __name__ == "__main__":
    raise SystemExit(main())
