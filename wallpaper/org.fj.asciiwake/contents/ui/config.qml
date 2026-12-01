import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtWebSockets
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    id: root

    property alias cfg_Image: imageField.text
    property alias cfg_Columns: colsSpin.value
    property alias cfg_Radius: radiusSpin.value
    property alias cfg_PollMs: pollSpin.value
    property alias cfg_Smooth: smoothBox.currentIndex
    property alias cfg_Fit: fitBox.currentIndex
    property alias cfg_Mouse: mouseBox.currentIndex
    property alias cfg_Conversion: conversionBox.currentIndex
    property alias cfg_PartialRects: partialRectsSpin.value
    property alias cfg_PartialReal: partialRealSpin.value
    property alias cfg_NoiseIntensity: noiseIntensitySpin.value
    property alias cfg_NoiseCoverage: noiseCoverageSpin.value
    property int cfg_PartialNonce: 0
    property alias cfg_ClickBurst: clickBurstBox.checked
    property alias cfg_Contrast: contrastSpin.value
    property alias cfg_Hue: hueSpin.value
    property alias cfg_Saturation: saturationSpin.value
    property int cfg_EffectHue: -1
    property string seenImage: ""
    property bool acceptImageChange: false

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
        Kirigami.FormData.label: "Detail:"
        from: 80
        to: 300
        stepSize: 20
    }

    SpinBox {
        id: radiusSpin
        Kirigami.FormData.label: "Effect size:"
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
        Kirigami.FormData.label: "Smoothness:"
        model: ["Fewer glyphs", "Thinner stroke"]
    }
    ComboBox {
        id: fitBox
        enabled: conversionBox.currentIndex === 0
        Kirigami.FormData.label: "Fit:"
        model: ["Keep aspect", "Stretched"]
    }
    ComboBox {
        id: conversionBox
        Kirigami.FormData.label: "Conversion:"
        model: ["Full image", "Partial (random mosaic)"]
    }
    SpinBox {
        id: partialRectsSpin
        enabled: conversionBox.currentIndex === 1
        Kirigami.FormData.label: "Partial rectangles:"
        from: 4
        to: 60
        stepSize: 1
    }
    SpinBox {
        id: partialRealSpin
        enabled: conversionBox.currentIndex === 1
        Kirigami.FormData.label: "Real photo share:"
        from: 0
        to: 100
        stepSize: 5
        textFromValue: function(value) { return value + "%" }
    }
    SpinBox {
        id: noiseIntensitySpin
        Kirigami.FormData.label: "ASCII noise intensity:"
        from: 0
        to: 100
        stepSize: 5
        textFromValue: function(value) { return value + "%" }
    }
    SpinBox {
        id: noiseCoverageSpin
        Kirigami.FormData.label: "ASCII noise coverage:"
        from: 0
        to: 100
        stepSize: 5
        textFromValue: function(value) { return value + "%" }
    }
    Button {
        text: "New random layout"
        onClicked: root.cfg_PartialNonce = root.cfg_PartialNonce + 1
    }
    ComboBox {
        id: mouseBox
        Kirigami.FormData.label: "Mouse:"
        model: ["Repel", "Attract", "Ripple", "Swirl", "Glitch", "Shock", "Scramble"]
    }
    CheckBox {
        id: clickBurstBox
        Kirigami.FormData.label: "Click:"
        text: "Explosion"
        checked: true
    }
    ComboBox {
        id: effectColorBox
        Kirigami.FormData.label: "Effect color:"
        model: ["None", "Scale"]
        Component.onCompleted: currentIndex = root.cfg_EffectHue < 0 ? 0 : 1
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
            Component.onCompleted: value = root.cfg_EffectHue < 0 ? 200 : root.cfg_EffectHue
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

    WebSocket {
        id: gradeSocket
        url: "ws://127.0.0.1:8765"
        active: true
        onStatusChanged: (st) => {
            if (st === WebSocket.Open)
                root.sendGrade()
            else if (st === WebSocket.Error && root.gradePending)
                root.gradeStatus = "Bridge is not running."
        }
        onTextMessageReceived: (message) => {
            try {
                var p = JSON.parse(message)
                if (p.converted === false)
                    root.gradeStatus = p.message || "Rebuild failed."
                else if (p.converted === true)
                    root.gradeStatus = "Rebuilt."
            } catch (e) {
            }
        }
    }

    property bool gradePending: false
    property string gradeKey: ""
    property bool gradeReady: false

    function currentGradeKey() {
        return imageField.text + "\n" + contrastSpin.value + "\n" + hueSpin.value + "\n" + saturationSpin.value + "\n" + colsSpin.value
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
        if (!gradeReady)
            gradeKey = currentGradeKey()
        if (currentGradeKey() === gradeKey)
            return
        if (!imageField.text) {
            gradeStatus = "Choose an image first. Contrast, hue, and saturation need the original photo, not the ASCII picture already on the desktop."
            return
        }
        gradePending = true
        gradeStatus = "Rebuilding…"
        sendGrade()
    }

    function sendGrade() {
        if (!gradePending || gradeSocket.status !== WebSocket.Open)
            return
        gradePending = false
        gradeSocket.sendTextMessage(JSON.stringify({
            convert: imageField.text,
            contrast: contrastSpin.value,
            hue: hueSpin.value,
            saturation: saturationSpin.value,
            cols: colsSpin.value
        }))
        gradeKey = currentGradeKey()
    }

    Label {
        text: gradeStatus
        visible: gradeStatus !== ""
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
        color: Kirigami.Theme.negativeTextColor
    }

    Label {
        text: "Choose the original photo. Choosing a new image resets contrast, hue, and saturation to 0. The desktop picture is already ASCII, so the sliders cannot change it by themselves. Contrast, hue, saturation, and detail rebuild only after Apply or OK, and only if one of those changed. Detail is the cell count of the longer side, 80–300. That takes a few seconds. The picture updates in place and this window stays open. Fit, smoothness, effect size, and sample rate do not rebuild. Keep aspect leaves black bars. Stretched fills the screen and distorts the picture. Effect size is 8–32, sample rate 16–33 ms. Below that the timer spins; above that the canvas gets large enough to hang the session."
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }

    Label {
        text: "Each cell reacts to the pointer. Icons and right-click stay. This preview shows the image only, not the pointer."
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
                destroy()
            }
            onRejected: destroy()
        }
    }
}
