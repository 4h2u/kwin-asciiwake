#!/usr/bin/env node
/* Runtime performance toggles: independent rollback and CPU texture parity. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")
const contents = path.join(__dirname, "org.fj.asciiwake", "contents")
const field = fs.readFileSync(path.join(contents, "ui", "GlyphField.qml"), "utf8")
const video = fs.readFileSync(path.join(contents, "ui", "VideoField.qml"), "utf8")
const main = fs.readFileSync(path.join(contents, "ui", "main.qml"), "utf8")
const config = fs.readFileSync(path.join(contents, "ui", "config.qml"), "utf8")
const shader = fs.readFileSync(path.join(contents, "shaders", "recolor.frag"), "utf8")
const upscale = fs.readFileSync(path.join(contents, "shaders", "upscale.frag"), "utf8")

assert.ok(main.includes("perfHalfResolution: { root.configEpoch; return root.configuration.PerfHalfResolution !== false }"))
assert.ok(main.includes("perfMusicTexture: { root.configEpoch; return root.configuration.PerfMusicTexture !== false }"))
assert.ok(video.includes("property bool halfResolution: true"))
assert.ok(video.includes("property bool musicTexture: true"))
assert.ok(field.includes("halfResolution: root.perfHalfResolution"))
assert.ok(field.includes("musicTexture: root.perfMusicTexture"))
assert.ok(video.includes("fragmentShader: \"shaders/upscale.frag.qsb\""))
assert.ok(video.includes("property real musicTextureActive: root.musicTexture && root.musicActive ? 1.0 : 0.0"))
assert.ok(shader.includes("if (musicTextureActive > 0.5)"))
assert.ok(upscale.includes("floor(qt_TexCoord0 * sourceSize)"))
assert.ok(!/[;{}]\s*(sin|cos|exp|pow)\s*\(/.test(upscale))
assert.ok(config.includes("cfg_PerfHalfResolution") && config.includes("cfg_PerfMusicTexture"))

const start = field.indexOf("    function musicTextureDistance")
const end = field.indexOf("    // Pass the inputs explicitly", start)
assert.ok(start >= 0 && end > start)
const context = {
    Math, Number, isFinite, musicTextureOut: [0, 0], columns: 9, rows: 9, musicOrigin: 3,
    musicMode: 1, musicLevel: .3, musicLow: .3, musicPulse: .3,
    musicVibrationSensitivity: 1, musicVibrationStrength: 1,
    musicRepelSway: 0, musicRepelFalloff: 1, musicAge: 1.2,
    musicVibrateSpeed: 1, musicRippleSpeed: 1, musicRippleSpacing: 1,
    musicSwirlSpeed: 1, musicSwirlRadial: .55, musicShakeSpeed: 1,
    musicShakeBeat: 1, musicWaveSpeed: 1, musicWaveSpacing: 1,
    musicMosaicSize: 8,
}
vm.createContext(context)
vm.runInContext(field.slice(start, end), context)
const out = context.musicTextureOut
context.musicTextureOffset(0, 4)
assert.strictEqual(context.musicTextureOut, out, "reused output array, no per-cell allocation")
assert.ok(Math.abs(out[0] - 1.158) < 1e-9)
assert.ok(Math.abs(out[1]) < 1e-9)
context.musicLevel = context.musicLow = context.musicPulse = 0
context.musicTextureOffset(0, 4)
assert.deepStrictEqual(out, [0, 0])
console.log("Half-resolution, CPU music texture, rollback and numeric parity OK")
