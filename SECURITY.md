# Security policy

## Supported versions

Security fixes target the current `main` branch. Use the latest reviewed revision; there is no separate backport or long-term-support policy.

## Report privately

Report suspected vulnerabilities through **GitHub private security advisories** for this repository. Do not include exploit details, personal files, tokens, or private configuration in a public issue. There is no separate security email address.

## Scope and threat model

The wallpaper bridge is intended to listen on **loopback only** (`ws://127.0.0.1:8765`). It is not a remote network service and must not be exposed to a LAN or the internet. Loopback is not an authentication boundary: other processes running as the same local user may be able to connect. Treat unexpected local bridge messages and file paths as untrusted input.

The project processes user-selected images/videos, reads the default audio output monitor through Cava, writes a user-local KWin patch and wallpaper, and uses Plasma/KWin configuration interfaces. It should not request or store credentials. Do not commit secrets, session cookies, private images, or live user configuration.

The installer and launcher are user-local. They refuse root installation, do not write to `/usr` or `/usr/local`, and do not modify the greeter or replace the system KWin. The patched library is accepted only for the normalized matching KWin version and expected hash. System package installation is a separate, explicitly requested operation by the distribution package manager.

Report issues such as unsafe path handling, arbitrary file writes, remote bridge exposure, code execution through crafted media/configuration, or bypass of the user-local/version/hash checks. Visual glitches and ordinary performance problems are normally bug reports rather than vulnerabilities.
