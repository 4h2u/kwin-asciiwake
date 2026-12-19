# Security policy

## Supported versions

Security fixes target the current `main` branch. Use the latest reviewed revision; there is no separate backport or long-term-support policy.

## Report privately

Report suspected vulnerabilities through **GitHub private security advisories** for this repository. Do not include exploit details, personal files, tokens, or private configuration in a public issue. There is no separate security email address.

## Scope and threat model

The wallpaper bridge listens on **loopback only** (`ws://127.0.0.1:8765`). It is not a remote service and must not be exposed to a LAN or the internet. A browser always sends an `Origin` header; Qt Quick and the settings client do not. The handshake rejects any request that carries an `Origin` before the connection is added to the client set or any cache, status, or command is processed. That stops a web page on this machine. It does not stop another process running as the same user that omits `Origin`: that process can already read this user's files. A shared token would not change that boundary, because the wallpaper process and the attacker would both be able to read a `0600` file. No per-install token is required for that reason.

The bridge accepts at most 8 WebSocket clients, 2 pending still conversions and 1 pending video conversion. Newer still-conversion sequence numbers still replace older ones. Messages above 30 per second on one connection are ignored. Image opens are limited to 16000 pixels on a side and 24 million pixels total. `ffprobe` and `ffmpeg` run in their own process group and are killed if they exceed their timeout.

Conversion state is `$XDG_STATE_HOME/asciiwake/state.json` (or `~/.local/state/asciiwake/state.json`), directory `0700`, file `0600`, written by a temporary file and replace. A symlink or non-regular path is refused. The old `/tmp/asciiwake-state.json` is ignored, not copied.

Python dependencies are installed from `requirements.txt` version ranges. There is no signed release key. Before installing a checkout, compare `git rev-parse HEAD` with the reviewed revision instead of trusting a tag name alone.

The project processes user-selected images/videos, reads the default audio output monitor through Cava, writes a user-local KWin patch and wallpaper, and uses Plasma/KWin configuration interfaces. It should not request or store credentials. Do not commit secrets, session cookies, private images, or live user configuration.

The installer and launcher are user-local. They refuse root installation, do not write to `/usr` or `/usr/local`, and do not modify the greeter or replace the system KWin. The patched library is accepted only for the normalized matching KWin version and expected hash. System package installation is a separate, explicitly requested operation by the distribution package manager.

Report issues such as unsafe path handling, arbitrary file writes, remote bridge exposure, code execution through crafted media/configuration, or bypass of the user-local/version/hash checks. Visual glitches and ordinary performance problems are normally bug reports rather than vulnerabilities.
