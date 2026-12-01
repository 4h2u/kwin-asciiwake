import QtQuick

// ASCII-Korn: statische Fullscreen-Schicht + echte Partikel-Glyphen,
// die auf Maus und Klick reagieren.
Item {
    id: root
    property real intensity: 0.0
    property real coverage: 0.3
    property real pointerX: -1
    property real pointerY: -1
    property real radius: 24
    property real time: 0
    property real clickTime: -100
    property real lastInput: 0
    property bool active: false
    readonly property string chars: "01<>[]{}/\\|#$%&*+=-?"
    readonly property int pool: 96

    function note(px, py) {
        pointerX = px
        pointerY = py
        lastInput = Date.now()
        active = true
        seed(px, py)
        ticker.running = true
    }
    function click(px, py) {
        note(px, py)
        clickTime = time
    }

    function freeSlot() {
        for (var i = 0; i < pool; ++i) {
            var it = grains.itemAt(i)
            if (it && !it.gVisible)
                return it
        }
        return null
    }
    function seed(px, py) {
        var R = Math.max(12, radius)
        var step = 8
        for (var y = py - R; y <= py + R; y += step) {
            for (var x = px - R; x <= px + R; x += step) {
                var dx = x - px
                var dy = y - py
                if (dx * dx + dy * dy > R * R)
                    continue
                var occupied = false
                for (var j = 0; j < pool; ++j) {
                    var o = grains.itemAt(j)
                    if (o && o.gVisible && Math.abs(o.gx - x) < 4 && Math.abs(o.gy - y) < 4) {
                        occupied = true
                        break
                    }
                }
                if (occupied)
                    continue
                var it = freeSlot()
                if (!it)
                    return
                it.gVisible = true
                it.gx = x
                it.gy = y
                it.bx = x
                it.by = y
                it.gvx = 0
                it.gvy = 0
                it.gch = chars.charAt((Math.random() * chars.length) | 0)
                it.glife = 1.0
                it.gcolor = Math.random() < 0.25 ? "#ffffff" : "#8dffb0"
            }
        }
    }

    Canvas {
        id: staticLayer
        anchors.fill: parent
        visible: root.intensity > 0.001
        renderStrategy: Canvas.Immediate
        antialiasing: false
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (root.intensity <= 0.001 || root.coverage <= 0.001)
                return
            var step = 9
            ctx.font = "10px 'DejaVu Sans Mono'"
            ctx.textBaseline = "middle"
            for (var y = 0; y < height; y += step) {
                for (var x = 0; x < width; x += step) {
                    if (Math.random() > root.coverage)
                        continue
                    ctx.globalAlpha = root.intensity * (0.15 + 0.85 * Math.random())
                    ctx.fillStyle = Math.random() < 0.25 ? "#ffffff" : "#8dffb0"
                    ctx.fillText(root.chars.charAt((Math.random() * root.chars.length) | 0),
                                 x, y + step / 2)
                }
            }
            ctx.globalAlpha = 1
        }
    }

    Repeater {
        id: grains
        model: root.pool
        delegate: Text {
            property bool gVisible: false
            property real gx: 0
            property real gy: 0
            property real bx: 0
            property real by: 0
            property real gvx: 0
            property real gvy: 0
            property real galpha: 0
            property string gch: ""
            property color gcolor: "#8dffb0"
            visible: gVisible
            x: gx
            y: gy
            text: gch
            color: gcolor
            opacity: galpha
            font.family: "DejaVu Sans Mono"
            font.pixelSize: 10
        }
    }

    FrameAnimation {
        id: ticker
        running: false
        onTriggered: {
            root.time += frameTime
            var now = Date.now()
            var idle = now - root.lastInput > 550
            var R = Math.max(12, root.radius)
            var pulse = Math.max(0, 1 - (root.time - root.clickTime) / 0.7)
            for (var i = 0; i < root.pool; ++i) {
                var it = grains.itemAt(i)
                if (!it || !it.gVisible) continue
                var dx = it.gx - root.pointerX
                var dy = it.gy - root.pointerY
                var d = Math.sqrt(dx * dx + dy * dy)
                if (d < R && d > 0.1) {
                    var force = (1 - d / R) * (0.9 + 2.2 * pulse)
                    it.gvx += dx / d * force
                    it.gvy += dy / d * force
                }
                it.gvx += (it.bx - it.gx) * 0.06
                it.gvy += (it.by - it.gy) * 0.06
                it.gvx *= 0.82
                it.gvy *= 0.82
                it.gx += it.gvx
                it.gy += it.gvy
                it.galpha = root.intensity * Math.min(1, it.glife) *
                            (0.35 + 0.65 * Math.min(1, d / R))
                if (idle && d > R * 1.4)
                    it.glife -= 0.02
                if (it.glife <= 0) {
                    it.gVisible = false
                }
            }
            var any = false
            for (var k = 0; k < root.pool; ++k) {
                var q = grains.itemAt(k)
                if (q && q.gVisible) { any = true; break }
            }
            if (!any) {
                running = false
                root.active = false
            }
        }
    }

    onIntensityChanged: staticLayer.requestPaint()
    onCoverageChanged: staticLayer.requestPaint()
    onWidthChanged: staticLayer.requestPaint()
    onHeightChanged: staticLayer.requestPaint()
    Component.onCompleted: staticLayer.requestPaint()
}
