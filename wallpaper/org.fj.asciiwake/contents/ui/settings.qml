import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import QtWebSockets

Item {
    id: root
    visible: true
    width: 1040
    height: 760
    property string title: "ASCII Wake Settings"
    property var settings: backend.config()
    property bool ready: false
    property bool dirty: false
    property string videoStatus: ""
    property bool busy: false
    property string busyText: ""
    property string resultText: ""
    property bool busyHadEvent: false
    property string testResult: ""
    function markDirty() { if (ready) dirty = true }
    function choosePath(file) { return decodeURIComponent(file.toString().replace(/^file:\/\//, "")) }
    function save() {
        root.videoStatus = ""
        root.busy = true
        root.busyHadEvent = false
        root.busyText = "Einstellungen werden angewendet"
        root.resultText = ""
        busyFallback.restart()
        if (!backend.save(JSON.stringify(settings))) {
            root.busy = false
            root.resultText = "Fehler beim Anwenden"
            videoStatus = "Could not apply settings"
        }
    }
    function baseName(path) { return String(path || "").split("/").pop() }
    function showResult(text) { resultText = text; resultTimer.restart() }
    function finishWork(ok, message) {
        busy = false
        busyFallback.stop()
        showResult(message || (ok ? "Fertig" : "Fehler"))
    }
    function handleBridgeText(message) {
        try {
            var p = JSON.parse(message)
            if (p.converting) {
                busy = true; busyHadEvent = true; busyText = "Bild wird konvertiert · " + baseName(p.image)
                busyFallback.restart()
            }
            if (p.videoConverting) {
                busy = true; busyHadEvent = true; busyText = "Video wird konvertiert · " + baseName(p.source)
                busyFallback.restart()
            }
            if (p.converted !== undefined && !p.superseded)
                finishWork(p.converted, p.converted ? "Bild fertig" : (p.message || "Bildkonvertierung fehlgeschlagen"))
            if (p.videoConverted !== undefined) {
                if (p.videoConverted && settings.Style === 3 && !p.videoGlyphIndex)
                    finishWork(false, "Video-Index fehlt")
                else
                    finishWork(p.videoConverted, p.videoConverted ? "Video fertig" : (p.message || "Videokonvertierung fehlgeschlagen"))
            }
            if (p.videoReady && !p.videoCache && (settings.Style !== 3 || p.videoGlyphIndex)) {
                settings.VideoLoop = p.videoReady
                settings.VideoGlyphIndex = settings.Style === 3 ? p.videoGlyphIndex : ""
                settings.VideoLineKey = p.videoLineKey || ""
                settings.VideoLineSource = p.source || settings.VideoLineSource
                settings.VideoEnabled = true
                videoStatus = "Video converted. Apply to save."
                root.markDirty()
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
        settings.Style = 2
        glyphSetChoice.popup.open()
        randomGlyphsCheck.clicked()
        edgeThresholdField.value = 4
        edgeColorsField.value = 6
        if (!backend.save(JSON.stringify(settings)))
            throw new Error("control save failed")
        var saved = JSON.parse(backend.readSaved())
        if (saved.GlyphSet !== 2 || saved.RandomGlyphs !== false
                || saved.EdgeThreshold !== 4 || saved.EdgeColors !== 6)
            throw new Error("saved control values mismatch")
        handleBridgeText(JSON.stringify({videoConverting: true, source: "/tmp/catvid.mp4"}))
        if (!busy || busyText.indexOf("catvid.mp4") < 0)
            throw new Error("video busy state missing")
        handleBridgeText(JSON.stringify({videoConverted: true}))
        if (busy || resultText !== "Video fertig")
            throw new Error("video completion did not clear busy")
        handleBridgeText(JSON.stringify({videoConverted: false, message: "Testfehler"}))
        if (busy || resultText !== "Testfehler")
            throw new Error("video error state missing")
        save()
        if (!busy)
            throw new Error("apply busy state missing")
        busyFallback.triggered()
        if (busy || resultText !== "Keine Änderungen")
            throw new Error("apply fallback did not clear busy")
        handleBridgeText(JSON.stringify({videoConverting: true, source: "/tmp/catvid.mp4"}))
        testResult = JSON.stringify({styles: styles, selections: selections,
            glyphSet: Number(settings.GlyphSet), random: settings.RandomGlyphs,
            edgeThreshold: Number(settings.EdgeThreshold), edgeColors: Number(settings.EdgeColors),
            popup: glyphSetChoice.popup.visible, busy: busy, busyText: busyText})
        } catch (e) {
            testResult = JSON.stringify({error: String(e)})
        }
    }
    Component.onCompleted: {
        ready = true
        if (backend.testMode)
            Qt.callLater(function() { root.runInteractiveTest(); backend.recordTestResult(root.testResult) })
    }
    Keys.onEscapePressed: Qt.quit()

    component InputField: TextField {
        color: "#26343c"
        palette { base: "#ffffff"; text: "#26343c"; placeholderText: "#687780"; highlight: "#e23b2f"; highlightedText: "#ffffff" }
        background: Rectangle { color: "#ffffff"; border.color: "#d5dde3"; radius: 1 }
    }
    component AppButton: Button {
        palette { button: "#f5f7fa"; buttonText: "#26343c"; highlight: "#e23b2f"; highlightedText: "#ffffff" }
        background: Rectangle { color: parent.checked ? "#e23b2f" : "#f5f7fa"; border.color: parent.checked ? "#e23b2f" : "#d5dde3"; radius: 1 }
        contentItem: Text { text: parent.text; color: parent.checked ? "#ffffff" : "#26343c"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
    }
    component NumberField: RowLayout {
        property string label: ""
        property alias value: spin.value
        property alias from: spin.from
        property alias to: spin.to
        property alias stepSize: spin.stepSize
        signal modified()
        Layout.fillWidth: true
        Label { text: label; color: "#53616b"; Layout.preferredWidth: 132 }
        SpinBox {
            id: spin
            onValueChanged: if (root.ready) { parent.modified(); root.markDirty() }
            palette { base: "#ffffff"; button: "#f5f7fa"; text: "#26343c"; buttonText: "#26343c"; highlight: "#e23b2f"; highlightedText: "#ffffff" }
            background: Rectangle { color: "#ffffff"; border.color: "#d5dde3"; radius: 1 }
        }
    }
    component Check: CheckBox {
        onToggled: if (root.ready) root.markDirty()
        indicator: Rectangle {
            width: 18; height: 18; color: parent.checked ? "#e23b2f" : "#ffffff"; border.color: "#9aabb5"; radius: 1
            Text { anchors.centerIn: parent; text: parent.parent.checked ? "✓" : ""; color: "#ffffff"; font.bold: true }
        }
        contentItem: Text { text: parent.text; color: "#26343c"; leftPadding: parent.indicator.width + 8; verticalAlignment: Text.AlignVCenter }
    }
    component Choice: ComboBox {
        id: choiceRoot
        onActivated: if (root.ready) root.markDirty()
        onPressedChanged: if (pressed) popup.open()
        Layout.fillWidth: true
        palette { window: "#ffffff"; windowText: "#26343c"; base: "#ffffff"; text: "#26343c"; button: "#f5f7fa"; buttonText: "#26343c"; highlight: "#e23b2f"; highlightedText: "#ffffff" }
        background: Rectangle { color: "#ffffff"; border.color: "#d5dde3"; radius: 1 }
        contentItem: Text { text: parent.displayText; color: "#26343c"; leftPadding: 10; verticalAlignment: Text.AlignVCenter }
        indicator: Text { text: "▾"; color: "#52616c"; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter }
        popup: Popup {
            y: choiceRoot.height
            width: choiceRoot.width
            implicitHeight: Math.min(320, contentItem.implicitHeight + 8)
            palette { window: "#ffffff"; windowText: "#26343c"; text: "#26343c"; highlight: "#e23b2f"; highlightedText: "#ffffff" }
            background: Rectangle { color: "#ffffff"; border.color: "#d5dde3" }
            contentItem: ListView {
                clip: true
                implicitHeight: contentHeight
                model: choiceRoot.popup.visible ? choiceRoot.delegateModel : null
                currentIndex: choiceRoot.highlightedIndex
                palette { text: "#26343c"; windowText: "#26343c"; highlight: "#e23b2f"; highlightedText: "#ffffff" }
                ScrollIndicator.vertical: ScrollIndicator { }
            }
        }
    }
    component Section: ColumnLayout {
        property string title: ""
        default property alias content: inner.data
        Layout.fillWidth: true
        spacing: 10
        Text { text: title.toUpperCase(); color: "#9a3a34"; font.bold: true; font.letterSpacing: 2.2; font.pixelSize: 12 }
        Rectangle { Layout.fillWidth: true; height: 1; color: "#e4e8ee" }
        ColumnLayout { id: inner; Layout.fillWidth: true; spacing: 8 }
    }

    Rectangle { anchors.fill: parent; color: "#d5e2ea" }

    Rectangle {
        anchors.fill: parent
        anchors.margins: 24
        color: "#ffffff"
        border.color: "#e4e8ee"
        radius: 2
        Rectangle {
            id: header
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
            height: 68
            color: "#f7f9fb"
            Text { anchors.centerIn: parent; text: "ASCII WAKE"; font.letterSpacing: 5; font.pixelSize: 20; font.bold: true; color: "#52616c" }
            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 12; width: 62; height: 3; color: "#e23b2f" }
        }
        Rectangle {
            id: rail
            anchors.top: header.bottom; anchors.bottom: parent.bottom; anchors.right: parent.right
            width: 58; color: "#f5f7fa"
            border.color: "#e4e8ee"
            Text { anchors.centerIn: parent; text: "設\n定"; color: "#e23b2f"; font.pixelSize: 22; font.letterSpacing: 4; horizontalAlignment: Text.AlignHCenter }
        }
        ScrollView {
            anchors.left: parent.left; anchors.right: rail.left; anchors.top: header.bottom; anchors.bottom: footer.top
            clip: true
            contentWidth: availableWidth
            ScrollBar.vertical: ScrollBar {
                policy: ScrollBar.AsNeeded
                contentItem: Rectangle { color: "#b8c5cc"; radius: 2 }
                background: Rectangle { color: "#eef2f5" }
            }
            ColumnLayout {
                width: Math.max(100, parent.width - 56)
                spacing: 22
                x: 28
                y: 24
                Section {
                    title: "Bild"
                    RowLayout {
                        Layout.fillWidth: true
                        InputField { Layout.fillWidth: true; text: settings.Image; placeholderText: "/path/to/image.jpg"; onEditingFinished: { settings.Image = text; root.markDirty() } }
                        AppButton { text: "Choose…"; onClicked: imageDialog.open() }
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
                                onClicked: { settings.Style = index; root.markDirty() }
                                background: Rectangle { color: parent.selected ? "#e23b2f" : "#f5f7fa"; border.color: parent.selected ? "#e23b2f" : "#e4e8ee"; radius: 2 }
                                contentItem: Text { text: parent.text; color: parent.selected ? "white" : "#33444e"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; wrapMode: Text.WordWrap }
                            }
                        }
                    }
                    RowLayout {
                        Choice { id: glyphSetChoice; objectName: "GlyphSetChoice"; model: ["ASCII ramp", "Kanji", "Katakana", "Hiragana", "Blocks"]; currentIndex: Number(settings.GlyphSet); onActivated: settings.GlyphSet = currentIndex; enabled: settings.Style !== 1 && settings.Style !== 3 }
                        Check { id: randomGlyphsCheck; objectName: "RandomGlyphsCheck"; text: "Random glyphs"; checked: settings.RandomGlyphs; onClicked: { settings.RandomGlyphs = !settings.RandomGlyphs; root.markDirty() } enabled: settings.Style === 0 || settings.Style === 2 }
                    }
                    RowLayout {
                        visible: settings.Style === 3
                        InputField { text: settings.LineBackground; inputMethodHints: Qt.ImhLatinOnly; onEditingFinished: { settings.LineBackground = text; root.markDirty() } }
                        InputField { text: settings.LineEdge; onEditingFinished: { settings.LineEdge = text; root.markDirty() } }
                        Label { text: "background / edges"; color: "#687780" }
                    }
                    RowLayout {
                        NumberField { id: edgeThresholdField; objectName: "EdgeThresholdField"; label: "Edge threshold"; from: 1; to: 12; value: settings.EdgeThreshold; onModified: settings.EdgeThreshold = value; enabled: settings.Style > 0 }
                        NumberField { id: edgeColorsField; objectName: "EdgeColorsField"; label: "Edge colours"; from: 2; to: 8; value: settings.EdgeColors; onModified: settings.EdgeColors = value; enabled: settings.Style > 0 && settings.Style !== 3 }
                    }
                }
                Section {
                    title: "Video"
                    Check { text: "Use video colour loop"; checked: settings.VideoEnabled; onToggled: settings.VideoEnabled = checked }
                    RowLayout {
                        Layout.fillWidth: true
                        InputField { Layout.fillWidth: true; text: settings.VideoLineSource || settings.VideoLoop; placeholderText: "/path/to/video.mp4"; onEditingFinished: { settings.VideoLineSource = text; settings.VideoLoop = text; root.markDirty() } }
                        AppButton { text: "Choose…"; onClicked: videoDialog.open() }
                        AppButton { text: "Convert"; onClicked: convertVideo() }
                    }
                    Text { text: videoStatus; color: "#9a3a34"; wrapMode: Text.WordWrap; visible: text.length > 0 }
                }
                Section {
                    title: "Layout"
                    RowLayout {
                        NumberField { label: "Detail"; from: 24; to: 300; value: settings.Columns; onModified: settings.Columns = value; enabled: settings.Rows === 0 }
                        NumberField { label: "Rows (0 auto)"; from: 0; to: 300; value: settings.Rows; onModified: settings.Rows = value }
                    }
                    RowLayout {
                        Choice { model: ["Keep aspect", "Stretched"]; currentIndex: Number(settings.Fit); onActivated: settings.Fit = currentIndex }
                        NumberField { label: "Downscale %"; from: 20; to: 100; stepSize: 5; value: settings.AspectScale; onModified: settings.AspectScale = value; enabled: settings.Fit === 0 }
                    }
                    Choice { model: ["Full image", "Partial (photo + ASCII)"]; currentIndex: Number(settings.Conversion); onActivated: settings.Conversion = currentIndex; enabled: settings.Style !== 3 }
                    ColumnLayout {
                        visible: settings.Conversion === 1 && settings.Style !== 3
                        Choice { model: ["Random mosaic", "Scattered", "Two face", "Top / bottom", "Diagonal split", "Spotlight", "Horizontal bands", "Vertical bands", "Checkerboard", "ASCII frame", "Contour ink", "Texture mosaic", "Heavy strokes", "Shadow cut", "Highlight cut", "Subject spotlight", "Directional hatch", "Chroma pop"]; currentIndex: Number(settings.PartialStyle); onActivated: settings.PartialStyle = currentIndex }
                        RowLayout {
                            NumberField { label: "Partial rectangles"; from: 4; to: 60; value: settings.PartialRects; onModified: settings.PartialRects = value }
                            NumberField { label: "Real photo %"; from: 0; to: 100; value: settings.PartialReal; onModified: settings.PartialReal = value }
                        }
                        AppButton { text: "New random layout"; onClicked: { settings.PartialNonce = Number(settings.PartialNonce) + 1; root.markDirty() } }
                    }
                }
                Section {
                    title: "Bewegung"
                    Choice { model: ["Repel", "Attract", "Ripple", "Swirl", "Glitch", "Shock", "Scramble", "Wave", "Fluid"]; currentIndex: Number(settings.Mouse); onActivated: settings.Mouse = currentIndex }
                    RowLayout {
                        NumberField { label: "Effect size"; from: 8; to: 32; value: settings.Radius; onModified: settings.Radius = value }
                        NumberField { label: "Sample ms"; from: 16; to: 33; value: settings.PollMs; onModified: settings.PollMs = value }
                    }
                    RowLayout {
                        Choice { model: ["Fewer glyphs", "Thinner stroke"]; currentIndex: Number(settings.Smooth); onActivated: settings.Smooth = currentIndex }
                        Choice { model: ["Paused", "Half speed", "3/4 speed", "Full speed"]; currentIndex: settings.BatteryRate === 0 ? 0 : settings.BatteryRate === 50 ? 1 : settings.BatteryRate === 75 ? 2 : 3; onActivated: settings.BatteryRate = [0, 50, 75, 100][currentIndex] }
                    }
                    Check { text: "Click shockwave"; checked: settings.ClickBurst; onToggled: settings.ClickBurst = checked }
                }
                Section {
                    title: "Farbe"
                    RowLayout {
                        NumberField { label: "Contrast"; from: -100; to: 100; value: settings.Contrast; onModified: settings.Contrast = value }
                        NumberField { label: "Hue"; from: -180; to: 180; value: settings.Hue; onModified: settings.Hue = value }
                    }
                    RowLayout {
                        NumberField { label: "Saturation"; from: -100; to: 100; value: settings.Saturation; onModified: settings.Saturation = value }
                        NumberField { label: "Brightness"; from: -100; to: 100; value: settings.Brightness; onModified: settings.Brightness = value }
                    }
                    RowLayout {
                        Check { text: "Image tint"; checked: settings.ImageTint; onToggled: settings.ImageTint = checked; enabled: settings.Style !== 3 }
                        NumberField { label: "Tint hue"; from: 0; to: 359; value: settings.ImageTintHue; onModified: settings.ImageTintHue = value; enabled: settings.ImageTint && settings.Style !== 3 }
                    }
                    RowLayout {
                        Check { text: "Effect color"; checked: settings.EffectHue >= 0; onToggled: settings.EffectHue = checked ? 200 : -1; enabled: settings.Style !== 3 }
                        NumberField { label: "Effect hue"; from: 0; to: 359; value: settings.EffectHue < 0 ? 200 : settings.EffectHue; onModified: settings.EffectHue = value; enabled: settings.EffectHue >= 0 && settings.Style !== 3 }
                    }
                }
                Item { Layout.preferredHeight: 8 }
            }
        }
        Rectangle {
            id: footer
            anchors.left: parent.left; anchors.right: rail.left; anchors.bottom: parent.bottom
            height: 64; color: "#f7f9fb"
            Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: "#e4e8ee" }
            RowLayout {
                anchors.fill: parent; anchors.margins: 16
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 5
                    Text { text: root.busy ? root.busyText : (root.resultText || (dirty ? "Unsaved changes" : "All changes applied")); color: root.busy || dirty ? "#e23b2f" : "#687780"; Layout.fillWidth: true; elide: Text.ElideMiddle }
                    ProgressBar {
                        visible: root.busy; indeterminate: true; Layout.fillWidth: true; Layout.preferredHeight: 5
                        background: Rectangle { color: "#e4e8ee"; radius: 2 }
                        contentItem: Item {
                            id: progressTrack
                            clip: true
                            Rectangle {
                                width: parent.width * 0.35; height: 5; color: "#e23b2f"; radius: 2
                                SequentialAnimation on x {
                                    running: root.busy; loops: Animation.Infinite
                                    NumberAnimation { from: 0; to: progressTrack.width * 0.65; duration: 800 }
                                    NumberAnimation { from: progressTrack.width * 0.65; to: 0; duration: 800 }
                                }
                            }
                        }
                    }
                }
                AppButton { text: "Close"; onClicked: Qt.quit() }
                AppButton {
                    text: "Apply"
                    enabled: !root.busy
                    Layout.preferredWidth: 150
                    onClicked: save()
                    background: Rectangle { color: "#e23b2f"; radius: 2 }
                    contentItem: Text { text: parent.text; color: "white"; font.bold: true; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                }
            }
        }
    }
    FileDialog {
        id: imageDialog
        title: "Image"
        fileMode: FileDialog.OpenFile
        nameFilters: ["Images (*.png *.jpg *.jpeg *.webp)", "All files (*)"]
        onAccepted: { settings.Image = choosePath(selectedFile); root.markDirty() }
    }
    FileDialog {
        id: videoDialog
        title: "Video"
        fileMode: FileDialog.OpenFile
        nameFilters: ["Video (*.mp4 *.mkv *.webm *.mov *.webp)", "All files (*)"]
        onAccepted: { settings.VideoLineSource = choosePath(selectedFile); settings.VideoLoop = settings.VideoLineSource; root.markDirty() }
    }
    function convertVideo() {
        var source = String(settings.VideoLineSource || settings.VideoLoop || "")
        if (!source || videoSocket.status !== WebSocket.Open) { videoStatus = "Bridge or source is not ready"; return }
        var rows = Number(settings.Rows)
        var key = source + "|" + Number(settings.Columns) + "|" + (rows > 0 ? "rows:" + rows : "auto") + "|" + Number(settings.Style) + "|" + Number(settings.EdgeThreshold) + "|" + Number(settings.EdgeColors) + "|av4"
        videoStatus = "Converting…"
        root.busy = true; root.busyHadEvent = false; root.busyText = "Video wird vorbereitet · " + baseName(source)
        busyFallback.restart()
        videoSocket.sendTextMessage(JSON.stringify({videoConvert: source, cols: Number(settings.Columns), rows: rows, fps: 15, duration: 10, style: Number(settings.Style), edgeThreshold: Number(settings.EdgeThreshold), edgeColors: Number(settings.EdgeColors), videoLineKey: key}))
    }
    WebSocket {
        id: videoSocket
        url: "ws://127.0.0.1:8765"
        active: !backend.testMode
        onTextMessageReceived: function(message) { root.handleBridgeText(message) }
    }
    Connections {
        target: backend
        function onSaved() { root.dirty = false }
        function onStatusChanged(message) { if (message && message !== "Applied") root.videoStatus = message }
    }
    Timer {
        id: busyFallback
        interval: 2500
        repeat: false
        onTriggered: {
            root.busy = false
            root.showResult(root.busyHadEvent ? "Arbeit läuft im Hintergrund" : "Keine Änderungen")
        }
    }
    Timer {
        id: resultTimer
        interval: 2500
        repeat: false
        onTriggered: root.resultText = ""
    }
    Timer {
        running: backend.testShot.length > 0
        interval: 1600
        onTriggered: root.capture(backend.testShot)
    }
}
