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
    NoiseField {
        id: noise
        anchors.fill: parent
        intensity: Math.max(0, Math.min(1,
            Number(root.configuration.NoiseIntensity || 0) / 100))
        coverage: Math.max(0, Math.min(1,
            Number(root.configuration.NoiseCoverage || 0) / 100))
        pointerX: root.pointerX
        pointerY: root.pointerY
        radius: root.clampRadius(root.configuration.Radius)
        maskRects: root.conversion === 1 ? root.maskRects : []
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
                    noise.click(p.x * root.width / Math.max(1, Screen.width),
                                p.y * root.height / Math.max(1, Screen.height))
                } else if (p.x !== undefined) {
                    root.pointerX = p.x * root.width / Math.max(1, Screen.width)
                    root.pointerY = p.y * root.height / Math.max(1, Screen.height)
                    field.note(p.x * field.width / Math.max(1, Screen.width),
                               p.y * field.height / Math.max(1, Screen.height))
                    noise.note(root.pointerX, root.pointerY)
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
