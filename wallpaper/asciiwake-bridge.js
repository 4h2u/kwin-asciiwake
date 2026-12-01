var lastX = -1, lastY = -1, probed = false;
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
}
var asciiwakeTimer = new QTimer();
asciiwakeTimer.interval = 8;
asciiwakeTimer.timeout.connect(asciiwakePoll);
asciiwakeTimer.start();
