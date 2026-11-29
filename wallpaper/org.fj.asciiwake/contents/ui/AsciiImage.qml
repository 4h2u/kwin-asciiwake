import QtQuick

// Image mode: zeigt ein fertig gerendertes ASCII-Bild (z. B. aus
// ASCII-generator) und legt bei Mausbewegung einen Partikel-Wake aus
// Zeichen in den Farben des Bildes darueber. Keine Neukonvertierung.
Item {
    id: root

    property string imagePath: ""
    property int columns: 160
    property int sampleRows: 90
    property int sampleCols: 160
    property int maxParts: 260
    property var grid: []
    property var parts: []

    function localUrl(path) {
        if (!path)
            return ""
        if (path.indexOf("://") >= 0)
            return path
        return "file://" + path
    }

    function colorAt(nx, ny) {
        if (!grid || grid.length < 4)
            return "#e8e8f0"
        var x = Math.max(0, Math.min(sampleCols - 1, Math.floor(nx * sampleCols)))
        var y = Math.max(0, Math.min(sampleRows - 1, Math.floor(ny * sampleRows)))
        var i = (y * sampleCols + x) * 4
        return "rgb(" + grid[i] + "," + grid[i + 1] + "," + grid[i + 2] + ")"
    }

    function note(px, py) {
        if (bg.status !== Image.Ready || width <= 0 || height <= 0)
            return
        var ramp = " .:-=+*#%@"
        for (var i = 0; i < 3; ++i) {
            if (parts.length >= maxParts)
                parts.shift()
            parts.push({
                x: px + (Math.random() - 0.5) * 26,
                y: py + (Math.random() - 0.5) * 20,
                vx: (Math.random() - 0.5) * 18,
                vy: -10 - Math.random() * 22,
                age: 0,
                life: 0.7 + Math.random() * 0.9,
                ch: ramp.charAt(Math.floor(Math.random() * ramp.length)),
                col: colorAt(px / width, py / height)
            })
        }
        if (!ticker.running)
            ticker.start()
        wake.requestPaint()
    }

    function leave() {
        // Partikel leben aus.
    }

    Image {
        id: bg
        anchors.fill: parent
        source: root.localUrl(root.imagePath)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        onStatusChanged: {
            if (status === Image.Ready)
                sampler.requestPaint()
        }
    }

    // Versteckte, kleine Canvas: liest die Bildfarben fuer den Wake.
    Canvas {
        id: sampler
        visible: false
        width: root.sampleCols
        height: root.sampleRows
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (bg.status === Image.Ready) {
                ctx.drawImage(bg, 0, 0, width, height)
                root.grid = ctx.getImageData(0, 0, width, height).data
            }
        }
    }

    Canvas {
        id: wake
        anchors.fill: parent
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.fillStyle = "red"; ctx.fillRect(10, 10, 80, 40); ctx.fillStyle = "blue"; ctx.fillRect(100, 10, 5 * root.parts.length, 20)
            var px = Math.max(9, Math.round(width / 150))
            ctx.font = px + "px 'DejaVu Sans Mono', monospace"
            ctx.textBaseline = "middle"
            for (var i = 0; i < root.parts.length; ++i) {
                var p = root.parts[i]
                var t = p.age / p.life
                ctx.globalAlpha = Math.max(0, 1 - t) * 0.85
                ctx.fillStyle = p.col
                ctx.fillText(p.ch, p.x, p.y)
            }
            ctx.globalAlpha = 1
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
            for (var i = 0; i < root.parts.length; ++i) {
                var p = root.parts[i]
                p.age += dt
                if (p.age < p.life) {
                    p.x += p.vx * dt
                    p.y += p.vy * dt
                    p.vy += 26 * dt
                    alive.push(p)
                }
            }
            root.parts = alive
            wake.requestPaint()
            if (!alive.length)
                running = false
        }
    }
}
