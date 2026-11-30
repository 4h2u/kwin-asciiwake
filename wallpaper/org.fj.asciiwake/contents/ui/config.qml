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
    property alias cfg_Contrast: contrastSpin.value
    property alias cfg_Hue: hueSpin.value
    property alias cfg_Saturation: saturationSpin.value

    TextField {
        id: imageField
        Kirigami.FormData.label: "Image:"
        placeholderText: "/path/to/image.jpg"
    }

    Button {
        text: "Choose…"
        onClicked: root.openPicker()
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
        Kirigami.FormData.label: "Fit:"
        model: ["Keep aspect", "Stretched"]
    }

    SpinBox {
        id: contrastSpin
        Kirigami.FormData.label: "Contrast:"
        from: -100
        to: 100
        stepSize: 5
        editable: true
    }

    SpinBox {
        id: hueSpin
        Kirigami.FormData.label: "Hue:"
        from: -180
        to: 180
        stepSize: 5
        editable: true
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
                saturationSpin.value = 0
                destroy()
            }
            onRejected: destroy()
        }
    }
}
