import QtQuick
import "cells.js" as Cells

// Echter Quad-Renderer. Die Zellen (2x2-Tintenmaske + Farbe) kommen
// vorberechnet aus cells.js (tools/quad_cells.py); QML zeichnet nur Rechtecke.
// Maus: Zellen unter dem Zeiger leuchten kurz auf und werden leicht versetzt.
Item {
    id: root

    property int columns: Cells.cols
    property int rows: Cells.rows
    property var masks: Cells.masks
    property var colors: Cells.colors
    property var trail: []
    property int maxTrail: 40

    readonly property real cw: width / Math.max(1, columns)
    readonly property real ch: height / Math.max(1, rows)

    function cellIndex(x, y) {
        var c = Math.floor(x / cw)
        var r = Math.floor(y / ch)
        if (c < 0 || r < 0 || c >= columns || r >= rows)
            return -1
        return r * columns + c
    }

    function brighten(color, add) {
        var r = parseInt(color.substr(1, 2), 16)
        var g = parseInt(color.substr(3, 2), 16)
        var b = parseInt(color.substr(5, 2), 16)
        return "rgb(" + Math.min(255, r + add) + ","
                + Math.min(255, g + add) + ","
                + Math.min(255, b + add) + ")"
    }

    function quad(ctx, i, x, y, w, h, color) {
        var mask = masks[i] || 0
        if (!mask)
            return
        var xm = x + (w >> 1)
        var ym = y + (h >> 1)
        ctx.fillStyle = color
        if (mask & 1) ctx.fillRect(x, y, xm - x, ym - y)
        if (mask & 2) ctx.fillRect(xm, y, x + w - xm, ym - y)
        if (mask & 4) ctx.fillRect(x, ym, xm - x, y + h - ym)
        if (mask & 8) ctx.fillRect(xm, ym, x + w - xm, y + h - ym)
    }

    function note(px, py) {
        var i = cellIndex(px, py)
        if (i < 0)
            return
        trail.push({
            i: i,
            age: 0,
            life: 0.5 + Math.random() * 0.45,
            dx: (Math.random() - 0.5) * 6,
            dy: (Math.random() - 0.5) * 6
        })
        if (trail.length > maxTrail)
            trail.shift()
        if (!ticker.running)
            ticker.start()
        overlay.requestPaint()
    }

    function leave() {
    }

    Canvas {
        id: base
        anchors.fill: parent
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate
        onPaint: {
            var ctx = getContext("2d")
            ctx.fillStyle = "#000000"
            ctx.fillRect(0, 0, width, height)
            for (var i = 0; i < masks.length; ++i) {
                var col = i % columns
                var row = (i / columns) | 0
                var x = Math.round(col * cw)
                var y = Math.round(row * ch)
                var w = Math.max(1, Math.round((col + 1) * cw) - x)
                var h = Math.max(1, Math.round((row + 1) * ch) - y)
                quad(ctx, i, x, y, w, h, colors[i])
            }
        }
        Component.onCompleted: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }

    Canvas {
        id: overlay
        anchors.fill: parent
        renderStrategy: Canvas.Immediate
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            for (var t = 0; t < trail.length; ++t) {
                var item = trail[t]
                var i = item.i
                var col = i % columns
                var row = (i / columns) | 0
                var x = Math.round(col * cw)
                var y = Math.round(row * ch)
                var w = Math.max(1, Math.round((col + 1) * cw) - x)
                var h = Math.max(1, Math.round((row + 1) * ch) - y)
                var k = 1 - item.age / item.life
                ctx.fillStyle = "#000000"
                ctx.fillRect(x - 2, y - 2, w + 4, h + 4)
                ctx.fillStyle = "rgba(150,225,255," + (0.30 * k).toFixed(3) + ")"
                ctx.fillRect(x - 2, y - 2, w + 4, h + 4)
                ctx.fillStyle = "rgba(210,245,255," + (0.90 * k).toFixed(3) + ")"
                ctx.fillRect(x + w * 0.3, y + h * 0.3, w * 0.4, h * 0.4)
            }
        }
    }

    Timer {
        id: ticker
        interval: 33
        repeat: true
        running: false
        onTriggered: {
            var alive = []
            var dt = 0.033
            for (var i = 0; i < trail.length; ++i) {
                var item = trail[i]
                item.age += dt
                if (item.age < item.life)
                    alive.push(item)
            }
            trail = alive
            overlay.requestPaint()
            if (!alive.length)
                running = false
        }
    }
}
