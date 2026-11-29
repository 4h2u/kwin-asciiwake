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
    property alias cfg_Smooth: smoothBox.currentIndex

    TextField {
        id: imageField
        Kirigami.FormData.label: "Bild:"
        placeholderText: "/pfad/zum/bild.jpg"
    }

    Button {
        text: "Wählen…"
        onClicked: picker.open()
    }

    SpinBox {
        id: colsSpin
        Kirigami.FormData.label: "Spalten:"
        from: 40
        to: 220
        stepSize: 10
    }

    SpinBox {
        id: radiusSpin
        Kirigami.FormData.label: "Effektgröße:"
        from: 8
        to: 32
        stepSize: 1
    }

    SpinBox {
        id: pollSpin
        Kirigami.FormData.label: "Abtastung (ms):"
        from: 16
        to: 33
        stepSize: 1
    }
    ComboBox {
        id: smoothBox
        Kirigami.FormData.label: "Flüssigkeit:"
        model: ["Weniger Zeichen", "Dünner Strich"]
    }

    Label {
        text: "Effektgröße 8–32, Abtastung 16–33 ms. Darunter würde der Timer durchdrehen, darüber wird das Canvas so groß, dass die Sitzung hängen kann. Beides wird im Code nochmal begrenzt, auch wenn die Config von Hand geändert wurde."
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }

    Label {
        text: "Jede Zelle reagiert auf den Zeiger. Icons und Rechtsklick bleiben. Die Vorschau hier zeigt nur das Bild, nicht die Maus."
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }

    FileDialog {
        id: picker
        title: "Bild"
        nameFilters: ["Bilder (*.png *.jpg *.jpeg *.webp *.bmp *.gif)"]
        onAccepted: imageField.text = decodeURIComponent(selectedFile.toString().replace(/^file:\/\//, ""))
    }
}
