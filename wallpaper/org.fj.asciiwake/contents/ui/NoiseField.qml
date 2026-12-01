import QtQuick
import QtQml.Models

// ASCII-Korn: statische Fullscreen-Schicht + einzelne Text-Partikel,
// die auf Maus und Klick mit echter Bewegung reagieren.
Item {
    id: root
    property real intensity: 0.0
    property real coverage: 0.3
    property real pointerX: -1
    property real pointerY: -1
    property real radius: 24
    property var maskRects: []
    property real time: 0
    property real clickTime: -100
    property real lastInput: 0
    property bool active: false
    readonly property string chars: "01<>[]{}/\\|#$%&*+=-?"
    readonly property int pool: 80

    function allowed(px, py) {
        if (!maskRects || maskRects.length === 0)
            return true
        var nx = px / Math.max(1, width)
        var ny = py / Math.max(1, height)
        for (var i = 0; i < maskRects.length; ++i) {
            var r = maskRects[i]
            if (nx >= r[0] && nx <= r[2] && ny >= r[1] && ny <= r[3])
                return true
        }
        return false
    }
    function note(px, py) {
        pointerX = px
        pointerY = py
        lastInput = Date.now()
        if (!allowed(px, py)) {
            active = false
            return
        }
        active = true
        seed(px, py)
        ticker.running = true
    }
    function click(px, py) {
        note(px, py)
        clickTime = time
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
                if (!allowed(x, y))
                    continue
                var occupied = false
                for (var j = 0; j < grains.count; ++j) {
                    var g = grains.get(j)
                    if (Math.abs(g.bx - x) < 5 && Math.abs(g.by - y) < 5) {
                        occupied = true
                        break
                    }
                }
                if (occupied || grains.count >= pool)
                    continue
                grains.append({
                    gx: x, gy: y, bx: x, by: y,
                    vx: 0, vy: 0, life: 1.0,
                    ch: chars.charAt((Math.random() * chars.length) | 0),
                    gcolor: Math.random() < 0.25 ? "#ffffff" : "#8dffb0"
                })
            }
        }
    }

    Canvas {
        id: staticLayer
        anchors.fill: parent
        z: 0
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
                    if (!root.allowed(x, y))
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

    ListModel { id: grains }

    Repeater {
        model: grains
        delegate: Item {
            x: gx - 8
            y: gy - 8
            width: 18
            height: 18
            visible: life > 0.01
            Text {
                anchors.centerIn: parent
                text: ch
                color: gcolor
                style: Text.Outline
                styleColor: "#000000"
                opacity: Math.min(1, root.intensity * 1.5) * life
                font.family: "DejaVu Sans Mono"
                font.pixelSize: 14
                font.bold: true
            }
        }
    }

    FrameAnimation {
        id: ticker
        running: false
        onTriggered: {
            root.time += frameTime
            var R = Math.max(12, root.radius)
            var pulse = Math.max(0, 1 - (root.time - root.clickTime) / 0.7)
            var idle = Date.now() - root.lastInput > 550
            for (var i = grains.count - 1; i >= 0; --i) {
                var p = grains.get(i)
                var dx = p.gx - root.pointerX
                var dy = p.gy - root.pointerY
                var d = Math.sqrt(dx * dx + dy * dy)
                var vx = p.vx
                var vy = p.vy
                var life = p.life
                if (d < R && d > 0.1) {
                    var force = (1 - d / R) * (1.1 + 2.6 * pulse)
                    vx += dx / d * force
                    vy += dy / d * force
                    life = Math.min(1.0, life + 0.03)
                }
                vx += (p.bx - p.gx) * 0.06
                vy += (p.by - p.gy) * 0.06
                vx *= 0.82
                vy *= 0.82
                if (idle && d > R * 1.4)
                    life -= 0.02
                if (life <= 0) {
                    grains.remove(i)
                    continue
                }
                grains.setProperty(i, "vx", vx)
                grains.setProperty(i, "vy", vy)
                grains.setProperty(i, "gx", p.gx + vx)
                grains.setProperty(i, "gy", p.gy + vy)
                grains.setProperty(i, "life", life)
            }
            if (grains.count === 0) {
                running = false
                root.active = false
            }
        }
    }

    onMaskRectsChanged: staticLayer.requestPaint()
    onIntensityChanged: staticLayer.requestPaint()
    onCoverageChanged: staticLayer.requestPaint()
    onWidthChanged: staticLayer.requestPaint()
    onHeightChanged: staticLayer.requestPaint()
    Component.onCompleted: staticLayer.requestPaint()
}
