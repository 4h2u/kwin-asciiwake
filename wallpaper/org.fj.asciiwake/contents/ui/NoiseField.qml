import QtQuick

// ASCII-Korn: statische Fullscreen-Schicht + echte Partikel mit
// Position, Geschwindigkeit, Feder und Klick-Impuls.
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
    property var particles: []
    readonly property real pad: Math.max(140, radius * 4 + 40)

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
                for (var j = 0; j < particles.length; ++j) {
                    if (Math.abs(particles[j].bx - x) < 4 &&
                            Math.abs(particles[j].by - y) < 4) {
                        occupied = true
                        break
                    }
                }
                if (occupied)
                    continue
                if (particles.length >= pool)
                    return
                particles.push({
                    x: x, y: y, bx: x, by: y,
                    vx: 0, vy: 0, life: 1.0,
                    ch: chars.charAt((Math.random() * chars.length) | 0),
                    color: Math.random() < 0.25 ? "#ffffff" : "#8dffb0"
                })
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

    Canvas {
        id: dynamicLayer
        width: root.pad
        height: root.pad
        visible: root.active && root.pointerX >= 0 && root.intensity > 0.001
        renderStrategy: Canvas.Immediate
        antialiasing: false
        x: Math.max(0, Math.min(root.width - width, root.pointerX - width / 2))
        y: Math.max(0, Math.min(root.height - height, root.pointerY - height / 2))
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (root.intensity <= 0.001)
                return
            ctx.font = "10px 'DejaVu Sans Mono'"
            ctx.textBaseline = "middle"
            for (var i = 0; i < root.particles.length; ++i) {
                var p = root.particles[i]
                var lx = p.x - dynamicLayer.x
                var ly = p.y - dynamicLayer.y
                if (lx < -10 || ly < -10 || lx > width + 10 || ly > height + 10)
                    continue
                ctx.globalAlpha = root.intensity * p.life *
                                  Math.max(0.12, 1 - Math.sqrt(
                                      (p.x - root.pointerX) * (p.x - root.pointerX) +
                                      (p.y - root.pointerY) * (p.y - root.pointerY)) /
                                      Math.max(1, root.radius * 1.5))
                ctx.fillStyle = p.color
                ctx.fillText(p.ch, lx, ly)
            }
            ctx.globalAlpha = 1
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
            for (var i = root.particles.length - 1; i >= 0; --i) {
                var p = root.particles[i]
                var dx = p.x - root.pointerX
                var dy = p.y - root.pointerY
                var d = Math.sqrt(dx * dx + dy * dy)
                if (d < R && d > 0.1) {
                    var force = (1 - d / R) * (0.9 + 2.4 * pulse)
                    p.vx += dx / d * force
                    p.vy += dy / d * force
                    p.life = Math.min(1.0, p.life + 0.02)
                }
                p.vx += (p.bx - p.x) * 0.06
                p.vy += (p.by - p.y) * 0.06
                p.vx *= 0.82
                p.vy *= 0.82
                p.x += p.vx
                p.y += p.vy
                if (idle && d > R * 1.4)
                    p.life -= 0.02
                if (p.life <= 0)
                    root.particles.splice(i, 1)
            }
            dynamicLayer.requestPaint()
            if (root.particles.length === 0) {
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
