import QtQuick

// Fixed ASCII glyphs (mask) recoloured by an animated colour loop.
// Characters, positions and resolution never change; every frame only changes
// the colour of the existing cells.
Item {
    id: root
    anchors.fill: parent
    clip: true

    property url colorSource: ""
    property url maskSource: ""
    property int columns: 300
    property int rows: 169
    property bool playing: true
    property var videoTexture: colourTexture
    property var fieldTexture: null

    Image {
        id: mask
        anchors.fill: parent
        source: root.maskSource
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        cache: false
        visible: false
    }

    ShaderEffectSource {
        id: maskTexture
        sourceItem: mask
        anchors.fill: parent
        live: false
        hideSource: true
    }

    AnimatedImage {
        id: colourLoop
        anchors.fill: parent
        source: root.colorSource
        fillMode: Image.Stretch
        playing: root.playing
        cache: false
        visible: false
    }

    ShaderEffectSource {
        id: colourTexture
        sourceItem: colourLoop
        anchors.fill: parent
        live: true
        hideSource: true
    }

    ShaderEffect {
        anchors.fill: parent
        property variant maskTexture: maskTexture
        property variant videoTexture: colourTexture
        property variant fieldTexture: root.fieldTexture
        property vector2d grid: Qt.vector2d(Math.max(1, root.columns), Math.max(1, root.rows))
        vertexShader: "shaders/recolor.vert.qsb"
        fragmentShader: "shaders/recolor.frag.qsb"
    }
}
