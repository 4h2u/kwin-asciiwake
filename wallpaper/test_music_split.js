#!/usr/bin/env node
/* Real QML smoothing/radius functions plus color-vs-motion wiring checks. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

const contents = path.join(__dirname, "org.fj.asciiwake", "contents")
const field = fs.readFileSync(path.join(contents, "ui", "GlyphField.qml"), "utf8")
const shader = fs.readFileSync(path.join(contents, "shaders", "recolor.frag"), "utf8")
const main = fs.readFileSync(path.join(contents, "ui", "main.qml"), "utf8")

const start = field.indexOf("    function softMusicLevel(value)")
const end = field.indexOf("    function fluidPower()", start)
const radiusStart = field.indexOf("    function musicSearchRadius(")
const radiusEnd = field.indexOf("    // Pass the inputs explicitly", radiusStart)
assert.ok(start >= 0 && end > start && radiusStart >= 0 && radiusEnd > radiusStart)

let now = 1000
const context = {
    Math, Number, isFinite, Date: { now: () => now },
    musicReactive: true, musicSmooth: true, musicSmoothness: 1,
    musicWritesBlocked: () => false,
    musicLevel: 0, musicLow: 0, musicMid: 0, musicHigh: 0,
    musicSmoothLevel: 0, musicSmoothLow: 0, musicSmoothMid: 0, musicSmoothHigh: 0,
    musicPulse: 0, musicBeatId: 0, musicLastAudio: 0,
    musicVoice: 0, musicVoiceConfidence: 0, musicVoiceActive: 0,
    musicTransient: 0, musicOnsetConfidence: 0, musicBrightness: 0, musicTonal: 0,
    musicVibrationStrength: 1,
    musicDynamics: 0, musicBassBoost: 1,
}
vm.createContext(context)
vm.runInContext(field.slice(start, end) + field.slice(radiusStart, radiusEnd), context)

context.applyAudio({level: 1, low: 1, mid: 1, high: 1, pulse: true, beat: 1})
const attack = context.musicLevel
assert.ok(attack > 0.05 && attack < 0.2, "smoothness must soften the initial attack")
assert.strictEqual(context.musicPulse, 1, "beat must remain sharp during smoothing")
now = 2000
context.applyAudio({level: 0, low: 0, mid: 0, high: 0, pulse: false, beat: 1})
assert.ok(context.musicLevel < attack && context.musicLevel > 0,
          "release must be gradual and wall-clock based")
assert.strictEqual(context.musicBeatId, 1)

// Zero smoothness bypasses the filter exactly.
context.musicSmoothness = 0
context.musicLastAudio = 0
context.applyAudio({level: 0.6, low: 0.6, mid: 0.6, high: 0.6, pulse: false, beat: 1})
assert.ok(Math.abs(context.musicLevel - 0.6) < 1e-12)

// Real QML dynamics increases contrast; bass boost affects low only.
context.musicDynamics = 0.5
context.musicBassBoost = 1.5
context.musicLastAudio = 0
context.applyAudio({level: 0.2, low: 0.2, mid: 0.2, high: 0.2, pulse: false, beat: 1})
const quiet = context.musicLevel
assert.ok(Math.abs(quiet - Math.pow(0.2, 1.5)) < 1e-12)
assert.ok(Math.abs(context.musicLow - Math.min(1, Math.pow(0.2, 1.5) * 1.5)) < 1e-12)
context.musicLastAudio = 0
context.applyAudio({level: 0.8, low: 0.8, mid: 0.8, high: 0.8, pulse: false, beat: 1})
const loud = context.musicLevel
assert.ok(loud / quiet > 4, "dynamics must expand rather than flatten contrast")
assert.ok(context.musicLow > 0.6 && context.musicLow < 1,
          "bass boost must keep headroom instead of clamping to 1")
context.musicLastAudio = 0
context.applyAudio({level: 1, low: 1, mid: 1, high: 1, pulse: false, beat: 1})
const extreme = context.musicLevel
assert.ok(extreme > loud, "extremely strong must remain above strong")
assert.ok(extreme < 1, "soft headroom must stay below full-scale")
context.musicLastAudio = 0
context.applyAudio({level: 0.8, low: 0.8, mid: 0.8, high: 0.8, pulse: false, beat: 1})
assert.ok(Math.abs(context.musicLevel - loud) < 1e-12, "strong must be repeatable")
context.musicLastAudio = 0
context.applyAudio({level: 0.8, low: 0.8, mid: 0.8, high: 0.8, pulse: true, beat: 2})
assert.strictEqual(context.musicPulse, 1, "beat pulse must not be shaped by dynamics")

// The real radius function consumes vibration sensitivity, not color settings.
context.musicVibrationSensitivity = 0.5
const low = context.musicSearchRadius(1, 0.5, 0.2, 1, 0, 0.5)
context.musicVibrationSensitivity = 2.0
const high = context.musicSearchRadius(1, 0.5, 0.2, 1, 0, 2.0)
assert.ok(high > low, "vibration sensitivity must increase conservative radius")
assert.strictEqual(context.musicSearchRadius(1, 0.5, 0.2, 1, 0, 0.5), low)

assert.ok(shader.includes("float motionLevel;") && shader.includes("float motionLow;"))
assert.ok(shader.includes("float musicColorSensitivity;"))
assert.ok(shader.includes("float musicColorStrength;"))
assert.ok(shader.includes("float musicVibrationStrength;"))
assert.ok(!shader.includes("float musicPower;"))
assert.ok(shader.includes("float power = clamp(musicVibrationStrength, 0.2, 2.5);"))
assert.ok(shader.includes("clamp(musicColorStrength, 0.2, 2.5)"))
assert.ok(main.includes("musicSmoothness") && main.includes("musicVibrationSensitivity"))
assert.ok(field.includes("musicVibrationStrength, musicMode, musicVibrationSensitivity"))
console.log("Music split, smoothing, dynamics contrast, bass boost, sharp beats and radius OK")
