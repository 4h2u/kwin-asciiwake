var lastX = -1, lastY = -1, lastDown = false, probed = false, lastFullscreen = false;
var lastCovered = false;
var coveredCandidate = false, coveredVotes = 0;
var lastActivity = 0, lastCoverCheck = 0, lastFullscreenCheck = 0, lastResend = 0;

function windowOnDesktop(w, desktop) {
    try {
        if (w.onAllDesktops === true) return true;
        // Prefer KWin's evaluated state over manually comparing desktop ids.
        if (typeof w.onCurrentDesktop === "boolean") return w.onCurrentDesktop;
        var ds = w.desktops;
        if (!ds || ds.length === 0) return false;
        var cur = desktopKey(desktop);
        for (var i = 0; i < ds.length; ++i)
            if (desktopKey(ds[i]) === cur) return true;
    } catch (e) {
        // An inaccessible/off-desktop window must not pin covered=true forever.
        return false;
    }
    return false;
}

function windowVisible(w) {
    return w && !w.minimized && !w.deleted && w.hidden !== true && w.visible !== false;
}

function windowCoversDesktop(w) {
    try {
        var screen = workspace.activeScreen;
        var area = workspace.clientArea(workspace.currentDesktop, screen, workspace.currentActivity);
        var g = w.frameGeometry;
        if (!area || !g) return false;
        return g.x <= area.x + 2 && g.y <= area.y + 2
            && g.x + g.width >= area.x + area.width - 2
            && g.y + g.height >= area.y + area.height - 2;
    } catch (e) {
        return false;
    }
}
function anyFullscreen() {
    try {
        var ws = workspace.windowList();
        var active = workspace.activeWindow;
        for (var i = 0; i < ws.length; ++i) {
            var w = ws[i];
            if (!windowVisible(w)) continue;
            if (!windowOnDesktop(w, workspace.currentDesktop)) continue;
            if (w.fullScreen === true || w.fullscreen === true) return true;
            // Some Qt/Electron fullscreen-like windows do not set KWin's
            // fullScreen flag. Only the active covering window is treated as a
            // fullscreen surface; ordinary windows/covered state stay music-on.
            if (active && w === active && w.normalWindow && windowCoversDesktop(w))
                return true;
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
        var ws = workspace.windowList();
        for (var i = 0; i < ws.length; ++i) {
            var w = ws[i];
            if (!windowVisible(w) || !w.normalWindow) continue;
            var onThis = windowOnDesktop(w, desktop);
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
    var now = Date.now();
    if (p.x !== lastX || p.y !== lastY) {
        lastX = p.x;
        lastY = p.y;
        lastActivity = now;
        callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetCursor", p.x, p.y);
    }
    // The window list changes rarely; checking it every 8 ms would be waste.
    if (now - lastCoverCheck >= 48) {
        lastCoverCheck = now;
        var covered = windowUnder(p, workspace.currentDesktop);
        if (covered === lastCovered) {
            coveredCandidate = covered;
            coveredVotes = 0;
        } else if (covered === coveredCandidate) {
            ++coveredVotes;
        } else {
            coveredCandidate = covered;
            coveredVotes = 1;
        }
        // Require three equal samples (~144 ms) so transient/off-desktop hits
        // cannot flap the wallpaper into a permanently covered state.
        if (coveredVotes >= 3 && coveredCandidate !== lastCovered) {
            lastCovered = coveredCandidate;
            coveredVotes = 0;
            callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetCovered", lastCovered);
            if (!lastCovered) {
                // The pointer may have stayed perfectly still while a window
                // closed/desktop changed. Re-arm QML without waiting for a move.
                callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetCursor", p.x, p.y);
            }
        }
    }
    var down = buttonDown();
    if (down) {
        lastActivity = now;
        if (!lastDown)
            callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetClick", p.x, p.y);
    }
    lastDown = down;
    // Cursor/click polling stays at 8 ms; fullscreen changes are rare and can
    // pause/resume within 256 ms without scanning the window list every tick.
    if (now - lastFullscreenCheck >= 256) {
        lastFullscreenCheck = now;
        var full = anyFullscreen();
        if (full !== lastFullscreen) {
            lastFullscreen = full;
            callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetPaused", full);
        }
    }
    // A restarted bridge or plasmashell starts from its defaults. Resend the
    // current covered/paused state once a second; the bridge drops unchanged
    // values, so this is silent unless someone actually lost the state.
    if (now - lastResend >= 1000) {
        lastResend = now;
        callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetCovered", lastCovered);
        callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetPaused", lastFullscreen);
    }
    // Active pointer/click work stays at 8 ms; an idle mouse needs only 16 ms.
    // Window coverage/fullscreen/recovery above retain time-based cadences.
    var interval = now - lastActivity < 250 ? 8 : 16;
    if (asciiwakeTimer.interval !== interval)
        asciiwakeTimer.interval = interval;
}
// KWin scripting keeps the global object across a script reload. Without
// this guard the old timer keeps running and every DBus call happens twice.
if (typeof asciiwakeTimer !== "undefined" && asciiwakeTimer)
    asciiwakeTimer.stop();
var asciiwakeTimer = new QTimer();
asciiwakeTimer.interval = 8;
asciiwakeTimer.timeout.connect(asciiwakePoll);
asciiwakeTimer.start();
