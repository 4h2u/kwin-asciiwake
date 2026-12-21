# Mouse fix (branch `experiment/mouse-click-safe`)

Base: `187a263` (main, last build confirmed stable).

## What is in here

| File | Change | Takes effect |
|---|---|---|
| `wallpaper/asciiwake_bridge.py` | `SetPaused` returns `bool` instead of `[bool]` | immediately (bridge restart) |
| `wallpaper/asciiwake-bridge.js` | the old QTimer is stopped before rebuild | immediately (script reload) |
| `wallpaper/asciiwake-load-script.sh` | loads `asciiwakeclick` only if it is not already active | from the next login |
| `wallpaper/org.fj.asciiwake/contents/ui/main.qml` | global → screen-local cursor coordinates | only with more than one monitor |
| `effect/metadata.json` | explicit plugin `Id` removed | only after rebuilding the `.so` |

## Verified

- `Ping` → `pong`; `SetPaused false/true` no longer raises
  `SignatureBodyMismatchError` (previously on every fullscreen change).
- KWin script and click effect loaded; `plasmashell` restarted (PID
  487823 → 503981), wallpaper renders, no QML errors in the journal.
- A synthetic click (`SetClick 960 600`) visibly starts the wave
  (screenshot diff 373513 pixels).

## Rollback

```bash
tools/mouse-fix/rollback.sh            # repo and installed files back to the stable tag
git -C "$REPO" switch main             # back to the new version
```

`rollback.sh` and `apply.sh` derive the repo from their own path
(`tools/mouse-fix/../../`). If the checkout lives elsewhere,
`REPO=/path/to/repo tools/mouse-fix/rollback.sh` is enough.

Rollback uses the moving tag `stable` (currently `e3f49de`, last confirmed build)
and restores the wallpaper, shader, bridge, KWin script and loader from it.

## Open

- `asciiwakeclick.so` still crashes on **unload** in
  `EffectsHandler::unloadEffect` (SIGSEGV). The fix only prevents the
  second `loadEffect`, not the unload itself.
- Effect color: moving cells now get the full neon color of the
  selected hue (saturated, bright core, soft halo); resting glyphs
  keep their image color.
