var lastX = -1, lastY = -1, lastDown = false, probed = false, lastFullscreen = false;
var lastCovered = false, coverTick = 0;
function anyFullscreen() {
    try {
        var ws = workspace.windowList();
        for (var i = 0; i < ws.length; ++i) {
            var w = ws[i];
            if (!w || w.minimized || w.deleted) continue;
            if (w.fullScreen === true) return true;
        }
    } catch (e) {}
    return false;
}
// Is an ordinary window (not the desktop or a panel) under the pointer?
// The wallpaper is visible through translucent windows, so the pointer must
// only drive it on the bare desktop.
function desktopKey(d) {
    try {
        if (d === null || d === undefined) return "";
        if (typeof d === "object" && d.id !== undefined) return String(d.id);
        return String(d);
    } catch (e) { return ""; }
}

function windowUnder(p, desktop) {
    try {
        var cur = desktopKey(desktop);
        var ws = workspace.windowList();
        for (var i = 0; i < ws.length; ++i) {
            var w = ws[i];
            if (!w || w.minimized || w.deleted || !w.normalWindow) continue;
            var onThis = w.onAllDesktops === true;
            if (!onThis) {
                try {
                    var ds = w.desktops;
                    if (!ds || ds.length === 0) {
                        onThis = true;
                    } else {
                        for (var d = 0; d < ds.length; ++d)
                            if (desktopKey(ds[d]) === cur) { onThis = true; break; }
                    }
                } catch (e) { onThis = true; }
            }
            if (!onThis) continue;
            var g = w.frameGeometry;
            if (!g) continue;
            if (p.x >= g.x && p.x < g.x + g.width && p.y >= g.y && p.y < g.y + g.height)
                return true;
        }
    } catch (e) {}
    return false;
}

function buttonDown() {
    try {
        if (typeof workspace.mouseButtons === "function")
            return Number(workspace.mouseButtons()) !== 0;
        if (workspace.mouseButtons !== undefined)
            return Number(workspace.mouseButtons) !== 0;
    } catch (e) {}
    return false;
}

function asciiwakePoll() {
    if (!probed) {
        probed = true;
        var names = [];
        try {
            for (var key in workspace)
                names.push(key);
        } catch (e) {
            names.push("err");
        }
        callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "Note", names.join(",").slice(0, 500));
    }
    var p = workspace.cursorPos;
    if (!p)
        return;
    if (p.x !== lastX || p.y !== lastY) {
        lastX = p.x;
        lastY = p.y;
        callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetCursor", p.x, p.y);
    }
    // The window list changes rarely; checking it every 8 ms would be waste.
    if ((coverTick = (coverTick + 1) % 6) === 0) {
        var covered = windowUnder(p, workspace.currentDesktop);
        if (covered !== lastCovered) {
            lastCovered = covered;
            callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetCovered", covered);
        }
    }
    var down = buttonDown();
    if (down && !lastDown)
        callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetClick", p.x, p.y);
    lastDown = down;
    var full = anyFullscreen();
    if (full !== lastFullscreen) {
        lastFullscreen = full;
        callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetPaused", full);
    }
    // A restarted bridge or plasmashell starts from its defaults. Resend the
    // current covered/paused state once a second; the bridge drops unchanged
    // values, so this is silent unless someone actually lost the state.
    if ((coverTick % 125) === 0) {
        callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetCovered", lastCovered);
        callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetPaused", lastFullscreen);
    }
}
// KWin scripting keeps the global object across a script reload. Without
// this guard the old timer keeps running and every DBus call happens twice.
if (typeof asciiwakeTimer !== "undefined" && asciiwakeTimer)
    asciiwakeTimer.stop();
var asciiwakeTimer = new QTimer();
asciiwakeTimer.interval = 8;
asciiwakeTimer.timeout.connect(asciiwakePoll);
asciiwakeTimer.start();
