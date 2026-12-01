import QtQuick

// ASCII-Korn: statische Fullscreen-Schicht + interaktive Zone um den Cursor.
Item {
    id: root
    property real intensity: 0.0
    property real coverage: 0.3
    property real pointerX: -1
    property real pointerY: -1
    property real radius: 190
    property real time: 0
    property real clickTime: -100
    property real lastInput: 0
    readonly property string chars: "01<>[]{}/\\|#$%&*+=-?"
    readonly property real pad: 420

    function note(px, py) {
        pointerX = px
        pointerY = py
        lastInput = Date.now()
        ticker.running = true
    }
    function click(px, py) {
        note(px, py)
        clickTime = time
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
        visible: root.pointerX >= 0 && root.intensity > 0.001
        renderStrategy: Canvas.Immediate
        antialiasing: false
        x: Math.max(0, Math.min(root.width - width, root.pointerX - width / 2))
        y: Math.max(0, Math.min(root.height - height, root.pointerY - height / 2))
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (root.intensity <= 0.001 || root.coverage <= 0.001)
                return
            var step = 9
            var cx = width / 2
            var cy = height / 2
            var R = root.radius
            var pulse = Math.max(0, 1 - (root.time - root.clickTime) / 0.8)
            ctx.font = "10px 'DejaVu Sans Mono'"
            ctx.textBaseline = "middle"
            for (var y = 0; y < height; y += step) {
                for (var x = 0; x < width; x += step) {
                    if (Math.random() > root.coverage)
                        continue
                    var dx = x - cx
                    var dy = y - cy
                    var d = Math.sqrt(dx * dx + dy * dy)
                    var push = Math.max(0, 1 - d / R)
                    var force = (18 + 34 * pulse) * push
                    var ox = d > 0.1 ? dx / d * force : 0
                    var oy = d > 0.1 ? dy / d * force : 0
                    ctx.globalAlpha = root.intensity * (0.2 + 0.8 * Math.random())
                    ctx.fillStyle = Math.random() < 0.35 ? "#ffffff" : "#8dffb0"
                    ctx.fillText(root.chars.charAt((Math.random() * root.chars.length) | 0),
                                 x + ox, y + oy + step / 2)
                }
            }
            ctx.globalAlpha = 1
        }
    }

    FrameAnimation {
        id: ticker
        running: false
        onTriggered: {
            root.time += frameTime
            dynamicLayer.requestPaint()
            if (Date.now() - root.lastInput > 450)
                running = false
        }
    }

    onIntensityChanged: {
        staticLayer.requestPaint()
        dynamicLayer.requestPaint()
    }
    onCoverageChanged: {
        staticLayer.requestPaint()
        dynamicLayer.requestPaint()
    }
    onWidthChanged: staticLayer.requestPaint()
    onHeightChanged: staticLayer.requestPaint()
    Component.onCompleted: staticLayer.requestPaint()
}
