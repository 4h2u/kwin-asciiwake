var lastX = -1, lastY = -1;
function asciiwakePoll() {
    var p = workspace.cursorPos;
    if (p.x !== lastX || p.y !== lastY) {
        lastX = p.x;
        lastY = p.y;
        callDBus("org.fj.AsciiWake", "/org/fj/AsciiWake", "org.fj.AsciiWake", "SetCursor", p.x, p.y);
    }
}
var asciiwakeTimer = new QTimer();
// 8 ms: two samples per 60 Hz frame. 0 or 1 spins the timer.
asciiwakeTimer.interval = 8;
asciiwakeTimer.timeout.connect(asciiwakePoll);
asciiwakeTimer.start();
