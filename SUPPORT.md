# Support

## Supported environment

ASCII Wake is tested on **Arch Linux and EndeavourOS with KDE Plasma 6**. The KWin patch is built against the matching KWin source tag. Other distributions may be detected through `kwin_wayland --version`, alternate `libkwin` directories, `ldconfig`, `pkg-config`, or QML paths, but build/runtime compatibility is not guaranteed.

Only user-local installation under `~/.local` is supported. Do not copy the patch into `/usr`, replace the system KWin, or modify the greeter. The installer never restarts KWin; log out and back in after installing the library.

## Before opening an issue

Use the bug-report template and include:

- Distribution, Plasma and KWin versions, GPU/compositor, and installation method.
- Exact reproduction steps and whether the problem affects still images, video, line art, pointer effects, or music.
- Whether a clean user configuration changes the result. Do not upload private configuration or media.
- Relevant test output, without secrets or unrelated personal data.

Useful read-only checks are:

```bash
./verify.sh
bash tests/test_common.sh
kwin_wayland --version
systemctl --user status asciiwake-bridge.service
journalctl --user -u asciiwake-bridge.service -n 100 --no-pager
journalctl --user -u plasma-kwin_wayland.service -n 100 --no-pager
```

For music problems, also include `cava --version` and `pactl get-default-sink`. For a performance spike, record the time and whether CPU, GPU, conversion, Cava, or accent/theme reload activity increased. Do not restart KWin or install a system patch as a diagnostic shortcut.

A connection refused before any status message is the browser-origin gate, not a dead bridge. The settings window and the wallpaper do not send `Origin`. Use GitHub issues for bugs and feature requests. Use [SECURITY.md](SECURITY.md) instead of a public issue for a suspected vulnerability. Development and test instructions are in [CONTRIBUTING.md](CONTRIBUTING.md).
