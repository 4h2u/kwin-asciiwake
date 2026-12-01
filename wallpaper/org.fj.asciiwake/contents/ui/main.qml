import QtQuick
import QtQuick.Window
import QtWebSockets
import org.kde.plasma.plasmoid

WallpaperItem {
    id: root

    // Preview windows are small. Only the real desktop window gets the observer,
    // otherwise the settings dialog would be covered.
    readonly property var desk: Window.window
    readonly property bool liveDesktop: desk
        && desk.width >= Screen.width * 0.75
        && desk.height >= Screen.height * 0.75

    // The relay is parented to null until this is set, so Window.window
    // inside the relay is always null. Use the wallpaper item's window.
    readonly property Item overlayParent: liveDesktop ? desk.contentItem : null

    function loadMask() {
        var xhr = new XMLHttpRequest()
        xhr.open("GET", "partial.json")
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE
                    || (xhr.status !== 200 && xhr.status !== 0))
                return
            try {
                var data = JSON.parse(xhr.responseText)
                if (data && data.rects)
                    root.maskRects = data.rects
            } catch (e) {}
        }
        xhr.send()
    }

    Component.onCompleted: loadMask()

    function reloadPartial() {
        partialImage.source = ""
        partialImage.source = "partial.png"
        partialRevision++
    }

    function clampPoll(v) {
        var n = Math.round(Number(v))
        if (!isFinite(n))
            return 16
        return Math.max(16, Math.min(33, n))
    }

    function clampRadius(v) {
        var n = Math.round(Number(v))
        if (!isFinite(n))
            return 24
        return Math.max(8, Math.min(32, n))
    }

    property var maskRects: []
    property real pointerX: -1
    property real pointerY: -1
    readonly property int conversion: {
        var c = Number(root.configuration.Conversion)
        return isFinite(c) ? c : 0
    }

    Image {
        id: originalLayer
        anchors.fill: parent
        source: root.configuration.Image || ""
        fillMode: Image.Stretch
        visible: root.conversion === 1
        cache: true
        asynchronous: true
    }

    Image {
        id: asciiSource
        source: "base.png"
        visible: false
        cache: true
    }

    Repeater {
        model: root.conversion === 1 ? root.maskRects : []
        delegate: Image {
            property var rectData: modelData
            x: rectData[0] * root.width
            y: rectData[1] * root.height
            width: (rectData[2] - rectData[0]) * root.width
            height: (rectData[3] - rectData[1]) * root.height
            source: "base.png"
            fillMode: Image.Stretch
            cache: true
            sourceClipRect: {
                if (!asciiSource.sourceSize || asciiSource.sourceSize.width <= 0)
                    return Qt.rect(0, 0, 0, 0)
                return Qt.rect(rectData[0] * asciiSource.sourceSize.width,
                               rectData[1] * asciiSource.sourceSize.height,
                               (rectData[2] - rectData[0]) * asciiSource.sourceSize.width,
                               (rectData[3] - rectData[1]) * asciiSource.sourceSize.height)
            }
            Canvas {
                anchors.fill: parent
                visible: Number(root.configuration.NoiseIntensity || 0) > 0
                renderStrategy: Canvas.Immediate
                antialiasing: false
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    var ni = Math.max(0, Math.min(1,
                        Number(root.configuration.NoiseIntensity || 0) / 100))
                    var nc = Math.max(0, Math.min(1,
                        Number(root.configuration.NoiseCoverage || 0) / 100))
                    if (ni <= 0 || nc <= 0)
                        return
                    var step = 9
                    ctx.font = "10px 'DejaVu Sans Mono'"
                    ctx.textBaseline = "middle"
                    for (var y = 0; y < height; y += step) {
                        for (var x = 0; x < width; x += step) {
                            if (Math.random() > nc)
                                continue
                            ctx.globalAlpha = ni * (0.15 + 0.85 * Math.random())
                            ctx.fillStyle = Math.random() < 0.25 ? "#ffffff" : "#8dffb0"
                            ctx.fillText("01<>[]{}/\\|#$%&*+=-?".charAt((Math.random() * 21) | 0),
                                         x, y + step / 2)
                        }
                    }
                    ctx.globalAlpha = 1
                }
                Component.onCompleted: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
            }
        }
    }

    ListModel { id: noiseGrains }
    Repeater {
        id: noiseRep
        model: noiseGrains
        delegate: Text {
            x: gx - 10; y: gy - 10
            width: 22; height: 22
            text: ch
            color: "#8dffb0"
            style: Text.Outline; styleColor: "#000000"
            font.pixelSize: 24; font.bold: true
            opacity: 0.9 * life
            visible: life > 0.01
        }
    }
    property real noiseTime: 0
    property real noiseClick: -100
    property real noiseLast: 0
    property bool noiseActive: false
    function noiseAllowed(px, py) {
        if (!maskRects || maskRects.length === 0)
            return false
        var nx = px / Math.max(1, width), ny = py / Math.max(1, height)
        for (var i = 0; i < maskRects.length; ++i) {
            var r = maskRects[i]
            if (nx >= r[0] && nx <= r[2] && ny >= r[1] && ny <= r[3])
                return true
        }
        return false
    }
    function noiseSeed(px, py) {
        if (!noiseAllowed(px, py)) return
        var R = Math.max(16, clampRadius(configuration.Radius))
        for (var y = py - R; y <= py + R; y += 9) {
            for (var x = px - R; x <= px + R; x += 9) {
                if ((x-px)*(x-px) + (y-py)*(y-py) > R*R) continue
                if (noiseGrains.count >= 64) return
                noiseGrains.append({ gx: x, gy: y, bx: x, by: y,
                    vx: 0, vy: 0, life: 1,
                    ch: "01<>[]{}/\\|#$%&*+=-?".charAt((Math.random()*21)|0) })
            }
        }
    }
    function noisePrune(px, py) {
        var R = Math.max(16, clampRadius(configuration.Radius))
        for (var i = noiseGrains.count - 1; i >= 0; --i) {
            var g = noiseGrains.get(i)
            var dx = g.bx - px, dy = g.by - py
            if (dx*dx + dy*dy > R*R*4)
                noiseGrains.remove(i)
        }
    }
    function noteNoise(px, py) {
        pointerX = px; pointerY = py; noiseLast = Date.now(); noiseActive = true
        noisePrune(px, py)
        noiseSeed(px, py); noiseTicker.running = true
    }
    function clickNoise(px, py) { noteNoise(px, py); noiseClick = noiseTime }
    FrameAnimation {
        id: noiseTicker
        running: false
        onTriggered: {
            root.noiseTime += frameTime
            var pulse = Math.max(0, 1 - (root.noiseTime - root.noiseClick) / 0.7)
            var idle = Date.now() - root.noiseLast > 550
            var R = Math.max(16, root.clampRadius(root.configuration.Radius))
            for (var i = noiseGrains.count - 1; i >= 0; --i) {
                var p = noiseGrains.get(i)
                var dx = p.gx - root.pointerX, dy = p.gy - root.pointerY
                var d = Math.sqrt(dx*dx + dy*dy)
                var vx = p.vx, vy = p.vy, life = p.life
                if (d < R && d > 0.1) {
                    var f = (1 - d/R) * (1.2 + 2.8*pulse)
                    vx += dx/d*f; vy += dy/d*f; life = Math.min(1, life + 0.03)
                }
                vx += (p.bx-p.gx)*0.06; vy += (p.by-p.gy)*0.06
                vx *= 0.8; vy *= 0.8
                if (idle && d > R*1.4) life -= 0.02
                if (life <= 0) { noiseGrains.remove(i); continue }
                noiseGrains.setProperty(i,"vx",vx); noiseGrains.setProperty(i,"vy",vy)
                noiseGrains.setProperty(i,"gx",p.gx+vx); noiseGrains.setProperty(i,"gy",p.gy+vy)
                noiseGrains.setProperty(i,"life",life)
            }
            if (noiseGrains.count === 0) { running = false; root.noiseActive = false }
        }
    }

    GlyphField {
        id: field
        anchors.fill: parent
        overlayOnly: root.conversion === 1
        asciiRects: root.conversion === 1 ? root.maskRects : []
        radiusSetting: root.clampRadius(root.configuration.Radius)
        smoothMode: root.configuration.Smooth === 1 ? 1 : 0
        fitMode: root.configuration.Fit === 1 ? 1 : 0
        mouseMode: {
            var m = root.configuration.Mouse
            if (m === undefined || m === null)
                return 0
            return Math.max(0, Math.min(6, Math.round(m)))
        }
        effectHue: {
            var h = root.configuration.EffectHue
            if (h === undefined || h === null || h < 0)
                return -1
            return Math.max(0, Math.min(359, Math.round(h)))
        }
        clickBurst: root.configuration.ClickBurst !== false
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        propagateComposedEvents: true
        onPressed: (mouse) => {
            field.burst(mouse.x, mouse.y)
            mouse.accepted = false
        }
    }

    // Cursor kommt von der KWin-Bridge (kein Layer-Input auf KDE).
    property string lastConvertRequest: "\u0000"
    property string pendingConvert: ""

    function clampGrade(v, lo, hi) {
        var n = Math.round(Number(v))
        if (!isFinite(n))
            return 0
        return Math.max(lo, Math.min(hi, n))
    }

    function convertKey() {
        var img = root.configuration.Image || ""
        return [
            img,
            root.clampGrade(root.configuration.Contrast, -100, 100),
            root.clampGrade(root.configuration.Hue, -180, 180),
            root.clampGrade(root.configuration.Saturation, -100, 100),
            root.clampGrade(root.configuration.PartialRects, 4, 60),
            root.clampGrade(root.configuration.PartialReal, 0, 100),
            Number(root.configuration.PartialNonce) || 0
        ].join("\u001f")
    }

    function maybeConvert() {
        var key = root.convertKey()
        if (key === lastConvertRequest)
            return
        pendingConvert = key
        convertHold.restart()
    }

    function tryConvert() {
        var key = root.convertKey()
        if (key === lastConvertRequest)
            return
        if (bridge.status !== WebSocket.Open)
            return
        var parts = key.split("\u001f")
        lastConvertRequest = key
        bridge.sendTextMessage(JSON.stringify({
            convert: parts[0],
            contrast: Number(parts[1]),
            hue: Number(parts[2]),
            saturation: Number(parts[3]),
            rects: Number(parts[4]),
            real: Number(parts[5]),
            nonce: Number(parts[6])
        }))
    }

    function sendConvert() {
        var key = root.convertKey()
        if (key !== pendingConvert || key === lastConvertRequest)
            return
        if (bridge.status !== WebSocket.Open)
            return
        var parts = key.split("\u001f")
        lastConvertRequest = key
        bridge.sendTextMessage(JSON.stringify({
            convert: parts[0],
            contrast: Number(parts[1]),
            hue: Number(parts[2]),
            saturation: Number(parts[3]),
            rects: Number(parts[4]),
            real: Number(parts[5]),
            nonce: Number(parts[6])
        }))
    }

    WebSocket {
        id: bridge
        url: "ws://127.0.0.1:8765"
        active: true
        onStatusChanged: (st) => {
            if (st === WebSocket.Open) {
                root.tryConvert()
                root.pushPoll()
            } else if (st === WebSocket.Error || st === WebSocket.Closed) {
                bridgeRetry.restart()
            }
        }
        onTextMessageReceived: (message) => {
            try {
                var p = JSON.parse(message)
                if (p.click) {
                    field.burst(p.x * field.width / Math.max(1, Screen.width),
                                p.y * field.height / Math.max(1, Screen.height))
                    root.clickNoise(p.x * root.width / Math.max(1, Screen.width),
                                p.y * root.height / Math.max(1, Screen.height))
                } else if (p.x !== undefined) {
                    root.pointerX = p.x * root.width / Math.max(1, Screen.width)
                    root.pointerY = p.y * root.height / Math.max(1, Screen.height)
                    field.note(p.x * field.width / Math.max(1, Screen.width),
                               p.y * field.height / Math.max(1, Screen.height))
                    root.noteNoise(root.pointerX, root.pointerY)
                }
                if (p.mask)
                    root.maskRects = p.mask
                if (p.partial)
                    partialImage.source = p.partial
                else if (p.converted)
                    root.reloadPartial()
                if (p.chars)
                    field.applyCells(p)
            } catch (e) {
            }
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

    function pushPoll() {
        if (bridge.status !== WebSocket.Open)
            return
        bridge.sendTextMessage(JSON.stringify({
            pollMs: root.clampPoll(root.configuration.PollMs)
        }))
    }


    Timer {
        id: convertHold
        interval: 2000
        onTriggered: root.sendConvert()
    }
    Timer {
        interval: 1000
        repeat: true
        running: true
        onTriggered: {
            root.tryConvert()
            root.pushPoll()
        }
    }
}
