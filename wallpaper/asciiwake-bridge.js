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
// Fest 16 ms. Nicht aus der Config: 0 oder 1 lässt den Timer durchdrehen
// und kann die Sitzung einfrieren. Die Einstellung begrenzt nur die Bridge.
asciiwakeTimer.interval = 16;
asciiwakeTimer.timeout.connect(asciiwakePoll);
asciiwakeTimer.start();
