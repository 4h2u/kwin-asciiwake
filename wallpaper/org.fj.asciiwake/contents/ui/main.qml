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

    GlyphField {
        id: field
        anchors.fill: parent
        radiusSetting: root.clampRadius(root.configuration.Radius)
        smoothMode: root.configuration.Smooth === 1 ? 1 : 0
    }

    // Cursor kommt von der KWin-Bridge (kein Layer-Input auf KDE).
    property string lastConvertRequest: "\u0000"

    function maybeConvert() {
        var img = root.configuration.Image || ""
        if (img === lastConvertRequest)
            return
        lastConvertRequest = img
        if (bridge.status === WebSocket.Open)
            bridge.sendTextMessage(JSON.stringify({ convert: img }))
    }

    WebSocket {
        id: bridge
        url: "ws://127.0.0.1:8765"
        active: true
        onStatusChanged: (st) => {
            if (st === WebSocket.Open) {
                root.maybeConvert()
                root.pushPoll()
            }
        }
        onTextMessageReceived: (message) => {
            try {
                var p = JSON.parse(message)
                if (p.x !== undefined)
                    field.note(p.x * field.width / Math.max(1, Screen.width),
                               p.y * field.height / Math.max(1, Screen.height))
            } catch (e) {
            }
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
        interval: 1000
        repeat: true
        running: true
        onTriggered: {
            root.maybeConvert()
            root.pushPoll()
        }
    }
}
