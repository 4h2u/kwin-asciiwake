import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import QtWebSockets
import org.kde.kirigami as Kirigami

Item {
    id: root
    visible: true
    width: 1040
    height: 760
    property string title: "ASCII Wake Settings"
    property var settings: backend.config()
    property var presets: backend.listPresets()
    property int selectedPresetIndex: 0
    property string presetStatus: ""
    Connections {
        target: backend
        function onReloadRequested() {
            root.settings = backend.config()
            root.refreshPresets()
            root.dirty = false
            root.resultText = ""
            root.musicAdvancedOpen = false
        }
        function onPresetsChanged() {
            root.refreshPresets()
        }
    }
    property bool ready: false
    property bool dirty: false
    property string videoStatus: ""
    property bool busy: false
    property bool converting: false
    property string busyText: ""
    property string resultText: ""
    property bool busyHadEvent: false
    property bool pendingVideoApply: false
    property string testResult: ""
    property var styleItems: []
    property int tab: 0
    property string menuFont: backend.font()
    property string accentMode: "off"
    property string accentColor: "#7a173a"
    property var accentPreview: ({hex: "#7a173a", source: "Sakura accent"})
    property var recentImages: []
    property var recentVideos: []
    property bool recentImagesExpanded: false
    property bool recentVideosExpanded: false
    property bool deskAvailable: false
    property bool deskHidden: false
    property bool deskBusy: false
    property string deskMessage: ""
    property bool outlineAvailable: false
    property bool outlineEnabled: false
    property bool outlineBusy: false
    property string outlineMessage: ""
    property var perf: ({})
    property real perfFps: 0
    property var wake: ({})
    property real lastImageMs: -1
    property real lastVideoMs: -1
    property real imageStart: 0
    property real videoStart: 0
    property int styleSelectionCount: {
        if (!ready) return 0
        var n = 0
        for (var k = 0; k < 4; ++k)
            if (styleRepeater.itemAt(k).selected) ++n
        return n
    }
    property bool popupVisible: glyphSetChoice.popup.visible
    function markDirty() { if (ready) dirty = true }
    function commit() {
        // QML does not notify bindings when fields of a JS object change.
        // A shallow copy re-evaluates all settings.* bindings.
        settings = Object.assign({}, settings)
        markDirty()
    }
    function set(key, value) {
        settings[key] = value
        commit()
    }
    property string musicPresetName: ""
    property bool musicAdvancedOpen: false
    function musicPresetValues(name) {
        var values = {
            MusicColor: 3, MusicMode: 4, MusicOrigin: 6, MusicGradient: 2.0,
            MusicColorSensitivity: 1.2, MusicVibrationSensitivity: 1.0,
            MusicColorStrength: 1.5, MusicVibrationStrength: 2.0,
            MusicSmoothness: 0.15, MusicDynamics: 0.5, MusicBassBoost: 2.2,
            MusicVibrateSpeed: 1.0, MusicRepelSway: 1.0, MusicRepelFalloff: 1.0,
            MusicRippleSpeed: 1.0, MusicRippleSpacing: 1.0,
            MusicSwirlSpeed: 1.5, MusicSwirlRadial: 0.55,
            MusicShakeSpeed: 1.0, MusicShakeBeat: 1.0,
            MusicWaveSpeed: 1.0, MusicWaveSpacing: 1.0, MusicMosaicSize: 8.0
        }
        if (name === "Bass Focus") {
            values.MusicColorSensitivity = 1.1; values.MusicColorStrength = 1.3
            values.MusicVibrationStrength = 1.8; values.MusicSmoothness = 0.12
            values.MusicDynamics = 0.35; values.MusicBassBoost = 2.1
        } else if (name === "EDM Pulse") {
            values.MusicColor = 6; values.MusicMode = 2
            values.MusicColorSensitivity = 1.15; values.MusicColorStrength = 1.6
            values.MusicVibrationStrength = 1.8; values.MusicSmoothness = 0.08
            values.MusicDynamics = 0.3; values.MusicBassBoost = 1.5
            values.MusicRippleSpeed = 1.2
        } else if (name === "Ambient") {
            values.MusicColor = 5; values.MusicMode = 3; values.MusicGradient = 1.7
            values.MusicColorSensitivity = 1.0; values.MusicVibrationSensitivity = 0.8
            values.MusicColorStrength = 1.0; values.MusicVibrationStrength = 1.0
            values.MusicSmoothness = 0.45; values.MusicDynamics = 0.25
            values.MusicBassBoost = 1.0; values.MusicSwirlSpeed = 1.2
            values.MusicSwirlRadial = 0.6
        } else if (name === "Mosaic Labyrinth") {
            values.MusicMode = 6; values.MusicColorStrength = 1.4
            values.MusicVibrationStrength = 1.7; values.MusicSmoothness = 0.2
            values.MusicDynamics = 0.4; values.MusicBassBoost = 1.6
            values.MusicMosaicSize = 4
        }
        return values
    }
    function applyMusicPreset(name) {
        musicPresetName = name
        var values = musicPresetValues(name)
        for (var key in values)
            root.set(key, values[key])
    }
    function choosePath(file) { return decodeURIComponent(file.toString().replace(/^file:\/\//, "")) }
    function openColorPicker(title, value, target) {
        colorPicker.openValue(title, value, target)
    }
    function usesLineArtGlyphs() {
        var value = settings.LineArtGlyphs
        return !(value === false || Number(value) === 0
                 || String(value).toLowerCase() === "false")
    }
    function videoConversionKey(source) {
        var rows = Number(settings.Rows)
        var key = source + "|" + Number(settings.Columns) + "|"
            + (rows > 0 ? "rows:" + rows : "auto") + "|" + Number(settings.Style) + "|"
            + Number(settings.EdgeThreshold) + "|" + Number(settings.EdgeColors)
        if (Number(settings.Style) === 3 && Number(settings.LineArtEffect) === 1)
            key += "|sobel:" + Number(settings.SobelStrength) + ":" + Number(settings.SobelThreshold)
        else if (Number(settings.Style) === 3 && Number(settings.LineArtEffect) === 2)
            key += "|scharr:" + Number(settings.SobelStrength) + ":" + Number(settings.SobelThreshold)
        if (Number(settings.Style) === 3 && usesLineArtGlyphs() && Number(settings.LineArtGlyphSet) > 0)
            key += "|line-glyphs:" + Number(settings.LineArtGlyphSet)
        if (Number(settings.Style) === 3 && !usesLineArtGlyphs()) {
            var bg = normalizeAccent(settings.LineBackground) || "#ffffff"
            var edge = normalizeAccent(settings.LineEdge) || "#000000"
            key += "|direct:" + bg + ":" + edge
        }
        return key + "|av4"
    }
    function videoNeedsConvert() {
        if (!settings.VideoEnabled)
            return false
        var source = String(settings.VideoLineSource || settings.VideoLoop || "")
        if (!source)
            return false
        var key = videoConversionKey(source)
        var loop = String(settings.VideoLoop || "")
        return String(settings.VideoLineKey || "") !== key
            || loop === source
            || (Number(settings.Style) === 3 && usesLineArtGlyphs()
                && !String(settings.VideoGlyphIndex || ""))
    }
    function save() {
        if (!backend.testMode && root.videoNeedsConvert()) {
            if (root.busy)
                return
            if (videoSocket.status !== WebSocket.Open) {
                root.resultText = "Bridge is not ready for video conversion"
                root.videoStatus = "Video conversion needs the bridge"
                return
            }
            root.pendingVideoApply = true
            root.convertVideo()
            return
        }
        root.videoStatus = ""
        root.busy = true
        root.busyHadEvent = false
        root.busyText = "Applying settings"
        root.resultText = ""
        busyFallback.restart()
        if (!backend.save(JSON.stringify(settings))) {
            root.busy = false
            root.resultText = "Failed to apply settings"
            videoStatus = "Could not apply settings"
            return
        }
        if (!backend.applyAccent(root.accentMode, root.accentColor)) {
            root.busy = false
            root.resultText = "System accent could not be applied"
            return
        }
        root.refreshAccentPreview()
        root.refreshRecents()
    }
    function baseName(path) { return String(path || "").split("/").pop() }
    function refreshRecents() {
        root.recentImages = backend.recentImages()
        root.recentVideos = backend.recentVideos()
    }
    function currentVideoPath() {
        return String(settings.VideoLineSource || settings.VideoLoop || "")
    }
    function setVideoSource(path) {
        settings.VideoLineSource = path
        settings.VideoLoop = path
        // The old conversion is no longer valid for a freshly selected source.
        settings.VideoLineKey = ""
        settings.VideoGlyphIndex = ""
        commit()
    }
    function restoreRecent(entry, kind) {
        if (root.busy || !entry || !entry.path)
            return
        var next = Object.assign({}, entry.settings || {})
        if (kind === "image") {
            next.Image = entry.path
        } else {
            next.VideoLineSource = entry.path
            next.VideoLoop = entry.path
            next.VideoLineKey = ""
            next.VideoGlyphIndex = ""
        }
        root.settings = next
        root.commit()
        save()
    }
    function normalizeAccent(value) {
        var text = String(value || "").trim()
        if (text.length === 7 && text.charAt(0) === "#" && /^[0-9A-Fa-f]{6}$/.test(text.substring(1)))
            return text.toLowerCase()
        return ""
    }
    function refreshAccentPreview() {
        root.accentPreview = backend.wallpaperAccent(String(settings.Image || ""))
    }
    function refreshDeskClear() {
        root.deskAvailable = backend.deskClearAvailable()
        root.deskHidden = backend.deskClearHidden()
    }
    function refreshOutline() {
        root.outlineAvailable = backend.outlineAvailable()
        root.outlineEnabled = backend.outlineEnabled()
    }
    function toggleOutline() {
        if (!root.outlineAvailable || root.outlineBusy)
            return
        root.outlineBusy = true
        root.outlineMessage = "Toggling window outline…"
        outlineToggleDelay.restart()
    }
    function finishOutline() {
        var ok = backend.toggleOutline()
        root.outlineBusy = false
        root.outlineEnabled = backend.outlineEnabled()
        root.outlineMessage = backend.outlineMessage() || (ok ? (root.outlineEnabled ? "Window outline enabled" : "Window outline disabled") : "Outline toggle failed")
    }
    function toggleDeskClear() {
        if (!root.deskAvailable || root.deskBusy)
            return
        root.deskBusy = true
        root.deskMessage = "Toggling desktop icons…"
        deskToggleDelay.restart()
    }
    function finishDeskClear() {
        var ok = backend.toggleDeskClear()
        root.deskBusy = false
        root.deskHidden = backend.deskClearHidden()
        root.deskMessage = backend.deskClearMessage() || (ok ? (root.deskHidden ? "Desktop icons hidden" : "Desktop icons shown") : "Desk Clear failed")
    }
    function syncPerfWatch() {
        if (videoSocket.status === WebSocket.Open)
            videoSocket.sendTextMessage(JSON.stringify({perfWatch: root.tab === 1}))
        if (root.tab === 1)
            root.perf = backend.perf()
        else
            root.perfFps = 0
    }
    onTabChanged: root.syncPerfWatch()
    Component.onDestruction: {
        if (videoSocket.status === WebSocket.Open)
            videoSocket.sendTextMessage(JSON.stringify({perfWatch: false}))
    }
    function showResult(text) { resultText = text; resultTimer.restart() }
    function finishWork(ok, message) {
        busy = false
        converting = false
        busyFallback.stop()
        conversionFallback.stop()
        showResult(message || (ok ? "Done" : "Error"))
    }
    function refreshPresets(selectName) {
        var list = backend.listPresets() || []
        root.presets = list
        if (list.length === 0) {
            root.selectedPresetIndex = 0
            return
        }
        if (selectName) {
            for (var i = 0; i < list.length; ++i) {
                if (list[i].name === selectName) {
                    root.selectedPresetIndex = i
                    return
                }
            }
        }
        if (root.selectedPresetIndex >= list.length)
            root.selectedPresetIndex = Math.max(0, list.length - 1)
    }
    function hasPresetMedia(obj) {
        if (!obj)
            return false
        if (obj.VideoEnabled === true)
            return Boolean(String(obj.VideoLineSource || obj.VideoLoop || "").trim())
        return Boolean(String(obj.Image || "").trim())
    }
    function presetChoiceLabels() {
        if (!root.presets || root.presets.length === 0)
            return ["No presets saved"]
        var labels = []
        for (var i = 0; i < root.presets.length; ++i) {
            var prefix = root.presets[i].mediaKind === "video" ? "Video: " : ""
            labels.push(root.presets[i].name + " (" + prefix + root.presets[i].imageName + ")")
        }
        return labels
    }
    function selectedPresetName() {
        if (!root.presets || root.presets.length === 0)
            return ""
        var idx = Math.max(0, Math.min(root.presets.length - 1, root.selectedPresetIndex))
        return String(root.presets[idx].name || "")
    }
    function applyPresetSettings(parsed) {
        if (!root.hasPresetMedia(parsed)) {
            root.presetStatus = "Preset must include an image or active video loop"
            root.showResult(root.presetStatus)
            return false
        }
        var next = {}
        for (var k in settings)
            next[k] = settings[k]
        for (var pk in parsed)
            next[pk] = parsed[pk]
        settings = next
        dirty = true
        save()
        return true
    }
    function saveCurrentPreset(nameText) {
        var clean = String(nameText || "").trim()
        if (!clean) {
            root.presetStatus = "Enter a preset name first"
            root.showResult(root.presetStatus)
            return
        }
        if (!root.hasPresetMedia(settings)) {
            root.presetStatus = settings.VideoEnabled === true
                ? "Choose a video before saving a video preset"
                : "Choose an image (or enable video loop) before saving a preset"
            root.showResult(root.presetStatus)
            return
        }
        var ok = backend.savePreset(clean, JSON.stringify(settings))
        root.presetStatus = backend.presetMessage()
        root.showResult(root.presetStatus || (ok ? "Preset saved" : "Preset save failed"))
        if (ok) {
            root.refreshPresets(clean)
            presetNameField.text = ""
        }
    }
    function loadSelectedPreset() {
        var name = root.selectedPresetName()
        if (!name) {
            root.presetStatus = "No preset selected"
            root.showResult(root.presetStatus)
            return
        }
        var raw = backend.loadPreset(name)
        root.presetStatus = backend.presetMessage()
        if (!raw) {
            root.showResult(root.presetStatus || "Could not load preset")
            return
        }
        try {
            root.applyPresetSettings(JSON.parse(raw))
        } catch (e) {
            root.presetStatus = "Invalid preset data"
            root.showResult(root.presetStatus)
        }
    }
    function deleteSelectedPreset() {
        var name = root.selectedPresetName()
        if (!name)
            return
        var ok = backend.deletePreset(name)
        root.presetStatus = backend.presetMessage()
        root.showResult(root.presetStatus || (ok ? "Preset deleted" : "Delete failed"))
        if (ok)
            root.refreshPresets()
    }
    function handleBridgeText(message) {
        try {
            var p = JSON.parse(message)
            if (p.converting) {
                root.imageStart = Date.now()
                busy = true; busyHadEvent = true; root.converting = true
                busyText = "Converting image · " + baseName(p.image)
                busyFallback.stop()
                conversionFallback.restart()
            }
            if (p.videoConverting) {
                root.videoStart = Date.now()
                busy = true; busyHadEvent = true; root.converting = true
                busyText = "Converting video · " + baseName(p.source)
                busyFallback.stop()
                conversionFallback.restart()
            }
            if (p.converted !== undefined && !p.superseded) {
                if (root.imageStart > 0) {
                    root.lastImageMs = Date.now() - root.imageStart
                    root.imageStart = 0
                }
                finishWork(p.converted, p.converted ? "Image ready" : (p.message || "Image conversion failed"))
            }
            if (p.videoConverted !== undefined) {
                if (root.videoStart > 0) {
                    root.lastVideoMs = Date.now() - root.videoStart
                    root.videoStart = 0
                }
                var lineReady = Number(settings.Style) !== 3
                                || (usesLineArtGlyphs() ? !!p.videoGlyphIndex : p.videoDirect === true)
                if (p.videoConverted && !lineReady) {
                    root.pendingVideoApply = false
                    finishWork(false, usesLineArtGlyphs() ? "Video index missing" : "Direct video missing")
                } else {
                    if (!p.videoConverted)
                        root.pendingVideoApply = false
                    finishWork(p.videoConverted, p.videoConverted ? "Video ready" : (p.message || "Video conversion failed"))
                }
            }
            if (p.perf) {
                root.wake = p.perf
                root.perfFps = Number(p.perf.fps || 0)
            }
            if (p.videoReady && (Number(settings.Style) !== 3
                    || (usesLineArtGlyphs() ? !!p.videoGlyphIndex : p.videoDirect === true))
                    && (!p.videoCache || root.busy || root.pendingVideoApply)) {
                root.set("VideoLoop", p.videoReady)
                root.set("VideoGlyphIndex", Number(settings.Style) === 3 && usesLineArtGlyphs() ? p.videoGlyphIndex : "")
                root.set("VideoLineKey", p.videoLineKey || "")
                root.set("VideoLineSource", p.source || settings.VideoLineSource)
                root.set("VideoEnabled", true)
                if (p.videoCache && root.busy)
                    finishWork(true, "Video ready")
                videoStatus = "Video converted. Apply to save."
                if (root.pendingVideoApply) {
                    root.pendingVideoApply = false
                    root.videoStatus = ""
                    Qt.callLater(function() { root.save() })
                }
            }
        } catch (e) { videoStatus = "Invalid bridge response" }
    }
    function capture(path) {
        root.grabToImage(function(result) { result.saveToFile(path); Qt.quit() })
    }
    function runInteractiveTest() {
        try {
        var styles = [], selections = []
        for (var i = 0; i < 4; ++i) {
            styleRepeater.itemAt(i).clicked()
            styles.push(Number(settings.Style))
            var count = 0
            for (var j = 0; j < 4; ++j)
                if (styleRepeater.itemAt(j).selected) ++count
            selections.push(count)
            if (!backend.save(JSON.stringify(settings))) {
                testResult = "save failed"
                return
            }
            if (JSON.parse(backend.readSaved()).Style !== i)
                throw new Error("saved Style mismatch at " + i)
        }
        glyphSetChoice.currentIndex = 2
        glyphSetChoice.activated(2)
        root.set("Style", 2)
        glyphSetChoice.popup.open()
        root.set("RandomGlyphs", false)
        randomGlyphsCheck.clicked()
        edgeThresholdField.value = 4
        edgeColorsField.value = 6
        if (!backend.save(JSON.stringify(settings)))
            throw new Error("control save failed")
        var saved = JSON.parse(backend.readSaved())
        if (saved.GlyphSet !== 2 || saved.RandomGlyphs !== true
                || saved.EdgeThreshold !== 4 || saved.EdgeColors !== 6)
            throw new Error("saved control values mismatch")
        handleBridgeText(JSON.stringify({videoConverting: true, source: "/tmp/catvid.mp4"}))
        if (!busy || busyText.indexOf("catvid.mp4") < 0)
            throw new Error("video busy state missing")
        handleBridgeText(JSON.stringify({videoConverted: true}))
        if (busy || resultText !== "Video ready")
            throw new Error("video completion did not clear busy")
        handleBridgeText(JSON.stringify({videoConverted: false, message: "Test error"}))
        if (busy || resultText !== "Test error")
            throw new Error("video error state missing")
        root.set("Style", 3)
        lineArtEffectChoice.currentIndex = 1
        lineArtEffectChoice.activated(1)
        sobelStrengthField.value = 3.3
        sobelThresholdField.value = 0.26
        if (edgeThresholdField.enabled || !sobelControls.visible)
            throw new Error("Sobel control visibility mismatch")
        if (videoConversionKey("/tmp/catvid.mp4").indexOf("sobel:3.3:0.26") < 0)
            throw new Error("Sobel video key mismatch")
        if (!backend.save(JSON.stringify(settings)))
            throw new Error("Sobel control save failed")
        saved = JSON.parse(backend.readSaved())
        if (saved.LineArtEffect !== 1 || Math.abs(saved.SobelStrength - 3.3) > 0.001
                || Math.abs(saved.SobelThreshold - 0.26) > 0.001)
            throw new Error("saved Sobel values mismatch")
        root.set("LineArtGlyphs", true)
        if (!useLineArtGlyphsCheck.visible || !usesLineArtGlyphs())
            throw new Error("Use glyphs visibility/default mismatch")
        useLineArtGlyphsCheck.clicked()
        if (usesLineArtGlyphs() || lineArtGlyphSetChoice.visible
                || videoConversionKey("/tmp/catvid.mp4").indexOf("|direct:") < 0)
            throw new Error("direct line-art selection/key mismatch")
        if (!backend.save(JSON.stringify(settings)))
            throw new Error("Use glyphs save failed")
        if (JSON.parse(backend.readSaved()).LineArtGlyphs !== false)
            throw new Error("saved Use glyphs mismatch")
        handleBridgeText(JSON.stringify({videoConverting: true, source: "/tmp/catvid.mp4"}))
        handleBridgeText(JSON.stringify({videoConverted: true, videoDirect: true}))
        if (busy || resultText !== "Video ready")
            throw new Error("direct video completion was not accepted")
        useLineArtGlyphsCheck.clicked()
        if (!usesLineArtGlyphs())
            throw new Error("Use glyphs could not be re-enabled")
        if (videoConversionKey("/tmp/catvid.mp4").indexOf("|direct:") >= 0)
            throw new Error("glyph video key still contains direct marker")
        if (!backend.save(JSON.stringify(settings)))
            throw new Error("Use glyphs re-enable save failed")
        if (JSON.parse(backend.readSaved()).LineArtGlyphs !== true)
            throw new Error("saved Use glyphs re-enable mismatch")
        if (!lineArtGlyphSetChoice.visible || Number(settings.LineArtGlyphSet) !== 0)
            throw new Error("line-art glyph set visibility/default mismatch")
        lineArtGlyphSetChoice.currentIndex = 2
        lineArtGlyphSetChoice.activated(2)
        if (videoConversionKey("/tmp/catvid.mp4").indexOf("|line-glyphs:2") < 0)
            throw new Error("line-art glyph video key mismatch")
        if (!backend.save(JSON.stringify(settings)))
            throw new Error("line-art glyph set save failed")
        if (JSON.parse(backend.readSaved()).LineArtGlyphSet !== 2)
            throw new Error("saved line-art glyph set mismatch")
        if (settings.MusicReactive === true)
            musicReactiveCheck.clicked()
        if (settings.MusicReactive === true || musicOriginChoice.visible || musicModeChoice.visible)
            throw new Error("music default/origin visibility mismatch")
        musicReactiveCheck.clicked()
        if (settings.MusicReactive !== true || !musicModeChoice.visible || musicOriginChoice.visible)
            throw new Error("music reactive basic/advanced default visibility mismatch")
        root.musicAdvancedOpen = true
        if (!musicOriginChoice.visible)
            throw new Error("advanced music controls did not open")
        if (settings.MusicPauseUnderWindows !== true || !musicPauseUnderWindowsCheck.visible)
            throw new Error("music covering pause default/visibility mismatch")
        root.set("MusicPauseUnderWindows", false)
        if (settings.MusicPauseUnderWindows !== false)
            throw new Error("music covering pause did not disable: checked=" + musicPauseUnderWindowsCheck.checked + " value=" + settings.MusicPauseUnderWindows)
        if (!backend.save(JSON.stringify(settings)))
            throw new Error("music covering pause save failed")
        if (JSON.parse(backend.readSaved()).MusicPauseUnderWindows !== false)
            throw new Error("saved music covering pause mismatch")
        root.set("MusicPauseUnderWindows", true)
        if (settings.MusicPauseUnderWindows !== true)
            throw new Error("music covering pause did not resume")
        if (settings.MusicCapture !== false || !musicCaptureCheck.visible)
            throw new Error("native capture default/visibility mismatch")
        root.set("MusicCapture", true)
        if (settings.MusicCapture !== true)
            throw new Error("native capture did not enable")
        if (!backend.save(JSON.stringify(settings)))
            throw new Error("native capture save failed")
        if (JSON.parse(backend.readSaved()).MusicCapture !== true)
            throw new Error("saved native capture mismatch")
        root.set("MusicCapture", false)
        if (settings.MusicBlast !== true || !musicBlastCheck.visible
                || !musicBlastThresholdField.visible)
            throw new Error("loudness blast default/visibility mismatch")
        if (Math.abs(Number(settings.MusicBlastThreshold) - 0.61) > 0.001)
            throw new Error("loudness blast default threshold mismatch")
        if (Math.abs(Number(settings.MusicBlastFlameGradient) - 0.6) > 0.001)
            throw new Error("flame gradient default mismatch")
        if (Math.abs(Number(settings.MusicBlastBase) - 0.12) > 0.001)
            throw new Error("blast base default mismatch")
        if (!musicSmoothnessField.visible)
            throw new Error("smoothness slider visibility mismatch")
        if (settings.Glow !== false || !colorGlowCheck.visible)
            throw new Error("color glow default/visibility mismatch")
        root.set("Glow", true)
        if (!backend.save(JSON.stringify(settings)))
            throw new Error("color glow save failed")
        if (JSON.parse(backend.readSaved()).Glow !== true)
            throw new Error("saved color glow mismatch")
        root.set("Glow", false)
        if (settings.BlackAndWhite !== false || !blackAndWhiteCheck.visible)
            throw new Error("black-and-white default/visibility mismatch")
        blackAndWhiteCheck.clicked()
        if (settings.BlackAndWhite !== true)
            throw new Error("black-and-white did not enable")
        if (!backend.save(JSON.stringify(settings)))
            throw new Error("black-and-white save failed")
        if (JSON.parse(backend.readSaved()).BlackAndWhite !== true)
            throw new Error("saved black-and-white mismatch")
        root.set("BlackAndWhite", false)
        if (settings.MusicBlastFlameColor1 !== "#ff2e05"
                || settings.MusicBlastFlameColor2 !== "#ffa82e"
                || settings.MusicBlastFlameColor3 !== "#fff2c7")
            throw new Error("flame color defaults mismatch")
        root.set("MusicBlast", false)
        if (settings.MusicBlast !== false || musicBlastThresholdField.visible)
            throw new Error("loudness blast did not disable")
        root.set("MusicBlast", true)
        root.set("MusicBlastThreshold", 0.92)
        if (!backend.save(JSON.stringify(settings)))
            throw new Error("loudness blast save failed")
        var blastSaved = JSON.parse(backend.readSaved())
        if (blastSaved.MusicBlast !== true || Math.abs(blastSaved.MusicBlastThreshold - 0.92) > 0.001)
            throw new Error("saved loudness blast mismatch")
        root.set("MusicBlast", true)
        root.set("MusicBlastThreshold", 0.61)
        root.set("MusicColor1", "#010203")
        root.set("MusicColor2", "#040506")
        root.set("MusicColor3", "#070809")
        root.set("MusicColor4", "#0a0b0c")
        var presetNames = ["Balanced", "Bass Focus", "EDM Pulse", "Ambient", "Mosaic Labyrinth"]
        for (var presetIndex = 0; presetIndex < presetNames.length; ++presetIndex) {
            var presetName = presetNames[presetIndex]
            musicPresetChoice.currentIndex = presetIndex + 1
            musicPresetChoice.activated(presetIndex + 1)
            var expected = root.musicPresetValues(presetName)
            for (var key in expected)
                if (settings[key] !== expected[key])
                    throw new Error("music preset " + presetName + " mismatch at " + key)
            if (settings.MusicColor1 !== "#010203" || settings.MusicColor2 !== "#040506"
                    || settings.MusicColor3 !== "#070809" || settings.MusicColor4 !== "#0a0b0c")
                throw new Error("music preset changed palette at " + presetName)
            if (presetName === "Balanced" && (settings.MusicColorSensitivity !== 1.2
                    || settings.MusicVibrationSensitivity !== 1.0
                    || settings.MusicColorStrength !== 1.5
                    || settings.MusicVibrationStrength !== 2.0
                    || settings.MusicSmoothness !== 0.15 || settings.MusicDynamics !== 0.5
                    || settings.MusicBassBoost !== 2.2 || settings.MusicSwirlRadial !== 0.55
                    || settings.MusicMosaicSize !== 8))
                throw new Error("Balanced preset does not match promoted defaults")
            if (presetName === "EDM Pulse" && (settings.MusicRippleSpeed !== 1.2
                    || !musicRippleSpeedField.visible || !musicRippleSpacingField.visible))
                throw new Error("EDM Pulse controls/visibility mismatch")
            if (presetName === "Ambient" && (settings.MusicSwirlSpeed !== 1.2
                    || settings.MusicSwirlRadial !== 0.6 || !musicSwirlSpeedField.visible))
                throw new Error("Ambient controls/visibility mismatch")
            if (presetName === "Mosaic Labyrinth" && (settings.MusicMosaicSize !== 4
                    || !musicMosaicSizeField.visible))
                throw new Error("Mosaic Labyrinth controls/visibility mismatch")
            if (!backend.save(JSON.stringify(settings)))
                throw new Error("music preset save failed at " + presetName)
            var presetSaved = JSON.parse(backend.readSaved())
            if (presetSaved.MusicColor !== expected.MusicColor
                    || presetSaved.MusicMode !== expected.MusicMode
                    || presetSaved.MusicDynamics !== expected.MusicDynamics
                    || presetSaved.MusicBassBoost !== expected.MusicBassBoost
                    || presetSaved.MusicColor1 !== "#010203" || presetSaved.MusicColor2 !== "#040506"
                    || presetSaved.MusicColor3 !== "#070809" || presetSaved.MusicColor4 !== "#0a0b0c")
                throw new Error("saved music preset mismatch at " + presetName)
        }
        musicOriginChoice.currentIndex = 3
        musicOriginChoice.activated(3)
        musicModeChoice.currentIndex = 1
        musicModeChoice.activated(1)
        musicColorChoice.currentIndex = 0
        musicColorChoice.activated(0)
        if (musicGradientField.visible)
            throw new Error("music gradient must hide with colors off")
        musicColorChoice.currentIndex = 2
        musicColorChoice.activated(2)
        if (!musicGradientField.visible)
            throw new Error("music gradient must stay visible for rainbow")
        musicColorChoice.currentIndex = 3
        musicColorChoice.activated(3)
        if (musicGradientField.visible || !musicBandColorsRow.visible)
            throw new Error("Bands color visibility mismatch")
        if (!backend.save(JSON.stringify(settings)))
            throw new Error("Bands color mode save failed")
        if (JSON.parse(backend.readSaved()).MusicColor !== 3)
            throw new Error("saved Bands color mode mismatch")
        for (var colorMode = 4; colorMode <= 6; ++colorMode) {
            musicColorChoice.currentIndex = colorMode
            musicColorChoice.activated(colorMode)
            var wantsGradient = colorMode === 5 || colorMode === 6
            if (musicGradientField.visible !== wantsGradient || !musicBandColorsRow.visible)
                throw new Error("music color visibility mismatch at " + colorMode)
            if (!backend.save(JSON.stringify(settings)))
                throw new Error("music color mode save failed at " + colorMode)
            if (JSON.parse(backend.readSaved()).MusicColor !== colorMode)
                throw new Error("saved music color mode mismatch at " + colorMode)
        }
        if (musicControlsInfo.expanded)
            throw new Error("music control info must default to collapsed")
        musicControlsInfoToggle.clicked(null)
        if (!musicControlsInfo.expanded)
            throw new Error("music control info did not expand")
        musicControlsInfoToggle.clicked(null)
        musicColorChoice.currentIndex = 2
        musicColorChoice.activated(2)
        musicColorSensitivityField.value = 0.75
        musicVibrationSensitivityField.value = 1.5
        musicColorStrengthField.value = 0.8
        musicVibrationStrengthField.value = 1.8
        musicSmoothnessField.value = 0.65
        musicDynamicsField.value = 0.55
        musicBassBoostField.value = 1.6
        if (!backend.save(JSON.stringify(settings)))
            throw new Error("music settings save failed")
        saved = JSON.parse(backend.readSaved())
        if (saved.MusicReactive !== true || saved.MusicOrigin !== 3
                || saved.MusicMode !== 1 || saved.MusicColor !== 2
                || Math.abs(saved.MusicColorSensitivity - 0.75) > 0.001
                || Math.abs(saved.MusicVibrationSensitivity - 1.5) > 0.001
                || Math.abs(saved.MusicColorStrength - 0.8) > 0.001
                || Math.abs(saved.MusicVibrationStrength - 1.8) > 0.001
                || Math.abs(saved.MusicSmoothness - 0.65) > 0.001
                || Math.abs(saved.MusicDynamics - 0.55) > 0.001
                || Math.abs(saved.MusicBassBoost - 1.6) > 0.001
                || saved.MusicSplitMigrated !== true)
            throw new Error("saved music settings mismatch")
        musicVibrateSpeedField.value = 1.2
        musicRepelSwayField.value = 0
        musicRepelFalloffField.value = 1.2
        musicRippleSpeedField.value = 1.3
        musicRippleSpacingField.value = 0.8
        musicSwirlSpeedField.value = 1.4
        musicSwirlRadialField.value = 0
        musicShakeSpeedField.value = 1.6
        musicShakeBeatField.value = 0
        musicWaveSpeedField.value = 1.7
        musicWaveSpacingField.value = 0.9
        musicMosaicSizeField.value = 6
        var modeFields = [
            [musicVibrateSpeedField],
            [musicRepelSwayField, musicRepelFalloffField],
            [musicRippleSpeedField, musicRippleSpacingField],
            [musicSwirlSpeedField, musicSwirlRadialField],
            [musicShakeSpeedField, musicShakeBeatField],
            [musicWaveSpeedField, musicWaveSpacingField],
            [musicMosaicSizeField]
        ]
        for (var mode = 0; mode < modeFields.length; ++mode) {
            musicModeChoice.currentIndex = mode
            musicModeChoice.activated(mode)
            for (var group = 0; group < modeFields.length; ++group)
                for (var field = 0; field < modeFields[group].length; ++field)
                    if (modeFields[group][field].visible !== (group === mode))
                        throw new Error("music mode visibility mismatch at " + mode + "/" + group)
            if (!backend.save(JSON.stringify(settings)))
                throw new Error("music mode save failed at " + mode)
            if (JSON.parse(backend.readSaved()).MusicMode !== mode)
                throw new Error("saved music mode mismatch at " + mode)
        }
        saved = JSON.parse(backend.readSaved())
        if (Math.abs(saved.MusicVibrateSpeed - 1.2) > 0.001
                || saved.MusicRepelSway !== 0 || Math.abs(saved.MusicRepelFalloff - 1.2) > 0.001
                || Math.abs(saved.MusicRippleSpeed - 1.3) > 0.001 || Math.abs(saved.MusicRippleSpacing - 0.8) > 0.001
                || Math.abs(saved.MusicSwirlSpeed - 1.4) > 0.001 || saved.MusicSwirlRadial !== 0
                || Math.abs(saved.MusicShakeSpeed - 1.6) > 0.001 || saved.MusicShakeBeat !== 0
                || Math.abs(saved.MusicWaveSpeed - 1.7) > 0.001 || Math.abs(saved.MusicWaveSpacing - 0.9) > 0.001
                || saved.MusicMosaicSize !== 6)
            throw new Error("saved mode-specific music controls mismatch")

        root.openColorPicker("Line background", "#ffffff", "LineBackground")
        if (!colorPicker.visible || !colorPicker.setFromHex("#123456"))
            throw new Error("Sakura color picker did not open/accept hex")
        colorPicker.colorAccepted(colorPicker.currentHex)
        colorPicker.close()
        if (settings.LineBackground !== "#123456")
            throw new Error("color picker OK did not commit")
        root.openColorPicker("Line edges", "#000000", "LineEdge")
        colorPicker.setFromHex("#abcdef")
        colorPicker.close()
        if (settings.LineEdge !== "#000000")
            throw new Error("color picker Cancel changed the setting")
        if (colorPicker.setFromHex("invalid"))
            throw new Error("color picker accepted invalid hex")
        root.openColorPicker("System accent color", root.accentColor, "accent")
        colorPicker.hue = 0.58
        colorPicker.saturation = 0.55
        colorPicker.value = 0.72
        colorPicker.syncFromHSV()
        var pickedAccent = colorPicker.currentHex
        colorPicker.colorAccepted(pickedAccent)
        colorPicker.close()
        if (root.accentColor !== pickedAccent)
            throw new Error("accent picker did not commit")
        save()
        if (!busy)
            throw new Error("apply busy state missing")
        busyFallback.triggered()
        if (busy || resultText !== "No changes")
            throw new Error("apply fallback did not clear busy")
        handleBridgeText(JSON.stringify({videoConverting: true, source: "/tmp/catvid.mp4"}))
        glyphSetChoice.popup.close()
        if (backend.testInteractive)
            root.openColorPicker("Line background", settings.LineBackground, "LineBackground")
        testResult = JSON.stringify({styles: styles, selections: selections,
            glyphSet: Number(settings.GlyphSet), random: settings.RandomGlyphs,
            edgeThreshold: Number(settings.EdgeThreshold), edgeColors: Number(settings.EdgeColors),
            popup: glyphSetChoice.popup.visible, busy: busy, busyText: busyText})
        } catch (e) {
            testResult = JSON.stringify({error: String(e), stack: String(e.stack || "")})
        }
    }
    Component.onCompleted: {
        ready = true
        root.accentMode = backend.accentMode()
        root.accentColor = backend.accentColor()
        root.refreshAccentPreview()
        root.refreshRecents()
        root.refreshDeskClear()
        root.refreshOutline()
        if (backend.testTab === 1)
            root.tab = 1
        styleItems = [styleRepeater.itemAt(0), styleRepeater.itemAt(1), styleRepeater.itemAt(2), styleRepeater.itemAt(3)]
        if (backend.testMode)
            Qt.callLater(function() { root.runInteractiveTest(); backend.recordTestResult(root.testResult) })
    }
    Keys.onEscapePressed: backend.close()

    component InputField: TextField {
        font.family: root.menuFont
        color: "#3d2730"
        palette { base: "#ffffff"; text: "#3d2730"; placeholderText: "#80656e"; highlight: "#7a173a"; highlightedText: "#ffffff" }
        background: Rectangle { color: "#ffffff"; border.color: "#e5cbd2"; radius: 1 }
    }
    component TabLabel: Item {
        property string label: ""
        property bool selected: false
        signal clicked()
        implicitWidth: labelText.implicitWidth + 2
        implicitHeight: 32
        Text {
            id: labelText
            anchors.left: parent.left
            anchors.bottom: underline.top
            anchors.bottomMargin: 6
            text: parent.label
            color: parent.selected ? "#7a173a" : "#8a6a74"
            font.pixelSize: 12
            font.letterSpacing: 1.4
            font.bold: parent.selected
            font.family: root.menuFont
        }
        Rectangle {
            id: underline
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            width: parent.selected ? labelText.implicitWidth : 0
            height: 2
            color: "#7a173a"
            Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }
        MouseArea { anchors.fill: parent; onClicked: parent.clicked() }
    }
    component AppButton: Button {
        id: control
        font.family: root.menuFont
        hoverEnabled: true
        property bool selected: false
        opacity: control.enabled ? 1.0 : 0.42
        palette { button: "#fff7f9"; buttonText: "#3d2730"; highlight: "#7a173a"; highlightedText: "#ffffff" }
        background: Rectangle {
            color: control.selected ? "#7a173a" : "#fff7f9"
            border.color: control.selected ? "#7a173a" : "#e5cbd2"
            radius: 1
            clip: true
            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: (control.enabled && (control.hovered || control.pressed)) ? parent.width : 0
                color: "#7a173a"
                Behavior on width { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
            }
        }
        contentItem: Text {
            text: control.text
            color: (control.selected || (control.enabled && (control.hovered || control.pressed))) ? "#ffffff" : "#3d2730"
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
        }
    }
    component SakuraColorPicker: Popup {
        id: picker
        property string title: "Choose color"
        property string target: ""
        property color currentColor: "#7a173a"
        property string currentHex: "#7a173a"
        property real hue: 0
        property real saturation: 0
        property real value: 0
        signal colorAccepted(string value)

        width: 640
        height: 500
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape
        padding: 24
        background: Rectangle {
            color: "#fbe7ea"
            border.color: "#e2b8c2"
            border.width: 2
            radius: 3
        }

        function hexFromCurrent() {
            function channel(v) {
                var text = Math.max(0, Math.min(255, Math.round(v * 255))).toString(16)
                return text.length < 2 ? "0" + text : text
            }
            return "#" + channel(currentColor.r) + channel(currentColor.g) + channel(currentColor.b)
        }
        function syncFromHSV() {
            currentColor = Qt.hsva(hue, saturation, value, 1)
            currentHex = hexFromCurrent()
            hexInput.text = currentHex
        }
        function setFromHex(text) {
            var normalized = root.normalizeAccent(text)
            if (!normalized)
                return false
            var r = parseInt(normalized.substring(1, 3), 16) / 255
            var g = parseInt(normalized.substring(3, 5), 16) / 255
            var b = parseInt(normalized.substring(5, 7), 16) / 255
            var maximum = Math.max(r, g, b)
            var minimum = Math.min(r, g, b)
            var delta = maximum - minimum
            var h = 0
            if (delta > 0) {
                if (maximum === r)
                    h = ((g - b) / delta) / 6
                else if (maximum === g)
                    h = ((b - r) / delta + 2) / 6
                else
                    h = ((r - g) / delta + 4) / 6
            }
            hue = (h + 1) % 1
            saturation = maximum > 0 ? delta / maximum : 0
            value = maximum
            currentColor = Qt.hsva(hue, saturation, value, 1)
            currentHex = normalized
            hexInput.text = normalized
            return true
        }
        function openValue(newTitle, color, newTarget) {
            title = newTitle
            target = newTarget
            setFromHex(color)
            open()
        }
        function pickSV(mouse) {
            saturation = Math.max(0, Math.min(1, mouse.x / Math.max(1, svArea.width)))
            value = 1 - Math.max(0, Math.min(1, mouse.y / Math.max(1, svArea.height)))
            syncFromHSV()
        }

        contentItem: ColumnLayout {
            spacing: 16
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: picker.title
                    color: "#7a173a"
                    font.family: root.menuFont
                    font.pixelSize: 20
                    font.bold: true
                }
                AppButton { text: "×"; Layout.preferredWidth: 42; onClicked: picker.close() }
            }
            Rectangle {
                id: svArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 210
                color: Qt.hsva(picker.hue, 1, 1, 1)
                border.color: "#e2b8c2"
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "#ffffff" }
                        GradientStop { position: 1; color: "transparent" }
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 1; color: "#000000" }
                    }
                }
                Rectangle {
                    x: Math.max(0, Math.min(parent.width - width, picker.saturation * parent.width - width / 2))
                    y: Math.max(0, Math.min(parent.height - height, (1 - picker.value) * parent.height - height / 2))
                    width: 18; height: 18; radius: 9
                    color: "transparent"
                    border.color: "#3d2730"
                    border.width: 4
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: 7
                        color: "transparent"
                        border.color: "#fffafb"
                        border.width: 2
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    onPressed: picker.pickSV(mouse)
                    onPositionChanged: if (pressed) picker.pickSV(mouse)
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Label { text: "Hue"; color: "#3d2730"; font.family: root.menuFont; Layout.preferredWidth: 54 }
                Slider {
                    id: hueSlider
                    Layout.fillWidth: true
                    from: 0; to: 1; stepSize: 0.001
                    value: picker.hue
                    onMoved: { picker.hue = value; picker.syncFromHSV() }
                    background: Rectangle {
                        x: hueSlider.leftPadding
                        y: hueSlider.topPadding + hueSlider.availableHeight / 2 - height / 2
                        width: hueSlider.availableWidth
                        height: 10
                        radius: 5
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.00; color: "#ff0000" }
                            GradientStop { position: 0.17; color: "#ffff00" }
                            GradientStop { position: 0.33; color: "#00ff00" }
                            GradientStop { position: 0.50; color: "#00ffff" }
                            GradientStop { position: 0.67; color: "#0000ff" }
                            GradientStop { position: 0.83; color: "#ff00ff" }
                            GradientStop { position: 1.00; color: "#ff0000" }
                        }
                    }
                    handle: Rectangle {
                        x: hueSlider.leftPadding + hueSlider.visualPosition * (hueSlider.availableWidth - width)
                        y: hueSlider.topPadding + hueSlider.availableHeight / 2 - height / 2
                        width: 18; height: 18; radius: 9
                        color: Qt.hsva(picker.hue, 1, 1, 1)
                        border.color: "#7a173a"
                        border.width: 2
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Rectangle {
                    width: 76; height: 42
                    color: picker.currentColor
                    border.color: "#c4a4ae"
                }
                InputField {
                    id: hexInput
                    Layout.fillWidth: true
                    text: picker.currentHex
                    inputMethodHints: Qt.ImhLatinOnly
                    onEditingFinished: if (!picker.setFromHex(text)) text = picker.currentHex
                }
                Label { text: "HSV " + Math.round(picker.hue * 360) + "°"; color: "#6b4a56"; font.family: root.menuFont }
            }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                AppButton { text: "Cancel"; onClicked: picker.close() }
                AppButton {
                    text: "OK"
                    selected: true
                    onClicked: { picker.colorAccepted(picker.currentHex); picker.close() }
                }
            }
        }
    }
    component RecentChip: Rectangle {
        id: recentChip
        property string label: ""
        property string fullPath: ""
        property string thumbSource: ""
        property bool isVideo: false
        signal clicked()
        implicitWidth: 104; implicitHeight: 82; width: implicitWidth; height: implicitHeight; radius: 2
        color: "transparent"
        Rectangle {
            id: thumbFrame
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
            height: 58
            color: "#f8e8ec"
            clip: true
            radius: 1
            Image {
                id: chipImage
                anchors.fill: parent
                source: recentChip.thumbSource
                sourceSize: Qt.size(208, 116)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                visible: recentChip.thumbSource.length > 0 && status !== Image.Error
            }
            Rectangle {
                anchors.fill: parent
                color: "#f8e8ec"
                visible: recentChip.thumbSource.length === 0 || chipImage.status === Image.Error
                Text {
                    anchors.centerIn: parent
                    text: recentChip.isVideo ? "No video preview" : "No preview"
                    color: "#80656e"; font.family: root.menuFont; font.pixelSize: 10
                }
            }
            Rectangle {
                anchors.left: parent.left; anchors.top: parent.top; anchors.margins: 4
                width: 36; height: 15; radius: 1; color: "#7a173a"; opacity: 0.90
                visible: recentChip.isVideo
                Text {
                    anchors.centerIn: parent; text: "VIDEO"; color: "#fffafb"
                    font.family: root.menuFont; font.pixelSize: 8; font.letterSpacing: 0.6
                }
            }
            Rectangle {
                anchors.fill: parent
                z: 10
                color: "transparent"
                radius: 1
                border.color: "#7a173a"
                border.width: chipMouse.containsMouse ? 3 : 2
            }
        }
        Text {
            anchors.top: thumbFrame.bottom
            anchors.topMargin: 3
            anchors.left: parent.left; anchors.right: parent.right
            height: 20
            text: recentChip.label
            color: chipMouse.containsMouse ? "#7a173a" : "#5c3144"
            font.family: root.menuFont; font.pixelSize: 10
            elide: Text.ElideMiddle; horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignTop
        }
        MouseArea {
            id: chipMouse
            anchors.fill: parent; hoverEnabled: true
            z: 20
            onClicked: recentChip.clicked()
        }
        ToolTip.visible: chipMouse.containsMouse
        ToolTip.text: recentChip.fullPath
    }
    component NumberField: RowLayout {
        property string label: ""
        property alias value: spin.value
        property alias from: spin.from
        property alias to: spin.to
        property alias stepSize: spin.stepSize
        signal modified()
        Layout.fillWidth: true
        Label { font.family: root.menuFont; text: label; color: "#6b4a56"; Layout.preferredWidth: 132 }
        SpinBox {
            id: spin
            font.family: root.menuFont
            onValueChanged: if (root.ready) { parent.modified(); root.markDirty() }
            palette { base: "#ffffff"; button: "#fff7f9"; text: "#3d2730"; buttonText: "#3d2730"; highlight: "#7a173a"; highlightedText: "#ffffff" }
            background: Rectangle { color: "#ffffff"; border.color: "#e5cbd2"; radius: 1 }
        }
    }
    component SakuraSlider: Slider {
        id: control
        implicitHeight: 24
        leftPadding: 0
        rightPadding: 0
        background: Rectangle {
            x: control.leftPadding
            y: control.topPadding + control.availableHeight / 2 - height / 2
            width: control.availableWidth
            height: 6
            radius: 3
            color: "#f2dce1"
            Rectangle {
                width: control.visualPosition * parent.width
                height: parent.height
                radius: 3
                color: "#7a173a"
            }
        }
        handle: Rectangle {
            x: control.leftPadding + control.visualPosition * (control.availableWidth - width)
            y: control.topPadding + control.availableHeight / 2 - height / 2
            width: 12; height: 12; radius: 6
            color: "#7a173a"
        }
    }
    component RealSlider: ColumnLayout {
        property string label: ""
        property alias value: slider.value
        property real from: 0
        property real to: 1
        property real stepSize: 0.01
        signal modified()
        Layout.fillWidth: true
        spacing: 4
        RowLayout {
            Layout.fillWidth: true
            // The label centers over the slider's usable width; the readout
            // occupies the same right column without colliding with the text.
            Label { font.family: root.menuFont; text: label; color: "#6b4a56"; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter }
            Label { font.family: root.menuFont; text: Number(slider.value).toFixed(2); color: "#6b4a56"; Layout.preferredWidth: 46; horizontalAlignment: Text.AlignRight }
        }
        SakuraSlider {
            id: slider
            Layout.fillWidth: true
            from: parent.from; to: parent.to; stepSize: parent.stepSize
            onValueChanged: if (root.ready) { parent.modified(); root.markDirty() }
        }
    }
    component HueSlider: RowLayout {
        objectName: label
        property string label: ""
        property alias value: hueSlider.value
        property int from: 0
        property int to: 359
        signal modified()
        Layout.fillWidth: true
        Label { font.family: root.menuFont; text: label; color: "#6b4a56"; Layout.preferredWidth: 132 }
        Slider {
            id: hueSlider
            Layout.fillWidth: true
            from: parent.from
            to: parent.to
            stepSize: 1
            onValueChanged: if (root.ready) { parent.modified(); root.markDirty() }
            function hueColor(t) {
                var v = from + (to - from) * t
                var h = ((v % 360) + 360) % 360
                var c = 0.72
                var x = c * (1 - Math.abs((h / 60) % 2 - 1))
                var m = 0.14
                var r = 0, g = 0, b = 0
                if (h < 60) { r = c; g = x }
                else if (h < 120) { r = x; g = c }
                else if (h < 180) { g = c; b = x }
                else if (h < 240) { g = x; b = c }
                else if (h < 300) { r = x; b = c }
                else { r = c; b = x }
                return Qt.rgba((r + m) * 0.92, (g + m) * 0.92, (b + m) * 0.92, 1)
            }
            background: Rectangle {
                x: hueSlider.leftPadding
                y: hueSlider.topPadding + hueSlider.availableHeight / 2 - height / 2
                width: hueSlider.availableWidth
                height: 10
                radius: 5
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.00; color: hueSlider.hueColor(0.00) }
                    GradientStop { position: 0.10; color: hueSlider.hueColor(0.10) }
                    GradientStop { position: 0.20; color: hueSlider.hueColor(0.20) }
                    GradientStop { position: 0.30; color: hueSlider.hueColor(0.30) }
                    GradientStop { position: 0.40; color: hueSlider.hueColor(0.40) }
                    GradientStop { position: 0.50; color: hueSlider.hueColor(0.50) }
                    GradientStop { position: 0.60; color: hueSlider.hueColor(0.60) }
                    GradientStop { position: 0.70; color: hueSlider.hueColor(0.70) }
                    GradientStop { position: 0.80; color: hueSlider.hueColor(0.80) }
                    GradientStop { position: 0.90; color: hueSlider.hueColor(0.90) }
                    GradientStop { position: 1.00; color: hueSlider.hueColor(1.00) }
                }
            }
            handle: Rectangle {
                x: hueSlider.leftPadding + hueSlider.visualPosition * (hueSlider.availableWidth - width)
                y: hueSlider.topPadding + hueSlider.availableHeight / 2 - height / 2
                width: 12; height: 12; radius: 6
                color: "#7a173a"
            }
        }
        Label { font.family: root.menuFont; text: hueSlider.value + "°"; color: "#6b4a56"; Layout.preferredWidth: 46; horizontalAlignment: Text.AlignRight }
    }
    component Check: CheckBox {
        id: checkRoot
        font.family: root.menuFont
        padding: 0
        spacing: 8
        onToggled: if (root.ready) root.markDirty()
        indicator: Rectangle {
            width: 18; height: 18
            anchors.verticalCenter: parent.verticalCenter
            color: checkRoot.checked ? "#7a173a" : "#ffffff"
            border.color: "#c4a4ae"; radius: 1
            Text {
                font.family: root.menuFont
                anchors.centerIn: parent
                text: checkRoot.checked ? "✓" : ""
                color: "#ffffff"; font.bold: true
            }
        }
        contentItem: Text {
            text: checkRoot.text
            font.family: root.menuFont
            color: "#3d2730"
            leftPadding: checkRoot.indicator.width + 8
            verticalAlignment: Text.AlignVCenter
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    component Choice: ComboBox {
        id: choiceRoot
        font.family: root.menuFont
        onActivated: if (root.ready) root.markDirty()
        Layout.fillWidth: true
        palette { window: "#ffffff"; windowText: "#3d2730"; base: "#ffffff"; text: "#3d2730"; button: "#fff7f9"; buttonText: "#3d2730"; highlight: "#7a173a"; highlightedText: "#ffffff" }
        background: Rectangle { color: "#ffffff"; border.color: "#e5cbd2"; radius: 1 }
        contentItem: Text { text: parent.displayText; color: "#3d2730"; leftPadding: 10; verticalAlignment: Text.AlignVCenter }
        indicator: Text { text: "▾"; color: "#5c3144"; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter }
        delegate: ItemDelegate {
            id: choiceItem
            required property var modelData
            required property int index
            width: ListView.view ? ListView.view.width : choiceRoot.width
            text: {
                var role = choiceRoot.textRole
                if (role && choiceItem.modelData !== null && typeof choiceItem.modelData === "object")
                    return String(choiceItem.modelData[role] === undefined ? "" : choiceItem.modelData[role])
                return String(choiceItem.modelData)
            }
            highlighted: choiceRoot.highlightedIndex === index
            hoverEnabled: true
            background: Rectangle {
                color: choiceItem.highlighted ? "#fbe7ea" : (choiceItem.hovered ? "#f2dce1" : "#fffafb")
            }
            contentItem: Text {
                text: choiceItem.text
                color: choiceItem.highlighted ? "#7a173a" : "#3d2730"
                font.family: root.menuFont
                font.pixelSize: 13
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }
            onClicked: {
                choiceRoot.currentIndex = index
                choiceRoot.activated(index)
                choiceRoot.popup.close()
            }
        }
        popup: Popup {
            y: choiceRoot.height
            width: choiceRoot.width
            implicitHeight: Math.min(320, contentItem.implicitHeight + 8)
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
            palette { window: "#ffffff"; windowText: "#3d2730"; text: "#3d2730"; highlight: "#7a173a"; highlightedText: "#ffffff" }
            background: Rectangle { color: "#ffffff"; border.color: "#e5cbd2" }
            contentItem: ListView {
                clip: true
                implicitHeight: contentHeight
                model: choiceRoot.popup.visible ? choiceRoot.delegateModel : null
                currentIndex: choiceRoot.highlightedIndex
                palette { text: "#3d2730"; windowText: "#3d2730"; highlight: "#7a173a"; highlightedText: "#ffffff" }
                ScrollIndicator.vertical: ScrollIndicator { }
            }
        }
    }
    component PerfBar: ColumnLayout {
        property string jp: ""
        property string en: ""
        property real value: 0
        property real max: 100
        property bool unavailable: false
        Layout.fillWidth: true
        spacing: 4
        RowLayout {
            Layout.fillWidth: true
            Text { font.family: root.menuFont; text: (jp.length ? jp + " / " : "") + en; color: "#6b4a56"; font.pixelSize: 11; font.letterSpacing: 1 }
            Text { font.family: root.menuFont; text: unavailable ? "—" : Math.round(value) + "%"; color: "#7a173a"; font.bold: true; Layout.fillWidth: true; horizontalAlignment: Text.AlignRight }
        }
        Item {
            Layout.fillWidth: true; height: 18
            Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; height: 3; radius: 1; color: "#f0d7de" }
            Image {
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                width: parent.width * Math.min(1, Math.max(0, value / Math.max(1, max)))
                height: 18
                source: "sumi-stroke.svg"
                fillMode: Image.Stretch
                opacity: 0.95
                Behavior on width { NumberAnimation { duration: 220 } }
            }
        }
    }
    component Section: ColumnLayout {
        id: section
        property string title: ""
        property bool collapsed: false
        default property alias content: inner.data
        Layout.fillWidth: true
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Text { font.family: root.menuFont; text: section.title.toUpperCase(); color: "#7a173a"; font.bold: true; font.letterSpacing: 2.2; font.pixelSize: 12 }
            Item { Layout.fillWidth: true }
            Text { text: section.collapsed ? "▸" : "▾"; color: "#7a173a"; font.family: root.menuFont; font.pixelSize: 12 }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: section.collapsed = !section.collapsed
            }
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: "#f2dce1" }
        Item {
            id: sectionBody
            Layout.fillWidth: true
            Layout.preferredHeight: section.collapsed ? 0 : inner.implicitHeight
            Layout.minimumHeight: 0
            clip: true
            Behavior on Layout.preferredHeight { NumberAnimation { duration: 240; easing.type: Easing.InOutCubic } }
            ColumnLayout {
                id: inner
                width: parent.width
                spacing: 8
                y: section.collapsed ? -inner.implicitHeight : 0
                opacity: section.collapsed ? 0 : 1
                Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.InOutCubic } }
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            }
        }
    }

    Rectangle { anchors.fill: parent; color: "#fbe7ea" }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        onPressed: backend.startMove()
    }
    Image {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: 340
        height: 480
        source: "sakura-totoro.png"
        fillMode: Image.PreserveAspectFit
        opacity: 0.55
        asynchronous: false
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: 24
        color: "#ffffff"
        border.color: "#f2dce1"
        radius: 2
        Rectangle {
            id: header
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
            height: 132
            color: "#fffafb"
            AnimatedImage {
                anchors.right: titleText.left
                anchors.rightMargin: 16
                y: 2
                width: 100; height: 90
                source: "sakura-cat.webp"
                fillMode: Image.PreserveAspectFit
                opacity: 1.0
                playing: true
                cache: false
                asynchronous: false
            }
            MouseArea {
                anchors.left: parent.left
                anchors.right: closeButton.left
                anchors.top: parent.top
                height: 64
                onPressed: backend.startMove()
            }
            Item {
                id: closeButton
                objectName: "CloseButton"
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                width: 40
                height: 40
                Text {
                    anchors.centerIn: parent
                    text: "×"
                    color: "#8a6a74"
                    font.pixelSize: 20
                    font.family: root.menuFont
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: backend.close()
                }
            }
            Text {
                id: titleText
                anchors.top: parent.top
                anchors.topMargin: 16
                anchors.horizontalCenter: parent.horizontalCenter
                text: "ASCII WAKE"
                font.letterSpacing: 5
                font.pixelSize: 20
                font.bold: true
                font.family: root.menuFont
                color: "#5c3144"
            }
            Text {
                anchors.top: parent.top
                anchors.topMargin: 46
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Sakura Editorial"
                color: "#80656e"
                font.pixelSize: 11
                font.letterSpacing: 2
                font.family: root.menuFont
            }
            Row {
                anchors.left: parent.left
                anchors.leftMargin: 28
                anchors.bottom: parent.bottom
                spacing: 28
                TabLabel { label: "01 SETTINGS"; selected: root.tab === 0; onClicked: root.tab = 0 }
                TabLabel { label: "02 PERFORMANCE"; selected: root.tab === 1; onClicked: root.tab = 1 }
            }
        }
        Rectangle {
            id: rail
            anchors.top: header.bottom; anchors.bottom: parent.bottom; anchors.right: parent.right
            width: 58; color: "#fff7f9"
            border.color: "#f2dce1"
            Text { font.family: root.menuFont; anchors.centerIn: parent; text: root.tab === 0 ? "01\n/\n02" : "02\n/\n02"; color: "#7a173a"; font.pixelSize: 16; font.letterSpacing: 3; horizontalAlignment: Text.AlignHCenter }
        }
        Text { font.family: root.menuFont; anchors.left: parent.left; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter; text: "S\nA\nK\nU\nR\nA"; color: "#7a173a"; opacity: 0.36; font.pixelSize: 10; font.letterSpacing: 2; horizontalAlignment: Text.AlignHCenter }
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 70
            anchors.top: header.bottom
            anchors.topMargin: 2
            text: "朝"
            color: "#f2d7df"
            opacity: 0.62
            font.pixelSize: 170
            font.family: "Shippori Mincho"
        }
        Image {
            // Keep the decorative line art inside the white content area;
            // it must not draw a fragment over the pink rail at the boundary.
            anchors.right: rail.left
            anchors.bottom: footer.top
            anchors.rightMargin: 4
            anchors.bottomMargin: 4
            width: 250
            height: 360
            source: "sakura-totoro.png"
            fillMode: Image.PreserveAspectFit
            opacity: 0.28
            asynchronous: false
        }
        ScrollView {
            id: settingsScroll
            anchors.left: parent.left; anchors.right: rail.left; anchors.top: header.bottom; anchors.bottom: footer.top
            clip: true
            contentWidth: availableWidth
            visible: root.tab === 0
            data: [
                Kirigami.WheelHandler {
                    target: settingsScroll.contentItem
                    // Qt's default is wheelScrollLines * 20. Use 1.5x for a
                    // noticeably quicker settings scroll without jumping pages.
                    horizontalStepSize: Math.max(3, Qt.styleHints.wheelScrollLines) * 30
                    verticalStepSize: Math.max(3, Qt.styleHints.wheelScrollLines) * 30
                }
            ]
            ScrollBar.vertical: ScrollBar {
                policy: ScrollBar.AsNeeded
                contentItem: Rectangle { color: "#b993a0"; radius: 2 }
                background: Rectangle { color: "#f8e8ec" }
            }
            ColumnLayout {
                width: Math.max(100, parent.width - 56)
                spacing: 22
                x: 28
                y: 24
                Section {
                    title: "Presets"
                    RowLayout {
                        Layout.fillWidth: true
                        Choice {
                            id: presetChoice
                            objectName: "PresetChoice"
                            Layout.fillWidth: true
                            model: root.presetChoiceLabels()
                            currentIndex: root.selectedPresetIndex
                            enabled: root.presets.length > 0
                            onActivated: function(idx) { root.selectedPresetIndex = idx }
                        }
                        AppButton {
                            objectName: "LoadPresetButton"
                            text: "Load"
                            enabled: root.presets.length > 0
                            onClicked: root.loadSelectedPreset()
                        }
                        AppButton {
                            objectName: "DeletePresetButton"
                            text: "Delete"
                            enabled: root.presets.length > 0
                            onClicked: root.deleteSelectedPreset()
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        InputField {
                            id: presetNameField
                            objectName: "PresetNameField"
                            Layout.fillWidth: true
                            placeholderText: "Preset name (saves current image/video + settings)"
                            onAccepted: root.saveCurrentPreset(text)
                        }
                        AppButton {
                            objectName: "SavePresetButton"
                            text: "Save preset"
                            selected: true
                            onClicked: root.saveCurrentPreset(presetNameField.text)
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        AppButton {
                            objectName: "ExportPresetButton"
                            text: "Export JSON…"
                            onClicked: {
                                if (!root.hasPresetMedia(settings)) {
                                    root.presetStatus = settings.VideoEnabled === true
                                        ? "Choose a video before exporting a video preset"
                                        : "Choose an image (or enable video loop) before exporting"
                                    root.showResult(root.presetStatus)
                                    return
                                }
                                presetExportDialog.open()
                            }
                        }
                        AppButton {
                            objectName: "ImportPresetButton"
                            text: "Import JSON…"
                            onClicked: presetImportDialog.open()
                        }
                        Label {
                            Layout.fillWidth: true
                            font.family: root.menuFont
                            font.pixelSize: 12
                            color: "#80656e"
                            elide: Text.ElideRight
                            text: root.presetStatus
                                  ? root.presetStatus
                                  : "Each preset stores the current image or active video loop + all settings."
                        }
                    }
                }
                Section {
                    title: "Image & Video"
                    Check {
                        id: blackAndWhiteCheck
                        objectName: "BlackAndWhiteCheck"
                        text: "Black and white"
                        checked: settings.BlackAndWhite === true
                        visible: settings.Style !== 3
                        onClicked: root.set("BlackAndWhite", !settings.BlackAndWhite)
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        InputField { Layout.fillWidth: true; text: settings.Image; placeholderText: "/path/to/image.jpg"; onEditingFinished: { root.set("Image", text) } }
                        AppButton { text: "Choose…"; onClicked: imageDialog.open() }
                    }
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 24
                        visible: root.recentImages.length > 0
                        color: "transparent"
                        Row {
                            id: recentImagesLabelRow
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            Text {
                                text: "Recent images"; color: "#7a173a"; font.family: root.menuFont
                                font.pixelSize: 13; font.bold: true; font.letterSpacing: 0.6
                            }
                            Text {
                                text: root.recentImagesExpanded ? "▾" : "▸"
                                color: "#7a173a"; font.family: root.menuFont; font.pixelSize: 12
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.recentImagesExpanded = !root.recentImagesExpanded
                        }
                    }
                    Item {
                        id: recentImagesTray
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.recentImagesExpanded ? recentImagesRow.implicitHeight : 0
                        visible: root.recentImages.length > 0
                        clip: true
                        Behavior on Layout.preferredHeight { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                        Row {
                            id: recentImagesRow
                            width: parent.width; spacing: 6
                            x: root.recentImagesExpanded ? 0 : 28
                            opacity: root.recentImagesExpanded ? 1 : 0
                            Behavior on x { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            Repeater {
                                model: root.recentImages
                                RecentChip {
                                    visible: modelData.path !== settings.Image
                                    label: root.baseName(modelData.path)
                                    fullPath: modelData.path
                                    thumbSource: backend.thumbnailUrl(modelData.path, false)
                                    isVideo: false
                                    onClicked: root.restoreRecent(modelData, "image")
                                }
                            }
                        }
                    }
                    GridLayout {
                        Layout.fillWidth: true; columns: 4
                        Repeater {
                            id: styleRepeater
                            model: ["Shaded", "Edges only", "Edges + shading", "Line art"]
                            AppButton {
                                Layout.fillWidth: true
                                objectName: "styleCard"
                                text: modelData
                                property bool selected: Number(settings.Style) === index
                                onClicked: { root.set("Style", index) }
                                background: Rectangle {
                                    id: cardBg
                                    color: "#fff7f9"
                                    border.color: parent.selected ? "#7a173a" : "#f2dce1"
                                    radius: 2
                                    clip: true
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: cardBg.parent && cardBg.parent.hovered && !cardBg.parent.selected ? cardBg.width : 0
                                        color: "#f2dce1"
                                        Behavior on width { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                                    }
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: cardBg.parent && cardBg.parent.selected ? cardBg.width : 0
                                        color: "#7a173a"
                                        Behavior on width { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                                    }
                                }
                                contentItem: Text {
                                    text: parent.text
                                    color: parent.selected ? "#ffffff" : "#3d2730"
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    wrapMode: Text.WordWrap
                                    Behavior on color { ColorAnimation { duration: 150 } }
                                }
                            }
                        }
                    }
                    RowLayout {
                        visible: settings.Style !== 1 && settings.Style !== 3
                        Choice { id: glyphSetChoice; objectName: "GlyphSetChoice"; model: ["ASCII ramp", "Kanji", "Katakana", "Hiragana", "Blocks"]; currentIndex: Number(settings.GlyphSet); onActivated: root.set("GlyphSet", currentIndex); enabled: settings.Style !== 1 && settings.Style !== 3 }
                        Check { id: randomGlyphsCheck; objectName: "RandomGlyphsCheck"; text: "Random glyphs"; checked: settings.RandomGlyphs; onClicked: { root.set("RandomGlyphs", !settings.RandomGlyphs) } enabled: settings.Style === 0 || settings.Style === 2 }
                    }
                    Check { id: colorGlowCheck; objectName: "ColorGlowCheck"; text: "Color glow"; checked: settings.Glow === true; onClicked: root.set("Glow", !settings.Glow) }
                    RowLayout {
                        Label { font.family: root.menuFont; text: "Menu typeface"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        Choice {
                            id: fontChoice; Layout.preferredWidth: 360; model: backend.fonts(); textRole: "name"
                            onActivated: backend.setFont(model[currentIndex].family)
                            Component.onCompleted: {
                                for (var i = 0; i < model.length; ++i)
                                    if (model[i].family === backend.font()) currentIndex = i
                            }
                        }
                        Text { text: "Sakura · ASCII 123"; color: "#3d2730"; font.family: root.menuFont; font.pixelSize: 16 }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: settings.Style === 3
                        Label { font.family: root.menuFont; text: "Line effect"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        Choice { id: lineArtEffectChoice; objectName: "LineArtEffectChoice"; model: ["Contour (DoG)", "Sobel Lines (recommended)", "Scharr Color (Di Zenzo)"]; currentIndex: Number(settings.LineArtEffect); onActivated: root.set("LineArtEffect", currentIndex) }
                    }
                    RowLayout {
                        visible: settings.Style === 3
                        Check { id: useLineArtGlyphsCheck; objectName: "UseLineArtGlyphs"; text: "Use glyphs"; checked: usesLineArtGlyphs(); onClicked: root.set("LineArtGlyphs", !usesLineArtGlyphs()) }
                        Label { font.family: root.menuFont; text: "Off draws the direct line mask"; color: "#80656e" }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: settings.Style === 3 && usesLineArtGlyphs()
                        Label { font.family: root.menuFont; text: "Line-art glyphs"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        Choice { id: lineArtGlyphSetChoice; objectName: "LineArtGlyphSetChoice"; model: ["Box drawing", "ASCII", "Kanji", "Katakana", "Hiragana", "Blocks"]; currentIndex: Number(settings.LineArtGlyphSet); onActivated: root.set("LineArtGlyphSet", currentIndex) }
                    }
                    ColumnLayout {
                        id: sobelControls
                        Layout.fillWidth: true
                        visible: settings.Style === 3 && Number(settings.LineArtEffect) > 0
                        RealSlider { id: sobelStrengthField; objectName: "SobelStrengthField"; label: Number(settings.LineArtEffect) === 2 ? "Line strength" : "Sobel strength"; from: 0; to: 4; stepSize: 0.01; value: settings.SobelStrength; onModified: root.set("SobelStrength", value) }
                        RealSlider { id: sobelThresholdField; objectName: "SobelThresholdField"; label: Number(settings.LineArtEffect) === 2 ? "Line threshold" : "Sobel threshold"; from: 0; to: 1; stepSize: 0.01; value: settings.SobelThreshold; onModified: root.set("SobelThreshold", value) }
                    }
                    RowLayout {
                        visible: settings.Style === 3
                        Rectangle {
                            width: 28; height: 28; radius: 1
                            color: String(settings.LineBackground || "#ffffff")
                            border.color: "#c4a4ae"
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true
                                onClicked: {
                                    root.openColorPicker("Line background", String(settings.LineBackground || "#ffffff"), "LineBackground")
                                }
                                ToolTip.visible: containsMouse
                                ToolTip.text: "Choose line background color"
                            }
                        }
                        InputField { Layout.preferredWidth: 96; text: settings.LineBackground; inputMethodHints: Qt.ImhLatinOnly; onEditingFinished: { root.set("LineBackground", text) } }
                        Rectangle {
                            width: 28; height: 28; radius: 1
                            color: String(settings.LineEdge || "#000000")
                            border.color: "#c4a4ae"
                            MouseArea {
                                anchors.fill: parent; hoverEnabled: true
                                onClicked: {
                                    root.openColorPicker("Line edges", String(settings.LineEdge || "#000000"), "LineEdge")
                                }
                                ToolTip.visible: containsMouse
                                ToolTip.text: "Choose line edge color"
                            }
                        }
                        InputField { Layout.preferredWidth: 96; text: settings.LineEdge; onEditingFinished: { root.set("LineEdge", text) } }
                        Label { font.family: root.menuFont; text: "background / edges"; color: "#80656e" }
                    }
                    RowLayout {
                        visible: settings.Style === 1 || settings.Style === 2
                                 || (settings.Style === 3 && Number(settings.LineArtEffect) === 0)
                        NumberField { id: edgeThresholdField; objectName: "EdgeThresholdField"; label: settings.Style === 3 ? "Contour threshold" : "Edge threshold"; from: 1; to: 12; value: settings.EdgeThreshold; onModified: root.set("EdgeThreshold", value); enabled: settings.Style > 0 && !(settings.Style === 3 && Number(settings.LineArtEffect) > 0) }
                        NumberField { id: edgeColorsField; objectName: "EdgeColorsField"; visible: settings.Style === 1 || settings.Style === 2; label: "Edge colours"; from: 2; to: 8; value: settings.EdgeColors; onModified: root.set("EdgeColors", value); enabled: settings.Style > 0 && settings.Style !== 3 }
                    }
                    Check { text: "Use video colour loop"; checked: settings.VideoEnabled; onToggled: root.set("VideoEnabled", checked )}
                    RowLayout {
                        Layout.fillWidth: true
                        InputField { Layout.fillWidth: true; text: settings.VideoLineSource || settings.VideoLoop; placeholderText: "/path/to/video.mp4"; onEditingFinished: root.setVideoSource(text) }
                        AppButton { text: "Choose…"; onClicked: videoDialog.open() }
                        AppButton { text: "Convert"; onClicked: convertVideo() }
                    }
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 24
                        visible: root.recentVideos.length > 0
                        color: "transparent"
                        Row {
                            id: recentVideosLabelRow
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            Text {
                                text: "Recent videos"; color: "#7a173a"; font.family: root.menuFont
                                font.pixelSize: 13; font.bold: true; font.letterSpacing: 0.6
                            }
                            Text {
                                text: root.recentVideosExpanded ? "▾" : "▸"
                                color: "#7a173a"; font.family: root.menuFont; font.pixelSize: 12
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.recentVideosExpanded = !root.recentVideosExpanded
                        }
                    }
                    Item {
                        id: recentVideosTray
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.recentVideosExpanded ? recentVideosRow.implicitHeight : 0
                        visible: root.recentVideos.length > 0
                        clip: true
                        Behavior on Layout.preferredHeight { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                        Row {
                            id: recentVideosRow
                            width: parent.width; spacing: 6
                            x: root.recentVideosExpanded ? 0 : 28
                            opacity: root.recentVideosExpanded ? 1 : 0
                            Behavior on x { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            Repeater {
                                model: root.recentVideos
                                RecentChip {
                                    visible: modelData.path !== root.currentVideoPath()
                                    label: root.baseName(modelData.path)
                                    fullPath: modelData.path
                                    thumbSource: backend.thumbnailUrl(modelData.path, true)
                                    isVideo: true
                                    onClicked: root.restoreRecent(modelData, "video")
                                }
                            }
                        }
                    }
                    Text { font.family: root.menuFont; text: videoStatus; color: "#7a173a"; wrapMode: Text.WordWrap; visible: text.length > 0 }
                }
                Section {
                    title: "Layout"
                    RowLayout {
                        NumberField { label: "Detail"; from: 24; to: 300; value: settings.Columns; onModified: root.set("Columns", value); enabled: settings.Rows === 0 }
                        NumberField { label: "Rows (0 auto)"; from: 0; to: 300; value: settings.Rows; onModified: root.set("Rows", value )}
                    }
                    RowLayout {
                        Choice { model: ["Keep aspect", "Stretched"]; currentIndex: Number(settings.Fit); onActivated: root.set("Fit", currentIndex )}
                        NumberField { label: "Downscale %"; from: 20; to: 100; stepSize: 5; value: settings.AspectScale; onModified: root.set("AspectScale", value); enabled: settings.Fit === 0 }
                    }
                    Choice { model: ["Full image", "Partial (photo + ASCII)"]; currentIndex: Number(settings.Conversion); onActivated: root.set("Conversion", currentIndex); enabled: settings.Style !== 3 }
                    ColumnLayout {
                        visible: settings.Conversion === 1 && settings.Style !== 3
                        Choice { model: ["Random mosaic", "Scattered", "Two face", "Top / bottom", "Diagonal split", "Spotlight", "Horizontal bands", "Vertical bands", "Checkerboard", "ASCII frame", "Contour ink", "Texture mosaic", "Heavy strokes", "Shadow cut", "Highlight cut", "Subject spotlight", "Directional hatch", "Chroma pop"]; currentIndex: Number(settings.PartialStyle); onActivated: root.set("PartialStyle", currentIndex )}
                        RowLayout {
                            NumberField { label: "Partial rectangles"; from: 4; to: 60; value: settings.PartialRects; onModified: root.set("PartialRects", value); enabled: [0, 1, 6, 7, 8].indexOf(Number(settings.PartialStyle)) >= 0 || (Number(settings.PartialStyle) >= 10 && Number(settings.PartialStyle) <= 17) }
                            NumberField { label: "Real photo %"; from: 0; to: 100; value: settings.PartialReal; onModified: root.set("PartialReal", value); enabled: [0, 1, 6, 7].indexOf(Number(settings.PartialStyle)) >= 0 || (Number(settings.PartialStyle) >= 10 && Number(settings.PartialStyle) <= 17) }
                        }
                        AppButton { text: "New random layout"; enabled: Number(settings.PartialStyle) === 0 || Number(settings.PartialStyle) === 1; onClicked: { root.set("PartialNonce", Number(settings.PartialNonce) + 1) } }
                    }
                }
                Section {
                    title: "Motion"
                    Choice { model: ["Repel", "Attract", "Ripple", "Swirl", "Glitch", "Shock", "Scramble", "Wave", "Fluid"]; currentIndex: Number(settings.Mouse); onActivated: root.set("Mouse", currentIndex )}
                    RowLayout {
                        NumberField { label: "Effect size"; from: 8; to: 32; value: settings.Radius; onModified: root.set("Radius", value ); visible: Number(settings.Mouse) !== 7 && Number(settings.Mouse) !== 8 }
                        NumberField { label: "Sample ms"; from: 16; to: 33; value: settings.PollMs; onModified: root.set("PollMs", value )}
                    }
                    RealSlider {
                        id: fluidStrengthField
                        objectName: "FluidStrengthField"
                        visible: Number(settings.Mouse) === 8
                        label: "Fluid strength"
                        from: 0.5
                        to: 2.5
                        stepSize: 0.05
                        value: Number(settings.FluidStrength || 1)
                        onModified: root.set("FluidStrength", value)
                    }
                    RealSlider {
                        id: waveStrengthField
                        objectName: "WaveStrengthField"
                        visible: Number(settings.Mouse) === 7
                        label: "Wave intensity"
                        from: 0.5
                        to: 2.5
                        stepSize: 0.05
                        value: Number(settings.WaveStrength || 1)
                        onModified: root.set("WaveStrength", value)
                    }
                    RealSlider {
                        id: scrambleSpeedField
                        objectName: "ScrambleSpeedField"
                        visible: Number(settings.Mouse) === 6
                        label: "Scramble speed"
                        from: 0.25
                        to: 3.0
                        stepSize: 0.05
                        value: Number(settings.ScrambleSpeed || 1)
                        onModified: root.set("ScrambleSpeed", value)
                    }
                    RealSlider {
                        id: glitchStrengthField
                        objectName: "GlitchStrengthField"
                        visible: Number(settings.Mouse) === 4
                        label: "Glitch strength"
                        from: 0.5
                        to: 2.5
                        stepSize: 0.05
                        value: Number(settings.GlitchStrength || 1)
                        onModified: root.set("GlitchStrength", value)
                    }
                    RowLayout {
                        Choice { model: ["Fewer glyphs", "Thinner stroke"]; currentIndex: Number(settings.Smooth); onActivated: root.set("Smooth", currentIndex ); visible: Number(settings.Mouse) !== 7 && Number(settings.Mouse) !== 8 }
                        Choice { model: ["Paused", "Half speed", "3/4 speed", "Full speed"]; currentIndex: settings.BatteryRate === 0 ? 0 : settings.BatteryRate === 50 ? 1 : settings.BatteryRate === 75 ? 2 : 3; onActivated: root.set("BatteryRate", [0, 50, 75, 100][currentIndex] )}
                    }
                    Check { text: "Click shockwave"; checked: settings.ClickBurst; onToggled: root.set("ClickBurst", checked ); visible: Number(settings.Mouse) !== 8 }
                }
                Section {
                    title: "Music"
                    Check { id: musicReactiveCheck; objectName: "MusicReactiveCheck"; text: "Music reactive (system output)"; checked: settings.MusicReactive; onClicked: root.set("MusicReactive", !settings.MusicReactive) }
                    Check {
                        id: musicPauseUnderWindowsCheck
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen
                        text: "Pause music visualization under covering windows"
                        checked: settings.MusicPauseUnderWindows !== false
                        onClicked: root.set("MusicPauseUnderWindows", !settings.MusicPauseUnderWindows)
                    }
                    Check {
                        id: musicCaptureCheck
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen
                        text: "Native low-latency audio capture (Cava fallback)"
                        checked: settings.MusicCapture === true
                        onClicked: root.set("MusicCapture", !settings.MusicCapture)
                    }
                    Check {
                        id: musicBlastCheck
                        visible: settings.MusicReactive === true
                        text: "Flames / Loudness blast at figure edges"
                        checked: settings.MusicBlast === true
                        onClicked: root.set("MusicBlast", !settings.MusicBlast)
                    }
                    RealSlider {
                        id: musicBlastThresholdField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && settings.MusicBlast === true
                        label: "Difference to base tone strength"
                        from: 0.1; to: 0.99; stepSize: 0.01
                        value: settings.MusicBlastThreshold === undefined ? 0.61 : Number(settings.MusicBlastThreshold)
                        onModified: root.set("MusicBlastThreshold", value)
                    }
                    RealSlider {
                        id: musicBlastFlameGradientField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && settings.MusicBlast === true
                        label: "Flame gradient (reach)"
                        from: 0.0; to: 1.0; stepSize: 0.01
                        value: settings.MusicBlastFlameGradient === undefined ? 0.6 : Number(settings.MusicBlastFlameGradient)
                        onModified: root.set("MusicBlastFlameGradient", value)
                    }
                    RealSlider {
                        id: musicBlastBaseField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && settings.MusicBlast === true
                        label: "Base tone strength"
                        from: 0.0; to: 0.5; stepSize: 0.01
                        value: settings.MusicBlastBase === undefined ? 0.12 : Number(settings.MusicBlastBase)
                        onModified: root.set("MusicBlastBase", value)
                    }
                    RowLayout {
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && settings.MusicBlast === true
                        Label { font.family: root.menuFont; text: "Flame colors"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        RowLayout {
                            spacing: 5
                            Rectangle {
                                width: 26; height: 26; radius: 1
                                color: String(settings.MusicBlastFlameColor1 || "#ff2e05")
                                border.color: "#c4a4ae"
                                MouseArea {
                                    anchors.fill: parent; hoverEnabled: true
                                    onClicked: root.openColorPicker("Flame color (ember)", String(settings.MusicBlastFlameColor1 || "#ff2e05"), "MusicBlastFlameColor1")
                                    ToolTip.visible: containsMouse
                                    ToolTip.text: "Choose flame ember color"
                                }
                            }
                            InputField { Layout.preferredWidth: 82; text: settings.MusicBlastFlameColor1; onEditingFinished: { root.set("MusicBlastFlameColor1", text) } }
                        }
                        RowLayout {
                            spacing: 5
                            Rectangle {
                                width: 26; height: 26; radius: 1
                                color: String(settings.MusicBlastFlameColor2 || "#ffa82e")
                                border.color: "#c4a4ae"
                                MouseArea {
                                    anchors.fill: parent; hoverEnabled: true
                                    onClicked: root.openColorPicker("Flame color (hot)", String(settings.MusicBlastFlameColor2 || "#ffa82e"), "MusicBlastFlameColor2")
                                    ToolTip.visible: containsMouse
                                    ToolTip.text: "Choose flame hot color"
                                }
                            }
                            InputField { Layout.preferredWidth: 82; text: settings.MusicBlastFlameColor2; onEditingFinished: { root.set("MusicBlastFlameColor2", text) } }
                        }
                        RowLayout {
                            spacing: 5
                            Rectangle {
                                width: 26; height: 26; radius: 1
                                color: String(settings.MusicBlastFlameColor3 || "#fff2c7")
                                border.color: "#c4a4ae"
                                MouseArea {
                                    anchors.fill: parent; hoverEnabled: true
                                    onClicked: root.openColorPicker("Flame color (core)", String(settings.MusicBlastFlameColor3 || "#fff2c7"), "MusicBlastFlameColor3")
                                    ToolTip.visible: containsMouse
                                    ToolTip.text: "Choose flame core color"
                                }
                            }
                            InputField { Layout.preferredWidth: 82; text: settings.MusicBlastFlameColor3; onEditingFinished: { root.set("MusicBlastFlameColor3", text) } }
                        }
                    }
                    RowLayout {
                        visible: settings.MusicReactive === true
                        Label { font.family: root.menuFont; text: "Music preset"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        Choice {
                            id: musicPresetChoice
                            model: ["Music preset", "Balanced", "Bass Focus", "EDM Pulse", "Ambient", "Mosaic Labyrinth"]
                            currentIndex: 0
                            onActivated: if (currentIndex > 0) root.applyMusicPreset(model[currentIndex])
                        }
                    }
                    RowLayout {
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen
                        Label { font.family: root.menuFont; text: "Beat origin"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        Choice { id: musicOriginChoice; objectName: "MusicOriginChoice"; model: ["Canvas line", "Top", "Bottom", "Left", "Right", "Diagonal", "Center"]; currentIndex: Number(settings.MusicOrigin); onActivated: root.set("MusicOrigin", currentIndex) }
                    }
                    RowLayout {
                        visible: settings.MusicReactive === true
                        Label { font.family: root.menuFont; text: "Music effect"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        Choice { id: musicModeChoice; objectName: "MusicModeChoice"; model: ["Vibrate", "Repel", "Ripple", "Swirl", "Shake", "Wave", "Mosaic", "Spectrum Bloom"]; currentIndex: Number(settings.MusicMode); onActivated: root.set("MusicMode", currentIndex) }
                    }
                    RowLayout {
                        visible: settings.MusicReactive === true
                        Label { font.family: root.menuFont; text: "Music colors"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        Choice { id: musicColorChoice; objectName: "MusicColorChoice"; model: ["Off", "Cava gradient", "Rainbow", "Bands", "Dominant", "Aurora", "Pulse", "Voice Aura"]; currentIndex: Number(settings.MusicColor); onActivated: root.set("MusicColor", currentIndex) }
                    }
                    RowLayout {
                        id: musicBandColorsRow
                        visible: settings.MusicReactive === true && (Number(settings.MusicColor) === 1 || Number(settings.MusicColor) >= 3)
                        Label { font.family: root.menuFont; text: (Number(settings.MusicColor) === 3 || Number(settings.MusicColor) === 4) ? "Band colors" : "Gradient colors"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        RowLayout {
                            spacing: 5
                            Rectangle {
                                width: 26; height: 26; radius: 1
                                color: String(settings.MusicColor1 || "#ff3939")
                                border.color: "#c4a4ae"
                                MouseArea {
                                    anchors.fill: parent; hoverEnabled: true
                                    onClicked: root.openColorPicker((Number(settings.MusicColor) === 3 || Number(settings.MusicColor) === 4) ? "Low/Bass band color" : "Gradient color 1", String(settings.MusicColor1 || "#ff3939"), "MusicColor1")
                                    ToolTip.visible: containsMouse
                                    ToolTip.text: (Number(settings.MusicColor) === 3 || Number(settings.MusicColor) === 4) ? "Choose Low/Bass band color" : "Choose gradient color 1"
                                }
                            }
                            InputField { Layout.preferredWidth: 82; text: settings.MusicColor1; onEditingFinished: { root.set("MusicColor1", text) } }
                        }
                        RowLayout {
                            spacing: 5
                            Rectangle {
                                width: 26; height: 26; radius: 1
                                color: String(settings.MusicColor2 || "#0098ff")
                                border.color: "#c4a4ae"
                                MouseArea {
                                    anchors.fill: parent; hoverEnabled: true
                                    onClicked: root.openColorPicker((Number(settings.MusicColor) === 3 || Number(settings.MusicColor) === 4) ? "Mid band color" : "Gradient color 2", String(settings.MusicColor2 || "#0098ff"), "MusicColor2")
                                    ToolTip.visible: containsMouse
                                    ToolTip.text: (Number(settings.MusicColor) === 3 || Number(settings.MusicColor) === 4) ? "Choose Mid band color" : "Choose gradient color 2"
                                }
                            }
                            InputField { Layout.preferredWidth: 82; text: settings.MusicColor2; onEditingFinished: { root.set("MusicColor2", text) } }
                        }
                        RowLayout {
                            spacing: 5
                            Rectangle {
                                width: 26; height: 26; radius: 1
                                color: String(settings.MusicColor3 || "#ff4086")
                                border.color: "#c4a4ae"
                                MouseArea {
                                    anchors.fill: parent; hoverEnabled: true
                                    onClicked: root.openColorPicker((Number(settings.MusicColor) === 3 || Number(settings.MusicColor) === 4) ? "High band color" : "Gradient color 3", String(settings.MusicColor3 || "#ff4086"), "MusicColor3")
                                    ToolTip.visible: containsMouse
                                    ToolTip.text: (Number(settings.MusicColor) === 3 || Number(settings.MusicColor) === 4) ? "Choose High band color" : "Choose gradient color 3"
                                }
                            }
                            InputField { Layout.preferredWidth: 82; text: settings.MusicColor3; onEditingFinished: { root.set("MusicColor3", text) } }
                        }
                        RowLayout {
                            spacing: 5
                            Rectangle {
                                width: 26; height: 26; radius: 1
                                color: String(settings.MusicColor4 || "#a433ff")
                                border.color: "#c4a4ae"
                                MouseArea {
                                    anchors.fill: parent; hoverEnabled: true
                                    onClicked: root.openColorPicker((Number(settings.MusicColor) === 3 || Number(settings.MusicColor) === 4) ? "Beat band color" : "Gradient color 4", String(settings.MusicColor4 || "#a433ff"), "MusicColor4")
                                    ToolTip.visible: containsMouse
                                    ToolTip.text: (Number(settings.MusicColor) === 3 || Number(settings.MusicColor) === 4) ? "Choose Beat band color" : "Choose gradient color 4"
                                }
                            }
                            InputField { Layout.preferredWidth: 82; text: settings.MusicColor4; onEditingFinished: { root.set("MusicColor4", text) } }
                        }
                    }
                    ColumnLayout {
                        id: gradientPreview
                        property bool expanded: false
                        visible: settings.MusicReactive === true && (Number(settings.MusicColor) === 1 || Number(settings.MusicColor) >= 3)
                        Layout.fillWidth: true
                        spacing: 4
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Text { font.family: root.menuFont; text: (Number(settings.MusicColor) === 3 || Number(settings.MusicColor) === 4) ? "Band preview" : "Gradient preview"; color: "#7a173a"; font.bold: true; font.letterSpacing: 0.6; font.pixelSize: 12 }
                            Item { Layout.fillWidth: true }
                            Text { text: gradientPreview.expanded ? "▾" : "▸"; color: "#7a173a"; font.family: root.menuFont; font.pixelSize: 12 }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: gradientPreview.expanded = !gradientPreview.expanded
                            }
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: gradientPreview.expanded ? 40 : 0
                            Layout.minimumHeight: 0
                            clip: true
                            Behavior on Layout.preferredHeight { NumberAnimation { duration: 220; easing.type: Easing.InOutCubic } }
                            Rectangle {
                                width: parent.width
                                height: 40
                                radius: 2
                                border.color: "#d8b8c2"
                                y: gradientPreview.expanded ? 0 : -height
                                opacity: gradientPreview.expanded ? 1 : 0
                                Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.InOutCubic } }
                                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                gradient: Gradient {
                                    orientation: Gradient.Vertical
                                    GradientStop { position: 0.0; color: String(settings.MusicColor1 || "#ff3939") }
                                    GradientStop { position: 0.333; color: String(settings.MusicColor2 || "#0098ff") }
                                    GradientStop { position: 0.666; color: String(settings.MusicColor3 || "#ff4086") }
                                    GradientStop { position: 1.0; color: String(settings.MusicColor4 || "#a433ff") }
                                }
                            }
                        }
                    }
                    RealSlider {
                        id: musicColorStrengthField
                        visible: settings.MusicReactive === true && Number(settings.MusicColor) > 0
                        label: "Color strength"
                        from: 0.2; to: 2.5; stepSize: 0.05
                        value: Number(settings.MusicColorStrength || 1.5)
                        onModified: root.set("MusicColorStrength", value)
                    }
                    RealSlider {
                        id: musicVibrationStrengthField
                        visible: settings.MusicReactive === true
                        label: "Motion strength"
                        from: 0.2; to: 2.5; stepSize: 0.05
                        value: Number(settings.MusicVibrationStrength || 2.0)
                        onModified: root.set("MusicVibrationStrength", value)
                    }
                    RowLayout {
                        visible: settings.MusicReactive === true
                        Layout.fillWidth: true
                        Layout.topMargin: 6
                        AppButton {
                            id: musicAdvancedToggle
                            objectName: "MusicAdvancedToggle"
                            text: (root.musicAdvancedOpen ? "▾ " : "▸ ") + "Advanced Music Tuning"
                            onClicked: root.musicAdvancedOpen = !root.musicAdvancedOpen
                        }
                    }
                    RealSlider {
                        id: musicGradientField
                        objectName: "MusicGradientField"
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && (Number(settings.MusicColor) === 1 || Number(settings.MusicColor) === 2 || Number(settings.MusicColor) >= 5)
                        label: "Music gradient"
                        from: 0.25
                        to: 3.0
                        stepSize: 0.05
                        value: Number(settings.MusicGradient || 2)
                        onModified: root.set("MusicGradient", value)
                    }
                    RealSlider {
                        id: musicColorSensitivityField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && Number(settings.MusicColor) > 0
                        label: "Color sensitivity"
                        from: 0.25; to: 3.0; stepSize: 0.05
                        value: Number(settings.MusicColorSensitivity || 1.2)
                        onModified: root.set("MusicColorSensitivity", value)
                    }
                    RealSlider {
                        id: musicVibrationSensitivityField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen
                        label: "Vibration sensitivity"
                        from: 0.25; to: 3.0; stepSize: 0.05
                        value: Number(settings.MusicVibrationSensitivity || 1.0)
                        onModified: root.set("MusicVibrationSensitivity", value)
                    }
                    RealSlider {
                        id: musicSmoothnessField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen
                        label: "Music smoothness (0 = off)"
                        from: 0; to: 1; stepSize: 0.05
                        value: settings.MusicSmooth === false ? 0 : Number(settings.MusicSmoothness || 0.15)
                        onModified: { root.set("MusicSmoothness", value); root.set("MusicSmooth", value > 0) }
                    }
                    RealSlider {
                        id: musicDynamicsField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen
                        label: "Dynamics"
                        from: 0; to: 1; stepSize: 0.05
                        value: settings.MusicDynamics === undefined ? 0.5 : Number(settings.MusicDynamics)
                        onModified: root.set("MusicDynamics", value)
                    }
                    RealSlider {
                        id: musicBassBoostField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen
                        label: "Bass boost"
                        from: 0.5; to: 2.5; stepSize: 0.05
                        value: Number(settings.MusicBassBoost || 2.2)
                        onModified: root.set("MusicBassBoost", value)
                    }
                    RealSlider {
                        id: musicVibrateSpeedField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && Number(settings.MusicMode) === 0
                        label: "Vibrate speed"
                        from: 0.5; to: 2.5; stepSize: 0.05
                        value: Number(settings.MusicVibrateSpeed || 1)
                        onModified: root.set("MusicVibrateSpeed", value)
                    }
                    RealSlider {
                        id: musicRepelSwayField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && Number(settings.MusicMode) === 1
                        label: "Repel sway"
                        from: 0; to: 2; stepSize: 0.05
                        value: settings.MusicRepelSway === undefined ? 1.0 : Number(settings.MusicRepelSway)
                        onModified: root.set("MusicRepelSway", value)
                    }
                    RealSlider {
                        id: musicRepelFalloffField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && Number(settings.MusicMode) === 1
                        label: "Repel falloff"
                        from: 0.6; to: 1.5; stepSize: 0.05
                        value: Number(settings.MusicRepelFalloff || 1)
                        onModified: root.set("MusicRepelFalloff", value)
                    }
                    RealSlider {
                        id: musicRippleSpeedField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && Number(settings.MusicMode) === 2
                        label: "Ripple speed"
                        from: 0.5; to: 2.5; stepSize: 0.05
                        value: Number(settings.MusicRippleSpeed || 1)
                        onModified: root.set("MusicRippleSpeed", value)
                    }
                    RealSlider {
                        id: musicRippleSpacingField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && Number(settings.MusicMode) === 2
                        label: "Ripple spacing"
                        from: 0.5; to: 2.5; stepSize: 0.05
                        value: Number(settings.MusicRippleSpacing || 1)
                        onModified: root.set("MusicRippleSpacing", value)
                    }
                    RealSlider {
                        id: musicSwirlSpeedField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && Number(settings.MusicMode) === 3
                        label: "Swirl speed"
                        from: 0.5; to: 2.5; stepSize: 0.05
                        value: Number(settings.MusicSwirlSpeed || 1.5)
                        onModified: root.set("MusicSwirlSpeed", value)
                    }
                    RealSlider {
                        id: musicSwirlRadialField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && Number(settings.MusicMode) === 3
                        label: "Swirl radial"
                        from: 0; to: 2; stepSize: 0.05
                        value: settings.MusicSwirlRadial === undefined ? 0.55 : Number(settings.MusicSwirlRadial)
                        onModified: root.set("MusicSwirlRadial", value)
                    }
                    RealSlider {
                        id: musicShakeSpeedField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && Number(settings.MusicMode) === 4
                        label: "Shake speed"
                        from: 0.5; to: 2.5; stepSize: 0.05
                        value: Number(settings.MusicShakeSpeed || 1)
                        onModified: root.set("MusicShakeSpeed", value)
                    }
                    RealSlider {
                        id: musicShakeBeatField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && Number(settings.MusicMode) === 4
                        label: "Shake beat"
                        from: 0; to: 1; stepSize: 0.05
                        value: settings.MusicShakeBeat === undefined ? 1.0 : Number(settings.MusicShakeBeat)
                        onModified: root.set("MusicShakeBeat", value)
                    }
                    RealSlider {
                        id: musicWaveSpeedField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && Number(settings.MusicMode) === 5
                        label: "Wave speed"
                        from: 0.5; to: 2.5; stepSize: 0.05
                        value: Number(settings.MusicWaveSpeed || 1)
                        onModified: root.set("MusicWaveSpeed", value)
                    }
                    RealSlider {
                        id: musicWaveSpacingField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && Number(settings.MusicMode) === 5
                        label: "Wave spacing"
                        from: 0.5; to: 2.5; stepSize: 0.05
                        value: Number(settings.MusicWaveSpacing || 1)
                        onModified: root.set("MusicWaveSpacing", value)
                    }
                    RealSlider {
                        id: musicMosaicSizeField
                        visible: settings.MusicReactive === true && root.musicAdvancedOpen && Number(settings.MusicMode) === 6
                        label: "Mosaic size"
                        from: 2; to: 8; stepSize: 1
                        value: Number(settings.MusicMosaicSize || 8)
                        onModified: root.set("MusicMosaicSize", value)
                    }
                    Text { visible: settings.MusicReactive === true; font.family: root.menuFont; text: "might fry your pc if you have a lot of rows on!"; color: "#7a173a"; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                    ColumnLayout {
                        id: musicControlsInfo
                        property bool expanded: false
                        visible: settings.MusicReactive === true
                        Layout.fillWidth: true
                        spacing: 4
                        RowLayout {
                            Layout.fillWidth: true
                            Text { font.family: root.menuFont; text: "About color and vibration controls"; color: "#7a173a"; font.bold: true; font.pixelSize: 12 }
                            Item { Layout.fillWidth: true }
                            Text { text: musicControlsInfo.expanded ? "▾" : "▸"; color: "#7a173a"; font.family: root.menuFont; font.pixelSize: 12 }
                            MouseArea {
                                id: musicControlsInfoToggle
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: musicControlsInfo.expanded = !musicControlsInfo.expanded
                            }
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: musicControlsInfo.expanded ? musicControlsInfoText.implicitHeight : 0
                            clip: true
                            Behavior on Layout.preferredHeight { NumberAnimation { duration: 220; easing.type: Easing.InOutCubic } }
                            Text {
                                id: musicControlsInfoText
                                anchors.left: parent.left; anchors.right: parent.right
                                font.family: root.menuFont
                                color: "#80656e"
                                wrapMode: Text.WordWrap
                                text: "Color sensitivity: How strongly audio drives the additive color.\n\nVibration sensitivity: How strongly audio drives the selected motion.\n\nColor strength: Overall brightness of the additive color.\n\nVibration strength: Overall amplitude of the selected motion.\n\nMusic smoothness: Softens analog level changes with time-based attack and release; beats stay sharp."
                            }
                        }
                    }
                }
                Section {
                    title: "Color"
                    RowLayout {
                        NumberField { label: "Contrast"; from: -100; to: 100; value: settings.Contrast; onModified: root.set("Contrast", value )}
                        HueSlider { label: "Hue"; from: -180; to: 180; value: settings.Hue; onModified: root.set("Hue", value )}
                    }
                    RowLayout {
                        NumberField { label: "Saturation"; from: -100; to: 100; value: settings.Saturation; onModified: root.set("Saturation", value )}
                        NumberField { label: "Brightness"; from: -100; to: 100; value: settings.Brightness; onModified: root.set("Brightness", value )}
                    }
                    RowLayout {
                        Check { text: "Image tint"; checked: settings.ImageTint; onToggled: root.set("ImageTint", checked); enabled: settings.Style !== 3 }
                        HueSlider { label: "Tint hue"; from: 0; to: 359; value: settings.ImageTintHue; onModified: root.set("ImageTintHue", value); enabled: settings.ImageTint && settings.Style !== 3 }
                    }
                    RowLayout {
                        Check { text: "Effect color"; checked: settings.EffectHue >= 0; onToggled: root.set("EffectHue", checked ? 200 : -1); enabled: settings.Style !== 3 }
                        HueSlider { label: "Effect hue"; from: 0; to: 359; value: settings.EffectHue < 0 ? 200 : settings.EffectHue; onModified: root.set("EffectHue", value); enabled: settings.EffectHue >= 0 && settings.Style !== 3 }
                    }
                }
                Section {
                    title: "System accent"
                    RowLayout {
                        Label { font.family: root.menuFont; text: "Mode"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        Choice {
                            model: ["Off", "Wallpaper accent", "Manual"]
                            currentIndex: root.accentMode === "auto" ? 1 : root.accentMode === "manual" ? 2 : 0
                            onActivated: root.accentMode = ["off", "auto", "manual"][currentIndex]
                        }
                    }
                    RowLayout {
                        visible: root.accentMode === "manual"
                        Label { font.family: root.menuFont; text: "Accent color"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        Rectangle {
                            width: 28; height: 28; radius: 1; color: root.accentColor; border.color: "#c4a4ae"
                            MouseArea { anchors.fill: parent; onClicked: root.openColorPicker("System accent color", root.accentColor, "accent") }
                        }
                        InputField {
                            Layout.fillWidth: true
                            text: root.accentColor
                            onEditingFinished: {
                                var c = root.normalizeAccent(text)
                                if (c) root.accentColor = c; else text = root.accentColor
                            }
                        }
                        AppButton { text: "Choose…"; onClicked: root.openColorPicker("System accent color", root.accentColor, "accent") }
                    }
                    RowLayout {
                        visible: root.accentMode === "auto"
                        Label { font.family: root.menuFont; text: "Preview"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        Rectangle { width: 28; height: 28; radius: 1; color: String(root.accentPreview.hex || "#7a173a"); border.color: "#c4a4ae" }
                        Label { font.family: root.menuFont; Layout.fillWidth: true; elide: Text.ElideRight; color: "#3d2730"; text: String(root.accentPreview.hex || "#7a173a") + (root.accentPreview.source ? " · " + root.accentPreview.source : "") }
                    }
                }
                Section {
                    title: "Desk Clear"
                    RowLayout {
                        Label { font.family: root.menuFont; text: "Desktop icons"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        Label { font.family: root.menuFont; text: root.deskHidden ? "Hidden" : "Shown"; color: "#3d2730" }
                        Item { Layout.fillWidth: true }
                        AppButton {
                            text: root.deskBusy ? "Working…" : (root.deskHidden ? "Show icons" : "Hide icons")
                            enabled: root.deskAvailable && !root.deskBusy
                            onClicked: root.toggleDeskClear()
                        }
                    }
                    Text {
                        font.family: root.menuFont
                        text: "Hide folders and loose files on the desktop; panels and widgets stay. Toggling restarts plasmashell once. Uses the bundled deskclear tool."
                        color: "#80656e"; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true
                    }
                    Text {
                        visible: root.deskMessage.length > 0
                        font.family: root.menuFont
                        text: root.deskMessage
                        color: "#7a173a"
                        font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true
                    }
                }
                Section {
                    title: "Window outline"
                    RowLayout {
                        Label { font.family: root.menuFont; text: "Accent Outline"; color: "#6b4a56"; Layout.preferredWidth: 132 }
                        Label { font.family: root.menuFont; text: root.outlineEnabled ? "Enabled" : "Disabled"; color: "#3d2730" }
                        Item { Layout.fillWidth: true }
                        AppButton {
                            text: root.outlineBusy ? "Working…" : (root.outlineEnabled ? "Disable" : "Enable")
                            enabled: root.outlineAvailable && !root.outlineBusy
                            onClicked: root.toggleOutline()
                        }
                    }
                    Text {
                        font.family: root.menuFont
                        text: "Thin window outline in the current accent color (KWin effect winborder43). The bundled plugin is installed with ASCII Wake; the toggle applies live."
                        color: "#80656e"; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true
                    }
                    Text {
                        visible: root.outlineMessage.length > 0
                        font.family: root.menuFont
                        text: root.outlineMessage
                        color: "#7a173a"
                        font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true
                    }
                }
                Item { Layout.preferredHeight: 8 }
            }
        }
        Rectangle {
            anchors.left: parent.left; anchors.right: rail.left; anchors.top: header.bottom; anchors.bottom: footer.top
            visible: root.tab === 1; color: "#ffffff"
            Image {
                anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.rightMargin: 14; anchors.bottomMargin: 6
                width: 250; height: 370
                source: "sakura-illustration.png"
                fillMode: Image.PreserveAspectFit
                opacity: 0.62
                asynchronous: false
            }
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 32; spacing: 14
                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    AppButton {
                        objectName: "openInstallerButton"
                        text: "Open Installer"
                        onClicked: if (!backend.openInstaller()) root.showResult("ASCII Wake Installer not found")
                    }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 34
                    Item {
                        width: 186; height: 186
                        Image {
                            anchors.fill: parent
                            source: "enso-circle.svg"
                            fillMode: Image.PreserveAspectFit
                            opacity: 0.9
                            asynchronous: false
                        }
                        Column {
                            anchors.centerIn: parent; spacing: 3
                            Text { font.family: root.menuFont; anchors.horizontalCenter: parent.horizontalCenter; text: root.perfFps > 0 ? root.perfFps.toFixed(1) : "—"; color: "#7a173a"; font.pixelSize: 38; font.bold: true }
                            Text { font.family: root.menuFont; anchors.horizontalCenter: parent.horizontalCenter; text: "RENDER / FPS"; color: "#6b4a56"; font.pixelSize: 11; font.letterSpacing: 2 }
                            Text { font.family: root.menuFont; anchors.horizontalCenter: parent.horizontalCenter; text: "TICK " + (1000 / Math.max(8, Number(settings.PollMs))).toFixed(1) + " Hz"; color: "#80656e"; font.pixelSize: 10 }
                            Text { font.family: root.menuFont; anchors.horizontalCenter: parent.horizontalCenter; text: root.perfFps > 0 ? "FRAME " + (1000 / root.perfFps).toFixed(1) + " ms" : "FRAME —"; color: "#80656e"; font.pixelSize: 10 }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 14
                        PerfBar { jp: ""; en: "PLASMASHELL CPU"; value: Number(root.perf.cpu_plasma || 0) }
                        PerfBar { jp: ""; en: "BRIDGE CPU"; value: Number(root.perf.cpu_bridge || 0) }
                        Text { font.family: root.menuFont; text: "ASCII WAKE PROCESS LOAD"; color: "#b993a0"; font.pixelSize: 9; font.letterSpacing: 2 }
                    }
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: "#f2dce1" }
                RowLayout {
                    Layout.fillWidth: true; spacing: 34
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 8
                        Text { font.family: root.menuFont; text: "WALLPAPER"; color: "#7a173a"; font.bold: true; font.letterSpacing: 2; font.pixelSize: 11 }
                        Text { font.family: root.menuFont; text: "Grid  " + (Number(root.wake.cols) > 0 && Number(root.wake.rows) > 0 ? Number(root.wake.cols) + " × " + Number(root.wake.rows) + " · " + (Number(root.wake.cols) * Number(root.wake.rows)) + " cells" : "—"); color: "#3d2730" }
                        Text { font.family: root.menuFont; text: "Style  " + (["Shaded", "Edges only", "Edges + shading", "Line art"][Number(root.wake.style || 0)] || "—"); color: "#3d2730" }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 8
                        Text { font.family: root.menuFont; text: "STATE"; color: "#7a173a"; font.bold: true; font.letterSpacing: 2; font.pixelSize: 11 }
                        Text { font.family: root.menuFont; text: "Video  " + (root.wake.videoMode === true ? (root.wake.videoPaused === true ? "Paused" : "Playing") : "Off"); color: "#3d2730" }
                        Text { font.family: root.menuFont; text: "View  " + (root.wake.covered === true ? "Covered" : "Visible"); color: "#3d2730" }
                    }
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: "#f2dce1" }
                RowLayout {
                    Layout.fillWidth: true; spacing: 34
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 8
                        Text { font.family: root.menuFont; text: "CONVERT"; color: "#7a173a"; font.bold: true; font.letterSpacing: 2; font.pixelSize: 11 }
                        Text { font.family: root.menuFont; text: "Image  " + (root.lastImageMs >= 0 ? Math.round(root.lastImageMs) + " ms" : "—"); color: "#3d2730" }
                        Text { font.family: root.menuFont; text: "Video  " + (root.lastVideoMs >= 0 ? (root.lastVideoMs / 1000).toFixed(2) + " s" : "—"); color: "#3d2730" }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 8
                        Text { font.family: root.menuFont; text: "MEMORY"; color: "#7a173a"; font.bold: true; font.letterSpacing: 2; font.pixelSize: 11 }
                        Text { font.family: root.menuFont; text: "plasmashell  " + (root.perf.rss_plasma !== undefined ? Math.round(root.perf.rss_plasma) + " MB" : "—"); color: "#3d2730" }
                        Text { font.family: root.menuFont; text: "bridge  " + (root.perf.rss_bridge !== undefined ? Math.round(root.perf.rss_bridge) + " MB" : "—"); color: "#3d2730" }
                    }
                }
                Item { Layout.fillHeight: true }
                Text { font.family: root.menuFont; text: "HOST  CPU " + Math.round(Number(root.perf.cpu || 0)) + "% · GPU " + (root.perf.gpu !== undefined && Number(root.perf.gpu) >= 0 ? Math.round(Number(root.perf.gpu)) + "%" : "—") + " · RAM " + Math.round(Number(root.perf.ram || 0)) + "%"; color: "#b993a0"; font.pixelSize: 10; font.letterSpacing: 1 }
                Text { font.family: root.menuFont; text: "LIVE TELEMETRY · ACTIVE ONLY ON THIS TAB"; color: "#b993a0"; font.pixelSize: 10; font.letterSpacing: 2 }
            }
        }
        Rectangle {
            id: footer
            anchors.left: parent.left; anchors.right: rail.left; anchors.bottom: parent.bottom
            height: 64; color: "#fffafb"
            Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: "#f2dce1" }
            RowLayout {
                anchors.fill: parent; anchors.margins: 16
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 5
                    Text { font.family: root.menuFont; text: root.busy ? root.busyText : (root.resultText || (dirty ? "Unsaved changes" : "All changes applied")); color: root.busy || dirty ? "#7a173a" : "#80656e"; Layout.fillWidth: true; elide: Text.ElideMiddle }
                    ProgressBar {
                        visible: root.busy; indeterminate: true; Layout.fillWidth: true; Layout.preferredHeight: 5
                        background: Rectangle { color: "#f2dce1"; radius: 2 }
                        contentItem: Item {
                            id: progressTrack
                            clip: true
                            Rectangle {
                                width: parent.width * 0.35; height: 5; color: "#7a173a"; radius: 2
                                SequentialAnimation on x {
                                    running: root.busy; loops: Animation.Infinite
                                    NumberAnimation { from: 0; to: progressTrack.width * 0.65; duration: 800 }
                                    NumberAnimation { from: progressTrack.width * 0.65; to: 0; duration: 800 }
                                }
                            }
                        }
                    }
                }
                AppButton { text: "Close"; onClicked: backend.close() }
                AppButton {
                    text: "Apply"
                    enabled: !root.busy
                    Layout.preferredWidth: 150
                    onClicked: save()
                    background: Rectangle {
                        id: applyBg
                        color: "#7a173a"; radius: 2; clip: true
                        Rectangle {
                            anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                            width: (applyBg.parent.hovered || applyBg.parent.pressed) ? applyBg.width : 0
                            color: "#a23a5c"
                            Behavior on width { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
                        }
                    }
                    contentItem: Text { text: parent.text; color: "white"; font.bold: true; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                }
            }
        }
        MouseArea { anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom; width: 6; z: 20; onPressed: backend.startMove() }
        MouseArea { anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; width: 6; z: 20; onPressed: backend.startMove() }
        MouseArea { anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; height: 6; z: 20; onPressed: backend.startMove() }
        MouseArea { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 6; z: 20; onPressed: backend.startMove() }
    }
    Timer {
        id: outlineToggleDelay
        interval: 50
        repeat: false
        onTriggered: root.finishOutline()
    }
    Timer {
        id: deskToggleDelay
        interval: 50
        repeat: false
        onTriggered: root.finishDeskClear()
    }
    SakuraColorPicker {
        id: colorPicker
        onColorAccepted: function(value) {
            if (target === "accent") {
                root.accentColor = value
                root.markDirty()
            } else if (target) {
                root.set(target, value)
            }
        }
    }
    FileDialog {
        id: imageDialog
        title: "Image"
        fileMode: FileDialog.OpenFile
        nameFilters: ["Images (*.png *.jpg *.jpeg *.webp)", "All files (*)"]
        onAccepted: { root.set("Image", choosePath(selectedFile)) }
    }
    FileDialog {
        id: videoDialog
        title: "Video"
        fileMode: FileDialog.OpenFile
        nameFilters: ["Video (*.mp4 *.mkv *.webm *.mov *.webp *.gif)", "All files (*)"]
        onAccepted: { root.setVideoSource(choosePath(selectedFile)) }
    }
    FileDialog {
        id: presetExportDialog
        title: "Export ASCII Wake Preset"
        fileMode: FileDialog.SaveFile
        nameFilters: ["ASCII Wake Preset (*.json)", "All files (*)"]
        onAccepted: {
            var dest = choosePath(selectedFile)
            var name = String(presetNameField.text || "").trim() || root.selectedPresetName()
            var ok = backend.exportPreset(name, JSON.stringify(settings), dest)
            root.presetStatus = backend.presetMessage()
            root.showResult(root.presetStatus || (ok ? "Preset exported" : "Export failed"))
        }
    }
    FileDialog {
        id: presetImportDialog
        title: "Import ASCII Wake Preset"
        fileMode: FileDialog.OpenFile
        nameFilters: ["ASCII Wake Preset (*.json)", "All files (*)"]
        onAccepted: {
            var raw = backend.importPreset(choosePath(selectedFile))
            root.presetStatus = backend.presetMessage()
            if (!raw) {
                root.showResult(root.presetStatus || "Import failed")
                return
            }
            try {
                var imported = JSON.parse(raw)
                root.refreshPresets(imported.name)
                root.applyPresetSettings(imported.settings)
            } catch (e) {
                root.presetStatus = "Invalid preset file"
                root.showResult(root.presetStatus)
            }
        }
    }
    function convertVideo() {
        var source = String(settings.VideoLineSource || settings.VideoLoop || "")
        if (!source || videoSocket.status !== WebSocket.Open) { videoStatus = "Bridge or source is not ready"; return }
        var rows = Number(settings.Rows)
        var key = videoConversionKey(source)
        videoStatus = "Converting…"
        root.busy = true; root.busyHadEvent = false; root.busyText = "Preparing video · " + baseName(source)
        busyFallback.restart()
        videoSocket.sendTextMessage(JSON.stringify({videoConvert: source, cols: Number(settings.Columns), rows: rows, fps: 15, duration: 10, style: Number(settings.Style), edgeThreshold: Number(settings.EdgeThreshold), edgeColors: Number(settings.EdgeColors), videoLineKey: key, lineArtEffect: Number(settings.LineArtEffect), sobelStrength: Number(settings.SobelStrength), sobelThreshold: Number(settings.SobelThreshold), lineArtGlyphs: usesLineArtGlyphs(), lineArtGlyphSet: usesLineArtGlyphs() ? Number(settings.LineArtGlyphSet) : 0, lineBackground: normalizeAccent(settings.LineBackground) || "#ffffff", lineEdge: normalizeAccent(settings.LineEdge) || "#000000"}))
    }
    WebSocket {
        id: videoSocket
        url: "ws://127.0.0.1:8765"
        active: !backend.testMode
        onStatusChanged: function(status) { if (status === WebSocket.Open) root.syncPerfWatch() }
        onTextMessageReceived: function(message) { root.handleBridgeText(message) }
    }
    Connections {
        target: backend
        function onSaved() { root.dirty = false }
        function onStatusChanged(message) { if (message && message !== "Applied") root.videoStatus = message }
        function onFontChanged(family) { root.menuFont = family }
        function onUpdateAvailableChanged() {
            if (backend.updateAvailable)
                updatePopup.open()
            else
                updatePopup.close()
        }
        function onUpdatePromptRequested() {
            if (backend.updateAvailable)
                updatePopup.open()
        }
    }
    Timer {
        id: updateCheckTimer
        interval: 500
        repeat: false
        running: !backend.testMode
        onTriggered: backend.checkUpdates()
    }
    Timer {
        id: busyFallback
        interval: 2500
        repeat: false
        onTriggered: {
            if (root.converting) {
                conversionFallback.restart()
                return
            }
            root.busy = false
            root.showResult(root.busyHadEvent ? "Work continues in the background" : "No changes")
        }
    }
    Timer {
        id: conversionFallback
        // Image/video conversion can take well over 2.5 s. Keep the progress
        // bar up until converted/videoConverted or a
        // generous timeout; normal config-only saves still use busyFallback.
        interval: 300000
        repeat: false
        onTriggered: {
            if (!root.converting)
                return
            root.converting = false
            root.busy = false
            root.showResult("Conversion continues in the background")
        }
    }
    Timer {
        id: resultTimer
        interval: 2500
        repeat: false
        onTriggered: root.resultText = ""
    }
    Timer {
        id: perfTimer
        interval: 1000
        repeat: true
        running: root.tab === 1
        onTriggered: root.perf = backend.perf()
    }
    Timer {
        running: backend.testShot.length > 0
        interval: 1600
        onTriggered: root.capture(backend.testShot)
    }
    Popup {
        id: updatePopup
        modal: true
        focus: true
        width: 470
        height: 255
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        closePolicy: backend.updateRunning ? Popup.NoAutoClose : Popup.CloseOnEscape
        background: Rectangle {
            color: "#fbe7ea"
            border.color: "#e2b8c2"
            border.width: 2
            radius: 3
        }
        contentItem: ColumnLayout {
            anchors.fill: parent
            anchors.margins: 24
            spacing: 12
            Text {
                text: backend.updateRunning ? "Updating…" : (backend.updateCanApply ? "Update available" : "Update status")
                color: "#7a173a"
                font.family: root.menuFont
                font.pixelSize: 22
                font.bold: true
            }
            Text {
                text: backend.updateSummary
                color: "#3d2730"
                font.family: root.menuFont
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 5
                visible: backend.updateRunning || backend.updateProgress > 0
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: backend.updateStage
                        color: "#6b4a56"
                        font.family: root.menuFont
                        font.pixelSize: 12
                        Layout.fillWidth: true
                    }
                    Text {
                        text: Math.round(Math.max(0, Math.min(1, backend.updateProgress)) * 100) + "%"
                        color: "#7a173a"
                        font.family: root.menuFont
                        font.pixelSize: 12
                        font.bold: true
                    }
                }
                Rectangle {
                    id: updateProgressTrack
                    Layout.fillWidth: true
                    height: 10
                    radius: 5
                    color: "#efd3da"
                    border.color: "#d9adb8"
                    border.width: 1
                    clip: true
                    Rectangle {
                        height: parent.height
                        width: Math.round(parent.width * Math.max(0, Math.min(1, backend.updateProgress)))
                        radius: 5
                        color: "#7a173a"
                        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                AppButton { text: backend.updateCanApply ? "Later" : "Close"; enabled: !backend.updateRunning; onClicked: if (!backend.updateRunning) updatePopup.close() }
                AppButton {
                    id: fixPlasmaRetryButton
                    objectName: "FixPlasmaRetryButton"
                    text: "Fix Plasma & Retry"
                    selected: true
                    visible: backend.updateNeedsPlasmaFix
                    enabled: !backend.updateRunning && backend.updateNeedsPlasmaFix
                    onClicked: backend.fixPlasmaAndRetryUpdate()
                }
                AppButton {
                    id: updateNowButton
                    text: "Update now"
                    selected: true
                    visible: backend.updateCanApply && !backend.updateNeedsPlasmaFix
                    enabled: !backend.updateRunning && backend.updateCanApply && !backend.updateNeedsPlasmaFix
                    onClicked: {
                        if (!backend.applyUpdate()) {
                            root.showResult("ASCII Wake updater not found")
                            updatePopup.close()
                        }
                    }
                }
            }
        }
    }
}
