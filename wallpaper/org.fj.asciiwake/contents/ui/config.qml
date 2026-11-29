import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    id: root

    property alias cfg_Image: imageField.text
    property alias cfg_Columns: colsSpin.value
    property alias cfg_Radius: radiusSpin.value
    property alias cfg_PollMs: pollSpin.value

    TextField {
        id: imageField
        Kirigami.FormData.label: "Image:"
        placeholderText: "/path/to/image.jpg"
    }

    Button {
        text: "Choose…"
        onClicked: picker.open()
    }

    SpinBox {
        id: colsSpin
        Kirigami.FormData.label: "Columns:"
        from: 40
        to: 220
        stepSize: 10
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

    Label {
        text: "Effect size is 8–32. Sample rate is 16–33 ms. Below that the timer spins and can freeze the session. Above that the canvas gets large enough to hang the session. The code clamps both again, even if the config file is edited by hand."
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }

    Label {
        text: "Each cell reacts to the pointer. Icons and right-click stay with Plasma. This preview shows the image only, not the pointer."
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }

    FileDialog {
        id: picker
        title: "Image"
        nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.bmp *.gif)"]
        onAccepted: imageField.text = decodeURIComponent(selectedFile.toString().replace(/^file:\/\//, ""))
    }
}
