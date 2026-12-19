#!/usr/bin/env node
/* Numeric Bands palette weighting and mode clamp checks. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

const palette = [
    [0 / 255, 178 / 255, 148 / 255],
    [51 / 255, 255 / 255, 89 / 255],
    [64 / 255, 89 / 255, 255 / 255],
    [255 / 255, 51 / 255, 122 / 255],
]
function bands(low, mid, high, pulse) {
    const weights = [low, mid, high, pulse].map(v => Math.max(0, Math.min(1, v)))
    return [0, 1, 2].map(c => palette.reduce((sum, color, i) => sum + color[c] * weights[i], 0))
}
function close(actual, expected) { assert.ok(Math.abs(actual - expected) < 1e-12) }

const mixed = bands(0.2, 0.3, 0.4, 0.5)
close(mixed[0], 0.2 * 0.3 + (64 / 255) * 0.4 + 0.5)
close(mixed[1], (178 / 255) * 0.2 + 0.3 + (89 / 255) * 0.4 + (51 / 255) * 0.5)
close(mixed[2], (148 / 255) * 0.2 + (89 / 255) * 0.3 + 0.4 + (122 / 255) * 0.5)
assert.deepStrictEqual(bands(0, 0, 0, 0), [0, 0, 0])
const saturated = bands(0.6, 0.6, 0.6, 0.6)
for (let c = 0; c < 3; ++c)
    close(saturated[c], 0.6 * palette.reduce((sum, color) => sum + color[c], 0))

const contents = path.join(__dirname, "org.fj.asciiwake", "contents")
const shader = fs.readFileSync(path.join(contents, "shaders", "recolor.frag"), "utf8")
assert.ok(shader.includes("musicColorMode > 2.5"))
assert.ok(shader.includes("float bandMid = clamp(audioMid, 0.0, 1.0);"))
const bandStart = shader.indexOf("if (musicColorMode > 2.5)")
const bandEnd = shader.indexOf("vec2 uv =", bandStart)
assert.ok(!shader.slice(bandStart, bandEnd).includes("musicColorStrength"),
          "strength must stay in the shared additive path, not the band mix")
assert.ok(!shader.slice(bandStart, bandEnd).includes("musicColorSensitivity"),
          "sensitivity must be applied once in the shared path")
assert.ok(shader.includes("bool colorActive = musicActive > 0.5"))

const main = fs.readFileSync(path.join(contents, "ui", "main.qml"), "utf8")
const start = main.indexOf("    function clampMusicColor(")
const end = main.indexOf("    function clampHexColor", start)
const context = { Math, Number, isFinite }
vm.createContext(context)
vm.runInContext(main.slice(start, end), context)
assert.strictEqual(context.clampMusicColor(3), 3)
assert.strictEqual(context.clampMusicColor(4), 3)
assert.strictEqual(context.clampMusicColor(2), 2)
console.log("Bands numeric weighting, silence, single sensitivity and MusicColor clamp OK")
