import QtQuick

// Statisches ASCII-Korn. Coverage = Wahrscheinlichkeit pro Zelle,
// Intensity = Deckkraft der gezeichneten Glyphen.
Canvas {
    id: root
    property real intensity: 0.0
    property real coverage: 0.3

    visible: intensity > 0.001
    renderStrategy: Canvas.Immediate
    antialiasing: false

    onPaint: {
        var ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        if (intensity <= 0.001 || coverage <= 0.001)
            return
        var step = 9
        var chars = "01<>[]{}/\\|#$%&*+=-?"
        ctx.font = "10px 'DejaVu Sans Mono'"
        ctx.textAlign = "left"
        ctx.textBaseline = "middle"
        for (var y = 0; y < height; y += step) {
            for (var x = 0; x < width; x += step) {
                if (Math.random() > coverage)
                    continue
                var a = intensity * (0.15 + 0.85 * Math.random())
                ctx.globalAlpha = a
                ctx.fillStyle = Math.random() < 0.25 ? "#ffffff" : "#8dffb0"
                ctx.fillText(chars.charAt((Math.random() * chars.length) | 0),
                             x, y + step / 2)
            }
        }
        ctx.globalAlpha = 1
    }

    onIntensityChanged: requestPaint()
    onCoverageChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    Component.onCompleted: requestPaint()
}
