import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtWebSockets
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    id: root

    property alias cfg_Image: imageField.text
    property alias cfg_VideoLoop: videoLoopField.text
    property alias cfg_VideoEnabled: videoEnabledBox.checked
    property alias cfg_ClickBurst: clickBurstBox.checked
    property bool cfg_Glow: false
    property bool cfg_BlackAndWhite: false
    property alias cfg_Columns: colsSpin.value
    property alias cfg_Radius: radiusSpin.value
    property alias cfg_PollMs: pollSpin.value
    // Plain properties, bound one way into the combo and written back on
    // activation. An alias plus an onCompleted assignment raced with the
    // config load and could write index 0 back, which reset Mouse to Repel.
    property int cfg_Smooth: 1
    property int cfg_Fit: 1
    property int cfg_Mouse: 4
    property real cfg_FluidStrength: 1.8
    property real cfg_WaveStrength: 1.0
    property real cfg_ScrambleSpeed: 1.85
    property real cfg_GlitchStrength: 2.0
    property bool cfg_MusicReactive: true
    property bool musicAdvancedOpen: false
    property bool cfg_MusicPauseUnderWindows: true
    property bool cfg_MusicCapture: false
    property bool cfg_MusicBlast: true
    property real cfg_MusicBlastThreshold: 0.61
    property real cfg_MusicBlastFlameGradient: 0.6
    property real cfg_MusicBlastBase: 0.12
    property bool cfg_MusicSmooth: true
    property string cfg_MusicBlastFlameColor1: "#ff2e05"
    property string cfg_MusicBlastFlameColor2: "#ffa82e"
    property string cfg_MusicBlastFlameColor3: "#fff2c7"
    property int cfg_MusicOrigin: 6
    property int cfg_MusicMode: 4
    property int cfg_MusicColor: 3
    property real cfg_MusicGradient: 2.0
    // Legacy keys remain readable so an old config can be migrated before the
    // first Plasma-config Apply overwrites the new sliders with 1.0 defaults.
    property real cfg_MusicSensitivity: 1.0
    property real cfg_MusicStrength: 1.0
    property real cfg_MusicColorSensitivity: 1.2
    property real cfg_MusicVibrationSensitivity: 1.0
    property real cfg_MusicColorStrength: 1.5
    property real cfg_MusicVibrationStrength: 2.0
    property real cfg_MusicSmoothness: 0.15
    property real cfg_MusicDynamics: 0.5
    property real cfg_MusicBassBoost: 2.2
    property bool cfg_MusicSplitMigrated: false
    property bool showMusicControlsInfo: false
    property real cfg_MusicVibrateSpeed: 1.0
    property real cfg_MusicRepelSway: 1.0
    property real cfg_MusicRepelFalloff: 1.0
    property real cfg_MusicRippleSpeed: 1.0
    property real cfg_MusicRippleSpacing: 1.0
    property real cfg_MusicSwirlSpeed: 1.5
    property real cfg_MusicSwirlRadial: 0.55
    property real cfg_MusicShakeSpeed: 1.0
    property real cfg_MusicShakeBeat: 1.0
    property real cfg_MusicWaveSpeed: 1.0
    property real cfg_MusicWaveSpacing: 1.0
    property real cfg_MusicMosaicSize: 8.0
    property string cfg_MusicColor1: "#ff3939"
    property string cfg_MusicColor2: "#0098ff"
    property string cfg_MusicColor3: "#ff4086"
    property string cfg_MusicColor4: "#a433ff"

    function applyMusicPreset(name) {
        cfg_MusicColor = 3; cfg_MusicMode = 4; cfg_MusicOrigin = 6; cfg_MusicGradient = 2.0
        cfg_MusicColorSensitivity = 1.2; cfg_MusicVibrationSensitivity = 1.0
        cfg_MusicColorStrength = 1.5; cfg_MusicVibrationStrength = 2.0
        cfg_MusicSmoothness = 0.15; cfg_MusicDynamics = 0.5; cfg_MusicBassBoost = 2.2
        cfg_MusicVibrateSpeed = 1.0; cfg_MusicRepelSway = 1.0; cfg_MusicRepelFalloff = 1.0
        cfg_MusicRippleSpeed = 1.0; cfg_MusicRippleSpacing = 1.0
        cfg_MusicSwirlSpeed = 1.5; cfg_MusicSwirlRadial = 0.55
        cfg_MusicShakeSpeed = 1.0; cfg_MusicShakeBeat = 1.0
        cfg_MusicWaveSpeed = 1.0; cfg_MusicWaveSpacing = 1.0; cfg_MusicMosaicSize = 8.0
        if (name === "Bass Focus") {
            cfg_MusicColorSensitivity = 1.1; cfg_MusicColorStrength = 1.3
            cfg_MusicVibrationStrength = 1.8; cfg_MusicSmoothness = 0.12
            cfg_MusicDynamics = 0.35; cfg_MusicBassBoost = 2.1
        } else if (name === "EDM Pulse") {
            cfg_MusicColor = 6; cfg_MusicMode = 2
            cfg_MusicColorSensitivity = 1.15; cfg_MusicColorStrength = 1.6
            cfg_MusicVibrationStrength = 1.8; cfg_MusicSmoothness = 0.08
            cfg_MusicDynamics = 0.3; cfg_MusicBassBoost = 1.5
            cfg_MusicRippleSpeed = 1.2
        } else if (name === "Ambient") {
            cfg_MusicColor = 5; cfg_MusicMode = 3; cfg_MusicGradient = 1.7
            cfg_MusicColorSensitivity = 1.0; cfg_MusicVibrationSensitivity = 0.8
            cfg_MusicColorStrength = 1.0; cfg_MusicVibrationStrength = 1.0
            cfg_MusicSmoothness = 0.45; cfg_MusicDynamics = 0.25
            cfg_MusicBassBoost = 1.0; cfg_MusicSwirlSpeed = 1.2; cfg_MusicSwirlRadial = 0.6
        } else if (name === "Mosaic Labyrinth") {
            cfg_MusicMode = 6; cfg_MusicColorStrength = 1.4
            cfg_MusicVibrationStrength = 1.7; cfg_MusicSmoothness = 0.2
            cfg_MusicDynamics = 0.4; cfg_MusicBassBoost = 1.6; cfg_MusicMosaicSize = 4
        }
        cfg_MusicSplitMigrated = true
    }

    Component.onCompleted: {
        if (!cfg_MusicSplitMigrated) {
            var legacySensitivity = cfg_MusicSensitivity
            var legacyStrength = cfg_MusicStrength
            // New defaults differ from 1.0; only an explicitly non-1 legacy
            // value proves this is a pre-split config.
            if (Math.abs(legacySensitivity - 1.0) > 0.0001) {
                cfg_MusicColorSensitivity = legacySensitivity
                cfg_MusicVibrationSensitivity = legacySensitivity
            }
            if (Math.abs(legacyStrength - 1.0) > 0.0001) {
                cfg_MusicColorStrength = legacyStrength
                cfg_MusicVibrationStrength = legacyStrength
            }
            cfg_MusicSplitMigrated = true
        }
    }
    property int cfg_Conversion: 0
    property int cfg_Style: 2
    property int cfg_GlyphSet: 1
    property bool cfg_RandomGlyphs: true
    property string cfg_LineBackground: "#ffffff"
    property string cfg_LineEdge: "#000000"
    property int cfg_LineArtEffect: 1
    property bool cfg_LineArtGlyphs: true
    property int cfg_LineArtGlyphSet: 0
    property real cfg_SobelStrength: 1.77
    property real cfg_SobelThreshold: 0.28
    property string cfg_VideoGlyphIndex: ""
    property string cfg_VideoLineKey: ""
    property string cfg_VideoLineSource: ""
    property alias cfg_EdgeThreshold: edgeThresholdSpin.value
    property alias cfg_EdgeColors: edgeColorsSpin.value
    property alias cfg_Rows: rowsSpin.value
    property alias cfg_PartialRects: partialRectsSpin.value
    property alias cfg_PartialReal: partialRealSpin.value
    property int cfg_PartialNonce: 25
    property int cfg_PartialStyle: 1
    property alias cfg_Contrast: contrastSpin.value
    property alias cfg_Hue: hueSpin.value
    property alias cfg_Saturation: saturationSpin.value
    property alias cfg_Brightness: brightnessSpin.value
    property int cfg_EffectHue: -1
    property int cfg_BatteryRate: 100
    property alias cfg_AspectScale: aspectScaleSpin.value
    property alias cfg_ImageTint: imageTintBox.checked
    property alias cfg_ImageTintHue: imageTintHueSlider.value
    property string seenImage: ""
    property bool acceptImageChange: false

    Button {
        Layout.fillWidth: true
        text: "Open ASCII Wake Settings"
        highlighted: true
        onClicked: videoSocket.sendTextMessage(JSON.stringify({openSettings: true}))
    }

    CheckBox {
        id: clickBurstBox
        text: "Click shockwave"
        Kirigami.FormData.label: "Click:"
        visible: root.cfg_Mouse !== 8
    }

    CheckBox {
        id: videoEnabledBox
        Kirigami.FormData.label: "Source:"
        text: "Use video colour loop"
    }

    CheckBox {
        id: blackAndWhiteBox
        Kirigami.FormData.label: "Colours:"
        text: "Black and white (weighted RGB)"
        checked: root.cfg_BlackAndWhite
        onClicked: root.cfg_BlackAndWhite = checked
        visible: root.cfg_Style !== 3
    }

    TextField {
        id: videoLoopField
        Kirigami.FormData.label: "Video loop:"
        placeholderText: "/path/to/loop.webp"
        enabled: videoEnabledBox.checked
    }

    Button {
        text: "Choose video loop…"
        enabled: videoEnabledBox.checked
        onClicked: videoLoopPicker.open()
    }

    FileDialog {
        id: videoLoopPicker
        title: "Video or colour loop"
        fileMode: FileDialog.OpenFile
        options: FileDialog.ReadOnly
        nameFilters: ["Video/WebP (*.webp *.mp4 *.mkv *.webm *.mov *.gif)", "All files (*)"]
        onAccepted: {
            var f = selectedFiles.length > 0 ? selectedFiles[0].toString() : selectedFile.toString()
            var path = decodeURIComponent(f.replace(/^file:\/\//, ""))
            if (videoSocket.status === WebSocket.Open) {
                videoStatus.text = "Converting video…"
                var detail = colsSpin.value
                videoSocket.sendTextMessage(JSON.stringify({
                    videoConvert: path, cols: detail, rows: rowsSpin.value, fps: 15, duration: 10,
                    style: root.cfg_Style, edgeThreshold: edgeThresholdSpin.value,
                    edgeColors: edgeColorsSpin.value,
                    lineArtEffect: root.cfg_LineArtEffect,
                    lineArtGlyphs: root.cfg_LineArtGlyphs,
                    lineArtGlyphSet: root.cfg_LineArtGlyphs ? root.cfg_LineArtGlyphSet : 0,
                    lineBackground: root.cfg_LineBackground,
                    lineEdge: root.cfg_LineEdge,
                    sobelStrength: root.cfg_SobelStrength,
                    sobelThreshold: root.cfg_SobelThreshold,
                    videoLineKey: path + "|" + detail + "|" + (rowsSpin.value > 0 ? "rows:" + rowsSpin.value : "auto") + "|" + root.cfg_Style
                                   + "|" + edgeThresholdSpin.value + "|" + edgeColorsSpin.value
                                   + (root.cfg_Style === 3 && root.cfg_LineArtEffect === 1
                                      ? "|sobel:" + root.cfg_SobelStrength + ":" + root.cfg_SobelThreshold
                                      : root.cfg_Style === 3 && root.cfg_LineArtEffect === 2
                                      ? "|scharr:" + root.cfg_SobelStrength + ":" + root.cfg_SobelThreshold : "")
                                   + (root.cfg_Style === 3 && !root.cfg_LineArtGlyphs
                                      ? "|direct:" + root.cfg_LineBackground + ":" + root.cfg_LineEdge : "")
                                   + (root.cfg_Style === 3 && root.cfg_LineArtGlyphs && root.cfg_LineArtGlyphSet > 0
                                      ? "|line-glyphs:" + root.cfg_LineArtGlyphSet : "")
                                   + "|av4"
                }))
            } else {
                videoStatus.text = "Bridge is not running."
            }
        }
    }

    Label {
        id: videoStatus
        visible: text !== ""
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }

    WebSocket {
        id: videoSocket
        url: "ws://127.0.0.1:8765"
        active: true
        onTextMessageReceived: (message) => {
            try {
                var p = JSON.parse(message)
                if (p.videoReady) {
                    videoLoopField.text = p.source || videoLoopField.text
                    root.cfg_VideoGlyphIndex = p.videoGlyphIndex || ""
                    root.cfg_VideoLineKey = p.videoLineKey || ""
                    root.cfg_VideoLineSource = p.source || ""
                    videoEnabledBox.checked = true
                    videoStatus.text = "Video converted."
                } else if (p.videoConverted === false) {
                    videoStatus.text = "Conversion failed: " + (p.message || "")
                }
            } catch (e) {
            }
        }
    }
    TextField {
        id: imageField
        Kirigami.FormData.label: "Image:"
        placeholderText: "/path/to/image.jpg"
        onTextChanged: {
            if (!root.acceptImageChange || text === root.seenImage)
                return
            root.seenImage = text
            hueSpin.value = 0
        }
    }

    Button {
        text: "Choose…"
        onClicked: root.openPicker()
    }
    Timer {
        interval: 0
        running: true
        repeat: false
        onTriggered: {
            root.seenImage = imageField.text
            root.acceptImageChange = true
        }
    }

    SpinBox {
        id: colsSpin
        Kirigami.FormData.label: "Detail (Rows Auto):"
        enabled: rowsSpin.value === 0
        from: 24
        to: 300
        stepSize: 4
    }

    SpinBox {
        id: rowsSpin
        Kirigami.FormData.label: "Rows:"
        from: 0
        to: 300
        stepSize: 4
        textFromValue: function(value) { return value === 0 ? "Auto" : value }
    }

    SpinBox {
        id: radiusSpin
        Kirigami.FormData.label: "Effect size:"
        visible: root.cfg_Mouse !== 7 && root.cfg_Mouse !== 8
        from: 8
        to: 32
        stepSize: 1
    }

    SpinBox {
        id: pollSpin
        Kirigami.FormData.label: "Sample rate (ms):"
        from: 16
        to: 33
        stepSize: 1
    }
    ComboBox {
        id: smoothBox
        currentIndex: root.cfg_Smooth
        onActivated: root.cfg_Smooth = currentIndex
        Kirigami.FormData.label: "Smoothness:"
        model: ["Fewer glyphs", "Thinner stroke"]
        visible: root.cfg_Mouse !== 7 && root.cfg_Mouse !== 8
    }
    ComboBox {
        id: fitBox
        currentIndex: root.cfg_Fit
        onActivated: root.cfg_Fit = currentIndex
        Kirigami.FormData.label: "Fit:"
        model: ["Keep aspect", "Stretched"]
    }
    SpinBox {
        id: aspectScaleSpin
        Kirigami.FormData.label: "Downscale:"
        visible: root.cfg_Fit === 0
        from: 20
        to: 100
        stepSize: 5
        value: 95
        textFromValue: function(value) { return value + "%" }
    }
    ComboBox {
        id: conversionBox
        enabled: root.cfg_Style !== 3
        currentIndex: root.cfg_Conversion
        onActivated: root.cfg_Conversion = currentIndex
        Kirigami.FormData.label: "Conversion:"
        model: ["Full image", "Partial (photo + ASCII)"]
    }
    ComboBox {
        id: partialStyleBox
        visible: root.cfg_Conversion === 1 && root.cfg_Style !== 3
        currentIndex: root.cfg_PartialStyle
        onActivated: root.cfg_PartialStyle = currentIndex
        Kirigami.FormData.label: "Partial style:"
        model: ["Random mosaic", "Scattered", "Two face", "Top / bottom",
                "Diagonal split", "Spotlight", "Horizontal bands", "Vertical bands",
                "Checkerboard", "ASCII frame", "Contour ink", "Texture mosaic",
                "Heavy strokes", "Shadow cut", "Highlight cut", "Subject spotlight",
                "Directional hatch", "Chroma pop"]
    }
    ComboBox {
        id: styleBox
        Kirigami.FormData.label: "Style:"
        model: ["Shaded", "Edges only", "Edges + shading", "Line art"]
        // One-way, like the other combos. An alias plus a bare assignment
        // raced with the config load and could write 0 back. onCompleted
        // sets the index, then restores the binding so a late load still lands.
        currentIndex: root.cfg_Style
        Component.onCompleted: {
            currentIndex = root.cfg_Style
            currentIndex = Qt.binding(function() { return root.cfg_Style })
        }
        onActivated: root.cfg_Style = currentIndex
    }
    ComboBox {
        id: glyphSetBox
        Kirigami.FormData.label: "Glyph set:"
        model: ["ASCII ramp", "Kanji", "Katakana", "Hiragana", "Blocks"]
        currentIndex: root.cfg_GlyphSet
        onActivated: root.cfg_GlyphSet = currentIndex
        enabled: root.cfg_Style !== 1 && root.cfg_Style !== 3
        visible: root.cfg_Style !== 1 && root.cfg_Style !== 3
    }
    CheckBox {
        id: randomGlyphsBox
        Kirigami.FormData.label: "Glyph variation:"
        text: "Random glyphs"
        checked: root.cfg_RandomGlyphs
        onClicked: root.cfg_RandomGlyphs = checked
        enabled: root.cfg_Style !== 1 && root.cfg_Style !== 3
        visible: root.cfg_Style !== 1 && root.cfg_Style !== 3
    }
    Label {
        visible: randomGlyphsBox.checked && root.cfg_Style !== 1 && root.cfg_Style !== 3
        text: "Different characters within matching brightness bands; stable for the same image and settings. Also applies to video. New random layout does not reroll glyphs."
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }
    CheckBox {
        id: colorGlowBox
        text: "Color glow"
        checked: root.cfg_Glow
        onClicked: root.cfg_Glow = checked
    }
    function validColor(text, fallback) {
        return /^#[0-9a-fA-F]{6}$/.test(text) ? text.toLowerCase() : fallback
    }
    TextField {
        id: lineBackgroundField
        Kirigami.FormData.label: "Background color:"
        visible: root.cfg_Style === 3
        text: root.cfg_LineBackground
        onEditingFinished: {
            root.cfg_LineBackground = root.validColor(text, "#ffffff")
            text = root.cfg_LineBackground
        }
    }
    Button {
        visible: root.cfg_Style === 3
        text: "Choose background…"
        onClicked: lineBackgroundDialog.open()
    }
    ColorDialog {
        id: lineBackgroundDialog
        selectedColor: root.cfg_LineBackground
        onAccepted: root.cfg_LineBackground = selectedColor.toString().toLowerCase()
    }
    TextField {
        id: lineEdgeField
        Kirigami.FormData.label: "Edge color:"
        visible: root.cfg_Style === 3
        text: root.cfg_LineEdge
        onEditingFinished: {
            root.cfg_LineEdge = root.validColor(text, "#000000")
            text = root.cfg_LineEdge
        }
    }
    Button {
        visible: root.cfg_Style === 3
        text: "Choose edges…"
        onClicked: lineEdgeDialog.open()
    }
    ColorDialog {
        id: lineEdgeDialog
        selectedColor: root.cfg_LineEdge
        onAccepted: root.cfg_LineEdge = selectedColor.toString().toLowerCase()
    }
    ComboBox {
        id: lineArtEffectBox
        Kirigami.FormData.label: "Line effect:"
        visible: root.cfg_Style === 3
        model: ["Contour (DoG)", "Sobel Lines (recommended)", "Scharr Color (Di Zenzo)"]
        currentIndex: root.cfg_LineArtEffect
        onActivated: root.cfg_LineArtEffect = currentIndex
    }
    CheckBox {
        id: lineArtGlyphsBox
        Kirigami.FormData.label: "Line rendering:"
        visible: root.cfg_Style === 3
        text: "Use glyphs (off draws the direct line mask)"
        checked: root.cfg_LineArtGlyphs
        onClicked: root.cfg_LineArtGlyphs = checked
    }
    ComboBox {
        id: lineArtGlyphSetBox
        Kirigami.FormData.label: "Line-art glyphs:"
        visible: root.cfg_Style === 3 && root.cfg_LineArtGlyphs
        model: ["Box drawing", "ASCII", "Kanji", "Katakana", "Hiragana", "Blocks"]
        currentIndex: root.cfg_LineArtGlyphSet
        onActivated: root.cfg_LineArtGlyphSet = currentIndex
    }
    Slider {
        id: sobelStrengthSlider
        Kirigami.FormData.label: root.cfg_LineArtEffect === 2 ? "Line strength:" : "Sobel strength:"
        visible: root.cfg_Style === 3 && root.cfg_LineArtEffect > 0
        from: 0; to: 4; stepSize: 0.01
        value: root.cfg_SobelStrength
        onMoved: root.cfg_SobelStrength = value
    }
    Label {
        visible: sobelStrengthSlider.visible
        text: Number(sobelStrengthSlider.value).toFixed(2)
    }
    Slider {
        id: sobelThresholdSlider
        Kirigami.FormData.label: root.cfg_LineArtEffect === 2 ? "Line threshold:" : "Sobel threshold:"
        visible: root.cfg_Style === 3 && root.cfg_LineArtEffect > 0
        from: 0; to: 1; stepSize: 0.01
        value: root.cfg_SobelThreshold
        onMoved: root.cfg_SobelThreshold = value
    }
    Label {
        visible: sobelThresholdSlider.visible
        text: Number(sobelThresholdSlider.value).toFixed(2)
    }
    SpinBox {
        id: edgeThresholdSpin
        Kirigami.FormData.label: root.cfg_Style === 3 ? "Contour threshold:" : "Edge threshold:"
        visible: root.cfg_Style === 1 || root.cfg_Style === 2
                 || (root.cfg_Style === 3 && root.cfg_LineArtEffect === 0)
        from: 1
        to: 12
        stepSize: 1
        value: 3
        enabled: root.cfg_Style > 0 && !(root.cfg_Style === 3 && root.cfg_LineArtEffect > 0)
    }
    SpinBox {
        id: edgeColorsSpin
        Kirigami.FormData.label: "Edge colours:"
        visible: root.cfg_Style === 1 || root.cfg_Style === 2
        from: 2
        to: 8
        stepSize: 1
        value: 8
        enabled: root.cfg_Style > 0 && root.cfg_Style !== 3
    }
    SpinBox {
        id: partialRectsSpin
        Kirigami.FormData.label: "Partial rectangles:"
        visible: root.cfg_Conversion === 1 && root.cfg_Style !== 3
        enabled: [0, 1, 6, 7, 8].indexOf(root.cfg_PartialStyle) >= 0
                 || (root.cfg_PartialStyle >= 10 && root.cfg_PartialStyle <= 17)
        from: 4
        to: 60
        stepSize: 1
    }
    SpinBox {
        id: partialRealSpin
        Kirigami.FormData.label: "Real photo share:"
        visible: root.cfg_Conversion === 1 && root.cfg_Style !== 3
        enabled: [0, 1, 6, 7].indexOf(root.cfg_PartialStyle) >= 0
                 || (root.cfg_PartialStyle >= 10 && root.cfg_PartialStyle <= 17)
        from: 0
        to: 100
        stepSize: 5
        textFromValue: function(value) { return value + "%" }
    }
    Label {
        visible: root.cfg_Conversion === 1 && root.cfg_PartialStyle >= 10 && root.cfg_Style !== 3
        text: "Image styles keep the photo dominant: 100% adds no ASCII; lower values increase accents up to a style-specific 15–35% cap."
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }
    Button {
        text: "New random layout"
        visible: root.cfg_Conversion === 1 && root.cfg_Style !== 3
        enabled: root.cfg_PartialStyle === 0 || root.cfg_PartialStyle === 1
        onClicked: root.cfg_PartialNonce = root.cfg_PartialNonce + 1
    }
    function batteryIndex(value) {
        return value >= 100 ? 0 : value >= 75 ? 1 : value >= 50 ? 2 : 3
    }
    ComboBox {
        id: batteryBox
        Kirigami.FormData.label: "On battery:"
        model: ["Full speed", "3/4 speed", "Half speed", "Paused"]
        currentIndex: root.batteryIndex(root.cfg_BatteryRate)
        onActivated: root.cfg_BatteryRate = [100, 75, 50, 0][currentIndex]
    }
    ComboBox {
        id: mouseBox
        currentIndex: root.cfg_Mouse
        onActivated: root.cfg_Mouse = currentIndex
        Kirigami.FormData.label: "Mouse:"
        model: ["Repel", "Attract", "Ripple", "Swirl", "Glitch", "Shock", "Scramble", "Wave", "Fluid"]
    }
    Slider {
        id: fluidStrengthSlider
        Kirigami.FormData.label: "Fluid strength:"
        visible: root.cfg_Mouse === 8
        from: 0.5
        to: 2.5
        stepSize: 0.05
        value: root.cfg_FluidStrength
        onMoved: root.cfg_FluidStrength = value
    }
    Label {
        visible: fluidStrengthSlider.visible
        text: Number(fluidStrengthSlider.value).toFixed(2)
    }
    CheckBox {
        id: musicReactiveBox
        Kirigami.FormData.label: "Music:"
        text: "Music reactive (system output)"
        checked: root.cfg_MusicReactive
        onClicked: root.cfg_MusicReactive = checked
    }
    CheckBox {
        id: musicPauseUnderWindowsBox
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen
        text: "Pause music visualization under covering windows"
        checked: root.cfg_MusicPauseUnderWindows
        onClicked: root.cfg_MusicPauseUnderWindows = checked
    }
    CheckBox {
        id: musicCaptureBox
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen
        text: "Native low-latency audio capture (Cava fallback)"
        checked: root.cfg_MusicCapture
        onClicked: root.cfg_MusicCapture = checked
    }
    CheckBox {
        id: musicBlastBox
        visible: root.cfg_MusicReactive
        text: "Flames / Loudness blast at figure edges"
        checked: root.cfg_MusicBlast
        onClicked: root.cfg_MusicBlast = checked
    }
    Slider {
        id: musicBlastThresholdSlider
        Kirigami.FormData.label: "Difference to base tone strength:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicBlast
        from: 0.1
        to: 0.99
        stepSize: 0.01
        value: root.cfg_MusicBlastThreshold
        onMoved: root.cfg_MusicBlastThreshold = value
    }
    Slider {
        id: musicBlastFlameGradientSlider
        Kirigami.FormData.label: "Flame gradient (reach):"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicBlast
        from: 0.0
        to: 1.0
        stepSize: 0.01
        value: root.cfg_MusicBlastFlameGradient
        onMoved: root.cfg_MusicBlastFlameGradient = value
    }
    Label {
        visible: musicBlastFlameGradientSlider.visible
        text: Number(musicBlastFlameGradientSlider.value).toFixed(2)
    }
    Slider {
        id: musicBlastBaseSlider
        Kirigami.FormData.label: "Base tone strength:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicBlast
        from: 0.0
        to: 0.5
        stepSize: 0.01
        value: root.cfg_MusicBlastBase
        onMoved: root.cfg_MusicBlastBase = value
    }
    Label {
        visible: musicBlastBaseSlider.visible
        text: Number(musicBlastBaseSlider.value).toFixed(2)
    }
    RowLayout {
        Kirigami.FormData.label: "Flame colors:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicBlast
        spacing: 6
        RowLayout {
            spacing: 2
            TextField {
                id: musicBlastFlameColor1Field
                Layout.preferredWidth: 78
                text: root.cfg_MusicBlastFlameColor1
                onEditingFinished: {
                    root.cfg_MusicBlastFlameColor1 = root.validColor(text, "#ff2e05")
                    text = root.cfg_MusicBlastFlameColor1
                }
            }
            Button {
                text: "…"
                implicitWidth: 30
                onClicked: musicBlastFlameColor1Dialog.open()
                ToolTip.text: "Choose flame ember color"
            }
            ColorDialog {
                id: musicBlastFlameColor1Dialog
                selectedColor: root.cfg_MusicBlastFlameColor1
                onAccepted: root.cfg_MusicBlastFlameColor1 = selectedColor.toString().toLowerCase()
            }
        }
        RowLayout {
            spacing: 2
            TextField {
                id: musicBlastFlameColor2Field
                Layout.preferredWidth: 78
                text: root.cfg_MusicBlastFlameColor2
                onEditingFinished: {
                    root.cfg_MusicBlastFlameColor2 = root.validColor(text, "#ffa82e")
                    text = root.cfg_MusicBlastFlameColor2
                }
            }
            Button {
                text: "…"
                implicitWidth: 30
                onClicked: musicBlastFlameColor2Dialog.open()
                ToolTip.text: "Choose flame hot color"
            }
            ColorDialog {
                id: musicBlastFlameColor2Dialog
                selectedColor: root.cfg_MusicBlastFlameColor2
                onAccepted: root.cfg_MusicBlastFlameColor2 = selectedColor.toString().toLowerCase()
            }
        }
        RowLayout {
            spacing: 2
            TextField {
                id: musicBlastFlameColor3Field
                Layout.preferredWidth: 78
                text: root.cfg_MusicBlastFlameColor3
                onEditingFinished: {
                    root.cfg_MusicBlastFlameColor3 = root.validColor(text, "#fff2c7")
                    text = root.cfg_MusicBlastFlameColor3
                }
            }
            Button {
                text: "…"
                implicitWidth: 30
                onClicked: musicBlastFlameColor3Dialog.open()
                ToolTip.text: "Choose flame core color"
            }
            ColorDialog {
                id: musicBlastFlameColor3Dialog
                selectedColor: root.cfg_MusicBlastFlameColor3
                onAccepted: root.cfg_MusicBlastFlameColor3 = selectedColor.toString().toLowerCase()
            }
        }
    }
    Label {
        visible: musicBlastThresholdSlider.visible
        text: Number(musicBlastThresholdSlider.value).toFixed(2)
    }
    ComboBox {
        id: musicPresetBox
        Kirigami.FormData.label: "Music preset:"
        visible: root.cfg_MusicReactive
        model: ["Music preset", "Balanced", "Bass Focus", "EDM Pulse", "Ambient", "Mosaic Labyrinth"]
        currentIndex: 0
        onActivated: if (currentIndex > 0) root.applyMusicPreset(model[currentIndex])
    }
    ComboBox {
        id: musicOriginBox
        Kirigami.FormData.label: "Beat origin:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen
        model: ["Canvas line", "Top", "Bottom", "Left", "Right", "Diagonal", "Center"]
        currentIndex: root.cfg_MusicOrigin
        onActivated: root.cfg_MusicOrigin = currentIndex
    }
    ComboBox {
        id: musicModeBox
        Kirigami.FormData.label: "Music effect:"
        visible: root.cfg_MusicReactive
        model: ["Vibrate", "Repel", "Ripple", "Swirl", "Shake", "Wave", "Mosaic", "Spectrum Bloom"]
        currentIndex: root.cfg_MusicMode
        onActivated: root.cfg_MusicMode = currentIndex
    }
    ComboBox {
        id: musicColorBox
        Kirigami.FormData.label: "Music colors:"
        visible: root.cfg_MusicReactive
        model: ["Off", "Cava gradient", "Rainbow", "Bands", "Dominant", "Aurora", "Pulse", "Voice Aura"]
        currentIndex: root.cfg_MusicColor
        onActivated: root.cfg_MusicColor = currentIndex
    }
    RowLayout {
        Kirigami.FormData.label: (root.cfg_MusicColor === 3 || root.cfg_MusicColor === 4) ? "Band colors:" : "Gradient colors:"
        visible: root.cfg_MusicReactive && (root.cfg_MusicColor === 1 || root.cfg_MusicColor >= 3)
        spacing: 6
        RowLayout {
            spacing: 2
            TextField {
                id: musicColor1Field
                Layout.preferredWidth: 78
                text: root.cfg_MusicColor1
                onEditingFinished: {
                    root.cfg_MusicColor1 = root.validColor(text, "#ff3939")
                    text = root.cfg_MusicColor1
                }
            }
            Button {
                text: "…"
                implicitWidth: 30
                onClicked: musicColor1Dialog.open()
                ToolTip.text: (root.cfg_MusicColor === 3 || root.cfg_MusicColor === 4) ? "Choose Low/Bass band color" : "Choose gradient color 1"
            }
            ColorDialog {
                id: musicColor1Dialog
                selectedColor: root.cfg_MusicColor1
                onAccepted: root.cfg_MusicColor1 = selectedColor.toString().toLowerCase()
            }
        }
        RowLayout {
            spacing: 2
            TextField {
                id: musicColor2Field
                Layout.preferredWidth: 78
                text: root.cfg_MusicColor2
                onEditingFinished: {
                    root.cfg_MusicColor2 = root.validColor(text, "#0098ff")
                    text = root.cfg_MusicColor2
                }
            }
            Button {
                text: "…"
                implicitWidth: 30
                onClicked: musicColor2Dialog.open()
                ToolTip.text: (root.cfg_MusicColor === 3 || root.cfg_MusicColor === 4) ? "Choose Mid band color" : "Choose gradient color 2"
            }
            ColorDialog {
                id: musicColor2Dialog
                selectedColor: root.cfg_MusicColor2
                onAccepted: root.cfg_MusicColor2 = selectedColor.toString().toLowerCase()
            }
        }
        RowLayout {
            spacing: 2
            TextField {
                id: musicColor3Field
                Layout.preferredWidth: 78
                text: root.cfg_MusicColor3
                onEditingFinished: {
                    root.cfg_MusicColor3 = root.validColor(text, "#ff4086")
                    text = root.cfg_MusicColor3
                }
            }
            Button {
                text: "…"
                implicitWidth: 30
                onClicked: musicColor3Dialog.open()
                ToolTip.text: (root.cfg_MusicColor === 3 || root.cfg_MusicColor === 4) ? "Choose High band color" : "Choose gradient color 3"
            }
            ColorDialog {
                id: musicColor3Dialog
                selectedColor: root.cfg_MusicColor3
                onAccepted: root.cfg_MusicColor3 = selectedColor.toString().toLowerCase()
            }
        }
        RowLayout {
            spacing: 2
            TextField {
                id: musicColor4Field
                Layout.preferredWidth: 78
                text: root.cfg_MusicColor4
                onEditingFinished: {
                    root.cfg_MusicColor4 = root.validColor(text, "#a433ff")
                    text = root.cfg_MusicColor4
                }
            }
            Button {
                text: "…"
                implicitWidth: 30
                onClicked: musicColor4Dialog.open()
                ToolTip.text: (root.cfg_MusicColor === 3 || root.cfg_MusicColor === 4) ? "Choose Beat band color" : "Choose gradient color 4"
            }
            ColorDialog {
                id: musicColor4Dialog
                selectedColor: root.cfg_MusicColor4
                onAccepted: root.cfg_MusicColor4 = selectedColor.toString().toLowerCase()
            }
        }
    }
    ColumnLayout {
        id: gradientPreviewConfig
        property bool expanded: false
        visible: root.cfg_MusicReactive && (root.cfg_MusicColor === 1 || root.cfg_MusicColor >= 3)
        Layout.fillWidth: true
        spacing: 4
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Label { text: (root.cfg_MusicColor === 3 || root.cfg_MusicColor === 4) ? "Band preview" : "Gradient preview"; color: "#7a173a" }
            Item { Layout.fillWidth: true }
            Label { text: gradientPreviewConfig.expanded ? "▾" : "▸"; color: "#7a173a" }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: gradientPreviewConfig.expanded = !gradientPreviewConfig.expanded
            }
        }
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: gradientPreviewConfig.expanded ? 40 : 0
            Layout.minimumHeight: 0
            clip: true
            Behavior on Layout.preferredHeight { NumberAnimation { duration: 220; easing.type: Easing.InOutCubic } }
            Rectangle {
                width: parent.width
                height: 40
                radius: 2
                border.color: "#d8b8c2"
                y: gradientPreviewConfig.expanded ? 0 : -height
                opacity: gradientPreviewConfig.expanded ? 1 : 0
                Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.InOutCubic } }
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: root.cfg_MusicColor1 }
                    GradientStop { position: 0.333; color: root.cfg_MusicColor2 }
                    GradientStop { position: 0.666; color: root.cfg_MusicColor3 }
                    GradientStop { position: 1.0; color: root.cfg_MusicColor4 }
                }
            }
        }
    }
    Slider {
        id: musicColorStrengthSlider
        Kirigami.FormData.label: "Color strength:"
        visible: root.cfg_MusicReactive && root.cfg_MusicColor > 0
        from: 0.2; to: 2.5; stepSize: 0.05
        value: root.cfg_MusicColorStrength
        onMoved: { root.cfg_MusicColorStrength = value; root.cfg_MusicSplitMigrated = true }
    }
    Label { visible: musicColorStrengthSlider.visible; text: Number(musicColorStrengthSlider.value).toFixed(2) }
    Slider {
        id: musicVibrationStrengthSlider
        Kirigami.FormData.label: "Motion strength:"
        visible: root.cfg_MusicReactive
        from: 0.2; to: 2.5; stepSize: 0.05
        value: root.cfg_MusicVibrationStrength
        onMoved: { root.cfg_MusicVibrationStrength = value; root.cfg_MusicSplitMigrated = true }
    }
    Label { visible: musicVibrationStrengthSlider.visible; text: Number(musicVibrationStrengthSlider.value).toFixed(2) }
    Button {
        id: musicAdvancedToggle
        visible: root.cfg_MusicReactive
        text: (root.musicAdvancedOpen ? "▾ " : "▸ ") + "Advanced Music Tuning"
        onClicked: root.musicAdvancedOpen = !root.musicAdvancedOpen
        background: Rectangle {
            implicitWidth: 226
            implicitHeight: 32
            color: musicAdvancedToggle.pressed ? "#f2dce1"
                 : musicAdvancedToggle.hovered ? "#7a173a" : "#fff7f9"
            border.color: musicAdvancedToggle.hovered || musicAdvancedToggle.pressed
                        ? "#7a173a" : "#e5cbd2"
            radius: 1
        }
        contentItem: Text {
            text: musicAdvancedToggle.text
            color: musicAdvancedToggle.hovered || musicAdvancedToggle.pressed
                 ? "#ffffff" : "#3d2730"
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    Slider {
        id: musicGradientSlider
        Kirigami.FormData.label: "Music gradient:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && (root.cfg_MusicColor === 1 || root.cfg_MusicColor === 2 || root.cfg_MusicColor >= 5)
        from: 0.25
        to: 3.0
        stepSize: 0.05
        value: root.cfg_MusicGradient
        onMoved: root.cfg_MusicGradient = value
    }
    Label {
        visible: musicGradientSlider.visible
        text: Number(musicGradientSlider.value).toFixed(2)
    }
    Slider {
        id: musicColorSensitivitySlider
        Kirigami.FormData.label: "Color sensitivity:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicColor > 0
        from: 0.25; to: 3.0; stepSize: 0.05
        value: root.cfg_MusicColorSensitivity
        onMoved: { root.cfg_MusicColorSensitivity = value; root.cfg_MusicSplitMigrated = true }
    }
    Label { visible: musicColorSensitivitySlider.visible; text: Number(musicColorSensitivitySlider.value).toFixed(2) }
    Slider {
        id: musicVibrationSensitivitySlider
        Kirigami.FormData.label: "Vibration sensitivity:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen
        from: 0.25; to: 3.0; stepSize: 0.05
        value: root.cfg_MusicVibrationSensitivity
        onMoved: { root.cfg_MusicVibrationSensitivity = value; root.cfg_MusicSplitMigrated = true }
    }
    Label { visible: musicVibrationSensitivitySlider.visible; text: Number(musicVibrationSensitivitySlider.value).toFixed(2) }
    Slider {
        id: musicSmoothnessSlider
        Kirigami.FormData.label: "Music smoothness (0 = off):"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen
        from: 0; to: 1; stepSize: 0.05
        value: root.cfg_MusicSmooth === false ? 0 : root.cfg_MusicSmoothness
        onMoved: { root.cfg_MusicSmoothness = value; root.cfg_MusicSmooth = value > 0; root.cfg_MusicSplitMigrated = true }
    }
    Label { visible: musicSmoothnessSlider.visible; text: Number(musicSmoothnessSlider.value).toFixed(2) }
    Slider {
        id: musicDynamicsSlider
        Kirigami.FormData.label: "Dynamics:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen
        from: 0; to: 1; stepSize: 0.05
        value: root.cfg_MusicDynamics
        onMoved: root.cfg_MusicDynamics = value
    }
    Label { visible: musicDynamicsSlider.visible; text: Number(musicDynamicsSlider.value).toFixed(2) }
    Slider {
        id: musicBassBoostSlider
        Kirigami.FormData.label: "Bass boost:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen
        from: 0.5; to: 2.5; stepSize: 0.05
        value: root.cfg_MusicBassBoost
        onMoved: root.cfg_MusicBassBoost = value
    }
    Label { visible: musicBassBoostSlider.visible; text: Number(musicBassBoostSlider.value).toFixed(2) }
    Slider {
        id: musicVibrateSpeedSlider
        Kirigami.FormData.label: "Vibrate speed:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicMode === 0
        from: 0.5; to: 2.5; stepSize: 0.05
        value: root.cfg_MusicVibrateSpeed
        onMoved: root.cfg_MusicVibrateSpeed = value
    }
    Label { visible: musicVibrateSpeedSlider.visible; text: Number(musicVibrateSpeedSlider.value).toFixed(2) }
    Slider {
        id: musicRepelSwaySlider
        Kirigami.FormData.label: "Repel sway:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicMode === 1
        from: 0; to: 2; stepSize: 0.05
        value: root.cfg_MusicRepelSway
        onMoved: root.cfg_MusicRepelSway = value
    }
    Label { visible: musicRepelSwaySlider.visible; text: Number(musicRepelSwaySlider.value).toFixed(2) }
    Slider {
        id: musicRepelFalloffSlider
        Kirigami.FormData.label: "Repel falloff:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicMode === 1
        from: 0.6; to: 1.5; stepSize: 0.05
        value: root.cfg_MusicRepelFalloff
        onMoved: root.cfg_MusicRepelFalloff = value
    }
    Label { visible: musicRepelFalloffSlider.visible; text: Number(musicRepelFalloffSlider.value).toFixed(2) }
    Slider {
        id: musicRippleSpeedSlider
        Kirigami.FormData.label: "Ripple speed:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicMode === 2
        from: 0.5; to: 2.5; stepSize: 0.05
        value: root.cfg_MusicRippleSpeed
        onMoved: root.cfg_MusicRippleSpeed = value
    }
    Label { visible: musicRippleSpeedSlider.visible; text: Number(musicRippleSpeedSlider.value).toFixed(2) }
    Slider {
        id: musicRippleSpacingSlider
        Kirigami.FormData.label: "Ripple spacing:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicMode === 2
        from: 0.5; to: 2.5; stepSize: 0.05
        value: root.cfg_MusicRippleSpacing
        onMoved: root.cfg_MusicRippleSpacing = value
    }
    Label { visible: musicRippleSpacingSlider.visible; text: Number(musicRippleSpacingSlider.value).toFixed(2) }
    Slider {
        id: musicSwirlSpeedSlider
        Kirigami.FormData.label: "Swirl speed:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicMode === 3
        from: 0.5; to: 2.5; stepSize: 0.05
        value: root.cfg_MusicSwirlSpeed
        onMoved: root.cfg_MusicSwirlSpeed = value
    }
    Label { visible: musicSwirlSpeedSlider.visible; text: Number(musicSwirlSpeedSlider.value).toFixed(2) }
    Slider {
        id: musicSwirlRadialSlider
        Kirigami.FormData.label: "Swirl radial:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicMode === 3
        from: 0; to: 2; stepSize: 0.05
        value: root.cfg_MusicSwirlRadial
        onMoved: root.cfg_MusicSwirlRadial = value
    }
    Label { visible: musicSwirlRadialSlider.visible; text: Number(musicSwirlRadialSlider.value).toFixed(2) }
    Slider {
        id: musicShakeSpeedSlider
        Kirigami.FormData.label: "Shake speed:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicMode === 4
        from: 0.5; to: 2.5; stepSize: 0.05
        value: root.cfg_MusicShakeSpeed
        onMoved: root.cfg_MusicShakeSpeed = value
    }
    Label { visible: musicShakeSpeedSlider.visible; text: Number(musicShakeSpeedSlider.value).toFixed(2) }
    Slider {
        id: musicShakeBeatSlider
        Kirigami.FormData.label: "Shake beat:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicMode === 4
        from: 0; to: 1; stepSize: 0.05
        value: root.cfg_MusicShakeBeat
        onMoved: root.cfg_MusicShakeBeat = value
    }
    Label { visible: musicShakeBeatSlider.visible; text: Number(musicShakeBeatSlider.value).toFixed(2) }
    Slider {
        id: musicWaveSpeedSlider
        Kirigami.FormData.label: "Wave speed:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicMode === 5
        from: 0.5; to: 2.5; stepSize: 0.05
        value: root.cfg_MusicWaveSpeed
        onMoved: root.cfg_MusicWaveSpeed = value
    }
    Label { visible: musicWaveSpeedSlider.visible; text: Number(musicWaveSpeedSlider.value).toFixed(2) }
    Slider {
        id: musicWaveSpacingSlider
        Kirigami.FormData.label: "Wave spacing:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicMode === 5
        from: 0.5; to: 2.5; stepSize: 0.05
        value: root.cfg_MusicWaveSpacing
        onMoved: root.cfg_MusicWaveSpacing = value
    }
    Label { visible: musicWaveSpacingSlider.visible; text: Number(musicWaveSpacingSlider.value).toFixed(2) }
    Slider {
        id: musicMosaicSizeSlider
        Kirigami.FormData.label: "Mosaic size:"
        visible: root.cfg_MusicReactive && root.musicAdvancedOpen && root.cfg_MusicMode === 6
        from: 2; to: 8; stepSize: 1
        value: root.cfg_MusicMosaicSize
        onMoved: root.cfg_MusicMosaicSize = value
    }
    Label { visible: musicMosaicSizeSlider.visible; text: Number(musicMosaicSizeSlider.value).toFixed(0) }
    Label {
        visible: root.cfg_MusicReactive
        text: "might fry your pc if you have a lot of rows on!"
        color: "#7a173a"
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }
    CheckBox {
        visible: root.cfg_MusicReactive
        text: "About color and vibration controls"
        checked: root.showMusicControlsInfo
        onToggled: root.showMusicControlsInfo = checked
    }
    Label {
        visible: root.cfg_MusicReactive && root.showMusicControlsInfo
        text: "Color sensitivity: How strongly audio drives the additive color.\n\nVibration sensitivity: How strongly audio drives the selected motion.\n\nColor strength: Overall brightness of the additive color.\n\nVibration strength: Overall amplitude of the selected motion.\n\nMusic smoothness: Softens analog level changes with time-based attack and release; beats stay sharp."
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }
    Slider {
        id: waveStrengthSlider
        Kirigami.FormData.label: "Wave intensity:"
        visible: root.cfg_Mouse === 7
        from: 0.5
        to: 2.5
        stepSize: 0.05
        value: root.cfg_WaveStrength
        onMoved: root.cfg_WaveStrength = value
    }
    Label {
        visible: waveStrengthSlider.visible
        text: Number(waveStrengthSlider.value).toFixed(2)
    }
    Slider {
        id: scrambleSpeedSlider
        Kirigami.FormData.label: "Scramble speed:"
        visible: root.cfg_Mouse === 6
        from: 0.25
        to: 3.0
        stepSize: 0.05
        value: root.cfg_ScrambleSpeed
        onMoved: root.cfg_ScrambleSpeed = value
    }
    Label {
        visible: scrambleSpeedSlider.visible
        text: Number(scrambleSpeedSlider.value).toFixed(2)
    }
    Slider {
        id: glitchStrengthSlider
        Kirigami.FormData.label: "Glitch strength:"
        visible: root.cfg_Mouse === 4
        from: 0.5
        to: 2.5
        stepSize: 0.05
        value: root.cfg_GlitchStrength
        onMoved: root.cfg_GlitchStrength = value
    }
    Label {
        visible: glitchStrengthSlider.visible
        text: Number(glitchStrengthSlider.value).toFixed(2)
    }
    Button {
        text: "Reset colors"
        Kirigami.FormData.label: "Colors:"
        onClicked: {
            contrastSpin.value = 0
            hueSpin.value = 0
            saturationSpin.value = 0
            brightnessSpin.value = 0
            root.cfg_EffectHue = -1
            effectColorBox.currentIndex = 0
            hueSlider.value = 200
            root.cfg_ImageTint = false
            imageTintBox.checked = false
            imageTintHueSlider.value = 200
        }
    }

    ComboBox {
        id: effectColorBox
        Kirigami.FormData.label: "Effect color:"
        enabled: root.cfg_Style !== 3
        model: ["None", "Scale"]
        currentIndex: root.cfg_EffectHue < 0 ? 0 : 1
        onActivated: {
            if (currentIndex === 0)
                root.cfg_EffectHue = -1
            else
                root.cfg_EffectHue = Math.round(hueSlider.value)
        }
    }
    function colorAt(h) {
        var l = 0.55
        var c = (1 - Math.abs(2 * l - 1))
        var hh = ((h % 360) + 360) % 360 / 60
        var x = c * (1 - Math.abs(hh % 2 - 1))
        var m = l - c / 2
        var r = 0
        var g = 0
        var b = 0
        if (hh < 1) { r = c; g = x }
        else if (hh < 2) { r = x; g = c }
        else if (hh < 3) { g = c; b = x }
        else if (hh < 4) { g = x; b = c }
        else if (hh < 5) { r = x; b = c }
        else { r = c; b = x }
        return Qt.rgba(r + m, g + m, b + m, 1)
    }
    CheckBox {
        id: imageTintBox
        Kirigami.FormData.label: "Image tint:"
        enabled: root.cfg_Style !== 3
        text: "Tint the whole static image"
    }
    Slider {
        id: imageTintHueSlider
        Kirigami.FormData.label: "Tint hue:"
        from: 0
        to: 359
        stepSize: 1
        enabled: imageTintBox.checked
        Component.onCompleted: value = root.cfg_ImageTintHue
    }
    Item {
        visible: effectColorBox.currentIndex === 1
        Kirigami.FormData.label: "Hue:"
        implicitWidth: 280
        width: 280
        implicitHeight: 28
        Slider {
            id: hueSlider
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            from: 0
            to: 359
            stepSize: 1
            implicitWidth: 1
            implicitHeight: 28
            value: root.cfg_EffectHue < 0 ? 200 : root.cfg_EffectHue
            onMoved: {
                if (effectColorBox.currentIndex === 1)
                    root.cfg_EffectHue = Math.round(value)
            }
            background: Rectangle {
                x: hueSlider.leftPadding
                y: hueSlider.topPadding + hueSlider.availableHeight / 2 - height / 2
                width: hueSlider.availableWidth
                height: 4
                radius: 2
                color: "#ffffff"
                implicitWidth: 1
                implicitHeight: 4
            }
            handle: Rectangle {
                x: hueSlider.leftPadding + hueSlider.visualPosition * (hueSlider.availableWidth - width)
                y: hueSlider.topPadding + hueSlider.availableHeight / 2 - height / 2
                width: 16
                height: 16
                radius: 8
                color: root.colorAt(hueSlider.value)
                border.width: 2
                border.color: "#111111"
            }
        }
    }

    SpinBox {
        id: contrastSpin
        Kirigami.FormData.label: "Contrast:"
        from: -100
        to: 100
        stepSize: 5
        editable: true
    }

    Item {
        Kirigami.FormData.label: "Hue:"
        implicitWidth: 280
        width: 280
        implicitHeight: 28
        Slider {
            id: hueSpin
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            from: -180
            to: 180
            stepSize: 1
            implicitWidth: 1
            implicitHeight: 28
            background: Rectangle {
                x: hueSpin.leftPadding
                y: hueSpin.topPadding + hueSpin.availableHeight / 2 - height / 2
                width: hueSpin.availableWidth
                height: 4
                radius: 2
                color: "#ffffff"
                implicitWidth: 1
                implicitHeight: 4
            }
            handle: Rectangle {
                x: hueSpin.leftPadding + hueSpin.visualPosition * (hueSpin.availableWidth - width)
                y: hueSpin.topPadding + hueSpin.availableHeight / 2 - height / 2
                width: 16
                height: 16
                radius: 8
                color: root.colorAt(hueSpin.value)
                border.width: 2
                border.color: "#111111"
            }
        }
    }

    SpinBox {
        id: saturationSpin
        Kirigami.FormData.label: "Saturation:"
        from: -100
        to: 100
        stepSize: 5
        editable: true
    }

    SpinBox {
        id: brightnessSpin
        Kirigami.FormData.label: "Brightness:"
        from: -100
        to: 100
        stepSize: 5
        editable: true
    }

    property bool gradePending: false
    property string gradeKey: ""
    property bool gradeReady: false

    function currentGradeKey() {
        return imageField.text + "\n" + contrastSpin.value + "\n" + hueSpin.value + "\n" + saturationSpin.value + "\n" + brightnessSpin.value + "\n" + colsSpin.value
    }

    Timer {
        interval: 0
        running: true
        repeat: false
        onTriggered: {
            root.gradeKey = root.currentGradeKey()
            root.gradeReady = true
        }
    }
    property string gradeStatus: ""

    function saveConfig() {
        // Conversion is handled by the wallpaper's main.qml conversion path.
    }

    function sendGrade() {
    }

    Label {
        text: gradeStatus
        visible: gradeStatus !== ""
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
        color: Kirigami.Theme.negativeTextColor
    }

    Label {
        text: "Choose the original photo. Choosing a new image resets contrast, hue, saturation, and brightness to 0. The desktop picture is already ASCII, so the sliders cannot change it by themselves. Contrast, hue, saturation, brightness, detail, Style, and Random glyphs rebuild only after Apply or OK, and only if one of those changed. Shaded is the brightness ramp. Random glyphs varies characters inside ten measured ink-coverage bands and also works in video mode. Edges only ignores it. Edges + shading keeps outlines and randomizes only the fill glyphs. Edge threshold and Edge colours apply to both edge styles, static images only, and also rebuild after Apply. Detail is the cell count of the longer side, 24–300. That takes a few seconds. The picture updates in place and this window stays open. Smoothness, effect size, and sample rate do not rebuild. Fit and Downscale rebuild only when they change the native content pixel size. Keep aspect leaves black bars. Stretched fills the screen and distorts the picture. Effect size is 8–32, sample rate 16–33 ms. Below that the timer spins; above that the canvas gets large enough to hang the session."
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }

    Label {
        text: "Partial style mixes the real photo with ASCII. Random mosaic is the default; Scattered adds many small boxes. Two face, Top / bottom, Diagonal split, Spotlight, and ASCII frame are fixed layouts. Horizontal and Vertical bands use both partial sliders; Checkerboard uses Partial rectangles for tile density. The image-driven styles analyse the actual photo: Contour ink selects strong Sobel edges, Texture mosaic selects local detail, Heavy strokes estimates line width, Shadow cut and Highlight cut select dark or bright regions, Subject spotlight fits an ellipse around detailed areas, Directional hatch follows local edge orientation, and Chroma pop selects saturated colours. For styles 10–17, Partial rectangles controls analysis-grid resolution and Real photo share controls ASCII coverage; both are deterministic and do not use New random layout. New random layout rerolls only Random mosaic and Scattered. Each cell reacts to the pointer inside ASCII areas. This preview shows the image only, not the pointer."
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }

    Label {
        text: "Fluid is a small local interaction with the wallpaper's existing glyph cells only. Moving over picture cells bends them elastically; strong strokes or clicks can tear small spinning chunks and healing holes. Every moved or detached cell keeps its original glyph and photo colour—no smoke glyphs, substitute characters or unrelated colors are added. Clicking empty or photo-only cells creates no particles, and partial mode restores the photo only in real holes without white wobble flashes. It works over full images, partial conversions and video without rebuilding. After chunks expire and wounds heal, the unchanged picture is restored and the ticker stops."
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }

    Label {
        text: "Base and partial images render at the desktop content's real physical pixel size, including device pixel ratio. This avoids a second blurry QML downscale. Changing screens, content size or pixel ratio rebuilds the same glyph selection at the new native resolution."
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }

    Label {
        text: "Line art uses one Edge color on one solid Background color (default black on white), including video. Use glyphs selects glyph rendering; Line-art glyphs chooses Box drawing, ASCII, Kanji, Katakana, Hiragana or Blocks; off shows the direct line mask instead, with a lossless colored video loop. Partial, shading fills, random glyphs, tint and neon are disabled/ignored. Contour (DoG) is the existing adaptive 2D detector and uses Contour threshold. Sobel Lines applies vkpaint's Rec.601 3x3 Sobel mask directly to the original source image. Scharr Color (Di Zenzo) uses an Oklab color structure tensor with 3x3 guided pre-filtering, rotation-invariant Scharr gradients, and hysteresis to preserve isoluminant color edges and close short line gaps. Strength (0–4) and Threshold (0–1) control both Sobel and Scharr Color. Edge colours is disabled."
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }

    function openPicker() {
        var dialog = pickerComponent.createObject(root)
        if (!dialog) {
            gradeStatus = "Could not open the file chooser."
            return
        }
        dialog.visible = true
    }

    Component {
        id: pickerComponent
        FileDialog {
            title: "Image"
            fileMode: FileDialog.OpenFile
            options: FileDialog.ReadOnly
            nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.bmp *.gif)"]
            onAccepted: {
                var files = selectedFiles
                var url = (files && files.length) ? files[0].toString() : selectedFile.toString()
                imageField.text = decodeURIComponent(url.replace(/^file:\/\//, ""))
                contrastSpin.value = 0
                hueSpin.value = 0
                Qt.callLater(function() { hueSpin.value = 0 })
                saturationSpin.value = 0
                brightnessSpin.value = 0
                destroy()
            }
            onRejected: destroy()
        }
    }
}
