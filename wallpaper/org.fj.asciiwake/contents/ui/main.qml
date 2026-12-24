import QtQuick
import QtQuick.Window
import QtWebSockets
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid

WallpaperItem {
    id: root

    // Wallpaper items can contribute actions to the desktop context menu.
    // The action opens our standalone settings window through the bridge.
    property bool settingsRequestPending: false
    property bool vpaintRequestPending: false
    function requestSettings() {
        if (bridge.status === WebSocket.Open) {
            bridge.sendTextMessage(JSON.stringify({openSettings: true}))
        } else {
            settingsRequestPending = true
            bridgeRetry.restart()
        }
    }
    function requestVpaint() {
        if (bridge.status === WebSocket.Open) {
            bridge.sendTextMessage(JSON.stringify({openVpaint: true}))
        } else {
            vpaintRequestPending = true
            bridgeRetry.restart()
        }
    }
    contextualActions: [
        PlasmaCore.Action {
            text: "ASCII Wake Settings…"
            icon.name: "asciiwake-settings"
            enabled: true
            onTriggered: root.requestSettings()
        },
        PlasmaCore.Action {
            text: "Open Vulkan Paint"
            icon.name: "vpaint"
            enabled: true
            onTriggered: root.requestVpaint()
        }
    ]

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
        var serial = ++root.maskLoadSerial
        var xhr = new XMLHttpRequest()
        xhr.open("GET", "partial.json")
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE
                    || (xhr.status !== 200 && xhr.status !== 0)
                    || serial !== root.maskLoadSerial)
                return
            try {
                var data = JSON.parse(xhr.responseText)
                if (data && data.rects)
                    root.maskRects = data.rects
            } catch (e) {}
        }
        xhr.send()
    }

    Component.onCompleted: {
        refreshTint()
        loadMask()
        configLateSync.restart()
    }

    function reloadPartial() {
        partialImage.source = ""
        partialImage.source = "partial.png?t=" + Date.now()
        loadMask()
    }

    function clampPoll(v) {
        var n = Math.round(Number(v))
        if (!isFinite(n))
            return 16
        return Math.max(16, Math.min(33, n))
    }

    function clampDetail(v) {
        var n = Math.round(Number(v))
        return isFinite(n) ? Math.max(24, Math.min(300, n)) : 84
    }

    function clampStyle(v) {
        var n = Number(v)
        if (v === null || v === undefined || typeof v === "boolean"
                || v === "" || !isFinite(n) || Math.floor(n) !== n
                || n < 0 || n > 3)
            return 2
        return n
    }

    function clampGlyphSet(v) {
        var n = Math.round(Number(v))
        return isFinite(n) && n >= 0 && n < 5 ? n : 1
    }

    function clampPartialStyle(v) {
        var n = Math.round(Number(v))
        return isFinite(n) && n >= 0 && n < 18 ? n : 1
    }

    // The wallpaper configuration map does not emit a property change for
    // every settings write, so the tint is re-read on the same 1 s tick that
    // drives the conversion. Without this the tint stayed at its boot value.
    property int imageTintHueValue: -1

    function refreshTint() {
        var on = root.configuration.ImageTint
        if (on === undefined || on === null)
            on = false
        if (root.clampStyle(root.configuration.Style) === 3)
            on = false
        var active = on === true || String(on) === "true" || Number(on) === 1
        var h = Number(root.configuration.ImageTintHue)
        if (!isFinite(h))
            h = 172
        root.imageTintHueValue = active && isFinite(h)
            ? Math.max(0, Math.min(359, Math.round(h))) : -1
    }

    function clampRows(v) {
        var n = Math.round(Number(v))
        if (!isFinite(n))
            return 93
        return Math.max(0, Math.min(300, n))
    }

    function clampEdgeThreshold(v) {
        var n = Math.round(Number(v))
        if (!isFinite(n))
            return 3
        return Math.max(1, Math.min(12, n))
    }

    function clampEdgeColors(v) {
        var n = Math.round(Number(v))
        if (!isFinite(n))
            return 8
        return Math.max(2, Math.min(8, n))
    }

    function clampLineArtEffect(v) {
        return Math.round(Number(v)) === 0 ? 0 : 1
    }

    function clampLineArtGlyphs(v) {
        if (v === undefined || v === null)
            return true
        return !(v === false || Number(v) === 0 || String(v).toLowerCase() === "false")
    }

    function clampLineArtGlyphSet(v) {
        var n = Math.round(Number(v))
        return isFinite(n) && n >= 0 && n <= 5 ? n : 0
    }

    function clampSobelStrength(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0, Math.min(4, n)) : 1.77
    }

    function clampSobelThreshold(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0, Math.min(1, n)) : 0.28
    }

    function clampFluidStrength(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.5, Math.min(2.5, n)) : 1.8
    }

    function clampWaveStrength(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.5, Math.min(2.5, n)) : 1.0
    }

    function clampScrambleSpeed(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.25, Math.min(3.0, n)) : 1.85
    }

    function clampGlitchStrength(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.5, Math.min(2.5, n)) : 2.0
    }

    function musicEnabled() {
        var value = root.configuration.MusicReactive
        var enabled = value === true || Number(value) === 1 || String(value).toLowerCase() === "true"
        if (root.covering && root.configuration.MusicPauseUnderWindows !== false)
            return false
        return enabled
    }

    function clampMusicOrigin(v) {
        var n = Math.round(Number(v))
        return isFinite(n) ? Math.max(0, Math.min(6, n)) : 6
    }

    function clampMusicMode(v) {
        var n = Math.round(Number(v))
        return isFinite(n) ? Math.max(0, Math.min(6, n)) : 4
    }

    function clampMosaicSize(v) {
        var n = Math.round(Number(v))
        return isFinite(n) ? Math.max(2, Math.min(8, n)) : 8
    }

    function clampMusicColor(v) {
        var n = Math.round(Number(v))
        return isFinite(n) ? Math.max(0, Math.min(6, n)) : 3
    }

    function clampMusicGradient(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.25, Math.min(3.0, n)) : 2.0
    }

    function clampMusicSensitivity(v, fallback = 1.0) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.25, Math.min(3.0, n)) : fallback
    }

    function clampMusicStrength(v, fallback = 1.0) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.2, Math.min(2.5, n)) : fallback
    }

    function clampMusicSmoothness(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.0, Math.min(1.0, n)) : 0.15
    }

    function clampMusicDynamics(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.0, Math.min(1.0, n)) : 0.5
    }

    function clampMusicBlastThreshold(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.1, Math.min(0.99, n)) : 0.61
    }

    function clampMusicBlastFlameGradient(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.0, Math.min(1.0, n)) : 0.6
    }

    function clampMusicBlastBase(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.0, Math.min(0.5, n)) : 0.12
    }

    function clampBassBoost(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.5, Math.min(2.5, n)) : 2.2
    }

    function clampMotionSpeed(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.5, Math.min(2.5, n)) : 1.0
    }

    function clampSwirlSpeed(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.5, Math.min(2.5, n)) : 1.5
    }

    function clampMotionAmount(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.0, Math.min(2.0, n)) : 1.0
    }

    function clampSwirlRadial(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.0, Math.min(2.0, n)) : 0.55
    }

    function clampMotionBeat(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.0, Math.min(1.0, n)) : 1.0
    }

    function clampRepelFalloff(v) {
        var n = Number(v)
        return isFinite(n) ? Math.max(0.6, Math.min(1.5, n)) : 1.0
    }

    function splitMusicValue(name, legacy, clamp, fallback) {
        var migrated = root.configuration.MusicSplitMigrated === true
                       || String(root.configuration.MusicSplitMigrated) === "true"
        var modern = root.configuration[name]
        var old = root.configuration[legacy]
        if (!migrated && old !== undefined && old !== null
                && Number(old) !== 1.0)
            return clamp(old)
        return modern === undefined || modern === null ? fallback : clamp(modern)
    }

    function clampHexColor(v, fallback) {
        var s = String(v || "").toLowerCase()
        return /^#[0-9a-f]{6}$/.test(s) ? s : fallback
    }

    function clampRadius(v) {
        var n = Math.round(Number(v))
        if (!isFinite(n))
            return 13
        return Math.max(8, Math.min(32, n))
    }

    // Bumped whenever the wallpaper config map changes. Every binding that
    // reads configuration.* references it, so a late config load (or a
    // settings reload) re-evaluates instead of latching the initial 0.
    property int configEpoch: 0

    property var maskRects: []
    property int maskLoadSerial: 0
    // A set VideoLoop always wins: never leave the old base image underneath.
    property bool videoPaused: false
    property bool onBattery: false
    property bool covered: false
    property bool covering: false
    onCoveringChanged: root.pushPoll()
    // Monotonic id per convert request. The bridge echoes it and drops
    // requests overtaken by a newer Apply, so the last state always wins.
    property int convertSeq: 0
    property int appliedSeq: 0
    property int lastSentSeq: 0
    property int lastResponseSeq: 0
    property real lastSentTime: 0
    property string lastVideoAttempt: ""
    property bool perfWatch: false
    property int perfFrames: 0
    property real perfStart: 0
    property string runtimeVideoKey: ""
    property string runtimeVideoLoop: ""
    property string runtimeVideoIndex: ""
    property string runtimeVideoSource: ""
    property bool runtimeVideoDirect: false
    property bool videoModeDirty: false
    property int directLineRevision: 0

    readonly property bool directLineArt: {
        root.configEpoch
        return root.clampStyle(root.configuration.Style) === 3
               && !root.clampLineArtGlyphs(root.configuration.LineArtGlyphs)
    }
    onDirectLineArtChanged: {
        // Keep the old runtime as a fallback, but force a fresh conversion for
        // the new rendering mode. Clearing the loop caused the video to vanish
        // when the saved key was still from the other mode.
        root.videoModeDirty = true
        root.lastVideoAttempt = ""
        root.configEpoch++
        root.tryConvert()
        root.maybeVideoConvert()
    }

    function maybeVideoConvert() {
        if (!root.videoMode || root.clampStyle(root.configuration.Style) !== 3
                || bridge.status !== WebSocket.Open)
            return
        var path = String(root.runtimeVideoSource || root.configuration.VideoLineSource
                          || root.configuration.VideoLoop || "")
        var detail = root.clampDetail(root.configuration.Columns)
        var videoRows = root.clampRows(root.configuration.Rows)
        var effect = root.clampLineArtEffect(root.configuration.LineArtEffect)
        var strength = root.clampSobelStrength(root.configuration.SobelStrength)
        var threshold = root.clampSobelThreshold(root.configuration.SobelThreshold)
        var key = path + "|" + detail + "|" + (videoRows > 0 ? "rows:" + videoRows : "auto") + "|3|"
                  + root.clampEdgeThreshold(root.configuration.EdgeThreshold) + "|"
                  + root.clampEdgeColors(root.configuration.EdgeColors)
        if (effect === 1)
            key += "|sobel:" + strength + ":" + threshold
        var lineGlyphSet = root.clampLineArtGlyphs(root.configuration.LineArtGlyphs)
                           ? root.clampLineArtGlyphSet(root.configuration.LineArtGlyphSet) : 0
        if (lineGlyphSet > 0)
            key += "|line-glyphs:" + lineGlyphSet
        if (!root.clampLineArtGlyphs(root.configuration.LineArtGlyphs)) {
            var bg = String(root.configuration.LineBackground || "#ffffff")
            var edge = String(root.configuration.LineEdge || "#000000")
            key += "|direct:" + (/^#[0-9a-fA-F]{6}$/.test(bg) ? bg.toLowerCase() : "#ffffff")
                   + ":" + (/^#[0-9a-fA-F]{6}$/.test(edge) ? edge.toLowerCase() : "#000000")
        }
        key += "|av4"
        var stored = String(root.runtimeVideoKey || root.configuration.VideoLineKey || "")
        if (!root.videoModeDirty && (stored === key || root.lastVideoAttempt === key))
            return
        root.videoModeDirty = false
        root.lastVideoAttempt = key
        bridge.sendTextMessage(JSON.stringify({
            videoConvert: path, cols: detail, rows: videoRows, fps: 15, duration: 10,
            style: 3, edgeThreshold: root.clampEdgeThreshold(root.configuration.EdgeThreshold),
            edgeColors: root.clampEdgeColors(root.configuration.EdgeColors), videoLineKey: key,
            lineArtEffect: effect, sobelStrength: strength, sobelThreshold: threshold,
            lineArtGlyphs: root.clampLineArtGlyphs(root.configuration.LineArtGlyphs),
            lineArtGlyphSet: lineGlyphSet,
            lineBackground: root.configuration.LineBackground || "#ffffff",
            lineEdge: root.configuration.LineEdge || "#000000"
        }))
    }

    readonly property bool videoMode: {
        root.configEpoch
        return root.configuration.VideoEnabled === true
               && String(root.runtimeVideoLoop || root.configuration.VideoLoop
                         || root.configuration.VideoLineSource || "").length > 0
    }
    readonly property int conversion: {
        root.configEpoch
        if (root.clampStyle(root.configuration.Style) === 3)
            return 0
        var c = Number(root.configuration.Conversion)
        return isFinite(c) ? c : 0
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
        visible: !root.videoMode && root.conversion === 1
    }

    Image {
        id: partialImage
        x: field.contentX
        y: field.contentY
        width: Math.max(1, field.contentW)
        height: Math.max(1, field.contentH)
        asynchronous: true
        source: root.videoMode ? "" : "partial.png"
        fillMode: Image.Stretch
        visible: !root.videoMode && root.conversion === 1 && status === Image.Ready
        cache: true
        onStatusChanged: if (status === Image.Ready) partialImageTexture.scheduleUpdate()
        onWidthChanged: if (status === Image.Ready) partialImageTexture.scheduleUpdate()
        onHeightChanged: if (status === Image.Ready) partialImageTexture.scheduleUpdate()
    }

    ShaderEffectSource {
        id: partialImageTexture
        sourceItem: partialImage
        x: partialImage.x
        y: partialImage.y
        width: partialImage.width
        height: partialImage.height
        visible: partialImage.visible
        live: false
        hideSource: true
    }

    ShaderEffect {
        x: partialImage.x
        y: partialImage.y
        width: partialImage.width
        height: partialImage.height
        visible: partialImage.visible
        property variant partialTexture: partialImageTexture
        property real tintHue: root.imageTintHueValue
        property real blackAndWhiteEnabled: {
            root.configEpoch
            return root.configuration.BlackAndWhite === true
                && root.clampStyle(root.configuration.Style) !== 3 ? 1.0 : 0.0
        }
        property real colorGlowEnabled: {
            root.configEpoch
            return root.configuration.Glow === true
                && root.clampStyle(root.configuration.Style) !== 3 ? 1.0 : 0.0
        }
        property real ambientGate: root.ambientActiveValue ? root.effectiveAmbientGate : 0.0
        property real ambientTime: root.ambientTime
        property vector4d ambient1: Qt.vector4d(root.ambient1[0], root.ambient1[1], root.ambient1[2], root.ambient1[3])
        property vector4d ambient2: Qt.vector4d(root.ambient2[0], root.ambient2[1], root.ambient2[2], root.ambient2[3])
        property vector4d ambient3: Qt.vector4d(root.ambient3[0], root.ambient3[1], root.ambient3[2], root.ambient3[3])
        property vector2d grid: Qt.vector2d(field.columns, field.rows)
        vertexShader: "shaders/recolor.vert.qsb"
        fragmentShader: "shaders/partial-tint.frag.qsb"
    }

    Rectangle {
        anchors.fill: parent
        color: String(root.configuration.LineBackground || "#ffffff")
        visible: root.directLineArt
    }

    Image {
        id: directLineImage
        x: field.contentX; y: field.contentY
        width: Math.max(1, field.contentW); height: Math.max(1, field.contentH)
        source: root.directLineArt && !root.videoMode
                ? "line-direct.png?t=" + root.directLineRevision : ""
        fillMode: Image.Stretch
        smooth: false
        asynchronous: true
        cache: false
        visible: root.directLineArt && !root.videoMode && status === Image.Ready
    }

    AnimatedImage {
        id: directLineVideo
        x: field.contentX; y: field.contentY
        width: Math.max(1, field.contentW); height: Math.max(1, field.contentH)
        source: {
            root.configEpoch
            if (!root.directLineArt || !root.videoMode)
                return ""
            if (root.runtimeVideoDirect && root.runtimeVideoLoop)
                return root.runtimeVideoLoop
            return String(root.configuration.VideoLineKey || "").indexOf("|direct:") >= 0
                   ? String(root.configuration.VideoLoop || "") : ""
        }
        fillMode: root.configuration.Fit === 1 ? Image.Stretch : Image.PreserveAspectCrop
        smooth: false
        playing: !root.videoPaused
        cache: false
        visible: root.directLineArt && root.videoMode && status === Image.Ready
    }

    GlyphField {
        id: field
        visible: !root.directLineArt
        anchors.fill: parent
        overlayOnly: root.videoMode ? false : root.conversion === 1
        asciiRects: root.videoMode ? [] : (root.conversion === 1 ? root.maskRects : [])
        radiusSetting: { root.configEpoch; return root.clampRadius(root.configuration.Radius) }
        smoothMode: { root.configEpoch; return Number(root.configuration.Smooth) === 0 ? 0 : 1 }
        fitMode: { root.configEpoch; return Number(root.configuration.Fit) === 0 ? 0 : 1 }
        imageTintHue: root.imageTintHueValue
        configuredStyle: { root.configEpoch; return root.clampStyle(root.configuration.Style) }
        videoGlyphIndexSource: {
            root.configEpoch
            if (!root.videoMode)
                return ""
            if (root.clampStyle(root.configuration.Style) === 3
                    && root.runtimeVideoDirect !== root.directLineArt) {
                var configDirect = String(root.configuration.VideoLineKey || "").indexOf("|direct:") >= 0
                return configDirect === root.directLineArt
                    ? String(root.configuration.VideoGlyphIndex || "") : ""
            }
            return String(root.runtimeVideoIndex || root.configuration.VideoGlyphIndex || "")
        }
        fluidBackdropSource: { root.configEpoch; return String(root.configuration.Image || "") }
        aspectScale: {
            root.configEpoch
            var s = Number(root.configuration.AspectScale)
            return isFinite(s) ? Math.max(20, Math.min(100, s)) / 100 : 0.95
        }
        mouseMode: {
            root.configEpoch
            var m = root.configuration.Mouse
            // A settings Apply can drop the key entirely; Wave is the
            // configured default for this wallpaper, Repel is an explicit 0.
            if (m === undefined || m === null)
                return 4
            return Math.max(0, Math.min(8, Math.round(m)))
        }
        effectHue: {
            root.configEpoch
            var h = root.configuration.EffectHue
            if (h === undefined || h === null || h < 0)
                return -1
            return Math.max(0, Math.min(359, Math.round(h)))
        }
        videoMode: root.videoMode
        videoLoop: {
            root.configEpoch
            if (!root.videoMode)
                return ""
            if (root.clampStyle(root.configuration.Style) === 3
                    && root.runtimeVideoDirect !== root.directLineArt) {
                var configDirect = String(root.configuration.VideoLineKey || "").indexOf("|direct:") >= 0
                return configDirect === root.directLineArt
                    ? String(root.configuration.VideoLoop || "") : ""
            }
            return String(root.runtimeVideoLoop || root.configuration.VideoLoop || "")
        }
        videoPaused: root.videoPaused
        battery: root.onBattery
        covered: root.covered
        batteryRate: {
            root.configEpoch
            var b = Number(root.configuration.BatteryRate)
            return isFinite(b) ? Math.max(0, Math.min(100, Math.round(b))) : 100
        }
        gradeContrast: { root.configEpoch; return Number(root.configuration.Contrast || 0) }
        gradeHue: { root.configEpoch; return Number(root.configuration.Hue || 0) }
        gradeSaturation: { root.configEpoch; return Number(root.configuration.Saturation || 0) }
        gradeBrightness: { root.configEpoch; return Number(root.configuration.Brightness || 0) }
        fluidStrength: {
            root.configEpoch
            return root.clampFluidStrength(root.configuration.FluidStrength)
        }
        waveStrength: {
            root.configEpoch
            return root.clampWaveStrength(root.configuration.WaveStrength)
        }
        scrambleSpeed: {
            root.configEpoch
            return root.clampScrambleSpeed(root.configuration.ScrambleSpeed)
        }
        glitchStrength: {
            root.configEpoch
            return root.clampGlitchStrength(root.configuration.GlitchStrength)
        }
        musicReactive: { root.configEpoch; return root.musicEnabled() }
        musicOrigin: { root.configEpoch; return root.clampMusicOrigin(root.configuration.MusicOrigin) }
        musicMode: { root.configEpoch; return root.clampMusicMode(root.configuration.MusicMode) }
        musicColorMode: {
            root.configEpoch
            return root.musicEnabled() ? root.clampMusicColor(root.configuration.MusicColor) : 0
        }
        musicGradient: {
            root.configEpoch
            return root.clampMusicGradient(root.configuration.MusicGradient)
        }
        musicColorSensitivity: { root.configEpoch; return root.splitMusicValue("MusicColorSensitivity", "MusicSensitivity", root.clampMusicSensitivity, 1.2) }
        musicVibrationSensitivity: { root.configEpoch; return root.splitMusicValue("MusicVibrationSensitivity", "MusicSensitivity", root.clampMusicSensitivity, 1.0) }
        musicColorStrength: { root.configEpoch; return root.splitMusicValue("MusicColorStrength", "MusicStrength", root.clampMusicStrength, 1.5) }
        musicVibrationStrength: { root.configEpoch; return root.splitMusicValue("MusicVibrationStrength", "MusicStrength", root.clampMusicStrength, 2.0) }
        musicSmoothness: { root.configEpoch; return root.clampMusicSmoothness(root.configuration.MusicSmoothness) }
        musicDynamics: { root.configEpoch; return root.clampMusicDynamics(root.configuration.MusicDynamics) }
        musicBassBoost: { root.configEpoch; return root.clampBassBoost(root.configuration.MusicBassBoost) }
        musicBlast: { root.configEpoch; return root.configuration.MusicBlast === true }
        musicBlastThreshold: { root.configEpoch; return root.clampMusicBlastThreshold(root.configuration.MusicBlastThreshold) }
        musicBlastFlameGradient: { root.configEpoch; return root.clampMusicBlastFlameGradient(root.configuration.MusicBlastFlameGradient) }
        musicBlastBase: { root.configEpoch; return root.clampMusicBlastBase(root.configuration.MusicBlastBase) }
        musicSmooth: {
            root.configEpoch
            var value = root.configuration.MusicSmooth
            return !(value === false || Number(value) === 0
                || String(value).toLowerCase() === "false")
        }
        glow: { root.configEpoch; return root.configuration.Glow === true }
        blackAndWhite: { root.configEpoch; return root.configuration.BlackAndWhite === true }
        ambientGate: root.effectiveAmbientGate
        ambientActiveCount: root.ambientEffectCountValue
        ambientTime: root.ambientTime
        ambient1: root.ambient1
        ambient2: root.ambient2
        ambient3: root.ambient3
        musicBlastFlameColor1: {
            root.configEpoch
            return root.clampHexColor(root.configuration.MusicBlastFlameColor1, "#ff2e05")
        }
        musicBlastFlameColor2: {
            root.configEpoch
            return root.clampHexColor(root.configuration.MusicBlastFlameColor2, "#ffa82e")
        }
        musicBlastFlameColor3: {
            root.configEpoch
            return root.clampHexColor(root.configuration.MusicBlastFlameColor3, "#fff2c7")
        }
        musicVibrateSpeed: { root.configEpoch; return root.clampMotionSpeed(root.configuration.MusicVibrateSpeed) }
        musicRepelSway: { root.configEpoch; return root.clampMotionAmount(root.configuration.MusicRepelSway) }
        musicRepelFalloff: { root.configEpoch; return root.clampRepelFalloff(root.configuration.MusicRepelFalloff) }
        musicRippleSpeed: { root.configEpoch; return root.clampMotionSpeed(root.configuration.MusicRippleSpeed) }
        musicRippleSpacing: { root.configEpoch; return root.clampMotionSpeed(root.configuration.MusicRippleSpacing) }
        musicSwirlSpeed: { root.configEpoch; return root.clampSwirlSpeed(root.configuration.MusicSwirlSpeed) }
        musicSwirlRadial: { root.configEpoch; return root.clampSwirlRadial(root.configuration.MusicSwirlRadial) }
        musicShakeSpeed: { root.configEpoch; return root.clampMotionSpeed(root.configuration.MusicShakeSpeed) }
        musicShakeBeat: { root.configEpoch; return root.clampMotionBeat(root.configuration.MusicShakeBeat) }
        musicWaveSpeed: { root.configEpoch; return root.clampMotionSpeed(root.configuration.MusicWaveSpeed) }
        musicWaveSpacing: { root.configEpoch; return root.clampMotionSpeed(root.configuration.MusicWaveSpacing) }
        musicMosaicSize: { root.configEpoch; return root.clampMosaicSize(root.configuration.MusicMosaicSize) }
        musicColor1: {
            root.configEpoch
            return root.clampHexColor(root.configuration.MusicColor1, "#ff3939")
        }
        musicColor2: {
            root.configEpoch
            return root.clampHexColor(root.configuration.MusicColor2, "#0098ff")
        }
        musicColor3: {
            root.configEpoch
            return root.clampHexColor(root.configuration.MusicColor3, "#ff4086")
        }
        musicColor4: {
            root.configEpoch
            return root.clampHexColor(root.configuration.MusicColor4, "#a433ff")
        }
        clickBurst: { root.configEpoch; return root.configuration.ClickBurst !== false }
        videoMosaic: root.videoMode && root.conversion === 1
        videoMosaicRects: root.videoMode && root.conversion === 1 ? root.maskRects : []
    }

    // The cursor comes from the KWin bridge (no layer input on KDE).
    property string lastConvertRequest: "\u0000"
    property string pendingConvert: ""

    function clampGrade(v, lo, hi) {
        var n = Math.round(Number(v))
        if (!isFinite(n))
            return 0
        return Math.max(lo, Math.min(hi, n))
    }

    function contentPixelSize() {
        if (!(field.contentW >= 1) || !(field.contentH >= 1))
            return [0, 0]
        var ratio = root.desk ? Number(root.desk.devicePixelRatio) : 1
        if (!(ratio > 0) && Number(Screen.devicePixelRatio) > 0)
            ratio = Number(Screen.devicePixelRatio)
        if (!(ratio > 0) || !isFinite(ratio))
            ratio = 1
        ratio = Math.max(0.5, Math.min(4, ratio))
        return [Math.max(64, Math.round(field.contentW * ratio)),
                Math.max(64, Math.round(field.contentH * ratio))]
    }

    function convertKey() {
        var img = root.configuration.Image || ""
        var style = root.clampStyle(root.configuration.Style)
        var pixels = root.contentPixelSize()
        // Edge sliders stay out of the style 0 key, so an unchanged shaded
        // image still matches and is not rebuilt.
        var parts = [
            img,
            root.clampGrade(root.configuration.Contrast, -100, 100),
            root.clampGrade(root.configuration.Hue, -180, 180),
            root.clampGrade(root.configuration.Saturation, -100, 100),
            root.clampGrade(root.configuration.Brightness, -100, 100),
            root.clampGrade(root.configuration.PartialRects, 4, 60),
            root.clampGrade(root.configuration.PartialReal, 0, 100),
            Number(root.configuration.PartialNonce) || 0,
            root.clampDetail(root.configuration.Columns),
            style,
            root.clampRows(root.configuration.Rows),
            root.clampPartialStyle(root.configuration.PartialStyle),
            root.clampGlyphSet(root.configuration.GlyphSet),
            style !== 1 && (root.configuration.RandomGlyphs === true
                            || String(root.configuration.RandomGlyphs) === "true"
                            || Number(root.configuration.RandomGlyphs) === 1) ? 1 : 0,
            pixels[0],
            pixels[1]
        ]
        if (style > 0) {
            parts.push(root.clampEdgeThreshold(root.configuration.EdgeThreshold))
            parts.push(root.clampEdgeColors(root.configuration.EdgeColors))
        }
        if (style === 3) {
            var bg = String(root.configuration.LineBackground || "#ffffff")
            var edge = String(root.configuration.LineEdge || "#000000")
            parts.push(/^#[0-9a-fA-F]{6}$/.test(bg) ? bg.toLowerCase() : "#ffffff")
            parts.push(/^#[0-9a-fA-F]{6}$/.test(edge) ? edge.toLowerCase() : "#000000")
            parts.push(root.clampLineArtEffect(root.configuration.LineArtEffect))
            parts.push(root.clampSobelStrength(root.configuration.SobelStrength))
            parts.push(root.clampSobelThreshold(root.configuration.SobelThreshold))
            parts.push(root.clampLineArtGlyphs(root.configuration.LineArtGlyphs) ? 1 : 0)
            parts.push(root.clampLineArtGlyphs(root.configuration.LineArtGlyphs)
                       ? root.clampLineArtGlyphSet(root.configuration.LineArtGlyphSet) : 0)
        }
        return parts.join("\u001f")
    }

    function convertBody(parts) {
        var body = {
            convert: parts[0],
            contrast: Number(parts[1]),
            hue: Number(parts[2]),
            saturation: Number(parts[3]),
            brightness: Number(parts[4]),
            rects: Number(parts[5]),
            real: Number(parts[6]),
            nonce: Number(parts[7]),
            cols: Number(parts[8]),
            style: Number(parts[9]),
            rows: Number(parts[10]),
            partialStyle: Number(parts[11]),
            glyphSet: Number(parts[12]),
            randomGlyphs: Number(parts[13]),
            pixelWidth: Number(parts[14]),
            pixelHeight: Number(parts[15]),
            seq: (root.convertSeq += 1)
        }
        if (parts.length > 17) {
            body.edgeThreshold = Number(parts[16])
            body.edgeColors = Number(parts[17])
        }
        if (body.style === 3) {
            body.lineBackground = parts[18] || "#ffffff"
            body.lineEdge = parts[19] || "#000000"
            body.lineArtEffect = Number(parts[20])
            body.sobelStrength = Number(parts[21])
            body.sobelThreshold = Number(parts[22])
            body.lineArtGlyphs = Number(parts[23]) !== 0
            body.lineArtGlyphSet = Number(parts[24])
        }
        return body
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
        bridge.sendTextMessage(JSON.stringify(root.convertBody(parts)))
        root.lastSentSeq = root.convertSeq
        root.lastSentTime = Date.now()
    }

    function sendConvert() {
        var key = root.convertKey()
        if (key !== pendingConvert || key === lastConvertRequest)
            return
        if (bridge.status !== WebSocket.Open)
            return
        var parts = key.split("\u001f")
        lastConvertRequest = key
        bridge.sendTextMessage(JSON.stringify(root.convertBody(parts)))
        root.lastSentSeq = root.convertSeq
        root.lastSentTime = Date.now()
    }

    WebSocket {
        id: bridge
        url: "ws://127.0.0.1:8765"
        active: true
        onStatusChanged: (st) => {
            if (st === WebSocket.Open) {
                root.lastConvertRequest = "\u0000"
                root.lastVideoAttempt = ""
                if (root.settingsRequestPending) {
                    root.settingsRequestPending = false
                    bridge.sendTextMessage(JSON.stringify({openSettings: true}))
                }
                if (root.vpaintRequestPending) {
                    root.vpaintRequestPending = false
                    bridge.sendTextMessage(JSON.stringify({openVpaint: true}))
                }
                root.lastPollPayload = ""
                root.tryConvert()
                root.pushPoll()
                root.maybeVideoConvert()
            } else if (st === WebSocket.Error || st === WebSocket.Closed) {
                root.lastPollPayload = ""
                field.resetMusic()
                bridgeRetry.restart()
            }
        }
        onTextMessageReceived: (message) => {
            try {
                var p = JSON.parse(message)
                if (p.seq !== undefined && p.seq > 0 && p.seq < root.appliedSeq)
                    return
                // KWin reports global cursor coordinates. Without the
                // screen offset a pointer on the second monitor maps outside
                // the grid and the effect never fires there.
                var vx = Screen.virtualX !== undefined ? Screen.virtualX : 0
                var vy = Screen.virtualY !== undefined ? Screen.virtualY : 0
                var lx = (p.x - vx) * field.width / Math.max(1, Screen.width)
                var ly = (p.y - vy) * field.height / Math.max(1, Screen.height)
                if (p.click && p.x !== undefined) {
                    field.click(lx, ly)
                } else if (p.x !== undefined) {
                    field.note(lx, ly)
                }
                if (p.seq !== undefined && p.converted !== undefined)
                    root.lastResponseSeq = Math.max(root.lastResponseSeq, p.seq)
                if (p.converted === false && (p.seq === undefined || p.seq === root.lastSentSeq))
                    root.lastConvertRequest = "\u0000"
                // HOOK wallpaperOccluded: p.covered is cursor-over-window, not
                // surface occlusion. Music must keep running under a window.
                if (p.covered !== undefined)
                    root.covered = p.covered
                if (p.musicClients !== undefined)
                    root.musicClients = Number(p.musicClients) || 0
                if (p.battery !== undefined)
                    root.onBattery = p.battery
                if (p.paused !== undefined)
                    root.videoPaused = p.paused
                if (p.covering !== undefined)
                    root.covering = p.covering
                if (p.configPush) {
                    root.configEpoch++
                    configPushTimer.restart()
                }
                if (p.perfWatch !== undefined) {
                    root.perfWatch = p.perfWatch === true
                    root.perfFrames = 0
                    root.perfStart = Date.now()
                }
                if (p.audio) {
                    field.applyAudio(p.audio)
                    if (p.audio.ambientGate !== undefined)
                        root.ambientGate = root.musicEnabled() ? Number(p.audio.ambientGate) : 1.0
                }
                if (p.videoMask) {
                    field.videoMaskSource = p.videoMask + "?t=" + Date.now()
                }
                if (p.videoGlyphIndex && root.clampStyle(root.configuration.Style) === 3) {
                    root.runtimeVideoIndex = p.videoGlyphIndex
                    root.runtimeVideoKey = p.videoLineKey || ""
                    root.configEpoch++
                } else if (p.videoGlyphIndex) {
                    root.lastVideoAttempt = ""
                }
                if (p.videoReady) {
                    var directPayload = p.videoDirect === true
                    root.runtimeVideoKey = p.videoLineKey || ""
                    root.runtimeVideoSource = p.source || root.runtimeVideoSource
                    if (root.clampStyle(root.configuration.Style) !== 3
                            || directPayload === root.directLineArt) {
                        root.runtimeVideoDirect = directPayload
                        root.runtimeVideoLoop = p.videoReady
                        root.lastVideoAttempt = ""
                        root.configEpoch++
                    }
                } else if (p.videoConverted === false) {
                    root.lastVideoAttempt = ""
                }
                if (p.mask !== undefined) {
                    // Invalidate the startup XHR so it cannot restore an old mask.
                    root.maskLoadSerial++
                    root.maskRects = p.mask
                }
                if (p.partial)
                    partialImage.source = p.partial
                else if (p.converted)
                    root.reloadPartial()
                if (p.converted)
                    root.directLineRevision++
                if (p.chars) {
                    if (p.seq !== undefined && p.seq > 0)
                        root.appliedSeq = Math.max(root.appliedSeq, p.seq)
                    field.applyCells(p)
                }
            } catch (e) {
            }
        }
    }

    // An Apply writes several keys at once; one debounced convert is enough.
    Timer {
        id: convertDebounce
        interval: 650
        repeat: false
        onTriggered: {
            root.tryConvert()
            root.maybeVideoConvert()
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

    property string lastPollPayload: ""
    property real ambientGate: 1.0
    // The audio gate is authoritative only while MusicReactive is on. After
    // turning MusicReactive off no further audio events arrive, so an old 0
    // must not keep ambient suppressed.
    readonly property real effectiveAmbientGate: root.musicEnabled() ? root.ambientGate : 1.0
    property real ambientTime: 0.0
    property var ambient1: {
        root.configEpoch
        return [Number(root.configuration.Ambient1Effect || 0),
                Number(root.configuration.Ambient1Amount || 0),
                Number(root.configuration.Ambient1Speed || 0),
                Number(root.configuration.Ambient1Density || 0)]
    }
    property var ambient2: {
        root.configEpoch
        return [Number(root.configuration.Ambient2Effect || 0),
                Number(root.configuration.Ambient2Amount || 0),
                Number(root.configuration.Ambient2Speed || 0),
                Number(root.configuration.Ambient2Density || 0)]
    }
    property var ambient3: {
        root.configEpoch
        return [Number(root.configuration.Ambient3Effect || 0),
                Number(root.configuration.Ambient3Amount || 0),
                Number(root.configuration.Ambient3Speed || 0),
                Number(root.configuration.Ambient3Density || 0)]
    }
    readonly property bool ambientActiveValue: {
        root.configEpoch
        return Number(root.configuration.Ambient1Effect || 0) > 0
            || Number(root.configuration.Ambient2Effect || 0) > 0
            || Number(root.configuration.Ambient3Effect || 0) > 0
    }
    readonly property int ambientEffectCountValue: {
        root.configEpoch
        return (Number(root.configuration.Ambient1Effect || 0) > 0 ? 1 : 0)
            + (Number(root.configuration.Ambient2Effect || 0) > 0 ? 1 : 0)
            + (Number(root.configuration.Ambient3Effect || 0) > 0 ? 1 : 0)
    }
    function ambientActive() { return root.ambientActiveValue }
    function ambientEffectCount() { return root.ambientEffectCountValue }
    Timer {
        interval: 50
        repeat: true
        running: root.ambientActiveValue && root.effectiveAmbientGate > 0.0001
        onTriggered: root.ambientTime += interval / 1000
    }
    property int musicClients: 0
    function pushPoll() {
        if (bridge.status !== WebSocket.Open)
            return
        var payload = JSON.stringify({
            pollMs: root.clampPoll(root.configuration.PollMs),
            musicReactive: root.musicEnabled(),
            musicCapture: root.configuration.MusicCapture === true,
            ambientActive: root.musicEnabled() && root.ambientActiveValue
        })
        // Identical steady-state polls must not re-enter the bridge audio
        // start path. A reconnect clears lastPollPayload and sends once.
        if (payload === root.lastPollPayload)
            return
        root.lastPollPayload = payload
        bridge.sendTextMessage(payload)
    }


    Timer {
        id: convertHold
        interval: 2000
        onTriggered: root.sendConvert()
    }
    Timer {
        id: configPushTimer
        interval: 250
        repeat: false
        onTriggered: {
            root.configEpoch++
            root.tryConvert()
            root.maybeVideoConvert()
        }
    }
    Timer {
        interval: 1000
        repeat: true
        running: true
        onTriggered: {
            root.refreshTint()
            if (root.lastConvertRequest !== "\u0000" && root.lastSentSeq > 0
                    && root.lastResponseSeq < root.lastSentSeq
                    && Date.now() - root.lastSentTime > 30000) {
                root.lastConvertRequest = "\u0000"
            }
            root.tryConvert()
            root.pushPoll()
        }
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        propagateComposedEvents: true
        onPressed: (mouse) => {
            field.click(mouse.x, mouse.y)
            mouse.accepted = false
        }
    }


    Connections {
        target: root.configuration
        function onValueChanged(key, value) {
            root.configEpoch = root.configEpoch + 1
            root.pushPoll()
            if (root.clampStyle(root.configuration.Style) !== 3)
                root.lastVideoAttempt = ""
            convertDebounce.restart()
        }
    }

    // One late re-read covers the case where the config map is populated after
    // Component.onCompleted without emitting valueChanged for the first load.
    Timer {
        id: configLateSync
        interval: 700
        repeat: false
        onTriggered: root.configEpoch = root.configEpoch + 1
    }
    // Live FPS is only counted while the settings Performance tab requests it.
    FrameAnimation {
        id: perfFrameAnimation
        running: root.perfWatch
        onTriggered: {
            root.perfFrames++
            if (root.perfStart === 0)
                root.perfStart = Date.now()
            var elapsed = Date.now() - root.perfStart
            if (elapsed >= 1000) {
                var fps = Math.round(root.perfFrames * 10000 / elapsed) / 10
                if (bridge.status === WebSocket.Open)
                    bridge.sendTextMessage(JSON.stringify({perf: {
                        fps: fps,
                        pollMs: root.clampPoll(root.configuration.PollMs),
                        cols: Number(field.columns) || 0,
                        rows: Number(field.rows) || 0,
                        style: root.clampStyle(root.configuration.Style),
                        videoMode: root.videoMode === true,
                        videoPaused: root.videoPaused === true,
                        covered: root.covered === true
                    }}))
                root.perfFrames = 0
                root.perfStart = Date.now()
            }
        }
    }
}
