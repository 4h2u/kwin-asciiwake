import QtQuick
import QtWebSockets
import org.fj.asciiwake 1.0
import "glyphcells.js" as Cells

Item {
    id: root
    anchors.fill: parent

    readonly property int columns: Cells.cols
    readonly property int rows: Cells.rows
    readonly property string chars: Cells.chars
    readonly property var colors: Cells.colors
    readonly property real cw: width / Math.max(1, columns)
    readonly property real ch: height / Math.max(1, rows)
    readonly property real fontPx: ch
    readonly property real radius: 24
    readonly property int poolSize: 100
    property var body: ({})
    property real pointerX: -1
    property real pointerY: -1
    property real lastInput: 0

    function note(px, py) {
        if (!AsciiWake.desktopAt(px, py)) {
            body = ({})
            paintItems()
            return
        }
        pointerX = px
        pointerY = py
        lastInput = Date.now()
        if (!ticker.running)
            ticker.start()
    }

    function paintItems() {
        var used = 0
        for (var key in body) {
            if (used >= poolSize) break
            var b = body[key]
            var i = +key
            if (chars.charAt(i) === " ") continue
            var item = pool.itemAt(used)
            if (!item) break
            item.x = (i % columns) * cw + b.x
            item.y = ((i / columns) | 0) * ch + b.y
            item.glyph = chars.charAt(i)
            item.ink = colors[i]
            item.visible = true
            used += 1
        }
        for (var k = used; k < poolSize; ++k) {
            var spare = pool.itemAt(k)
            if (spare) spare.visible = false
        }
    }

    function physics() {
        if (pointerX < 0 || pointerY < 0) return
        var R = radius
        var c0 = Math.max(0, Math.floor((pointerX - R) / cw))
        var c1 = Math.min(columns - 1, Math.floor((pointerX + R) / cw))
        var r0 = Math.max(0, Math.floor((pointerY - R) / ch))
        var r1 = Math.min(rows - 1, Math.floor((pointerY + R) / ch))
        var now = Date.now()
        for (var r = r0; r <= r1; ++r) {
            for (var c = c0; c <= c1; ++c) {
                var i = r * columns + c
                if (body[i]) continue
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
            var px = (i2 % columns) * cw + cw / 2
            var py = ((i2 / columns) | 0) * ch + ch / 2
            var dx2 = px - pointerX
            var dy2 = py - pointerY
            var d = Math.sqrt(dx2 * dx2 + dy2 * dy2)
            if (d < R && d > 0.001 && now - lastInput < 160) {
                var force = 1.4 * (1 - d / R)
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
            if (off > 8) {
                b.x *= 8 / off
                b.y *= 8 / off
                b.vx *= 0.5
                b.vy *= 0.5
            }
            if (d > R + 40 && off < 0.35 && Math.abs(b.vx) + Math.abs(b.vy) < 0.35)
                delete body[key]
        }
        paintItems()
    }

    Repeater {
        id: pool
        model: root.poolSize
        delegate: Item {
            id: cell
            property string glyph: ""
            property color ink: "#ffffff"
            width: root.cw
            height: root.ch
            visible: false
            Rectangle { anchors.fill: parent; color: "#000000" }
            Text {
                anchors.centerIn: parent
                text: cell.glyph
                color: cell.ink
                font.family: "DejaVu Sans Mono"
                font.pixelSize: Math.max(7, Math.round(root.fontPx))
                textFormat: Text.PlainText
            }
        }
    }

    WebSocket {
        id: bridge
        url: "ws://127.0.0.1:8765"
        active: true
        onStatusChanged: (st) => {
            if (st === WebSocket.Error || st === WebSocket.Closed)
                bridgeRetry.restart()
        }
        onTextMessageReceived: (message) => {
            try {
                var p = JSON.parse(message)
                if (p.x !== undefined) root.note(p.x, p.y)
            } catch (e) {}
        }
    }

    Timer {
        id: bridgeRetry
        interval: 1000
        onTriggered: {
            bridge.active = false
            bridge.active = true
        }
    }

    Timer {
        id: ticker
        interval: 16
        repeat: true
        running: false
        onTriggered: {
            root.physics()
            if (Date.now() - root.lastInput > 900)
                running = false
        }
    }
}
