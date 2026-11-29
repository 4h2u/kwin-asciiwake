import QtQuick
import QtQuick.Window
import "glyphcells.js" as Cells

// ASCII-Physik: Cursor ist ein Repulsor. Basis ist ein einmal gerendertes PNG;
// nur die bewegten Zeichen sind dynamische Text-Items (keine Fullscreen-Canvas).
Item {
    id: root

    property int columns: Cells.cols
    property int rows: Cells.rows
    property string chars: Cells.chars
    property var colors: Cells.colors
    property var body: ({})
    property real pointerX: -1
    property real pointerY: -1
    property real lastInput: 0

    readonly property real cw: width / Math.max(1, columns)
    readonly property real ch: height / Math.max(1, rows)
    readonly property real fontPx: ch
    readonly property string family: "DejaVu Sans Mono"
    // Pixelwerte sind für 1920 px Breite gebaut. fit ist gedeckelt, damit ein
    // falsches Screen.width das Canvas nicht auf Bildschirmgröße aufbläst.
    readonly property real fit: {
        var w = width > 200 ? width : Screen.width
        if (!(w > 0))
            return 1
        return Math.max(0.5, Math.min(1.25, w / 1920))
    }
    property int radiusSetting: 24
    function clampRadius(v) {
        var n = Math.round(Number(v))
        if (!isFinite(n))
            return 24
        return Math.max(8, Math.min(32, n))
    }
    // 48 px ist die harte Grenze für die Schleife. Darüber werden es
    // tausende Zellen pro Frame und plasmashell hängt.
    readonly property real radius: Math.max(6, Math.min(48, clampRadius(radiusSetting) * fit))
    readonly property int poolSize: 100

    function note(px, py) {
        pointerX = px
        pointerY = py
        lastInput = Date.now()
        if (!ticker.running)
            ticker.start()
    }

    function leave() {
    }

    readonly property int pad: Math.min(320, Math.max(96, Math.round(280 * fit)))

    function paintItems() {
        if (pointerX < 0 || pointerY < 0) {
            overlay.visible = false
            return
        }
        overlay.visible = true
        overlay.x = Math.max(0, Math.min(width - pad, pointerX - pad / 2))
        overlay.y = Math.max(0, Math.min(height - pad, pointerY - pad / 2))
        overlay.requestPaint()
    }

    function physics() {
        if (pointerX < 0 || pointerY < 0)
            return
        var R = radius
        if (!(R >= 6 && R <= 48))
            R = 16
        var c0 = Math.max(0, Math.floor((pointerX - R) / cw))
        var c1 = Math.min(columns - 1, Math.floor((pointerX + R) / cw))
        var r0 = Math.max(0, Math.floor((pointerY - R) / ch))
        var r1 = Math.min(rows - 1, Math.floor((pointerY + R) / ch))
        var now = Date.now()

        for (var r = r0; r <= r1; ++r) {
            for (var c = c0; c <= c1; ++c) {
                var i = r * columns + c
                if (body[i])
                    continue
                var cx = c * cw + cw / 2
                var cy = r * ch + ch / 2
                var dx = cx - pointerX
                var dy = cy - pointerY
                if (dx * dx + dy * dy < R * R)
                    body[i] = { x: 0, y: 0, vx: 0, vy: 0 }
            }
        }

        for (var key in body) {
            var b = body[key]
            var i2 = +key
            var col = i2 % columns
            var row = (i2 / columns) | 0
            var px = col * cw + cw / 2
            var py = row * ch + ch / 2
            var dx2 = px - pointerX
            var dy2 = py - pointerY
            var d = Math.sqrt(dx2 * dx2 + dy2 * dy2)
            if (d < R && d > 0.001 && now - lastInput < 160) {
                var force = 1.4 * fit * (1 - d / R)
                b.vx += (dx2 / d) * force
                b.vy += (dy2 / d) * force
            }
            b.vx += -0.085 * b.x
            b.vy += -0.085 * b.y
            b.vx *= 0.84
            b.vy *= 0.84
            b.x += b.vx
            b.y += b.vy
            var off = Math.sqrt(b.x * b.x + b.y * b.y)
            var cap = 8 * fit
            if (off > cap) {
                b.x *= cap / off
                b.y *= cap / off
                b.vx *= 0.5
                b.vy *= 0.5
            }
            if (d > R + 40 * fit && off < 0.35 &&
                    Math.abs(b.vx) + Math.abs(b.vy) < 0.35)
                delete body[key]
        }
        paintItems()
    }

    Image {
        id: base
        anchors.fill: parent
        source: "base.png"
        fillMode: Image.Stretch
        cache: true
        asynchronous: false
    }

    Canvas {
        id: overlay
        width: root.pad
        height: root.pad
        visible: false
        renderStrategy: Canvas.Immediate
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            var size = Math.max(7, Math.round(root.fontPx))
            ctx.font = size + "px '" + root.family + "'"
            ctx.textAlign = "left"
            ctx.textBaseline = "middle"
            var ox = x
            var oy = y
            for (var key in root.body) {
                var b = root.body[key]
                var i = +key
                if (root.chars.charAt(i) === " ")
                    continue
                var col = i % root.columns
                var row = (i / root.columns) | 0
                var ex = col * root.cw - ox
                var ey = row * root.ch - oy
                if (ex < -root.cw || ey < -root.ch || ex > width || ey > height)
                    continue
                ctx.fillStyle = "#000000"
                ctx.fillRect(ex - 1, ey - 1, root.cw + 2, root.ch + 2)
                ctx.fillStyle = root.colors[i]
                ctx.fillText(root.chars.charAt(i), ex + b.x, ey + b.y + root.ch * 0.55)
            }
        }
    }

    Timer {
        id: ticker
        interval: 16
        repeat: true
        running: false
        onTriggered: {
            physics()
            var moving = false
            for (var k in root.body) {
                var b = root.body[k]
                if (Math.abs(b.vx) + Math.abs(b.vy) > 0.08 ||
                        Math.abs(b.x) + Math.abs(b.y) > 0.4) {
                    moving = true
                    break
                }
            }
            if (!moving && Date.now() - root.lastInput > 350) {
                running = false
            }
        }
    }
}
