import QtQuick

// Chafa quad cells: each cell is the 2×2 ink mask (space ▘▝▀ ▖▌▞▛ ▗▚▐▜ ▄▙▟█),
// drawn as filled quadrants so the cells tile. Font glyphs leave gaps.
// Luminance is jp2a's BT.601 weights. Ink is the brightest pixel in a
// quadrant, not the box average, so thin strokes survive.
Item {
    id: field

    property string imagePath: ""
    property int columns: 140
    property int fontPx: 12
    property int gridCols: 1
    property int gridRows: 1
    property real cellW: 8
    property real cellH: 14
    property int sampleGen: 0
    property real builtW: -1
    property real builtH: -1
    property int activeCount: 0
    property bool ready: false
    property string status: "leer"
    property var indexOf: []
    property var reds: []
    property var greens: []
    property var blues: []
    property var energy: []
    property var shiftX: []
    property var shiftY: []
    property var drawnX: []
    property var drawnY: []
    property var held: []
    property bool pointing: false
    property real pointerX: -1
    property real pointerY: -1
    property var active: []
    property int hoverCol: -1
    property int hoverRow: -1
    property bool paintQueued: false
    property bool fullPaint: true
    property int viewW: 0
    property int viewH: 0
    property var dirty: []
    property var retired: []
    property int litCells: 0
    property int ink: -1
    property int probeW: 0
    property int peak: 0
    property int srcW: 0
    property int sampleW: 0
    signal gridReady()

    function localUrl(path) {
        if (!path)
            return ""
        if (path.indexOf("://") >= 0)
            return path
        return "file://" + path
    }

    function schedule() {
        rebuildTimer.restart()
    }

    function rebuild() {
        var w = viewW > 0 ? viewW : width
        var h = viewH > 0 ? viewH : height
        if (w < 40 || h < 40 || !imagePath) {
            status = imagePath ? "too small" : "no image"
            return
        }
        if (src.status !== Image.Ready) {
            status = "loading"
            return
        }
        if (ready && Math.abs(w - builtW) < 8 && Math.abs(h - builtH) < 8)
            return
        finishMetrics()
    }

    function finishMetrics() {
        status = "metrics"
        var w = viewW > 0 ? viewW : width
        var h = viewH > 0 ? viewH : height
        var advance = fm.advanceWidth("M")
        var line = Math.ceil(fm.height)
        var px = fm.font.pixelSize > 0 ? fm.font.pixelSize : fontPx
        if (advance < 1 || line < 1 || px < 1) {
            status = "font"
            return
        }
        var fit = Math.round((w / columns) / (advance / px))
        fontPx = Math.max(6, Math.min(42, fit))
        line = Math.max(1, Math.ceil(line * fontPx / px))
        var cols = columns
        var rows = Math.max(4, Math.floor(h / line))
        if (rows > 160)
            rows = 160
        if (ready && gridCols === cols && gridRows === rows && Math.abs(cellW - w / cols) < 0.5)
            return
        builtW = w
        builtH = h
        cellW = w / cols
        cellH = h / rows
        gridCols = cols
        gridRows = rows
        sampleGen++
        status = "paint"
        sample.requestPaint()
    }

    function commitSample(gen, px, sw, sh) {
        if (gen !== sampleGen)
            return
        var cols = gridCols
        var rows = gridRows
        var n = cols * rows
        var data = px.data
        sw = sw || cols
        sh = sh || rows
        if (!data || data.length < sw * sh * 4) {
            status = "sample empty"
            return
        }
        var idx = new Array(n)
        var rr = new Array(n)
        var gg = new Array(n)
        var bb = new Array(n)
        var en = new Array(n)
        var sx = new Array(n)
        var sy = new Array(n)
        var dxa = new Array(n)
        var dya = new Array(n)
        var hd = new Array(n)
        var lit = 0
        var peakSum = 0
        var bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
        function qstat(xa, xb, ya, yb) {
            var maxL = 0
            var sr = 0
            var sg = 0
            var sb = 0
            var sn = 0
            var ar = 0
            var ag = 0
            var ab = 0
            var an = 0
            for (var y = ya; y < yb; ++y) {
                var rowOff = y * sw * 4
                for (var x = xa; x < xb; ++x) {
                    var o = rowOff + x * 4
                    var r = data[o]
                    var g = data[o + 1]
                    var b = data[o + 2]
                    var lum = (0.2989 * r + 0.5870 * g + 0.1141 * b) / 255
                    ar += r
                    ag += g
                    ab += b
                    an++
                    if (lum > maxL)
                        maxL = lum
                    if (lum >= 0.08) {
                        sr += r
                        sg += g
                        sb += b
                        sn++
                    }
                }
            }
            if (an < 1)
                return [0, 0, 0, 0]
            if (sn < 1)
                return [maxL, ar / an, ag / an, ab / an]
            return [maxL, sr / sn, sg / sn, sb / sn]
        }
        for (var row = 0; row < rows; ++row) {
            var y0 = (row * sh / rows) | 0
            var y1 = (((row + 1) * sh / rows) | 0)
            if (y1 <= y0)
                y1 = y0 + 1
            var ym = y0 + ((y1 - y0) >> 1)
            if (ym <= y0)
                ym = y1
            for (var col = 0; col < cols; ++col) {
                var x0 = (col * sw / cols) | 0
                var x1 = (((col + 1) * sw / cols) | 0)
                if (x1 <= x0)
                    x1 = x0 + 1
                var xm = x0 + ((x1 - x0) >> 1)
                if (xm <= x0)
                    xm = x1
                var q0 = qstat(x0, xm, y0, ym)
                var q1 = qstat(xm, x1, y0, ym)
                var q2 = qstat(x0, xm, ym, y1)
                var q3 = qstat(xm, x1, ym, y1)
                var jitter = (bayer[(col & 3) + ((row & 3) << 2)] - 7.5) * 0.004
                var thresh = 0.10 + jitter
                var mask = 0
                var fr = 0
                var fg = 0
                var fb = 0
                var fn = 0
                var qs = [q0, q1, q2, q3]
                for (var q = 0; q < 4; ++q) {
                    if (qs[q][0] < thresh)
                        continue
                    mask |= 1 << q
                    fr += qs[q][1]
                    fg += qs[q][2]
                    fb += qs[q][3]
                    fn++
                }
                var i = row * cols + col
                idx[i] = mask
                if (mask)
                    lit++
                rr[i] = fn ? (fr / fn) | 0 : 0
                gg[i] = fn ? (fg / fn) | 0 : 0
                bb[i] = fn ? (fb / fn) | 0 : 0
                var sum = rr[i] + gg[i] + bb[i]
                if (sum > peakSum)
                    peakSum = sum
                en[i] = 0
                sx[i] = 0
                sy[i] = 0
                dxa[i] = 0
                dya[i] = 0
                hd[i] = 0
            }
        }
        indexOf = idx
        reds = rr
        greens = gg
        blues = bb
        energy = en
        shiftX = sx
        shiftY = sy
        drawnX = dxa
        drawnY = dya
        held = hd
        pointing = false
        active = []
        activeCount = 0
        hoverCol = -1
        hoverRow = -1
        dirty = []
        retired = []
        fullPaint = true
        litCells = lit
        peak = peakSum
        ready = true
        status = cols + "×" + rows
        basePaintTimer.restart()
        gridReady()
    }

    function leave() {
        pointing = false
        hoverCol = -1
        hoverRow = -1
        applyField()
    }

    function quant(v) {
        var s = v < 0 ? -1 : 1
        return s * (Math.round(Math.abs(v) / 2) * 2)
    }

    function pullOf(col, row) {
        var cx = (col + 0.5) * cellW
        var cy = (row + 0.5) * cellH
        var dx = pointerX - cx
        var dy = pointerY - cy
        var dist = Math.sqrt(dx * dx + dy * dy)
        var reachPx = 6 * Math.max(cellW, cellH)
        if (dist < 1 || dist > reachPx)
            return [0, 0]
        var t = 1 - dist / reachPx
        t = t * t
        var mag = Math.min(dist * 0.72, Math.min(cellW, cellH) * 1.2) * t
        return [quant(dx / dist * mag), quant(dy / dist * mag)]
    }

    function note(x, y) {
        if (!ready || cellW < 1 || cellH < 1)
            return
        if (pointing && Math.abs(x - pointerX) < 1 && Math.abs(y - pointerY) < 1)
            return
        var col = Math.floor(x / cellW)
        var row = Math.floor(y / cellH)
        if (col < 0 || row < 0 || col >= gridCols || row >= gridRows)
            return
        pointerX = x
        pointerY = y
        hoverCol = col
        hoverRow = row
        pointing = true
        applyField()
    }

    function energyAt(x, y) {
        if (!ready || !pointing || cellW < 1)
            return 0
        var col = Math.floor(x / cellW)
        var row = Math.floor(y / cellH)
        if (col === hoverCol && row === hoverRow)
            return 1
        return 0
    }

    function poke() {
        if (paintQueued)
            return
        paintQueued = true
        paintTimer.start()
    }

    function applyField() {
        if (!ready || !shiftX || shiftX.length < gridCols * gridRows)
            return
        var cols = gridCols
        var rows = gridRows
        var reach = 6
        var seen = {}
        if (pointing && hoverCol >= 0) {
            var c0 = Math.max(0, hoverCol - reach)
            var c1 = Math.min(cols - 1, hoverCol + reach)
            var r0 = Math.max(0, hoverRow - reach)
            var r1 = Math.min(rows - 1, hoverRow + reach)
            for (var row = r0; row <= r1; ++row) {
                for (var col = c0; col <= c1; ++col) {
                    var i = row * cols + col
                    var p = pullOf(col, row)
                    seen[i] = 1
                    if (shiftX[i] !== p[0] || shiftY[i] !== p[1]) {
                        shiftX[i] = p[0]
                        shiftY[i] = p[1]
                        dirty.push(i)
                    }
                    if ((p[0] !== 0 || p[1] !== 0) && !held[i]) {
                        active.push(i)
                        held[i] = 1
                    }
                }
            }
        }
        var next = []
        var src = active
        for (var k = 0; k < src.length; ++k) {
            var j = src[k]
            if (seen[j]) {
                if (shiftX[j] !== 0 || shiftY[j] !== 0)
                    next.push(j)
                else
                    held[j] = 0
                continue
            }
            var sx0 = shiftX[j]
            var sy0 = shiftY[j]
            var nx = sx0 > 2 ? sx0 - 2 : (sx0 < -2 ? sx0 + 2 : 0)
            var ny = sy0 > 2 ? sy0 - 2 : (sy0 < -2 ? sy0 + 2 : 0)
            if (nx !== sx0 || ny !== sy0) {
                shiftX[j] = nx
                shiftY[j] = ny
                dirty.push(j)
            }
            if (nx === 0 && ny === 0) {
                retired.push(j)
                held[j] = 0
            } else {
                next.push(j)
            }
        }
        active = next
        activeCount = next.length
        if (dirty.length > 0 || retired.length > 0)
            poke()
    }

    function paintQuad(ctx, i, x, y, w, h) {
        var mask = indexOf[i] || 0
        if (!mask)
            return
        var xm = x + (w >> 1)
        var ym = y + (h >> 1)
        ctx.fillStyle = "rgb(" + reds[i] + "," + greens[i] + "," + blues[i] + ")"
        if (mask & 1)
            ctx.fillRect(x, y, xm - x, ym - y)
        if (mask & 2)
            ctx.fillRect(xm, y, x + w - xm, ym - y)
        if (mask & 4)
            ctx.fillRect(x, ym, xm - x, y + h - ym)
        if (mask & 8)
            ctx.fillRect(xm, ym, x + w - xm, y + h - ym)
    }

    function paintCells(ctx, which) {
        var cols = gridCols
        for (var k = 0; k < which.length; ++k) {
            var i = which[k]
            var col = i % cols
            var row = (i / cols) | 0
            var x = Math.round(col * cellW)
            var y = Math.round(row * cellH)
            var w = Math.max(1, Math.round((col + 1) * cellW) - x)
            var h = Math.max(1, Math.round((row + 1) * cellH) - y)
            paintQuad(ctx, i, x, y, w, h)
        }
    }

    function paintMoved(ctx) {
        var gone = retired
        var draw = dirty
        retired = []
        dirty = []
        var touch = {}
        function mark(x, y, w, h) {
            ctx.fillStyle = "#000000"
            ctx.fillRect(x, y, w, h)
            var c0 = Math.max(0, Math.floor(x / cellW))
            var c1 = Math.min(gridCols - 1, Math.floor((x + w - 1) / cellW))
            var r0 = Math.max(0, Math.floor(y / cellH))
            var r1 = Math.min(gridRows - 1, Math.floor((y + h - 1) / cellH))
            for (var r = r0; r <= r1; ++r) {
                var base = r * gridCols
                for (var c = c0; c <= c1; ++c)
                    touch[base + c] = 1
            }
        }
        function wipe(i, ox, oy) {
            var col = i % gridCols
            var row = (i / gridCols) | 0
            var x = Math.round(col * cellW) + ox
            var y = Math.round(row * cellH) + oy
            var w = Math.max(1, Math.round((col + 1) * cellW) - Math.round(col * cellW))
            var h = Math.max(1, Math.round((row + 1) * cellH) - Math.round(row * cellH))
            mark(x, y, w, h)
        }
        var k, i, ox, oy
        for (k = 0; k < gone.length; ++k) {
            i = gone[k]
            ox = drawnX[i] || 0
            oy = drawnY[i] || 0
            wipe(i, ox, oy)
            if (ox !== 0 || oy !== 0)
                wipe(i, 0, 0)
            drawnX[i] = 0
            drawnY[i] = 0
        }
        for (k = 0; k < draw.length; ++k) {
            i = draw[k]
            ox = drawnX[i] || 0
            oy = drawnY[i] || 0
            wipe(i, ox, oy)
            if (ox !== 0 || oy !== 0)
                wipe(i, 0, 0)
        }
        var keys = Object.keys(touch)
        for (k = 0; k < keys.length; ++k) {
            i = +keys[k]
            if ((shiftX[i] || 0) === 0 && (shiftY[i] || 0) === 0) {
                var col = i % gridCols
                var row = (i / gridCols) | 0
                var x = Math.round(col * cellW)
                var y = Math.round(row * cellH)
                var w = Math.max(1, Math.round((col + 1) * cellW) - x)
                var h = Math.max(1, Math.round((row + 1) * cellH) - y)
                paintQuad(ctx, i, x, y, w, h)
                drawnX[i] = 0
                drawnY[i] = 0
            }
        }
        var live = active
        for (k = 0; k < live.length; ++k) {
            i = live[k]
            ox = shiftX[i] || 0
            oy = shiftY[i] || 0
            if (ox === 0 && oy === 0)
                continue
            var col2 = i % gridCols
            var row2 = (i / gridCols) | 0
            var x2 = Math.round(col2 * cellW)
            var y2 = Math.round(row2 * cellH)
            var w2 = Math.max(1, Math.round((col2 + 1) * cellW) - x2)
            var h2 = Math.max(1, Math.round((row2 + 1) * cellH) - y2)
            ctx.fillStyle = "#000000"
            ctx.fillRect(x2, y2, w2, h2)
            paintQuad(ctx, i, x2 + ox, y2 + oy, w2, h2)
            drawnX[i] = ox
            drawnY[i] = oy
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "#000000"
    }

    Image {
        id: src
        source: field.localUrl(field.imagePath)
        asynchronous: false
        cache: true
        visible: false
        onStatusChanged: {
            if (status === Image.Ready)
                field.schedule()
            else if (status === Image.Error)
                field.status = "image missing"
        }
    }

    FontMetrics {
        id: fm
        font.family: "DejaVu Sans Mono"
        font.pixelSize: field.fontPx
    }

    Canvas {
        id: sample
        z: -1
        width: 640
        height: 700
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate
        onPaint: {
            var gen = field.sampleGen
            var ctx = getContext("2d")
            if (src.status !== Image.Ready || field.gridCols < 2)
                return
            var iw = src.implicitWidth
            var ih = src.implicitHeight
            if (iw < 1 || ih < 1)
                return
            var cover = Math.max(field.gridCols / iw, field.gridRows / ih)
            var cw = field.gridCols / cover
            var ch = field.gridRows / cover
            var sx = (iw - cw) / 2
            var sy = (ih - ch) / 2
            var dw = field.gridCols * 4
            var dh = field.gridRows * 4
            if (dw > width || dh > height) {
                field.status = "too small"
                return
            }
            ctx.imageSmoothingEnabled = false
            ctx.drawImage(src, sx, sy, cw, ch, 0, 0, dw, dh)
            field.status = "sample"
            try {
                field.commitSample(gen, ctx.getImageData(0, 0, dw, dh), dw, dh)
            } catch (e) {
                field.status = "err"
            }
        }
    }

    // One persistent image. A second canvas plus clearRect flashes the
    // unshifted cells every frame; an FBO layer clears the buffer before paint.
    Canvas {
        id: base
        z: 1
        x: 0
        y: 0
        width: field.viewW
        height: field.viewH
        smooth: false
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate
        onPaint: {
            var ctx = getContext("2d")
            if (!field.ready || field.viewW < 40)
                return
            if (field.fullPaint) {
                ctx.fillStyle = "#000000"
                ctx.fillRect(0, 0, width, height)
                var n = field.gridCols * field.gridRows
                var all = new Array(n)
                for (var i = 0; i < n; ++i)
                    all[i] = i
                field.paintCells(ctx, all)
                field.fullPaint = false
                field.dirty = []
                field.retired = []
            }
            field.paintMoved(ctx)
        }
    }

    Text {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 8
        visible: !field.ready
        color: "#888888"
        font.family: "DejaVu Sans Mono"
        font.pixelSize: 14
        text: field.status
    }

    Timer {
        id: rebuildTimer
        interval: 60
        onTriggered: field.rebuild()
    }
    Timer {
        id: metricTimer
        interval: 0
        onTriggered: field.finishMetrics()
    }
    Timer {
        id: samplePaintTimer
        interval: 0
        onTriggered: sample.requestPaint()
    }
    Timer {
        id: basePaintTimer
        interval: 0
        onTriggered: base.requestPaint()
    }
    Timer {
        id: paintTimer
        interval: 16
        onTriggered: {
            field.paintQueued = false
            field.activeCount = field.active.length
            base.requestPaint()
        }
    }
    Timer {
        interval: 16
        repeat: true
        running: field.activeCount > 0 && !field.pointing
        onTriggered: field.applyField()
    }
    Timer {
        interval: 200
        repeat: true
        running: !field.ready
        onTriggered: field.rebuild()
    }

    onWidthChanged: {
        var w = Math.round(width)
        if (viewW > 0 && Math.abs(w - viewW) < 8)
            return
        fullPaint = true
        viewW = w
        schedule()
    }
    onHeightChanged: {
        var h = Math.round(height)
        if (viewH > 0 && Math.abs(h - viewH) < 8)
            return
        fullPaint = true
        viewH = h
        schedule()
    }
    onImagePathChanged: schedule()
    onColumnsChanged: schedule()
}
