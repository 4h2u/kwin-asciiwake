#!/usr/bin/env node
/* Focused causal-chain upgrades: real applyAudio + static wiring checks. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

const contents = path.join(__dirname, "org.fj.asciiwake", "contents")
const field = fs.readFileSync(path.join(contents, "ui", "GlyphField.qml"), "utf8")
const video = fs.readFileSync(path.join(contents, "ui", "VideoField.qml"), "utf8")
const shader = fs.readFileSync(path.join(contents, "shaders", "recolor.frag"), "utf8")

assert.ok(video.includes("source: root.playing && !root.lineArt ? root.colorSource : \"\""))
assert.ok(video.includes("playing: root.playing && !root.lineArt && !root.paused && root.visible"))
assert.ok(video.includes("lineArt && playing\n        ? glyphIndexLoop.sourceSize.width"))
assert.ok(shader.includes("if (lineArt < 0.5) {\n        video = texture(videoTexture, cell);"))
assert.ok(shader.includes("if (!black && lineArt < 0.5)"))
assert.ok(shader.includes("bool black = occupancyActive && sourceColor.a <= 0.001;"))
assert.ok(video.includes("glyphIndexEmptyTex"), "missing index needs a black fallback, not the color LUT")
assert.ok(video.includes("refreshStaticTextures()"), "desktop visibility must reschedule textures")
assert.ok(shader.includes("col = graded(blackAndWhiteSource(sourceColor.rgb));"))
assert.ok(field.includes("tileOccupancyEnabled: !root.lineArt && root.occupancyUseful && root.tileUseful"))
assert.ok(field.includes("tileUseful = p.tileUseful === true"))
assert.ok(shader.includes("float gradeHueCos;") && shader.includes("float gradeHueSin;"))
assert.ok(shader.includes("atten = atten * sqrt(sqrt(atten));"))
assert.ok(!shader.includes("pow(atten, 1.25)"))
assert.ok(!shader.includes("pow(clamp(movedLuma"))
assert.ok(field.includes('ctx.fillStyle = "rgb(" + wrv + "," + wgv + ",255)"'))
assert.ok(field.includes("ctx.fillRect(wc, wr, 1, 1)"))
assert.ok(!field.includes("putImageData(imageData"))

// Execute the real QML JS function with a minimal property harness.
const start = field.indexOf("    function softMusicLevel(value)")
const end = field.indexOf("    function fluidPower()", start)
assert.ok(start >= 0 && end > start)
const context = {
    Math, Number, isFinite, Date,
    musicReactive: true, musicSmooth: true, musicSmoothness: 0, musicDynamics: 0, musicBassBoost: 1,
    musicWritesBlocked: () => false,
    musicLevel: 0, musicLow: 0, musicMid: 0, musicHigh: 0,
    musicSmoothLevel: 0, musicSmoothLow: 0, musicSmoothMid: 0, musicSmoothHigh: 0,
    musicPulse: 0, musicBeatId: 0, musicLastAudio: 0,
    musicVoice: 0, musicVoiceConfidence: 0, musicVoiceActive: 0,
    musicTransient: 0, musicOnsetConfidence: 0, musicBrightness: 0, musicTonal: 0,
    musicBlast: false, musicBlastThreshold: 0.61, musicBlastDrive: 0,
    musicBlastBaseline: 0, musicBlastLastTrigger: 0, musicBlastWarmupUntil: 0,
    musicBlastBase: 0.0,
}
vm.createContext(context)
vm.runInContext(field.slice(start, end), context)
function audio(level, pulse = false, beat = 0) {
    context.applyAudio({ level, low: level, mid: level, high: level, pulse, beat })
}
audio(0.5)
assert.strictEqual(context.musicLevel, 0.5)
audio(0.501)
assert.strictEqual(context.musicLevel, 0.5, "sub-8-bit change must be suppressed")
audio(0.51)
assert.ok(Math.abs(context.musicLevel - 0.51) < 1e-9)
const before = context.musicLevel
context.musicWritesBlocked = () => true
audio(0.9)
assert.strictEqual(context.musicLevel, before, "paused music must not write levels")
context.musicWritesBlocked = () => false
context.applyAudio({ level: 0.51, low: 0.51, mid: 0.51, high: 0.51,
                     pulse: true, beat: 7 })
assert.strictEqual(context.musicBeatId, 7)
assert.strictEqual(context.musicPulse, 1, "beat fidelity must bypass deadband")

// Loudness blast trigger: one raw-level jump, not a slow ramp or sustained level.
context.musicBlast = true
context.musicBlastThreshold = 0.61
context.musicBlastDrive = 0
context.musicBlastBase = 0.0
context.musicBlastBaseline = 0.15
context.musicBlastLastTrigger = 0
context.musicBlastWarmupUntil = 0
context.musicLastAudio = Date.now() - 50
audio(0.8)
assert.ok(context.musicBlastDrive > 0, "sudden +0.7 level jump must trigger blast")
const driveAfterJump = context.musicBlastDrive
context.musicLastAudio = Date.now() - 50
audio(0.8)
assert.ok(context.musicBlastDrive <= driveAfterJump, "sustained high level must not re-trigger")
context.musicBlastDrive = 0
context.musicBlastBaseline = 0.1
context.musicBlastLastTrigger = 0
context.musicLastAudio = Date.now() - 50
for (var step = 1; step <= 10; ++step) {
    context.musicLastAudio = Date.now() - 50
    audio(Math.min(0.5, 0.1 + step * 0.04))
}
assert.strictEqual(context.musicBlastDrive, 0, "slow ramp must not trigger blast")

// Realistic low-level audio (0.15→0.32) must also be able to trigger.
context.musicBlastDrive = 0
context.musicBlastBaseline = 0.15
context.musicBlastLastTrigger = 0
context.musicLastAudio = Date.now() - 50
audio(0.32)
assert.ok(context.musicBlastDrive > 0, "relative jump at music RMS levels must trigger")

// Quiet noise must not trigger even when its relative change is large.
context.musicBlastDrive = 0
context.musicBlastBaseline = 0.05
context.musicBlastLastTrigger = 0
context.musicBlastWarmupUntil = 0
context.musicLastAudio = Date.now() - 50
audio(0.09)
assert.strictEqual(context.musicBlastDrive, 0, "quiet relative noise must not trigger")

// The bridge's unsaturated levelRaw must drive the blast even when the
// visual level is saturated at 1.0.
context.musicBlastDrive = 0
context.musicBlastBaseline = 0.1
context.musicBlastLastTrigger = 0
context.musicLastAudio = Date.now() - 50
context.applyAudio({ level: 1.0, levelRaw: 0.3, low: 1, mid: 1, high: 1 })
assert.ok(context.musicBlastDrive > 0, "unsaturated levelRaw must trigger a saturated visual level")

// The trigger must follow the mid/voice band, not bass/high instruments.
context.musicBlastDrive = 0
context.musicBlastBaseline = 0.1
context.musicBlastLastTrigger = 0
context.musicBlastWarmupUntil = 0
context.musicLastAudio = Date.now() - 50
context.applyAudio({ level: 1.0, levelRaw: 0.6, low: 0.9, mid: 0.1, high: 0.9 })
assert.strictEqual(context.musicBlastDrive, 0, "bass/high-only jump must not trigger")
context.applyAudio({ level: 1.0, levelRaw: 0.3, low: 0.9, mid: 0.3, high: 0.9 })
assert.ok(context.musicBlastDrive > 0, "mid/voice jump must trigger")

// A silence/noise-to-tone transition must not trigger above the base tone.
context.musicBlastDrive = 0
context.musicBlastBase = 0.12
context.musicBlastBaseline = 0.02
context.musicBlastLastTrigger = 0
context.musicBlastWarmupUntil = 0
context.musicLastAudio = Date.now() - 50
audio(0.3)
assert.strictEqual(context.musicBlastDrive, 0, "silence-to-tone must be rejected by base strength")

// Turning Smooth audio visualization off must bypass the one-pole filter.
context.musicSmooth = true
context.musicSmoothness = 1
context.musicSmoothLevel = 0
context.musicLevel = 0
context.musicLastAudio = Date.now() - 45
context.applyAudio({ level: 0.5, low: 0.5, mid: 0.5, high: 0.5 })
context.musicSmooth = false
context.musicLastAudio = Date.now() - 45
context.applyAudio({ level: 0.1, low: 0.1, mid: 0.1, high: 0.1 })
assert.ok(Math.abs(context.musicSmoothLevel - 0.1) < 1e-9,
          "Smooth audio visualization off must use direct response")
assert.ok(Math.abs(context.musicLevel - 0.1) < 1e-9, "visual level must follow directly")

console.log("Line-art bypass, exact hue math, Canvas batching and real audio deadband OK")
