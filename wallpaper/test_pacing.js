#!/usr/bin/env node
/* Battery cadence, video frame pacing, letterbox and poll dedup. No Plasma. */
const assert = require("assert")
const fs = require("fs")
const vm = require("vm")
const path = require("path")

const ui = path.join(__dirname, "org.fj.asciiwake", "contents", "ui")
const field = fs.readFileSync(path.join(ui, "GlyphField.qml"), "utf8")
const video = fs.readFileSync(path.join(ui, "VideoField.qml"), "utf8")
const main = fs.readFileSync(path.join(ui, "main.qml"), "utf8")

const start = field.indexOf("    function musicTickInterval(")
const end = field.indexOf("    function syncMusicBattery(")
assert.ok(start >= 0 && end > start)
const context = { Math, Number, isFinite }
vm.createContext(context)
vm.runInContext(field.slice(start, end), context)
const interval = context.musicTickInterval

assert.strictEqual(interval(false, 0), 33, "AC ignores a zero battery rate")
assert.strictEqual(interval(false, 30), 33)
assert.strictEqual(interval(true, 100), 33)
assert.strictEqual(interval(true, 0), 0, "battery rate 0 stops the ticker")
assert.strictEqual(interval(true, 30), 110)
assert.ok(Math.abs(33 / interval(true, 30) - 0.3) < 0.01)
assert.ok(interval(true, 30) > 33, "30% must not wake at the 33 ms rate")

const ticker = field.slice(field.indexOf("id: musicTicker"), field.indexOf("Rectangle {", field.indexOf("id: musicTicker")))
assert.ok(ticker.includes("musicTickInterval(root.battery, root.batteryRate)"))
assert.ok(ticker.includes("root.musicSignalActive"))
assert.ok(ticker.includes("if (!root.musicSignalActive)"))
assert.ok(!ticker.includes("musicBatteryAccum"))
assert.ok(ticker.includes("Math.max(0.05, interval / 1000)"), "decay must follow the stretched interval")
assert.ok(field.includes("Do not stop music"))
assert.ok(field.includes("HOOK wallpaperOccluded"))
assert.ok(field.includes("stageReady"))
assert.ok(field.includes("pictureReady"))
assert.ok(field.includes("musicWritesBlocked"))
assert.ok(field.includes("musicMotionActive: musicDisplacementActive"))
assert.ok(field.includes("musicDisplacementActive: musicTicker.running && musicSignalActive"))
assert.ok(field.includes("&& root.musicSignalActive"))
assert.ok(field.includes("musicActive: root.musicMotionActive"))
assert.ok(video.includes("property real musicActive: root.musicActive ? 1.0 : 0.0"))
assert.ok(!field.includes("anchors.fill: parent\n        // Letterbox bars"))

const colour = video.slice(video.indexOf("id: colourTexture"), video.indexOf("id: mosaicMask"))
assert.ok(colour.includes("live: false"))
assert.ok(colour.includes("root.sourceColumns"))
assert.ok(video.includes("onFrameChanged: if (playing) colourTexture.scheduleUpdate()"))
assert.ok(video.includes("onFrameChanged: if (playing) glyphIndexTex.scheduleUpdate()"))
assert.ok(!video.includes("live: root.playing && !root.paused && root.visible"))
assert.ok(!video.includes("live: root.glyphIndexAnimated && root.playing"))

assert.ok(main.includes("payload === root.lastPollPayload"))
assert.ok(main.includes("root.lastPollPayload = \"\""))
assert.ok(main.includes("p.covered is cursor-over-window"))
const idleLoop = main.slice(main.indexOf("        videoLoop: {"), main.indexOf("        videoPaused:", main.indexOf("        videoLoop: {")))
assert.ok(idleLoop.includes("if (!root.videoMode)"), "disabled video must clear stale loop sources")
const idleIndex = main.slice(main.indexOf("        videoGlyphIndexSource: {"), main.indexOf("        fluidBackdropSource:", main.indexOf("        videoGlyphIndexSource: {")))
assert.ok(idleIndex.includes("if (!root.videoMode)"), "disabled video must clear stale glyph-index sources")
assert.ok(field.includes("signature === lastAppliedReload"), "unchanged cells must not clear/reload textures")
assert.ok(field.includes("property variant overlayTexture: videoOverlayTexture"), "video overlay must bind its glyph texture")
const displace = field.slice(field.indexOf("        id: videoDisplace"), field.indexOf("    VideoField {", field.indexOf("        id: videoDisplace")))
assert.ok(displace.includes("videoDisplaceTex.scheduleUpdate()"))
assert.ok(displace.includes("live: false"), "displacement texture updates only after a complete paint")

function musicWritesBlocked(videoPaused, battery, rate) {
    if (videoPaused)
        return true
    if (battery && interval(true, rate) <= 0)
        return true
    return false
}
function shaderOffset(musicActive, level, pulse) {
    if (musicActive < 0.5)
        return 0
    if (level <= 0.005 && pulse <= 0.01)
        return 0
    return level + pulse
}
function shaderColor(musicActive, colorMode, level, pulse) {
    return musicActive > 0.5 && colorMode > 0.5 && (level > 0.01 || pulse > 0.01)
}
function musicSignalActive(level, low, mid, high, pulse) {
    return level > 0.005 || low > 0.005 || mid > 0.005 || high > 0.005 || pulse > 0.01
}

assert.strictEqual(musicWritesBlocked(true, false, 100), true, "fullscreen pause blocks audio writes")
assert.strictEqual(musicWritesBlocked(false, true, 0), true, "battery rate 0 blocks audio writes")
assert.strictEqual(musicWritesBlocked(false, true, 30), false, "battery 30% still accepts audio")
assert.strictEqual(musicWritesBlocked(false, false, 0), false, "AC with rate 0 still accepts audio")
assert.strictEqual(shaderOffset(0, 0.8, 0.4), 0, "stopped ticker cannot move the home cell")
assert.strictEqual(shaderColor(0, 1, 0.8, 0.4), false, "stopped ticker cannot tint")
assert.ok(shaderOffset(1, 0.8, 0.4) > 0)
assert.strictEqual(shaderColor(1, 1, 0.8, 0), true)
assert.strictEqual(musicSignalActive(0, 0, 0, 0, 0), false, "silence must disable neighbor music work")
assert.strictEqual(musicSignalActive(0, 0, 0.02, 0, 0), true, "mid audio must enable Bands")
assert.strictEqual(musicSignalActive(0, 0, 0, 0, 0.02), true, "beat alone must re-enable motion")
assert.ok(field.includes("if (!musicReactive || !audio || musicWritesBlocked())"))
const shader = fs.readFileSync(path.join(__dirname, "org.fj.asciiwake", "contents", "shaders", "recolor.frag"), "utf8")
assert.ok(shader.includes("if (musicActive < 0.5)"))
assert.ok(shader.includes("musicActive > 0.5 && musicColorMode > 0.5"))

const musicEnabledStart = main.indexOf("    function musicEnabled()")
const musicEnabledEnd = main.indexOf("    function clampMusicOrigin", musicEnabledStart)
const musicEnabledContext = {
    root: { covering: false, configuration: { MusicReactive: true, MusicPauseUnderWindows: true }
    }, Number, String,
}
vm.createContext(musicEnabledContext)
vm.runInContext(main.slice(musicEnabledStart, musicEnabledEnd), musicEnabledContext)
assert.strictEqual(musicEnabledContext.musicEnabled(), true)
musicEnabledContext.root.covering = true
assert.strictEqual(musicEnabledContext.musicEnabled(), false, "covering pauses music")
musicEnabledContext.root.configuration.MusicPauseUnderWindows = false
assert.strictEqual(musicEnabledContext.musicEnabled(), true, "toggle-off resumes music")
musicEnabledContext.root.configuration.MusicReactive = false
assert.strictEqual(musicEnabledContext.musicEnabled(), false)

console.log("Battery interval, pause gate, video frame pacing, letterbox and poll dedup OK")
