import QtQuick

// Colour loop over either a fixed glyph mask (atlasMode 0, the default)
// or a density atlas (atlasMode 1): each cell picks a glyph from its luma.
// Set atlasMode back to 0 to restore the fixed mask without reverting the branch.
Item {
    id: root
    clip: true

    property url colorSource: ""
    property url lutSource: "ramp-lut.png"
    property bool nearestColor: false
    property url maskSource: ""
    property int columns: 300
    property int rows: 169
    property bool playing: true
    property bool paused: false
    // Do not assign paused here: it is bound to GlyphField.videoPaused and
    // the bridge controls fullscreen pausing.
    property int fitMode: 0
    property int effectHue: -1
    property real gradeContrast: 0
    property real gradeHue: 0
    property real gradeHueCos: Math.cos(gradeHue * Math.PI / 180)
    property real gradeHueSin: Math.sin(gradeHue * Math.PI / 180)
    property real gradeSaturation: 0
    property real gradeBrightness: 0
    property real edgeBoost: 0.25
    property real dither: 1
    property bool mosaicEnabled: false
    property var mosaicRects: []
    onMosaicRectsChanged: {
        mosaicMask.requestPaint()
        mosaicTexture.scheduleUpdate()
    }
    property url atlasSource: ""
    property real atlasMode: 0
    property real atlasLevels: 10
    // 0 keeps the luma ramp. 1 reads a glyph id from glyphIndexSource.
    // 2 hashes the cell into one of ten coverage bands (random video mode).
    property real glyphMode: 0
    property real randomSeed: 0
    property real holeMode: 0
    property real lineArt: 0
    property color lineBackground: "#ffffff"
    property color lineEdge: "#000000"
    property real tintHue: -1
    property real audioLevel: 0
    property real audioLow: 0
    property real audioMid: 0
    property real audioHigh: 0
    property real audioPulse: 0
    property real audioTime: 0
    property real audioOrigin: 0
    property real musicMode: 0
    property real musicColorMode: 0
    property bool musicActive: false
    readonly property bool glyphIndexReady: (glyphMode < 0.5 || glyphMode > 1.5)
        ? true
        : (glyphIndexAnimated ? glyphIndexLoop.status === Image.Ready
                               : glyphIndexImage.status === Image.Ready)
    readonly property bool pictureReady: (playing && !lineArt ? colourLoop.status === Image.Ready
                                          : playing ? true : stillColour.status === Image.Ready)
                                         && atlas.status === Image.Ready
                                         && glyphIndexReady
    property real musicGradient: 1.0
    property real musicColorSensitivity: 1.0
    property real musicColorStrength: 1.0
    property bool musicBlast: true
    property real musicBlastDrive: 0.0
    property real musicBlastFlameGradient: 0.6
    property bool glow: false
    property bool blackAndWhite: false
    property real ambientGate: 0.0
    property int ambientActiveCount: 0
    readonly property bool ambientEnabled: ambientActiveCount > 0 && ambientGate > 0.0001
    property real ambientTime: 0.0
    property var ambient1: [0, 0, 0, 0]
    property var ambient2: [0, 0, 0, 0]
    property var ambient3: [0, 0, 0, 0]
    property color musicBlastFlameColor1: "#ff2e05"
    property color musicBlastFlameColor2: "#ffa82e"
    property color musicBlastFlameColor3: "#fff2c7"
    property real musicVibrationStrength: 1.0
    property real musicVibrateSpeed: 1.0
    property real musicRepelSway: 1.0
    property real musicRepelFalloff: 1.0
    property real musicRippleSpeed: 1.0
    property real musicRippleSpacing: 1.0
    property real musicSwirlSpeed: 1.0
    property real musicSwirlRadial: 1.0
    property real musicShakeSpeed: 1.0
    property real musicShakeBeat: 1.0
    property real musicWaveSpeed: 1.0
    property real musicWaveSpacing: 1.0
    property real musicMosaicSize: 4.0
    property real motionLevel: 0
    property real motionLow: 0
    property real motionPulse: 0
    property color musicColor1: "#ff3939"
    property color musicColor2: "#0098ff"
    property color musicColor3: "#ff4086"
    property color musicColor4: "#a433ff"
    property url glyphIndexSource: ""
    // Static glyph-index PNGs load through Image; video line art uses an
    // animated WebP index and therefore needs AnimatedImage.
    property bool glyphIndexAnimated: false
    property var videoTexture: colourTexture
    property var displaceSource: null
    property real displaceScale: 3.0
    property bool canvasDisplacementActive: false
    property real searchRadius: 0
    property url occupancySource: ""
    property bool occupancyEnabled: false
    property url tileOccupancySource: ""
    property bool tileOccupancyEnabled: false
    // The converter honours Detail and uses 16:9 rows by default. Do not make
    // the shader guess a fixed 300x188 grid: that distorts glyphs and samples
    // the wrong source pixels whenever the converted dimensions differ.
    // Line-art video takes its grid from the glyph-index WebP; no colour movie
    // is decoded merely to learn those dimensions.
    readonly property int sourceColumns: lineArt && playing
        ? glyphIndexLoop.sourceSize.width : colourLoop.implicitWidth
    readonly property int sourceRows: lineArt && playing
        ? glyphIndexLoop.sourceSize.height : colourLoop.implicitHeight

    function refreshStaticTextures() {
        colourTexture.scheduleUpdate()
        atlasTexture.scheduleUpdate()
        lutTexture.scheduleUpdate()
        glyphIndexTex.scheduleUpdate()
        occupancyTexture.scheduleUpdate()
        tileOccupancyTexture.scheduleUpdate()
    }
    onVisibleChanged: {
        // Hidden static fields may have finished loading while not rendering.
        if (visible)
            refreshStaticTextures()
    }

    Image {
        id: mask
        anchors.fill: parent
        source: root.maskSource
        onStatusChanged: if (status === Image.Ready) maskTexture.scheduleUpdate()
        fillMode: root.fitMode === 1 ? Image.Stretch : Image.PreserveAspectCrop
        asynchronous: false
        cache: false
        visible: false
    }

    ShaderEffectSource {
        id: maskTexture
        sourceItem: mask
        anchors.fill: parent
        // Not live: the mask is a full-screen texture. It updates on demand
        // when the source image finishes loading.
        live: false
        hideSource: true
    }

    AnimatedImage {
        id: colourLoop
        anchors.fill: parent
        source: root.playing && !root.lineArt ? root.colorSource : ""
        fillMode: root.fitMode === 1 ? Image.Stretch : Image.PreserveAspectCrop
        smooth: !root.nearestColor
        playing: root.playing && !root.lineArt && !root.paused && root.visible
        cache: false
        visible: false
        onStatusChanged: if (status === Image.Ready) colourTexture.scheduleUpdate()
        onSourceChanged: colourTexture.scheduleUpdate()
        // Source is 15 fps. A live FBO would repaint the scene at vsync.
        onFrameChanged: if (playing) colourTexture.scheduleUpdate()
        onPlayingChanged: if (playing) colourTexture.scheduleUpdate()
    }

    Image {
        id: stillColour
        anchors.fill: parent
        source: root.playing ? "" : root.colorSource
        fillMode: root.fitMode === 1 ? Image.Stretch : Image.PreserveAspectCrop
        smooth: !root.nearestColor
        asynchronous: false
        cache: false
        visible: false
        onStatusChanged: if (status === Image.Ready) colourTexture.scheduleUpdate()
        onSourceChanged: colourTexture.scheduleUpdate()
    }

    ShaderEffectSource {
        id: colourTexture
        sourceItem: root.playing && !root.lineArt ? colourLoop : stillColour
        anchors.fill: parent
        // Not live. Qt allocates this FBO at textureSize (the cell grid, or a
        // platform minimum if that is larger) and scales the source into it.
        // That is the Qt 6 ShaderEffectSource contract, not a runtime GPU
        // trace: live:true would also schedule afterAnimating every vsync.
        // Frame changes call scheduleUpdate, so a 15 fps WebP does not pin 60.
        live: false
        textureSize: Qt.size(
            Math.max(1, root.playing ? root.sourceColumns : stillColour.implicitWidth),
            Math.max(1, root.playing ? root.sourceRows : stillColour.implicitHeight))
        hideSource: true
    }

    Canvas {
        id: mosaicMask
        width: root.columns
        height: root.rows
        visible: true
        opacity: 0.01
        renderStrategy: Canvas.Immediate
        onPaint: {
            var ctx = getContext("2d")
            ctx.fillStyle = "#000000"
            ctx.fillRect(0, 0, width, height)
            ctx.fillStyle = "#ffffff"
            for (var i = 0; i < root.mosaicRects.length; ++i) {
                var r = root.mosaicRects[i]
                ctx.fillRect(r[0] * width, r[1] * height,
                             Math.max(1, (r[2] - r[0]) * width),
                             Math.max(1, (r[3] - r[1]) * height))
            }
        }
    }

    ShaderEffectSource {
        id: mosaicTexture
        sourceItem: mosaicMask
        width: root.columns
        height: root.rows
        live: false
        hideSource: true
    }

    Image {
        id: occupancy
        x: -4096
        source: root.occupancySource
        fillMode: Image.Stretch
        smooth: false
        asynchronous: false
        cache: false
        visible: true
        opacity: 0
        onStatusChanged: if (status === Image.Ready) occupancyTexture.scheduleUpdate()
        onSourceChanged: occupancyTexture.scheduleUpdate()
    }

    ShaderEffectSource {
        id: occupancyTexture
        sourceItem: occupancy
        width: Math.max(1, root.columns)
        height: Math.max(1, root.rows)
        textureSize: Qt.size(width, height)
        live: false
        smooth: false
        hideSource: true
    }

    Image {
        id: tileOccupancy
        x: -4096
        source: root.tileOccupancySource
        fillMode: Image.Stretch
        smooth: false
        asynchronous: false
        cache: false
        visible: true
        opacity: 0
        onStatusChanged: if (status === Image.Ready) tileOccupancyTexture.scheduleUpdate()
        onSourceChanged: tileOccupancyTexture.scheduleUpdate()
    }

    ShaderEffectSource {
        id: tileOccupancyTexture
        sourceItem: tileOccupancy
        width: Math.max(1, tileOccupancy.sourceSize.width)
        height: Math.max(1, tileOccupancy.sourceSize.height)
        textureSize: Qt.size(width, height)
        live: false
        smooth: false
        hideSource: true
    }

    Image {
        id: atlas
        x: -4096
        // Style 0 is the 320x32 density ramp. Edge atlases are a different
        // size, so only that mode follows the file or the glyphs squash.
        width: root.glyphMode > 0.5 ? Math.max(1, sourceSize.width) : Math.max(32, Math.round(root.atlasLevels) * 32)
        height: root.glyphMode > 0.5 ? Math.max(1, sourceSize.height) : 32
        source: root.atlasSource
        fillMode: Image.Stretch
        smooth: false
        asynchronous: false
        cache: true
        visible: true
        opacity: 0
        onStatusChanged: if (status === Image.Ready) atlasTexture.scheduleUpdate()
        onSourceChanged: atlasTexture.scheduleUpdate()
    }

    ShaderEffectSource {
        id: atlasTexture
        sourceItem: atlas
        width: root.glyphMode > 0.5 ? Math.max(1, atlas.sourceSize.width) : Math.max(32, Math.round(root.atlasLevels) * 32)
        height: root.glyphMode > 0.5 ? Math.max(1, atlas.sourceSize.height) : 32
        textureSize: Qt.size(root.glyphMode > 0.5 ? Math.max(1, atlas.sourceSize.width) : Math.max(32, Math.round(root.atlasLevels) * 32),
                              root.glyphMode > 0.5 ? Math.max(1, atlas.sourceSize.height) : 32)
        live: false
        smooth: false
        hideSource: true
    }

    Image {
        id: rampLut
        x: -4096
        width: 256
        height: 1
        source: root.lutSource
        fillMode: Image.Stretch
        smooth: false
        asynchronous: false
        cache: false
        visible: true
        opacity: 0
        onStatusChanged: if (status === Image.Ready) lutTexture.scheduleUpdate()
        onSourceChanged: lutTexture.scheduleUpdate()
    }

    ShaderEffectSource {
        id: lutTexture
        sourceItem: rampLut
        width: 256
        height: 1
        textureSize: Qt.size(256, 1)
        live: false
        smooth: false
        hideSource: true
    }

    AnimatedImage {
        id: glyphIndexLoop
        x: -4096
        width: Math.max(1, sourceSize.width)
        height: Math.max(1, sourceSize.height)
        source: root.glyphIndexAnimated ? root.glyphIndexSource : ""
        playing: root.playing && !root.paused && root.visible
        fillMode: Image.Stretch
        smooth: false
        asynchronous: false
        cache: false
        visible: true
        opacity: 0
        onStatusChanged: if (status === Image.Ready) glyphIndexTex.scheduleUpdate()
        onSourceChanged: glyphIndexTex.scheduleUpdate()
        onFrameChanged: if (playing) glyphIndexTex.scheduleUpdate()
        onPlayingChanged: if (playing) glyphIndexTex.scheduleUpdate()
    }
    Image {
        id: glyphIndexImage
        x: -4096
        width: Math.max(1, sourceSize.width)
        height: Math.max(1, sourceSize.height)
        source: root.glyphIndexAnimated ? "" : root.glyphIndexSource
        fillMode: Image.Stretch
        smooth: false
        asynchronous: false
        cache: false
        visible: true
        opacity: 0
        onStatusChanged: if (status === Image.Ready) glyphIndexTex.scheduleUpdate()
        onSourceChanged: glyphIndexTex.scheduleUpdate()
    }

    Rectangle {
        id: glyphIndexEmpty
        x: -4096
        width: 1
        height: 1
        color: "black"
        visible: true
        opacity: 0
    }
    ShaderEffectSource {
        id: glyphIndexEmptyTex
        sourceItem: glyphIndexEmpty
        width: 1
        height: 1
        textureSize: Qt.size(1, 1)
        live: false
        hideSource: true
    }
    ShaderEffectSource {
        id: glyphIndexTex
        sourceItem: root.glyphIndexAnimated ? glyphIndexLoop : glyphIndexImage
        width: Math.max(1, root.glyphIndexAnimated
                        ? glyphIndexLoop.sourceSize.width
                        : glyphIndexImage.sourceSize.width)
        height: Math.max(1, root.glyphIndexAnimated
                         ? glyphIndexLoop.sourceSize.height
                         : glyphIndexImage.sourceSize.height)
        textureSize: Qt.size(width, height)
        live: false
        smooth: false
        hideSource: true
    }

    ShaderEffect {
        id: recolor
        anchors.fill: parent
        // Keep the source renderable. ShaderEffectSource.hideSource removes it
        // from the normal scene while still producing the ambient texture;
        // visible=false would leave the overlay with an empty source.
        visible: true
        // The main wallpaper surface is opaque. Overlay ShaderEffects keep
        // their own existing blending behavior.
        blending: false
        property variant maskTexture: maskTexture
        property variant videoTexture: colourTexture
        property variant mosaicTexture: mosaicTexture
        property variant atlasTexture: atlasTexture
        property variant lutTexture: lutTexture
        // A missing index must not sample the colour LUT. That ramp is a
        // different picture (dense shading) and is what the wallpaper flips to
        // when a desktop switch drops the index texture before it is ready.
        property variant glyphIndexTexture: (root.glyphIndexAnimated
                                             ? glyphIndexLoop.status === Image.Ready
                                             : glyphIndexImage.status === Image.Ready)
                                            ? glyphIndexTex : glyphIndexEmptyTex
        property variant displaceTexture: root.displaceSource
        property real displaceScale: root.displaceScale
        property real canvasDisplacementActive: root.canvasDisplacementActive ? 1.0 : 0.0
        property real searchRadius: root.searchRadius
        property variant occupancyTexture: occupancyTexture
        property real occupancyEnabled: root.occupancyEnabled && occupancy.status === Image.Ready ? 1.0 : 0.0
        property variant tileOccupancyTexture: tileOccupancyTexture
        property real tileOccupancyEnabled: root.tileOccupancyEnabled && tileOccupancy.status === Image.Ready ? 1.0 : 0.0
        property vector2d tileGrid: Qt.vector2d(tileOccupancy.sourceSize.width, tileOccupancy.sourceSize.height)
        property vector2d grid: Qt.vector2d(Math.max(1, root.columns), Math.max(1, root.rows))
        property real contrast: root.gradeContrast
        property real gradeHue: root.gradeHue
        property real gradeHueCos: root.gradeHueCos
        property real gradeHueSin: root.gradeHueSin
        property real saturation: root.gradeSaturation
        property real brightness: root.gradeBrightness
        property real mosaicEnabled: root.mosaicEnabled ? 1.0 : 0.0
        property real effectHue: root.effectHue
        property real atlasMode: root.atlasMode
        property real atlasLevels: root.atlasLevels
        property vector2d atlasSize: Qt.vector2d(atlas.sourceSize.width > 1 ? atlas.sourceSize.width : 320, atlas.sourceSize.height > 1 ? atlas.sourceSize.height : 32)
        property real edgeBoost: root.edgeBoost
        property real dither: root.dither
        property real glyphMode: root.glyphMode
        property real randomSeed: root.randomSeed
        property real holeMode: root.holeMode
        property real lineArt: root.lineArt
        property vector4d lineBackground: Qt.vector4d(root.lineBackground.r, root.lineBackground.g, root.lineBackground.b, 1)
        property vector4d lineEdge: Qt.vector4d(root.lineEdge.r, root.lineEdge.g, root.lineEdge.b, 1)
        property real tintHue: root.tintHue
        property real audioLevel: root.audioLevel
        property real audioLow: root.audioLow
        property real audioMid: root.audioMid
        property real audioHigh: root.audioHigh
        property real audioPulse: root.audioPulse
        property real audioTime: root.audioTime
        property real audioOrigin: root.audioOrigin
        property real musicMode: root.musicMode
        property real musicActive: root.musicActive ? 1.0 : 0.0
        property real musicColorMode: root.musicColorMode
        property real musicGradient: root.musicGradient
        property real musicColorSensitivity: root.musicColorSensitivity
        property real musicColorStrength: root.musicColorStrength
        property real musicBlastEnabled: root.musicBlast ? 1.0 : 0.0
        property real audioBlast: root.musicBlastDrive
        property real musicBlastFlameGradient: root.musicBlastFlameGradient
        property real colorGlowEnabled: root.glow ? 1.0 : 0.0
        property real blackAndWhiteEnabled: root.blackAndWhite && root.lineArt < 0.5 ? 1.0 : 0.0
        property vector4d musicBlastFlameColor1: Qt.vector4d(root.musicBlastFlameColor1.r, root.musicBlastFlameColor1.g, root.musicBlastFlameColor1.b, 1)
        property vector4d musicBlastFlameColor2: Qt.vector4d(root.musicBlastFlameColor2.r, root.musicBlastFlameColor2.g, root.musicBlastFlameColor2.b, 1)
        property vector4d musicBlastFlameColor3: Qt.vector4d(root.musicBlastFlameColor3.r, root.musicBlastFlameColor3.g, root.musicBlastFlameColor3.b, 1)
        property real musicVibrationStrength: root.musicVibrationStrength
        property real musicVibrateSpeed: root.musicVibrateSpeed
        property real musicRepelSway: root.musicRepelSway
        property real musicRepelFalloff: root.musicRepelFalloff
        property real musicRippleSpeed: root.musicRippleSpeed
        property real musicRippleSpacing: root.musicRippleSpacing
        property real musicSwirlSpeed: root.musicSwirlSpeed
        property real musicSwirlRadial: root.musicSwirlRadial
        property real musicShakeSpeed: root.musicShakeSpeed
        property real musicShakeBeat: root.musicShakeBeat
        property real musicWaveSpeed: root.musicWaveSpeed
        property real musicWaveSpacing: root.musicWaveSpacing
        property real musicMosaicSize: root.musicMosaicSize
        property real motionLevel: root.motionLevel
        property real motionLow: root.motionLow
        property real motionPulse: root.motionPulse
        property vector4d musicColor1: Qt.vector4d(root.musicColor1.r, root.musicColor1.g, root.musicColor1.b, 1)
        property vector4d musicColor2: Qt.vector4d(root.musicColor2.r, root.musicColor2.g, root.musicColor2.b, 1)
        property vector4d musicColor3: Qt.vector4d(root.musicColor3.r, root.musicColor3.g, root.musicColor3.b, 1)
        property vector4d musicColor4: Qt.vector4d(root.musicColor4.r, root.musicColor4.g, root.musicColor4.b, 1)
        vertexShader: "shaders/recolor.vert.qsb"
        fragmentShader: "shaders/recolor.frag.qsb"
    }
    ShaderEffectSource {
        id: ambientTexture
        sourceItem: recolor
        live: root.ambientEnabled
        hideSource: root.ambientEnabled
        visible: root.ambientEnabled
    }
    ShaderEffect {
        anchors.fill: parent
        visible: root.ambientEnabled
        property variant sourceTexture: ambientTexture
        property real ambientGate: root.ambientGate
        property real ambientTime: root.ambientTime
        property vector4d ambient1: Qt.vector4d(root.ambient1[0], root.ambient1[1], root.ambient1[2], root.ambient1[3])
        property vector4d ambient2: Qt.vector4d(root.ambient2[0], root.ambient2[1], root.ambient2[2], root.ambient2[3])
        property vector4d ambient3: Qt.vector4d(root.ambient3[0], root.ambient3[1], root.ambient3[2], root.ambient3[3])
        vertexShader: "shaders/recolor.vert.qsb"
        fragmentShader: "shaders/ambient.frag.qsb"
    }
}
