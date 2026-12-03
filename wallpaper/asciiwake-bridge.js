var lastX = -1, lastY = -1, lastDown = false, probed = false, lastFullscreen = false;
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
    var down = buttonDown();
    if (down && !lastDown)
        callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetClick", p.x, p.y);
    lastDown = down;
    var full = anyFullscreen();
    if (full !== lastFullscreen) {
        lastFullscreen = full;
        callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetPaused", full);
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
