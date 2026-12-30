import QtQuick
import QtQuick.Window
import "glyphcells.js" as Cells
import "fluid.js" as Fluid
import "jelly.js" as Jelly
import "wavefield.js" as Wave
import "bodylist.js" as Bodies

// Resting picture is one PNG. Moved glyphs are redrawn on a small canvas
// around the cursor, not a fullscreen one uploaded every frame.
Item {
    id: root

    property int videoColumns: 0
    property int videoRows: 0
    // 1 edges only, 2 edges plus shading, after a conversion wrote glyph ids.
    // 0 is the luma ramp. Edge styles and random Shaded sample the index texture.
    property int renderedStyle: {
        var s = (typeof Cells.style === "number") ? Cells.style : 0
        return (s === 1 || s === 2 || s === 3) ? s : 0
    }
    property string lastAppliedReload: ""
    property bool randomGlyphs: (typeof Cells.randomGlyphs === "boolean")
                                && Cells.randomGlyphs && renderedStyle !== 1
    property bool occupancyUseful: (typeof Cells.occupancyUseful === "boolean")
                                   && Cells.occupancyUseful
    property bool tileUseful: (typeof Cells.tileUseful === "boolean") && Cells.tileUseful
    property int configuredStyle: -1
    property bool lineArt: configuredStyle === 3 || (configuredStyle < 0 && renderedStyle === 3)
    property color lineBackground: (typeof Cells.lineBackground === "string") ? Cells.lineBackground : "#ffffff"
    property color lineEdge: (typeof Cells.lineEdge === "string") ? Cells.lineEdge : "#000000"
    property bool glyphIndexed: renderedStyle === 1 || renderedStyle === 2 || renderedStyle === 3 || randomGlyphs
    property real randomSeed: (typeof Cells.randomSeed === "number") ? Cells.randomSeed : 0
    property int edgeGlyphs: (typeof Cells.glyphCount === "number" && Cells.glyphCount > 1) ? Cells.glyphCount : 17
    property int glyphSet: (typeof Cells.glyphSet === "number") ? Cells.glyphSet : 0
    property int densityLevels: (typeof Cells.levels === "number" && Cells.levels > 1) ? Cells.levels : 10
    property string glyphRamp: (typeof Cells.ramp === "string") ? Cells.ramp : " .:-=+*#%@"
    property int columns: videoMode && videoBase.sourceColumns > 0
                          ? videoBase.sourceColumns
                          : (videoColumns > 0 ? videoColumns : Cells.cols)
    property int rows: videoMode && videoBase.sourceRows > 0
                       ? videoBase.sourceRows
                       : (videoRows > 0 ? videoRows : Cells.rows)
    onColumnsChanged: fluidMaskDirty = true
    onRowsChanged: fluidMaskDirty = true
    property string chars: Cells.chars
    property var colors: Cells.colors
    property var bodies: Bodies.createList()
    // SoA arrays live on this stable list object; resetBodies() clears it.
    property var body: bodies
    property var bodyIds: bodies.ids
    property var waveField: Wave.createWave(900)
    property real pointerX: -1
    property real pointerY: -1
    property real aimX: -1
    property real aimY: -1
    property int live: 0
    property int smoothMode: 1
    property int fitMode: 1
    property int effectHue: -1
    property int imageTintHue: -1
    property bool overlayOnly: false
    property bool videoMode: false
    property url videoLoop: ""
    property url videoGlyphIndexSource: ""
    property url videoMaskSource: Qt.resolvedUrl("video-mask.png")
    property bool videoPaused: false
    property bool battery: false
    property bool covered: false
    property int batteryRate: 100
    property real batteryAccum: 0
    // Keep the videoPaused binding from main.qml intact; assigning here
    // would break fullscreen pause notifications after a loop change.
    // A fullscreen window covers the desktop. Stop the simulation instead of
    // running physics nobody can see.
    // Base music tick is 33 ms (~30 Hz). On battery the interval itself is
    // stretched, so a 30% rate wakes at ~9 Hz instead of firing at 33 ms and
    // discarding most ticks. 0 stops. AC and 100% stay at 33 ms.
    function musicTickInterval(onBattery, rate) {
        var base = 33
        if (!onBattery)
            return base
        var n = Math.round(Number(rate))
        if (!isFinite(n) || n <= 0)
            return 0
        if (n >= 100)
            return base
        return Math.max(base, Math.round(base * 100 / n))
    }
    function syncMusicBattery() {
        if (battery && batteryRate <= 0)
            resetMusic()
    }
    // Fullscreen pause and battery-stop must not accept new levels. A later
    // packet would otherwise rewrite uniforms while the ticker stays stopped.
    function musicWritesBlocked() {
        if (videoPaused)
            return true
        if (battery && musicTickInterval(true, batteryRate) <= 0)
            return true
        return false
    }
    function resetBodies() {
        bodies.clear()
        live = 0
    }
    function resetWave() {
        waveField.clear()
        waveLive = 0
    }
    function suspendMotion() {
        ticker.running = false
        resetBodies()
        resetWave()
        activeBursts = []
        burstLeft = 0
        clearFluid()
    }
    onVideoPausedChanged: if (videoPaused) { suspendMotion(); resetMusic() }
    // The pointer is over a window, not the desktop. Stop pointer physics
    // there. Do not stop music: `covered` is not wallpaper occlusion.
    // HOOK wallpaperOccluded: KWin does not report true surface visibility.
    // Leave music running under a window until that signal exists.
    onCoveredChanged: if (covered) suspendMotion()
    onBatteryChanged: root.syncMusicBattery()
    onBatteryRateChanged: root.syncMusicBattery()
    property real gradeContrast: 0
    property real gradeHue: 0
    property real gradeSaturation: 0
    property real gradeBrightness: 0
    property bool clickBurst: true
    property var fluidSolver: Fluid.createSolver()
    property var jellySolver: Jelly.createJelly()
    property bool fluidActive: false
    property bool fluidMaskDirty: true
    property real fluidLastX: -1
    property real fluidLastY: -1
    property real fluidLastTime: 0
    property real fluidLastImpact: 0
    property real fluidLastChunk: 0
    property var nearestResult: [0, 0, 1e9]
    property int fluidFrame: 0
    property real fluidAccumMs: 0
    property real fluidStepTick: 0
    property url fluidBackdropSource: ""
    onVideoModeChanged: fluidMaskDirty = true
    readonly property bool fluidRunning: mouseMode === 8 && ticker.running
    readonly property bool canvasDisplacementActive: ticker.running || fluidActive
    readonly property bool musicSignalActive: musicLevel > 0.005 || musicLow > 0.005
        || musicMid > 0.005 || musicHigh > 0.005 || musicPulse > 0.01
        || musicVoiceActive > 0.5 || musicTransient > 0.01 || musicBlastDrive > 0.01
    readonly property bool musicDisplacementActive: musicTicker.running && musicSignalActive
    // Silence must not keep the neighbor shader alive. Real audio/beat input
    // re-enables it immediately; battery/fullscreen still stop the ticker.
    // Battery rate 0 and fullscreen pause stop the ticker; stale uniforms must
    // not keep the home cell vibrating.
    readonly property bool musicMotionActive: musicDisplacementActive
    readonly property bool videoMusicActive: videoMode && !overlayOnly && musicMotionActive
    readonly property bool stillMusicActive: !videoMode && !overlayOnly && musicMotionActive
    function musicSearchRadius(levelValue, lowValue, pulseValue, powerValue, modeValue, sensitivityValue) {
        var sens = Math.max(0.25, Math.min(3.0, Number(sensitivityValue) || 1.0))
        var level = Math.max(0, Math.min(1, (Number(levelValue) || 0) * sens))
        var low = Math.max(0, Math.min(1, (Number(lowValue) || 0) * sens))
        var pulse = Math.max(0, Math.min(1, (Number(pulseValue) || 0) * sens))
        var power = Math.max(0.2, Math.min(2.5, Number(powerValue) || 1.0))
        var intensity = (Number(modeValue) > 0
            ? 0.035 + 0.22 * level + 0.30 * low + 0.65 * pulse
            : 0.06 + 0.26 * level + 0.34 * low + 0.38 * pulse) * power
        // Shader offsets are clamped to one JS unit and then use the fixed
        // displaceScale=3. Round the actual maximum reach up, capped at 3.
        return Math.max(1, Math.min(3, Math.ceil(Math.min(1, intensity) * 3)))
    }
    // Pass the inputs explicitly so Qt's binding engine tracks every level and
    // beat change, not just the ticker's running flag.
    readonly property real searchRadius: mouseMode === 8 && canvasDisplacementActive ? 2
        : (canvasDisplacementActive ? 3
            : (musicDisplacementActive
                ? musicSearchRadius(musicLevel, musicLow, musicPulse,
                                    musicVibrationStrength, musicMode, musicVibrationSensitivity)
                : 0))
    onCanvasDisplacementActiveChanged: {
        videoDisplace.requestPaint()
        videoDisplaceTex.scheduleUpdate()
    }
    property bool videoMosaic: false
    property var videoMosaicRects: []
    property var asciiRects: []
    onAsciiRectsChanged: {
        resetBodies()
        fluidMaskDirty = true
    }
    function cellAllowed(px, py) {
        if (!asciiRects || asciiRects.length === 0)
            return !overlayOnly
        if (contentW <= 0 || contentH <= 0)
            return false
        var nx = (px - contentX) / contentW
        var ny = (py - contentY) / contentH
        for (var i = 0; i < asciiRects.length; ++i) {
            var r = asciiRects[i]
            if (nx >= r[0] && nx <= r[2] && ny >= r[1] && ny <= r[3])
                return true
        }
        return false
    }
    function neonChannels(h) {
        var hh = ((h % 360) + 360) % 360 / 60
        function channel(offset) {
            var v = Math.abs((hh + offset) % 6 - 3) - 1
            return Math.max(0, Math.min(1, v))
        }
        return [channel(0), channel(4), channel(2)]
    }
    function movedColor(css, burst, displaced) {
        if (lineArt)
            return css
        if (effectHue < 0)
            return burst ? "#eaffff" : (blackAndWhite ? bwColor(css) : css)
        if (!burst && !displaced)
            return blackAndWhite ? bwColor(css) : css
        var rgb = [parseInt(css.substr(1, 2), 16) / 255,
                   parseInt(css.substr(3, 2), 16) / 255,
                   parseInt(css.substr(5, 2), 16) / 255]
        var luma = Math.max(0, Math.min(1,
            0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2]))
        var neon = neonChannels(effectHue)
        var core = 0.55 * luma * luma
        var out = []
        for (var i = 0; i < 3; ++i)
            out.push(Math.round(255 * Math.max(0, Math.min(1,
                neon[i] * (0.55 + 0.45 * luma) + core))))
        return "rgb(" + out[0] + "," + out[1] + "," + out[2] + ")"
    }
    function bwColor(css) {
        // Canvas colors bypass the recolor source path in partial mode. Apply
        // the same weighted luma at the source; repeated filtering is stable.
        if (lineArt)
            return css
        var text = String(css)
        var hex = /^#[0-9a-fA-F]{6}$/.test(text)
        var match = hex ? null : /^rgb\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)$/.exec(text)
        if (!hex && !match)
            return css
        var r = hex ? parseInt(text.substr(1, 2), 16) : parseInt(match[1], 10)
        var g = hex ? parseInt(text.substr(3, 2), 16) : parseInt(match[2], 10)
        var b = hex ? parseInt(text.substr(5, 2), 16) : parseInt(match[3], 10)
        var value = Math.round(Math.max(0, Math.min(255,
            (r * 2.000 + g * 0.300 + b * 0.110) / 2.410)))
        return "rgb(" + value + "," + value + "," + value + ")"
    }
    function drawOverlayGlyph(ctx, glyph, x, y) {
        ctx.fillText(glyph, x, y)
        // Bold does not thicken DejaVu's box-drawing glyphs in Canvas. The
        // edge atlas is a binary 16 px mask, so approximate its final stroke
        // with two extra passes instead of a supersampled canvas. Ramp glyphs
        // already match glyph_png.py's bold rendering and stay single-pass.
        if (!glyphIndexed || root.glyphRamp.indexOf(glyph) >= 0)
            return
        var spread = Math.max(0.5, ch / 16)
        ctx.fillText(glyph, x + spread, y)
        ctx.fillText(glyph, x, y + spread)
    }
    property real aspectScale: 1.0
    property real lastTick: 0
    property real lastInput: 0

    readonly property real contentW: {
        if (width <= 0 || height <= 0 || columns < 1 || rows < 1)
            return 0
        if (fitMode === 1)
            return width
        var grid = columns / rows
        var view = width / height
        return (view > grid ? height * grid : width) * aspectScale
    }
    readonly property real contentH: {
        if (width <= 0 || height <= 0 || columns < 1 || rows < 1)
            return 0
        if (fitMode === 1)
            return height
        var grid = columns / rows
        var view = width / height
        return (view > grid ? height : width / grid) * aspectScale
    }
    readonly property real contentX: (width - contentW) / 2
    readonly property real contentY: (height - contentH) / 2
    readonly property real cw: contentW / Math.max(1, columns)
    readonly property real ch: contentH / Math.max(1, rows)
    property real fontScale: (typeof Cells.fontScale === "number") ? Cells.fontScale : 1.2
    readonly property real fontPx: ch * fontScale
    property string family: (typeof Cells.fontFamily === "string") ? Cells.fontFamily : "DejaVu Sans Mono"
    property string fontWeight: (typeof Cells.fontWeight === "string") ? Cells.fontWeight : "bold"
    // Pixel values are built for a 1920 px width. fit is capped so a wrong
    // Screen.width cannot blow the canvas up to the full screen.
    readonly property real fit: {
        var w = width > 200 ? width : Screen.width
        if (!(w > 0))
            return 1
        return Math.max(0.5, Math.min(1.25, w / 1920))
    }
    property int radiusSetting: 13
    function clampRadius(v) {
        var n = Math.round(Number(v))
        if (!isFinite(n))
            return 24
        return Math.max(8, Math.min(32, n))
    }

    function clearFluid() {
        fluidActive = false
        fluidLastX = -1
        fluidLastY = -1
        fluidLastTime = 0
        fluidFrame = 0
        fluidAccumMs = 0
        fluidStepTick = 0
        if (fluidSolver)
            fluidSolver.clear()
        if (jellySolver)
            jellySolver.clear()
        fluidOverlay.visible = false
        videoDisplace.requestPaint()
    }

    function rebuildFluidMask() {
        jellySolver.resize(columns, rows)
        jellySolver.source = { chars: chars, colors: colors }
        var mask = jellySolver.mask
        mask.fill(0)
        var useUniformVideoMask = videoMode || !chars || chars.length === 0
        for (var row = 0; row < rows; ++row) {
            for (var col = 0; col < columns; ++col) {
                var cell = row * columns + col
                if (!useUniformVideoMask && chars.charAt(cell) === " ")
                    continue
                var x = contentX + (col + 0.5) * cw
                var y = contentY + (row + 0.5) * ch
                if (overlayOnly && !cellAllowed(x, y))
                    continue
                if (useUniformVideoMask || lineArt) {
                    mask[col + 1 + (row + 1) * jellySolver.stride] = 1
                    continue
                }
                var css = colors[cell] || "#000000"
                var r = parseInt(css.substr(1, 2), 16) / 255
                var g = parseInt(css.substr(3, 2), 16) / 255
                var b = parseInt(css.substr(5, 2), 16) / 255
                var luma = 0.299 * r + 0.587 * g + 0.114 * b
                mask[col + 1 + (row + 1) * jellySolver.stride]
                    = Math.max(0, Math.min(1, (luma - 0.03) / 0.75))
            }
        }
        fluidMaskDirty = false
    }

    function emitFluid(px, py, force) {
        if (mouseMode !== 8 || videoPaused || covered || contentW <= 0 || contentH <= 0)
            return
        var now = Date.now()
        if (!force && now - fluidLastTime < 16)
            return
        if (fluidSolver.columns !== columns || fluidSolver.rows !== rows) {
            fluidSolver.resize(columns, rows)
            fluidMaskDirty = true
        }
        if (fluidMaskDirty)
            rebuildFluidMask()
        var gx = (px - contentX) / Math.max(0.001, cw) + 0.5
        var gy = (py - contentY) / Math.max(0.001, ch) + 0.5
        var jellyIndex = Math.max(1, Math.min(columns, Math.floor(gx)))
                         + Math.max(1, Math.min(rows, Math.floor(gy))) * jellySolver.stride
        if (jellySolver.mask[jellyIndex] <= 0.03) {
            fluidLastTime = 0
            return
        }
        var vx = 0, vy = 0
        var dt = 1 / 30
        if (fluidLastTime > 0 && now - fluidLastTime <= 120) {
            dt = Math.max(1 / 240, Math.min(0.08, (now - fluidLastTime) / 1000))
            vx = (gx - fluidLastX) / dt
            vy = (gy - fluidLastY) / dt
        }
        vx = Math.max(-180, Math.min(180, vx))
        vy = Math.max(-180, Math.min(180, vy))
        var speed = Math.sqrt(vx * vx + vy * vy)
        var power = fluidPower()
        fluidSolver.splat(gx, gy, vx * power, vy * power,
                          (0.70 + Math.min(0.50, speed / 140)) * power)
        if (force || now - fluidLastImpact >= 24) {
            var normalX = speed > 1 ? -vx / speed : 0
            var normalY = speed > 1 ? -vy / speed : -1
            var impulse = Math.min(2.6, 0.25 + speed / 60) * power
            var allowChunk = force || (now - fluidLastChunk >= 90)
            var h = allowChunk
                ? fluidSolver.hash01((gx * 13) | 0, (gy * 17) | 0,
                                     fluidSolver.steps + (now / 80 | 0))
                : 1.0
            if (allowChunk)
                fluidLastChunk = now
            jellySolver.impact(gx, gy, normalX, normalY,
                               vx * power, vy * power, impulse, h)
            fluidLastImpact = now
        }
        fluidLastX = gx
        fluidLastY = gy
        fluidLastTime = now
        fluidActive = true
    }

    function placeFluidOverlay() {
        var jellyBounds = jellySolver.bounds
        if (!jellyBounds || contentW <= 0 || contentH <= 0) {
            fluidOverlay.visible = false
            return
        }
        var x0 = contentX + (jellyBounds.minX - 2) * cw
        var y0 = contentY + (jellyBounds.minY - 2) * ch
        var x1 = contentX + (jellyBounds.maxX + 1) * cw
        var y1 = contentY + (jellyBounds.maxY + 1) * ch
        x0 = Math.max(0, Math.floor(x0))
        y0 = Math.max(0, Math.floor(y0))
        x1 = Math.min(width, Math.ceil(x1))
        y1 = Math.min(height, Math.ceil(y1))
        if (x1 <= x0 || y1 <= y0) {
            fluidOverlay.visible = false
            return
        }
        fluidOverlay.x = x0
        fluidOverlay.y = y0
        fluidOverlay.width = x1 - x0
        fluidOverlay.height = y1 - y0
    }

    function stepFluid() {
        if (fluidMaskDirty)
            rebuildFluidMask()
        fluidSolver.step(jellySolver)
        jellySolver.update()
        fluidActive = jellySolver.activeCells.length > 0 || jellySolver.chunks.length > 0
        videoDisplace.requestPaint()
        if (!fluidActive || (!overlayOnly && !jellySolver.chunks.length)) {
            fluidOverlay.visible = false
            return
        }
        placeFluidOverlay()
        fluidOverlay.visible = true
        fluidOverlay.requestPaint()
    }

    function paintFluidDisplacement(ctx) {
        var jelly = jellySolver
        var list = jelly.activeCells
        for (var n = 0; n < list.length; ++n) {
            var k = list[n]
            var i = k % jelly.stride
            var j = (k / jelly.stride) | 0
            var dx = Math.max(-2, Math.min(2, jelly.jx[k]))
            var dy = Math.max(-2, Math.min(2, jelly.jy[k]))
            var rv = Math.round(128 + dx / 2 * 127)
            var gv = Math.round(128 + dy / 2 * 127)
            var bv = Math.round(128 * (1 - Math.min(1, jelly.hole[k])))
            ctx.fillStyle = "rgb(" + rv + "," + gv + "," + bv + ")"
            ctx.fillRect(i - 1, j - 1, 1, 1)
        }
    }

    function drawPartialJelly(ctx) {
        var jelly = jellySolver
        var list = jelly.activeCells
        if (!overlayOnly || !list.length)
            return
        ctx.font = fontWeight + " " + Math.max(7, Math.round(fontPx))
                   + "px '" + family + "'"
        ctx.textBaseline = "middle"
        for (var n = 0; n < list.length; ++n) {
            var k = list[n]
            var i = k % jelly.stride
            var j = (k / jelly.stride) | 0
            var col = i - 1, row = j - 1
            var hx = contentX + col * cw
            var hy = contentY + row * ch
            if ((jelly.hole[k] <= 0.01 && Math.abs(jelly.jx[k]) + Math.abs(jelly.jy[k]) <= 0.04)
                    || jelly.mask[k] <= 0.03
                    || !cellAllowed(hx + cw / 2, hy + ch / 2))
                continue
            if (root.lineArt) {
                ctx.globalAlpha = 1
                ctx.fillStyle = root.lineBackground
                ctx.fillRect(hx - fluidOverlay.x, hy - fluidOverlay.y, cw + 0.5, ch + 0.5)
            } else if (fluidBackdrop.status === Image.Ready) {
                var sw = fluidBackdrop.sourceSize.width
                var sh = fluidBackdrop.sourceSize.height
                ctx.globalAlpha = 1
                ctx.drawImage(fluidBackdrop, col / columns * sw, row / rows * sh,
                              sw / columns, sh / rows,
                              hx - fluidOverlay.x, hy - fluidOverlay.y, cw + 0.5, ch + 0.5)
            } else {
                ctx.globalAlpha = 1
                ctx.fillStyle = "#000000"
                ctx.fillRect(hx - fluidOverlay.x, hy - fluidOverlay.y, cw + 0.5, ch + 0.5)
            }
            var cell = row * columns + col
            var glyph = chars.charAt(cell)
            if (!glyph || glyph === " " || jelly.hole[k] > 0.72)
                continue
            var rampFill = (renderedStyle === 2 || randomGlyphs)
                           && glyphRamp.indexOf(glyph) >= 0
            var centred = glyphSet !== 0 || rampFill
            ctx.textAlign = centred ? "center" : "left"
            var x = hx + jelly.jx[k] * cw + (centred ? cw / 2 : 0) - fluidOverlay.x
            var y = hy + jelly.jy[k] * ch + ch * (centred ? 0.5 : 0.55) - fluidOverlay.y
            ctx.fillStyle = root.blackAndWhite ? root.bwColor(colors[cell]) : colors[cell]
            ctx.globalAlpha = 1 - jelly.hole[k]
            drawOverlayGlyph(ctx, glyph, x, y)
        }
        ctx.globalAlpha = 1
    }

    function drawFluidChunks(ctx) {
        var chunks = jellySolver.chunks
        if (!chunks.length)
            return
        ctx.font = fontWeight + " " + Math.max(7, Math.round(fontPx))
                   + "px '" + family + "'"
        ctx.textBaseline = "middle"
        for (var n = 0; n < chunks.length; ++n) {
            var chunk = chunks[n]
            var life = chunk.life / chunk.maxLife
            var scale = 0.6 + 0.4 * life
            ctx.save()
            ctx.translate(contentX + (chunk.x - 0.5) * cw - fluidOverlay.x,
                          contentY + (chunk.y - 0.5) * ch - fluidOverlay.y)
            ctx.rotate(chunk.rot)
            ctx.scale(scale, scale)
            ctx.globalAlpha = Math.pow(Math.max(0, life), 0.7)
            for (var p = 0; p < 25; ++p) {
                var glyph = chunk.glyphs[p]
                if (!glyph || glyph === " ")
                    continue
                var px = p % 5, py = (p / 5) | 0
                var rampFill = (renderedStyle === 2 || randomGlyphs)
                               && glyphRamp.indexOf(glyph) >= 0
                var centred = glyphSet !== 0 || rampFill
                ctx.textAlign = centred ? "center" : "left"
                ctx.fillStyle = root.blackAndWhite ? root.bwColor(chunk.colors[p]) : chunk.colors[p]
                drawOverlayGlyph(ctx, glyph,
                                 (px - 2) * cw + (centred ? cw / 2 : 0),
                                 (py - 2) * ch + ch * (centred ? 0.5 : 0.55))
            }
            ctx.restore()
        }
        ctx.globalAlpha = 1
    }
    // 48 px is the hard cap for the loop. Above that it is thousands of
    // cells per frame and plasmashell hangs.
    readonly property real radius: Math.max(6, Math.min(48, clampRadius(radiusSetting) * fit))
    readonly property int poolSize: smoothMode === 1 ? 36 : 28
    readonly property int activePool: overlayOnly ? 20 : poolSize

    function note(px, py) {
        if (videoPaused || covered)
            return
        if (contentW <= 0 || px < contentX || py < contentY
                || px > contentX + contentW || py > contentY + contentH) {
            pointerX = -1
            pointerY = -1
            aimX = -1
            aimY = -1
            if (mouseMode === 8)
                fluidLastTime = 0
            return
        }
        aimX = px
        aimY = py
        if (pointerX < 0) {
            pointerX = px
            pointerY = py
        }
        emitFluid(px, py)
        lastInput = Date.now()
        ticker.running = true
    }

    function leave() {
    }

    readonly property int pad: {
        var travel = mouseMode === 1 ? 40 : mouseMode === 3 ? 30 : mouseMode === 2 ? 16 : 8
        var need = Math.round((radius + travel * fit) * 2 + 24 * fit)
        var cap = smoothMode === 1 ? 280 : 400
        return Math.max(64, Math.min(cap, need))
    }
    onSmoothModeChanged: resetBodies()

    function placeOverlay() {
        var box = 512
        var minX = pointerX
        var minY = pointerY
        var maxX = pointerX
        var maxY = pointerY
        var ids = bodyIds
        for (var slot = 0; slot < ids.length; ++slot) {
            var i = ids[slot]
            var col = i % columns
            var row = (i / columns) | 0
            var hx = contentX + col * cw
            var hy = contentY + row * ch
            var ex = hx + body.x[i]
            var ey = hy + body.y[i]
            minX = Math.min(minX, hx - 2, ex - 2)
            minY = Math.min(minY, hy - 2, ey - 2)
            maxX = Math.max(maxX, hx + cw + 4, ex + cw + 4)
            maxY = Math.max(maxY, hy + ch + 4, ey + ch + 4)
        }
        for (var bi = 0; bi < activeBursts.length; ++bi) {
            var br = activeBursts[bi]
            if (br.left > 0 && br.r > 0) {
                minX = Math.min(minX, br.x - br.r - 4)
                minY = Math.min(minY, br.y - br.r - 4)
                maxX = Math.max(maxX, br.x + br.r + 4)
                maxY = Math.max(maxY, br.y + br.r + 4)
            }
        }
        var w, h, x, y
        if (maxX - minX <= box && maxY - minY <= box) {
            w = Math.min(box, width)
            h = Math.min(box, height)
            x = pointerX - w / 2
            y = pointerY - h / 2
            if (minX < x)
                x = minX
            if (minY < y)
                y = minY
            if (maxX > x + w)
                x = maxX - w
            if (maxY > y + h)
                y = maxY - h
        } else {
            x = minX
            y = minY
            w = maxX - minX
            h = maxY - minY
        }
        x = Math.max(0, Math.min(Math.max(0, width - 1), Math.floor(x)))
        y = Math.max(0, Math.min(Math.max(0, height - 1), Math.floor(y)))
        w = Math.max(1, Math.min(width - x, Math.ceil(w)))
        h = Math.max(1, Math.min(height - y, Math.ceil(h)))
        overlay.x = x
        overlay.y = y
        overlay.width = w
        overlay.height = h
    }

    function paintItems() {
        if (pointerX < 0 || pointerY < 0) {
            overlay.visible = false
            videoOverlay.visible = false
            return
        }
        // Scramble changes characters without moving cells. The fullscreen
        // shader only reads displacement, so its glyph-replacement overlay
        // must stay enabled outside partial conversion too.
        if (videoMode) {
            overlay.visible = false
            videoOverlay.visible = mouseMode === 6
            if (videoOverlay.visible)
                videoOverlay.requestPaint()
            return
        }
        if (!overlayOnly && mouseMode !== 6) {
            overlay.visible = false
            videoOverlay.visible = false
            return
        }
        placeOverlay()
        overlay.visible = true
        videoOverlay.visible = false
        overlay.requestPaint()
    }

    function nearest(px, py, x0, y0, x1, y1, out) {
        var vx = x1 - x0
        var vy = y1 - y0
        var len2 = vx * vx + vy * vy
        var t = 0
        if (len2 > 0.01)
            t = Math.max(0, Math.min(1, ((px - x0) * vx + (py - y0) * vy) / len2))
        var qx = x0 + t * vx
        var qy = y0 + t * vy
        var dx = px - qx
        var dy = py - qy
        out[0] = dx
        out[1] = dy
        out[2] = Math.sqrt(dx * dx + dy * dy)
        return out
    }

    property int mouseMode: 4
    property real fluidStrength: 1.8
    property real waveStrength: 1.0
    property real scrambleSpeed: 1.85
    property real glitchStrength: 2.0
    property bool musicReactive: false
    property int musicOrigin: 0
    property int musicMode: 0
    property int musicColorMode: 0
    property real musicGradient: 1.0
    property real musicColorSensitivity: 1.2
    property real musicVibrationSensitivity: 1.0
    property real musicColorStrength: 1.5
    property bool musicBlast: true
    property real musicBlastThreshold: 0.61
    property real musicBlastFlameGradient: 0.6
    property real musicBlastBase: 0.12
    property bool musicSmooth: true
    property bool glow: false
    property bool blackAndWhite: false
    property color musicBlastFlameColor1: "#ff2e05"
    property color musicBlastFlameColor2: "#ffa82e"
    property color musicBlastFlameColor3: "#fff2c7"
    property real musicVibrationStrength: 2.0
    property real musicSmoothness: 0.15
    property real musicVibrateSpeed: 1.0
    property real musicRepelSway: 1.0
    property real musicRepelFalloff: 1.0
    property real musicRippleSpeed: 1.0
    property real musicRippleSpacing: 1.0
    property real musicSwirlSpeed: 1.0
    property real musicSwirlRadial: 0.55
    property real musicShakeSpeed: 1.0
    property real musicShakeBeat: 1.0
    property real musicWaveSpeed: 1.0
    property real musicWaveSpacing: 1.0
    property real musicMosaicSize: 8.0
    property real musicDynamics: 0.5
    property real musicBassBoost: 2.2
    property color musicColor1: "#ff3939"
    property color musicColor2: "#0098ff"
    property color musicColor3: "#ff4086"
    property color musicColor4: "#a433ff"
    property real musicLevel: 0
    property real musicLow: 0
    property real musicMid: 0
    property real musicHigh: 0
    property real musicSmoothLevel: 0
    property real musicSmoothLow: 0
    property real musicSmoothMid: 0
    property real musicSmoothHigh: 0
    property real musicPulse: 0
    property real musicVoice: 0
    property real musicVoiceConfidence: 0
    property real musicVoiceActive: 0
    property real musicTransient: 0
    property real musicOnsetConfidence: 0
    property real musicBrightness: 0
    property real musicTonal: 0
    property real musicAge: 0
    property real musicBlastDrive: 0
    property real musicBlastBaseline: 0
    property real musicBlastLastTrigger: 0
    property real musicBlastWarmupUntil: 0
    property int musicBeatId: 0
    property real musicLastFrame: 0
    property real musicLastAudio: 0
    property real musicBatteryAccum: 0
    onMusicReactiveChanged: if (!musicReactive) resetMusic()

    function resetMusic() {
        musicAge = 0
        musicLevel = 0
        musicLow = 0
        musicMid = 0
        musicHigh = 0
        musicSmoothLevel = 0
        musicSmoothLow = 0
        musicSmoothMid = 0
        musicSmoothHigh = 0
        musicPulse = 0
        musicVoice = 0
        musicVoiceConfidence = 0
        musicVoiceActive = 0
        musicTransient = 0
        musicOnsetConfidence = 0
        musicBrightness = 0
        musicTonal = 0
        musicBlastDrive = 0
        musicBlastBaseline = 0
        musicBlastLastTrigger = 0
        musicBlastWarmupUntil = 0
        musicLastFrame = 0
        musicLastAudio = 0
    }

    // Leave headroom above 0.6 instead of clipping loud values to 1. Strong
    // and extremely strong signals therefore keep distinct visual amplitudes.
    function softMusicLevel(value) {
        if (value <= 0.6)
            return value
        return 0.6 + 0.4 * (1 - Math.exp(-(value - 0.6) / 0.6))
    }

    function applyAudio(audio) {
        if (!musicReactive || !audio || musicWritesBlocked())
            return
        var now = Date.now()
        var dt = musicLastAudio > 0
            ? Math.max(0.001, Math.min(0.25, (now - musicLastAudio) / 1000))
            : 1 / 30
        var smooth = musicSmooth === false
            ? 0 : Math.max(0, Math.min(1, Number(musicSmoothness) || 0))
        // Time-based one-pole attack/release, once per packet. Zero is exact
        // direct response; the global Smooth checkbox bypasses the filter.
        var alpha = smooth <= 0 ? 1 : 1 - Math.exp(-dt / (0.35 * smooth))
        var level = Number(audio.level)
        var nextLevel = isFinite(level) ? Math.max(0, Math.min(1, level)) : 0
        var rawLevel = Number(audio.levelRaw)
        var midLevel = Number(audio.mid)
        // Voice/guitar/keys live in the mid band; bass and cymbals dominate
        // the full mix and must not trigger the fire on their own.
        var nextBlastLevel = isFinite(midLevel)
            ? Math.max(0, Math.min(1, midLevel))
            : (isFinite(rawLevel)
                ? Math.max(0, Math.min(1, rawLevel)) : nextLevel)
        var voiceConfidence = Number(audio.voiceConfidence)
        if (audio.voiceNative === true && isFinite(voiceConfidence) && voiceConfidence > 0.01) {
            var voice = Number(audio.voice)
            var voiceLevel = isFinite(voice) ? Math.max(0, Math.min(1, voice)) : 0
            // Native voice/VAD can add a speech-driven jump, but the native
            // mid band must still drive flames for instruments and sudden
            // non-speech sounds. Cava keeps its old mid-band behavior.
            nextBlastLevel = Math.max(
                nextBlastLevel, voiceLevel * Math.min(1, voiceConfidence * 1.5))
        }
        var nextVoice = isFinite(Number(audio.voice)) ? Math.max(0, Math.min(1, Number(audio.voice))) : 0
        var nextVoiceConf = isFinite(voiceConfidence) ? Math.max(0, Math.min(1, voiceConfidence)) : 0
        var nextVoiceActive = audio.voiceActive === true ? 1 : 0
        var nextTransient = isFinite(Number(audio.transient)) ? Math.max(0, Math.min(1, Number(audio.transient))) : 0
        var nextOnsetConf = isFinite(Number(audio.onsetConfidence)) ? Math.max(0, Math.min(1, Number(audio.onsetConfidence))) : 0
        var nextBrightness = isFinite(Number(audio.brightness)) ? Math.max(0, Math.min(1, Number(audio.brightness))) : 0
        var nextTonal = isFinite(Number(audio.tonal)) ? Math.max(0, Math.min(1, Number(audio.tonal))) : 0
        if (Math.abs(nextVoice - (musicVoice || 0)) > 1 / 255 || (nextVoice === 0 && musicVoice !== 0))
            musicVoice = nextVoice
        if (Math.abs(nextVoiceConf - (musicVoiceConfidence || 0)) > 1 / 255 || (nextVoiceConf === 0 && musicVoiceConfidence !== 0))
            musicVoiceConfidence = nextVoiceConf
        if (musicVoiceActive !== nextVoiceActive)
            musicVoiceActive = nextVoiceActive
        if (Math.abs(nextTransient - (musicTransient || 0)) > 1 / 255 || (nextTransient === 0 && musicTransient !== 0))
            musicTransient = nextTransient
        if (Math.abs(nextOnsetConf - (musicOnsetConfidence || 0)) > 1 / 255 || (nextOnsetConf === 0 && musicOnsetConfidence !== 0))
            musicOnsetConfidence = nextOnsetConf
        if (Math.abs(nextBrightness - (musicBrightness || 0)) > 1 / 255 || (nextBrightness === 0 && musicBrightness !== 0))
            musicBrightness = nextBrightness
        if (Math.abs(nextTonal - (musicTonal || 0)) > 1 / 255 || (nextTonal === 0 && musicTonal !== 0))
            musicTonal = nextTonal
        var low = Number(audio.low)
        var nextLow = isFinite(low) ? Math.max(0, Math.min(1, low)) : 0
        var mid = Number(audio.mid)
        var nextMid = isFinite(mid) ? Math.max(0, Math.min(1, mid)) : 0
        var high = Number(audio.high)
        var nextHigh = isFinite(high) ? Math.max(0, Math.min(1, high)) : 0
        musicSmoothLevel += (nextLevel - musicSmoothLevel) * alpha
        musicSmoothLow += (nextLow - musicSmoothLow) * alpha
        musicSmoothMid += (nextMid - musicSmoothMid) * alpha
        musicSmoothHigh += (nextHigh - musicSmoothHigh) * alpha
        var dynamics = Math.max(0, Math.min(1, Number(musicDynamics)))
        var exponent = 1 + dynamics
        var bassBoost = Math.max(0.5, Math.min(2.5, Number(musicBassBoost)))
        var shapedLevel = softMusicLevel(Math.pow(Math.max(0, Math.min(1, musicSmoothLevel)), exponent))
        var shapedLow = softMusicLevel(Math.pow(Math.max(0, Math.min(1, musicSmoothLow)), exponent) * bassBoost)
        var shapedMid = softMusicLevel(Math.pow(Math.max(0, Math.min(1, musicSmoothMid)), exponent))
        var shapedHigh = softMusicLevel(Math.pow(Math.max(0, Math.min(1, musicSmoothHigh)), exponent))
        var hadAudio = musicLastAudio > 0 && now - musicLastAudio <= 250
        // Trigger on a sudden jump in the mid (voice) band, not on absolute
        // loudness and not on the smoothed visual level. A slow ramp changes
        // only a fraction per packet and must not fire the blast.
        if (!hadAudio) {
            musicBlastBaseline = nextBlastLevel
            musicBlastWarmupUntil = now + 300
        } else if (musicBlast) {
            var blastThreshold = Math.max(0.1, Math.min(0.99, Number(musicBlastThreshold) || 0.61))
            var baseValue = Number(musicBlastBase)
            var blastBase = isFinite(baseValue)
                ? Math.max(0.0, Math.min(0.5, baseValue)) : 0.12
            // Relative change against the previous raw packet: audible jumps
            // still trigger at the low RMS levels typical for music, while a
            // slow ramp changes only a small fraction per packet.
            var baseline = Math.max(0.02, musicBlastBaseline)
            var delta = nextBlastLevel - baseline
            var jump = delta / baseline
            // A relative jump alone would fire on quiet noise (0.05 -> 0.09).
            // Require a real loud onset too: a minimum level and a minimum
            // absolute packet-to-packet rise.
            if (now >= musicBlastWarmupUntil && baseline >= blastBase
                    && nextBlastLevel >= blastBase && nextLevel >= 0.18
                    && delta >= 0.05 && jump >= blastThreshold
                    && now - musicBlastLastTrigger >= 280) {
                var power = Math.min(1, 0.75 + 0.25 * Math.min(1, jump / Math.max(0.1, blastThreshold * 2)))
                musicBlastDrive = Math.max(musicBlastDrive, power)
                musicBlastLastTrigger = now
            }
            // Rolling EMA baseline so a 2-packet (~90 ms) vocal/mid rise still
            // produces a clean relative jump instead of being absorbed in 1 step.
            musicBlastBaseline = musicBlastBaseline + (nextBlastLevel - musicBlastBaseline) * 0.65
        } else {
            musicBlastDrive = 0
            musicBlastBaseline = nextBlastLevel
        }
        // One 8-bit level of deadband avoids redundant QML/uniform churn from
        // steady Cava values. Beat handling below is deliberately not gated.
        if (Math.abs(shapedLevel - musicLevel) > 1 / 255)
            musicLevel = shapedLevel
        if (Math.abs(shapedLow - musicLow) > 1 / 255)
            musicLow = shapedLow
        if (Math.abs(shapedMid - musicMid) > 1 / 255)
            musicMid = shapedMid
        if (Math.abs(shapedHigh - musicHigh) > 1 / 255)
            musicHigh = shapedHigh
        musicLastAudio = now
        var beat = Number(audio.beat) || 0
        if (audio.pulse === true || (beat > 0 && beat !== musicBeatId)) {
            musicBeatId = beat
            musicPulse = (audio.voiceNative === true && audio.onsetConfidence !== undefined)
                ? Math.max(0.35, nextOnsetConf) : 1.0
            musicLastFrame = 0
        }
        // Shader uniforms repaint music without a Canvas texture upload.
    }

    function fluidPower() {
        var n = Number(fluidStrength)
        return isFinite(n) ? Math.max(0.5, Math.min(2.5, n)) : 1.8
    }
    function wavePower() {
        var n = Number(waveStrength)
        return isFinite(n) ? Math.max(0.5, Math.min(2.5, n)) : 1.0
    }
    function scramblePower() {
        var n = Number(scrambleSpeed)
        return isFinite(n) ? Math.max(0.25, Math.min(3.0, n)) : 1.85
    }
    function glitchPower() {
        var n = Number(glitchStrength)
        return isFinite(n) ? Math.max(0.5, Math.min(2.5, n)) : 2.0
    }
    onMouseModeChanged: {
        resetBodies()
        resetWave()
        clearFluid()
    }

    function physics() {
        if (mouseMode === 8) {
            var nowF = Date.now()
            var fdt = fluidStepTick > 0 ? Math.max(4, Math.min(50, nowF - fluidStepTick)) : 33.33
            fluidStepTick = nowF
            fluidAccumMs += fdt
            if (fluidAccumMs >= 33.33) {
                fluidAccumMs = Math.min(fluidAccumMs - 33.33, 33.33)
                stepFluid()
            }
            return
        }
        var hasPointer = pointerX >= 0 && pointerY >= 0
        if (!hasPointer && live <= 0 && waveLive <= 0 && burstLeft <= 0)
            return
        var x0 = pointerX
        var y0 = pointerY
        var x1 = aimX >= 0 ? aimX : pointerX
        var y1 = aimY >= 0 ? aimY : pointerY
        if (hasPointer) {
            pointerX = x1
            pointerY = y1
        }
        var nowMs = Date.now()
        var dt = lastTick > 0 ? Math.max(8, Math.min(34, nowMs - lastTick)) : 8
        lastTick = nowMs
        var step = dt / 16
        var R = radius
        if (!(R >= 6 && R <= 48))
            R = 16
        var damp = Math.pow(0.84, step)
        var pushing = hasPointer && (nowMs - lastInput < 160)
        var gx = contentX
        var gy = contentY
        var gcw = cw
        var gch = ch
        var spring = 0.085
        var cap = 8 * fit
        if (mouseMode === 1) {
            spring = 0.015
            cap = 40 * fit
        } else if (mouseMode === 2) {
            spring = 0.04
            cap = 16 * fit
        } else if (mouseMode === 3) {
            spring = 0.02
            cap = 30 * fit
        }
        if (mouseMode === 4)
            cap = 14 * fit * glitchPower()
        else if (mouseMode === 6)
            cap = 14 * fit
        else if (mouseMode === 5)
            cap = 36 * fit
        var cap2 = cap * cap
        var glitch = mouseMode === 4 ? glitchPower() : 0
        var cycle = mouseMode === 6 ? 50 / scramblePower() : 1
        var ramp = root.glyphRamp
        var farDist = R + 40 * fit
        var invWaveLen = 1 / Math.max(8, 12 * fit)
        var ringRadius = mouseMode === 5 ? (nowMs / 7) % (R + 24 * fit) : 0
        var ringBand = 8 * fit
        var springStep = -spring * step

        var ids = bodyIds
        for (var slot = ids.length - 1; slot >= 0; --slot) {
            var i2 = ids[slot]
            var col = i2 % columns
            var row = (i2 / columns) | 0
            var px = gx + col * gcw + gcw / 2
            var py = gy + row * gch + gch / 2
            var hit = hasPointer ? nearest(px, py, x0, y0, x1, y1, nearestResult) : null
            var d = hasPointer ? hit[2] : 1e9
            if (d < R && d > 0.001 && pushing) {
                var nx = hit[0] / d
                var ny = hit[1] / d
                var force = 1.4 * fit * step * (1 - d / R)
                if (mouseMode === 1) {
                    var pull = 3.6 * fit * step
                    body.vx[i2] -= nx * pull
                    body.vy[i2] -= ny * pull
                    body.ch[i2] = ""
                } else if (mouseMode === 2) {
                    var amp = 14 * fit * (1 - d / R)
                    var wave = Math.sin(nowMs / 160 - d * invWaveLen)
                    body.x[i2] = nx * amp * wave
                    body.y[i2] = ny * amp * wave
                    body.vx[i2] = 0
                    body.vy[i2] = 0
                    body.ch[i2] = ""
                } else if (mouseMode === 3) {
                    var spin = 4.2 * fit * step
                    body.vx[i2] += -ny * spin
                    body.vy[i2] += nx * spin
                    body.vx[i2] -= nx * 0.6 * fit * step
                    body.vy[i2] -= ny * 0.6 * fit * step
                    body.ch[i2] = ""
                } else if (mouseMode === 4) {
                    body.x[i2] = (Math.random() * 2 - 1) * 12 * fit * glitch
                    body.y[i2] = (Math.random() * 2 - 1) * 4 * fit * glitch
                    body.vx[i2] = 0
                    body.vy[i2] = 0
                    body.ch[i2] = ramp.charAt((Math.random() * ramp.length) | 0)
                } else if (mouseMode === 5) {
                    if (Math.abs(d - ringRadius) < ringBand) {
                        body.vx[i2] += nx * 7 * fit * step
                        body.vy[i2] += ny * 7 * fit * step
                    }
                    body.ch[i2] = ""
                } else if (mouseMode === 6) {
                    body.x[i2] = 0
                    body.y[i2] = 0
                    body.vx[i2] = 0
                    body.vy[i2] = 0
                    body.ch[i2] = ramp.charAt(((nowMs / cycle + i2) | 0) % ramp.length)
                } else if (mouseMode !== 7) {
                    body.vx[i2] += nx * force
                    body.vy[i2] += ny * force
                    body.ch[i2] = ""
                }
            }
            var isBurstBody = body.burst[i2] !== 0
            if (isBurstBody || (mouseMode !== 2 && mouseMode !== 4 && mouseMode !== 6)) {
                body.vx[i2] += springStep * body.x[i2]
                body.vy[i2] += springStep * body.y[i2]
                body.vx[i2] *= damp
                body.vy[i2] *= damp
                body.x[i2] += body.vx[i2]
                body.y[i2] += body.vy[i2]
            }
            var bx = body.x[i2]
            var by = body.y[i2]
            var off2 = bx * bx + by * by
            if (off2 > cap2) {
                var off = Math.sqrt(off2)
                var invOff = cap / off
                body.x[i2] = bx * invOff
                body.y[i2] = by * invOff
                body.vx[i2] *= 0.5
                body.vy[i2] *= 0.5
                off2 = cap2
            }
            var settled = off2 < 0.1225 && Math.abs(body.vx[i2]) + Math.abs(body.vy[i2]) < 0.35
            var far = d > farDist
            var crowded = isBurstBody
                ? (live >= activePool + 260 && d > R + 8)
                : (live >= activePool && d > R + 8)
            if ((settled && (far || (isBurstBody && (!pushing || d > R)))) || crowded) {
                bodies.removeSlot(slot)
                live = bodies.live
            }
        }
        if (live < 0)
            live = 0

        if (hasPointer) {
            var minX = Math.min(x0, x1) - R
            var maxX = Math.max(x0, x1) + R
            var minY = Math.min(y0, y1) - R
            var maxY = Math.max(y0, y1) + R
            var c0 = Math.max(0, Math.floor((minX - gx) / gcw))
            var c1 = Math.min(columns - 1, Math.floor((maxX - gx) / gcw))
            var r0 = Math.max(0, Math.floor((minY - gy) / gch))
            var r1 = Math.min(rows - 1, Math.floor((maxY - gy) / gch))
            for (var r = r0; r <= r1; ++r) {
                for (var c = c0; c <= c1; ++c) {
                    if (smoothMode === 0 && ((c + r) & 1))
                        continue
                    if (live >= activePool)
                        break
                    var i = r * columns + c
                    if (bodies.has(i))
                        continue
                    var cx = gx + c * gcw + gcw / 2
                    var cy = gy + r * gch + gch / 2
                    if (!cellAllowed(cx, cy))
                        continue
                    if (nearest(cx, cy, x0, y0, x1, y1, nearestResult)[2] < R) {
                        bodies.put(i)
                        live = bodies.live
                    }
                }
            }
        }
        stepBurst(step)
        if (videoMode || !overlayOnly)
            videoDisplace.requestPaint()
        paintItems()
    }
    property var activeBursts: []
    property real burstX: -1
    property real burstY: -1
    property real burstR: 0
    property real burstSpeed: 18
    property real burstLimit: 1600
    property int burstLeft: 0

    function click(x, y) {
        if (videoPaused || covered)
            return
        pointerX = x
        pointerY = y
        aimX = x
        aimY = y
        lastInput = Date.now()
        if (mouseMode === 8) {
            emitFluid(x, y, true)
            var gx = (x - contentX) / Math.max(0.001, cw) + 0.5
            var gy = (y - contentY) / Math.max(0.001, ch) + 0.5
            var k = Math.max(1, Math.min(columns, Math.floor(gx)))
                    + Math.max(1, Math.min(rows, Math.floor(gy))) * jellySolver.stride
            if (jellySolver.mask[k] > 0.03) {
                var power = fluidPower()
                jellySolver.impact(gx, gy, 0, -1, 0, -15 * power, 1.7 * power, 0)
            }
        }
        if (clickBurst && mouseMode !== 8)
            burst(x, y)
        ticker.running = true
    }

    function burst(x, y) {
        var speed = Math.max(width, height) * 1.15 / 70
        var limit = Math.sqrt(width * width + height * height)
        var list = activeBursts
        if (list.length >= 4)
            list.shift()
        list.push({ x: x, y: y, r: 10, left: 80, speed: speed, limit: limit })
        activeBursts = list
        burstX = x
        burstY = y
        burstR = 10
        burstSpeed = speed
        burstLimit = limit
        burstLeft = 80
        ticker.running = true
    }

    function stepBurst(step) {
        if (mouseMode === 7)
            stepWave()
        else if (waveLive > 0)
            resetWave()
        if (activeBursts.length <= 0) {
            burstLeft = 0
            return
        }
        var dtStep = step > 0 ? step : 1
        var bgx = contentX
        var bgy = contentY
        var bgcw = cw
        var bgch = ch
        var kicked = 0
        var nextBursts = []
        var maxLeft = 0
        for (var bi = 0; bi < activeBursts.length; ++bi) {
            var b = activeBursts[bi]
            var advance = Math.max(8, b.speed) * dtStep
            var band = Math.max(18 * fit, advance * 1.6)
            var minX = b.x - b.r - band
            var maxX = b.x + b.r + band
            var minY = b.y - b.r - band
            var maxY = b.y + b.r + band
            var c0 = Math.max(0, Math.floor((minX - bgx) / bgcw))
            var c1 = Math.min(columns - 1, Math.floor((maxX - bgx) / bgcw))
            var r0 = Math.max(0, Math.floor((minY - bgy) / bgch))
            var r1 = Math.min(rows - 1, Math.floor((maxY - bgy) / bgch))
            var minR = Math.max(1, b.r - band)
            var maxR = b.r + band
            var minR2 = minR * minR
            var maxR2 = maxR * maxR
            var invLimit = 1 / Math.max(1, b.limit)
            var burstScale = fit * (1 + b.r * invLimit)
            for (var r = r0; r <= r1; ++r) {
                for (var c = c0; c <= c1; ++c) {
                    if (kicked > 260 || live >= activePool + 260)
                        break
                    var cx = bgx + c * bgcw + bgcw / 2
                    var cy = bgy + r * bgch + bgch / 2
                    var dx = cx - b.x
                    var dy = cy - b.y
                    var dist2 = dx * dx + dy * dy
                    if (dist2 < minR2 || dist2 > maxR2)
                        continue
                    if (!cellAllowed(cx, cy))
                        continue
                    var dist = Math.sqrt(dist2)
                    var i = r * columns + c
                    if (!bodies.has(i)) {
                        bodies.put(i)
                        live = bodies.live
                    }
                    bodies.burst[i] = 1
                    var invDist = 1 / dist
                    var nx = dx * invDist
                    var ny = dy * invDist
                    var away = 1 - Math.min(1, dist * invLimit)
                    var impulse = (16 + 12 * away) * burstScale
                    bodies.vx[i] += nx * impulse
                    bodies.vy[i] += ny * impulse
                    if (mouseMode === 7 && waveLive < waveCap - 128)
                        waveImpulse(c, r, 1.6)
                    kicked++
                }
            }
            b.r += advance
            b.left -= dtStep
            if (b.left > 0 && b.r <= b.limit + band) {
                nextBursts.push(b)
                if (b.left > maxLeft)
                    maxLeft = b.left
            }
        }
        activeBursts = nextBursts
        burstLeft = Math.ceil(maxLeft)
        if (nextBursts.length > 0) {
            var last = nextBursts[nextBursts.length - 1]
            burstX = last.x
            burstY = last.y
            burstR = last.r
        } else {
            burstR = 0
        }
    }
    property int waveLive: 0
    readonly property int waveCap: 900
    // Reused by the Wave canvas. writeOffset fills it; do not hold it across calls.
    property var waveOff: [0, 0]

    function waveImpulse(col, row, amount) {
        // A video-grid or applyCells resize clears the wave. See wavefield.ensure.
        if (waveField.ensure(columns, rows))
            waveLive = 0
        waveField.impulse(col, row, amount * wavePower())
        waveLive = waveField.count
    }

    function waveOffset(col, row) {
        if (waveField.ensure(columns, rows))
            waveLive = 0
        return waveField.writeOffset(col, row, waveOff)
    }

    function stepWave() {
        waveField.ensure(columns, rows)
        if (Date.now() - lastInput < 160 && pointerX >= 0 && !overlayOnly && columns > 0) {
            var gx = contentX
            var gy = contentY
            var gcw = Math.max(0.001, cw)
            var gch = Math.max(0.001, ch)
            waveImpulse(Math.floor((pointerX - gx) / gcw), Math.floor((pointerY - gy) / gch), 0.45)
        }
        if (waveField.count <= 0) {
            waveLive = 0
            return
        }
        waveField.step()
        waveLive = waveField.count
    }



    Timer {
        id: musicTicker
        // Cava supplies 30 Hz updates. The interval is the cadence: on battery
        // it lengthens, and dt below follows wall time so pulse decay and
        // colour phase do not run slow just because ticks are rarer.
        interval: {
            var ms = root.musicTickInterval(root.battery, root.batteryRate)
            return ms > 0 ? ms : 33
        }
        repeat: true
        running: root.musicReactive && !root.videoPaused
                 && root.musicSignalActive
                 && root.musicTickInterval(root.battery, root.batteryRate) > 0
        onTriggered: {
            var now = Date.now()
            var cap = Math.max(0.05, interval / 1000)
            var dt = root.musicLastFrame > 0
                ? Math.max(0.008, Math.min(cap, (now - root.musicLastFrame) / 1000))
                : Math.min(cap, interval / 1000)
            root.musicLastFrame = now
            root.musicAge += dt
            var smoothOn = root.musicSmooth !== false
            var smoothValue = Math.max(0.0, Math.min(1.0,
                isFinite(Number(root.musicSmoothness))
                    ? Number(root.musicSmoothness) : 0.15))
            var releaseRate = 0.6 + (1.0 - smoothValue) * 2.5
            // Faster beat release keeps pulses visible without letting fast
            // bass hits hold the Repel effect permanently high.
            if (root.musicPulse > 0)
                root.musicPulse *= Math.exp(-dt * (smoothOn ? releaseRate : 7.5))
            if (root.musicBlastDrive > 0)
                root.musicBlastDrive *= Math.exp(-dt * 2.5)
            if (root.musicTransient > 0)
                root.musicTransient *= Math.exp(-dt * 6.0)
            if (root.musicLastAudio > 0 && now - root.musicLastAudio > 250) {
                if (smoothOn) {
                    var decay = Math.exp(-dt * releaseRate)
                    root.musicLevel *= decay
                    root.musicLow *= decay
                    root.musicMid *= decay
                    root.musicHigh *= decay
                    root.musicSmoothLevel *= decay
                    root.musicSmoothLow *= decay
                    root.musicSmoothMid *= decay
                    root.musicSmoothHigh *= decay
                } else {
                    root.musicLevel = 0
                    root.musicLow = 0
                    root.musicMid = 0
                    root.musicHigh = 0
                    root.musicSmoothLevel = 0
                    root.musicSmoothLow = 0
                    root.musicSmoothMid = 0
                    root.musicSmoothHigh = 0
                    root.musicPulse = 0
                }
                // Fire and vocal/transient descriptors cut off cleanly when audio stops.
                root.musicBlastDrive = 0
                root.musicBlastBaseline = 0
                root.musicBlastLastTrigger = 0
                root.musicBlastWarmupUntil = 0
                root.musicVoiceActive = 0
                root.musicTransient = 0
                root.musicBrightness = 0
                root.musicTonal = 0
            }
            if (root.musicLevel < 0.005)
                root.musicLevel = 0
            if (root.musicLow < 0.005)
                root.musicLow = 0
            if (root.musicMid < 0.005)
                root.musicMid = 0
            if (root.musicHigh < 0.005)
                root.musicHigh = 0
            if (root.musicPulse < 0.01)
                root.musicPulse = 0
            if (root.musicBlastDrive < 0.01)
                root.musicBlastDrive = 0
            if (root.musicTransient < 0.01)
                root.musicTransient = 0
            if (!root.musicSignalActive) {
                root.musicAge = 0
                root.musicLastFrame = 0
            }
        }
    }

    // Letterbox only. A stretched picture covers the item, so a fullscreen
    // fill behind it would be a wasted write. Partial conversion keeps the
    // photo and draws no stage. Until the content size is known, one fill
    // hides the desktop.
    readonly property color stageColor: lineArt ? lineBackground : "#000000"
    readonly property bool pictureReady: videoMode ? videoBase.pictureReady : stillBase.pictureReady
    readonly property bool stageReady: !overlayOnly && contentW > 1 && contentH > 1 && pictureReady
    Rectangle {
        anchors.fill: parent
        z: 1
        color: root.stageColor
        // Above the picture until the first color and atlas frame is ready,
        // so a slow or missing texture cannot show the desktop through the center.
        visible: !root.overlayOnly && !root.stageReady
    }
    Rectangle {
        x: 0; y: 0
        width: Math.max(0, root.contentX)
        height: parent.height
        color: root.stageColor
        visible: root.stageReady && root.contentX > 0.5
    }
    Rectangle {
        x: root.contentX + root.contentW
        y: 0
        width: Math.max(0, root.width - root.contentX - root.contentW)
        height: parent.height
        color: root.stageColor
        visible: root.stageReady && width > 0.5
    }
    Rectangle {
        x: root.contentX
        y: 0
        width: Math.max(0, root.contentW)
        height: Math.max(0, root.contentY)
        color: root.stageColor
        visible: root.stageReady && root.contentY > 0.5
    }
    Rectangle {
        x: root.contentX
        y: root.contentY + root.contentH
        width: Math.max(0, root.contentW)
        height: Math.max(0, root.height - root.contentY - root.contentH)
        color: root.stageColor
        visible: root.stageReady && height > 0.5
    }

    Canvas {
        id: videoDisplace
        x: -4096
        width: Math.max(1, root.columns)
        height: Math.max(1, root.rows)
        visible: true
        opacity: 0.01
        renderStrategy: Canvas.Immediate
        onPaint: {
            var ctx = getContext("2d")
            ctx.fillStyle = "#808080"
            ctx.fillRect(0, 0, width, height)
            if (root.width <= 0 || root.height <= 0 || root.overlayOnly)
                return
            if (root.mouseMode === 8) {
                root.paintFluidDisplacement(ctx)
                videoDisplaceTex.scheduleUpdate()
                return
            }
            var scale = 3.0
            var pcw = root.videoMode ? root.width / Math.max(1, root.columns) : Math.max(0.001, root.cw)
            var pch = root.videoMode ? root.height / Math.max(1, root.rows) : Math.max(0.001, root.ch)
            var ids = root.bodyIds
            for (var n = 0; n < ids.length; ++n) {
                var i = ids[n]
                var b = root.body
                var col = i % root.columns
                var row = (i / root.columns) | 0
                if (col < 0 || row < 0 || col >= width || row >= height)
                    continue
                var ox = Math.max(-scale, Math.min(scale, b.x[i] / pcw))
                var oy = Math.max(-scale, Math.min(scale, b.y[i] / pch))
                var rv = Math.round(128 + ox / scale * 127)
                var gv = Math.round(128 + oy / scale * 127)
                ctx.fillStyle = "rgb(" + rv + "," + gv + ",255)"
                ctx.fillRect(col, row, 1, 1)
            }
            var waveIds = root.waveField.ids()
            for (var wn = 0; wn < waveIds.length; ++wn) {
                var wi = waveIds[wn]
                var wc = wi % root.columns
                var wr = (wi / root.columns) | 0
                if (wc < 0 || wr < 0 || wc >= width || wr >= height)
                    continue
                var off = root.waveOffset(wc, wr)
                var wb = root.bodies.has(wi)
                var bx = wb ? root.body.x[wi] / pcw : 0
                var by = wb ? root.body.y[wi] / pch : 0
                var wox = Math.max(-scale, Math.min(scale, bx + off[0]))
                var woy = Math.max(-scale, Math.min(scale, by + off[1]))
                var wrv = Math.round(128 + wox / scale * 127)
                var wgv = Math.round(128 + woy / scale * 127)
                ctx.fillStyle = "rgb(" + wrv + "," + wgv + ",255)"
                ctx.fillRect(wc, wr, 1, 1)
            }
            // Update only after the complete displacement canvas was painted.
            // A permanently live source can expose an intermediate texture
            // during pointer repaints and flip the glyph field visibly.
            videoDisplaceTex.scheduleUpdate()
        }
    }
    ShaderEffectSource {
        id: videoDisplaceTex
        x: -4096
        opacity: 0.01
        sourceItem: videoDisplace
        width: Math.max(1, root.columns)
        height: Math.max(1, root.rows)
        textureSize: Qt.size(Math.max(1, root.columns), Math.max(1, root.rows))
        live: false
        hideSource: true
        smooth: false
    }

    VideoField {
        id: videoBase
        x: root.contentX
        y: root.contentY
        width: Math.max(1, root.contentW)
        height: Math.max(1, root.contentH)
        visible: root.videoMode && !root.overlayOnly && videoBase.pictureReady
        colorSource: root.videoLoop
        maskSource: root.videoMaskSource
        atlasSource: root.lineArt ? "edge-atlas.png" : "density-atlas.png"
        atlasMode: 1
        atlasLevels: root.lineArt ? root.edgeGlyphs : root.densityLevels
        glyphMode: root.lineArt ? 1 : (root.randomGlyphs ? 2 : 0)
        glyphIndexSource: root.lineArt ? root.videoGlyphIndexSource : ""
        glyphIndexAnimated: true
        randomSeed: root.randomSeed / 4294967296.0
        holeMode: root.mouseMode === 8 ? 1 : 0
        lineArt: root.lineArt ? 1 : 0
        lineBackground: root.lineBackground
        lineEdge: root.lineEdge
        columns: root.columns
        rows: root.rows
        fitMode: root.fitMode
        effectHue: root.effectHue
        audioLevel: root.videoMusicActive ? root.musicLevel : 0
        audioLow: root.videoMusicActive ? root.musicLow : 0
        audioMid: root.videoMusicActive ? root.musicMid : 0
        audioHigh: root.videoMusicActive ? root.musicHigh : 0
        audioPulse: root.videoMusicActive ? root.musicPulse : 0
        audioVoiceActive: root.videoMusicActive ? root.musicVoiceActive : 0
        audioTransient: root.videoMusicActive ? root.musicTransient : 0
        audioBrightness: root.videoMusicActive ? root.musicBrightness : 0
        audioTonal: root.videoMusicActive ? root.musicTonal : 0
        audioTime: root.videoMusicActive ? root.musicAge : 0
        audioOrigin: root.musicOrigin
        musicMode: root.musicMode
        musicActive: root.musicMotionActive
        musicColorMode: root.musicReactive && root.videoMusicActive ? root.musicColorMode : 0
        musicGradient: root.musicGradient
        musicColorSensitivity: root.musicColorSensitivity
        musicColorStrength: root.musicColorStrength
        musicBlast: root.musicBlast
        musicBlastDrive: root.musicBlastDrive
        musicBlastFlameGradient: root.musicBlastFlameGradient
        glow: root.glow
        blackAndWhite: root.blackAndWhite
        musicBlastFlameColor1: root.musicBlastFlameColor1
        musicBlastFlameColor2: root.musicBlastFlameColor2
        musicBlastFlameColor3: root.musicBlastFlameColor3
        musicVibrationStrength: root.musicVibrationStrength
        musicVibrateSpeed: root.musicVibrateSpeed
        musicRepelSway: root.musicRepelSway
        musicRepelFalloff: root.musicRepelFalloff
        musicRippleSpeed: root.musicRippleSpeed
        musicRippleSpacing: root.musicRippleSpacing
        musicSwirlSpeed: root.musicSwirlSpeed
        musicSwirlRadial: root.musicSwirlRadial
        musicShakeSpeed: root.musicShakeSpeed
        musicShakeBeat: root.musicShakeBeat
        musicWaveSpeed: root.musicWaveSpeed
        musicWaveSpacing: root.musicWaveSpacing
        musicMosaicSize: root.musicMosaicSize
        motionLevel: root.videoMusicActive ? Math.min(1, root.musicLevel * root.musicVibrationSensitivity) : 0
        motionLow: root.videoMusicActive ? Math.min(1, root.musicLow * root.musicVibrationSensitivity) : 0
        motionPulse: root.videoMusicActive ? Math.min(1, root.musicPulse * root.musicVibrationSensitivity) : 0
        musicColor1: root.musicColor1
        musicColor2: root.musicColor2
        musicColor3: root.musicColor3
        musicColor4: root.musicColor4
        gradeContrast: root.gradeContrast
        gradeHue: root.gradeHue
        gradeSaturation: root.gradeSaturation
        gradeBrightness: root.gradeBrightness
        paused: root.videoPaused
        mosaicEnabled: root.videoMosaic
        mosaicRects: root.videoMosaicRects
        displaceSource: videoDisplaceTex
        displaceScale: root.mouseMode === 8 ? 2.0 : 3.0
        canvasDisplacementActive: root.canvasDisplacementActive
        searchRadius: root.videoMode && !root.overlayOnly ? root.searchRadius : 0
        occupancyEnabled: false
    }

    VideoField {
        id: stillBase
        x: root.contentX
        y: root.contentY
        width: Math.max(1, root.contentW)
        height: Math.max(1, root.contentH)
        visible: !root.videoMode && !root.overlayOnly && root.contentW > 1 && stillBase.pictureReady
        colorSource: "cell-color.png"
        lutSource: "static-lut.png"
        nearestColor: true
        maskSource: root.videoMaskSource
        atlasSource: (root.renderedStyle === 1 || root.renderedStyle === 2 || root.renderedStyle === 3)
                     ? "edge-atlas.png" : "density-atlas.png"
        atlasMode: 1
        atlasLevels: (root.renderedStyle === 1 || root.renderedStyle === 2 || root.renderedStyle === 3)
                     ? Math.max(2, root.edgeGlyphs) : root.densityLevels
        glyphMode: root.glyphIndexed ? 1 : 0
        glyphIndexAnimated: false
        holeMode: root.mouseMode === 8 ? 1 : 0
        lineArt: root.lineArt ? 1 : 0
        lineBackground: root.lineBackground
        lineEdge: root.lineEdge
        glyphIndexSource: root.glyphIndexed ? "glyph-index.png" : ""
        columns: root.columns
        rows: root.rows
        fitMode: 1
        effectHue: root.effectHue
        // Static image only. Video keeps tintHue at -1; the dialog writes
        // ImageTint on Apply, and this binding is what the shader samples.
        tintHue: root.imageTintHue
        audioLevel: root.stillMusicActive ? root.musicLevel : 0
        audioLow: root.stillMusicActive ? root.musicLow : 0
        audioMid: root.stillMusicActive ? root.musicMid : 0
        audioHigh: root.stillMusicActive ? root.musicHigh : 0
        audioPulse: root.stillMusicActive ? root.musicPulse : 0
        audioVoiceActive: root.stillMusicActive ? root.musicVoiceActive : 0
        audioTransient: root.stillMusicActive ? root.musicTransient : 0
        audioBrightness: root.stillMusicActive ? root.musicBrightness : 0
        audioTonal: root.stillMusicActive ? root.musicTonal : 0
        audioTime: root.stillMusicActive ? root.musicAge : 0
        audioOrigin: root.musicOrigin
        musicMode: root.musicMode
        musicActive: root.musicMotionActive
        musicColorMode: root.musicReactive && root.stillMusicActive ? root.musicColorMode : 0
        musicGradient: root.musicGradient
        musicColorSensitivity: root.musicColorSensitivity
        musicColorStrength: root.musicColorStrength
        musicBlast: root.musicBlast
        musicBlastDrive: root.musicBlastDrive
        musicBlastFlameGradient: root.musicBlastFlameGradient
        glow: root.glow
        blackAndWhite: root.blackAndWhite
        musicBlastFlameColor1: root.musicBlastFlameColor1
        musicBlastFlameColor2: root.musicBlastFlameColor2
        musicBlastFlameColor3: root.musicBlastFlameColor3
        musicVibrationStrength: root.musicVibrationStrength
        musicVibrateSpeed: root.musicVibrateSpeed
        musicRepelSway: root.musicRepelSway
        musicRepelFalloff: root.musicRepelFalloff
        musicRippleSpeed: root.musicRippleSpeed
        musicRippleSpacing: root.musicRippleSpacing
        musicSwirlSpeed: root.musicSwirlSpeed
        musicSwirlRadial: root.musicSwirlRadial
        musicShakeSpeed: root.musicShakeSpeed
        musicShakeBeat: root.musicShakeBeat
        musicWaveSpeed: root.musicWaveSpeed
        musicWaveSpacing: root.musicWaveSpacing
        musicMosaicSize: root.musicMosaicSize
        motionLevel: root.stillMusicActive ? Math.min(1, root.musicLevel * root.musicVibrationSensitivity) : 0
        motionLow: root.stillMusicActive ? Math.min(1, root.musicLow * root.musicVibrationSensitivity) : 0
        motionPulse: root.stillMusicActive ? Math.min(1, root.musicPulse * root.musicVibrationSensitivity) : 0
        musicColor1: root.musicColor1
        musicColor2: root.musicColor2
        musicColor3: root.musicColor3
        musicColor4: root.musicColor4
        gradeContrast: root.gradeContrast
        gradeHue: root.gradeHue
        gradeSaturation: root.gradeSaturation
        gradeBrightness: root.gradeBrightness
        paused: true
        playing: false
        mosaicEnabled: false
        displaceSource: videoDisplaceTex
        displaceScale: root.mouseMode === 8 ? 2.0 : 3.0
        canvasDisplacementActive: root.canvasDisplacementActive
        searchRadius: !root.videoMode && !root.overlayOnly ? root.searchRadius : 0
        occupancyEnabled: !root.lineArt && root.occupancyUseful
        occupancySource: "cell-occupancy.png"
        tileOccupancyEnabled: !root.lineArt && root.occupancyUseful && root.tileUseful
        tileOccupancySource: "cell-tile-reach.png"
    }

    function applyCells(p) {
        if (!p || !p.chars)
            return
        var signature = String(p.reload || "")
        if (signature && signature === lastAppliedReload)
            return
        glyphSet = (typeof p.glyphSet === "number") ? p.glyphSet : 0
        densityLevels = p.levels > 1 ? p.levels : 10
        family = p.fontFamily || "DejaVu Sans Mono"
        fontWeight = p.fontWeight || "bold"
        fontScale = Number(p.fontScale) > 0 ? Number(p.fontScale) : 1.2
        glyphRamp = p.ramp || " .:-=+*#%@"
        var density = Qt.resolvedUrl("density-atlas.png").toString().split("?")[0]
        var edgeAtlas = Qt.resolvedUrl("edge-atlas.png").toString().split("?")[0]
        var lineArtMode = p.style === 3
        var edgeCount = p.glyphCount > 1 ? p.glyphCount : edgeGlyphs
        videoBase.atlasSource = ""
        videoBase.atlasLevels = lineArtMode ? edgeCount : densityLevels
        videoBase.atlasSource = (lineArtMode ? edgeAtlas : density) + "?t=" + p.reload
        if (!videoMode) {
            columns = p.cols
            rows = p.rows
        }
        chars = p.chars
        colors = p.colors
        fluidMaskDirty = true
        renderedStyle = (p.style === 1 || p.style === 2 || p.style === 3) ? p.style : 0
        if (renderedStyle === 3) {
            lineBackground = p.lineBackground || "#ffffff"
            lineEdge = p.lineEdge || "#000000"
        }
        randomGlyphs = p.randomGlyphs === true && renderedStyle !== 1
        occupancyUseful = p.occupancyUseful === true
        tileUseful = p.tileUseful === true
        randomSeed = Number(p.randomSeed) || 0
        if (p.glyphCount > 1)
            edgeGlyphs = p.glyphCount
        resetBodies()
        resetWave()
        var cell = Qt.resolvedUrl("cell-color.png").toString().split("?")[0]
        var lut = Qt.resolvedUrl("static-lut.png").toString().split("?")[0]
        stillBase.colorSource = ""
        stillBase.lutSource = ""
        stillBase.colorSource = cell + "?t=" + p.reload
        stillBase.lutSource = lut + "?t=" + p.reload
        var occupancy = Qt.resolvedUrl("cell-occupancy.png").toString().split("?")[0]
        stillBase.occupancySource = ""
        if (occupancyUseful)
            stillBase.occupancySource = occupancy + "?t=" + p.reload
        var tiles = Qt.resolvedUrl("cell-tile-reach.png").toString().split("?")[0]
        stillBase.tileOccupancySource = ""
        if (occupancyUseful && tileUseful)
            stillBase.tileOccupancySource = tiles + "?t=" + p.reload
        if (glyphIndexed) {
            var atlas = Qt.resolvedUrl("edge-atlas.png").toString().split("?")[0]
            var index = Qt.resolvedUrl("glyph-index.png").toString().split("?")[0]
            if (renderedStyle === 0)
                atlas = density
            stillBase.atlasSource = ""
            stillBase.glyphIndexSource = ""
            stillBase.atlasLevels = renderedStyle === 0 ? densityLevels : edgeGlyphs
            stillBase.glyphMode = 1
            stillBase.atlasSource = atlas + "?t=" + p.reload
            stillBase.glyphIndexSource = index + "?t=" + p.reload
        } else {
            stillBase.glyphMode = 0
            stillBase.atlasLevels = densityLevels
            stillBase.atlasSource = ""
            stillBase.atlasSource = density + "?t=" + p.reload
            stillBase.glyphIndexSource = ""
        }
        lastAppliedReload = signature
    }

    Canvas {
        id: overlay
        width: 512
        height: 512
        visible: false
        renderStrategy: Canvas.Immediate
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            var size = Math.max(7, Math.round(root.fontPx))
            // glyph_png.py uses DejaVu Sans Mono Bold. Match its final 1x
            // weight without a FontLoader or a supersampled canvas buffer.
            ctx.font = root.fontWeight + " " + size + "px '" + root.family + "'"
            ctx.textAlign = "left"
            ctx.textBaseline = "middle"
            var ox = overlay.x
            var oy = overlay.y
            var ids = root.bodyIds
            for (var n = 0; n < ids.length; ++n) {
                var i = ids[n]
                var b = root.body
                var glyph = (b.ch[i] && b.ch[i] !== " ") ? b.ch[i] : root.chars.charAt(i)
                if (glyph === " ")
                    continue
                var col = i % root.columns
                var row = (i / root.columns) | 0
                var lx = root.contentX + col * root.cw - ox
                var ly = root.contentY + row * root.ch - oy
                if (lx < -root.cw || ly < -root.ch || lx > width || ly > height)
                    continue
                ctx.fillStyle = root.lineArt ? root.lineBackground : "#000000"
                ctx.fillRect(lx - 1, ly - 1, root.cw + 2, root.ch + 2)
                ctx.fillStyle = root.movedColor(root.colors[i], b.burst[i],
                    b.x[i] * b.x[i] + b.y[i] * b.y[i] > 0.01)
                // Style 2 centres its high-resolution ramp fills just like the
                // baked atlas. Its ASCII edge glyphs retain the old baseline.
                var rampFill = (root.renderedStyle === 2 || root.randomGlyphs)
                               && root.glyphRamp.indexOf(glyph) >= 0
                var centred = root.glyphSet !== 0 || rampFill
                ctx.textAlign = centred ? "center" : "left"
                var glyphX = lx + b.x[i] + (centred ? root.cw / 2 : 0)
                var glyphY = ly + b.y[i] + root.ch * (centred ? 0.5 : 0.55)
                root.drawOverlayGlyph(ctx, glyph, glyphX, glyphY)
            }
            if (root.activeBursts.length > 0) {
                ctx.strokeStyle = "#7ffcff"
                if (root.lineArt)
                    ctx.strokeStyle = root.lineEdge
                ctx.lineWidth = Math.max(2, 3 * root.fit)
                for (var bi = 0; bi < root.activeBursts.length; ++bi) {
                    var br = root.activeBursts[bi]
                    if (br.left <= 0 || br.r <= 0)
                        continue
                    ctx.globalAlpha = Math.max(0.15, br.left / 80)
                    ctx.beginPath()
                    ctx.arc(br.x - ox, br.y - oy, br.r, 0, Math.PI * 2)
                    ctx.stroke()
                }
                ctx.globalAlpha = 1
            }
            overlayTintTexture.scheduleUpdate()
        }
    }

    ShaderEffectSource {
        id: overlayTintTexture
        sourceItem: overlay
        x: overlay.x
        y: overlay.y
        width: overlay.width
        height: overlay.height
        visible: overlay.visible
        live: false
        hideSource: true
        smooth: false
    }

    ShaderEffect {
        x: overlay.x
        y: overlay.y
        width: overlay.width
        height: overlay.height
        visible: overlay.visible
        property variant partialTexture: overlayTintTexture
        property real tintHue: root.imageTintHue
        property real blackAndWhiteEnabled: root.blackAndWhite && !root.lineArt ? 1.0 : 0.0
        property real colorGlowEnabled: root.glow ? 1.0 : 0.0
        property vector2d grid: Qt.vector2d(root.columns, root.rows)
        vertexShader: "shaders/recolor.vert.qsb"
        fragmentShader: "shaders/partial-tint.frag.qsb"
    }

    Canvas {
        id: videoOverlay
        anchors.fill: parent
        visible: false
        renderStrategy: Canvas.Immediate
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            var size = Math.max(7, Math.round(root.fontPx))
            ctx.font = root.fontWeight + " " + size + "px '" + root.family + "'"
            ctx.textAlign = root.glyphSet === 0 ? "left" : "center"
            ctx.textBaseline = "middle"
            var ids = root.bodyIds
            for (var n = 0; n < ids.length; ++n) {
                var i = ids[n]
                var b = root.body
                var glyph = (b.ch[i] && b.ch[i] !== " ") ? b.ch[i] : root.chars.charAt(i)
                if (!glyph || glyph === " ")
                    glyph = root.glyphRamp.charAt(1 + i % Math.max(1, root.glyphRamp.length - 1))
                var col = i % root.columns
                var row = (i / root.columns) | 0
                var ex = root.contentX + col * root.cw
                var ey = root.contentY + row * root.ch
                if (ex < -root.cw || ey < -root.ch || ex > width || ey > height)
                    continue
                ctx.fillStyle = "#ffffff"
                var gx = ex + b.x[i] + (root.glyphSet === 0 ? 0 : root.cw / 2)
                var gy = ey + b.y[i] + root.ch * (root.glyphSet === 0 ? 0.55 : 0.5)
                ctx.fillText(glyph, gx, gy)
            }
            videoOverlayTexture.scheduleUpdate()
        }
    }

    ShaderEffectSource {
        id: videoOverlayTexture
        sourceItem: videoOverlay
        anchors.fill: parent
        live: false
        hideSource: true
    }

    ShaderEffect {
        anchors.fill: parent
        visible: videoOverlay.visible
        blending: true
        property variant overlayTexture: videoOverlayTexture
        property variant videoTexture: videoBase.videoTexture
        property real contrast: root.gradeContrast
        property real gradeHue: root.gradeHue
        property real gradeHueCos: videoBase.gradeHueCos
        property real gradeHueSin: videoBase.gradeHueSin
        property real saturation: root.gradeSaturation
        property real brightness: root.gradeBrightness
        property real effectHue: -1
        property real blackAndWhiteEnabled: root.blackAndWhite && !root.lineArt ? 1.0 : 0.0
        vertexShader: "shaders/recolor.vert.qsb"
        fragmentShader: "shaders/video-overlay.frag.qsb"
    }

    Image {
        id: fluidBackdrop
        source: root.fluidBackdropSource
        visible: false
        asynchronous: false
        cache: true
    }

    // Only existing picture cells are painted: partial soft-body cells and
    // torn chunks with their original glyph/photo colour. Fluid density stays
    // internal and never creates visible smoke or foreign characters.
    Canvas {
        id: fluidOverlay
        width: 1
        height: 1
        visible: false
        renderStrategy: Canvas.Immediate
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (root.mouseMode !== 8 || !root.fluidActive) {
                fluidOverlayTexture.scheduleUpdate()
                return
            }
            root.drawPartialJelly(ctx)
            root.drawFluidChunks(ctx)
            fluidOverlayTexture.scheduleUpdate()
        }
    }
    ShaderEffectSource {
        id: fluidOverlayTexture
        sourceItem: fluidOverlay
        x: fluidOverlay.x
        y: fluidOverlay.y
        width: fluidOverlay.width
        height: fluidOverlay.height
        visible: fluidOverlay.visible
        live: false
        hideSource: true
        smooth: false
    }
    ShaderEffect {
        x: fluidOverlay.x
        y: fluidOverlay.y
        width: fluidOverlay.width
        height: fluidOverlay.height
        visible: fluidOverlay.visible
        property variant partialTexture: fluidOverlayTexture
        // B/W applies to moving fluid glyphs; tint/glow stay as on the normal
        // partial overlay where those effects are enabled.
        property real tintHue: root.imageTintHue
        property real blackAndWhiteEnabled: root.blackAndWhite && !root.lineArt ? 1.0 : 0.0
        property real colorGlowEnabled: 0.0
        property vector2d grid: Qt.vector2d(root.columns, root.rows)
        vertexShader: "shaders/recolor.vert.qsb"
        fragmentShader: "shaders/partial-tint.frag.qsb"
    }

    FrameAnimation {
        id: ticker
        running: false
        onTriggered: {
            // Pointer physics only runs while the user is interacting, so this
            // vsync wake is not the idle music path. Music uses musicTicker.
            if (root.battery) {
                if (root.batteryRate <= 0) {
                    ticker.running = false
                    return
                }
                root.batteryAccum += root.batteryRate / 100.0
                if (root.batteryAccum < 1.0)
                    return
                root.batteryAccum -= 1.0
            } else if (root.batteryAccum !== 0) {
                root.batteryAccum = 0
            }
            physics()
            if (root.mouseMode === 8) {
                if (!root.fluidActive && Date.now() - root.lastInput > 120) {
                    running = false
                    root.clearFluid()
                }
                return
            }
            var moving = false
            var ids = root.bodyIds
            for (var k = 0; k < ids.length; ++k) {
                var b = root.body
                if (Math.abs(b.vx[ids[k]]) + Math.abs(b.vy[ids[k]]) > 0.08 ||
                        Math.abs(b.x[ids[k]]) + Math.abs(b.y[ids[k]]) > 0.4) {
                    moving = true
                    break
                }
            }
            if (root.waveLive > 0 || root.burstLeft > 0)
                moving = true
            if (!moving && Date.now() - root.lastInput > 350) {
                running = false
                root.resetBodies()
                root.resetWave()
                if (root.videoMode || !root.overlayOnly)
                    videoDisplace.requestPaint()
                overlay.visible = false
                videoOverlay.visible = false
            }
        }
    }
}
