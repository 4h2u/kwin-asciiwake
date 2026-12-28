#!/usr/bin/env node
/* Numeric Bands palette weighting and mode clamp checks. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

const palette = [
    [255 / 255, 57 / 255, 57 / 255],
    [0 / 255, 152 / 255, 255 / 255],
    [255 / 255, 64 / 255, 134 / 255],
    [164 / 255, 51 / 255, 255 / 255],
]
function bands(low, mid, high, pulse) {
    const weights = [low, mid, high, pulse].map(v => Math.max(0, Math.min(1, v)))
    return [0, 1, 2].map(c => palette.reduce((sum, color, i) => sum + color[c] * weights[i], 0))
}
function close(actual, expected) { assert.ok(Math.abs(actual - expected) < 1e-12) }

const mixed = bands(0.2, 0.3, 0.4, 0.5)
close(mixed[0], 0.2 * (255 / 255) + 0.3 * (0 / 255) + 0.4 * (255 / 255) + 0.5 * (164 / 255))
close(mixed[1], (57 / 255) * 0.2 + 0.3 * (152 / 255) + (64 / 255) * 0.4 + (51 / 255) * 0.5)
close(mixed[2], (57 / 255) * 0.2 + 0.3 * (255 / 255) + (134 / 255) * 0.4 + 0.5 * (255 / 255))
assert.deepStrictEqual(bands(0, 0, 0, 0), [0, 0, 0])
const saturated = bands(0.6, 0.6, 0.6, 0.6)
for (let c = 0; c < 3; ++c)
    close(saturated[c], 0.6 * palette.reduce((sum, color) => sum + color[c], 0))

function musicDistance(origin, col, row) {
    return [Math.abs(row - 4), row, 8 - row, col, 8 - col,
            Math.abs(col / 8 - row / 8) * 9, Math.hypot(col - 4, row - 4)][origin]
}
function musicStrength(origin, col, row) {
    const distance = musicDistance(origin, col, row)
    const attenuation = Math.exp(-distance / 7)
    // Hold the per-cell flicker fixed so this fixture measures distance alone.
    const h = 0.529
    const drive = 0.045 + 0.52 * 0.4 + 0.58 * 0.3 + 0.72 * 0.25
    let flicker = 0.60 + 0.40 * Math.sin(1.2 * 7 + h * Math.PI * 2)
    flicker += 0.12 * 0.25 * Math.sin(1.2 * 17 + h * 17)
    return Math.pow(attenuation, 1.25) * drive * Math.max(0.15, Math.min(1.15, flicker))
}
const color = bands(0.4, 0.3, 0.2, 0.25)
const originPairs = [
    [[4, 4], [4, 8]], [[4, 0], [4, 8]], [[4, 8], [4, 0]],
    [[0, 4], [8, 4]], [[8, 4], [0, 4]], [[0, 0], [8, 0]], [[4, 4], [8, 8]],
]
for (let origin = 0; origin < originPairs.length; ++origin) {
    const [near, far] = originPairs[origin]
    const nearLight = color.reduce((sum, c) => sum + c * musicStrength(origin, ...near), 0)
    const farLight = color.reduce((sum, c) => sum + c * musicStrength(origin, ...far), 0)
    assert.ok(nearLight > farLight, `Bands must be stronger near origin ${origin}`)
}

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
assert.ok(shader.includes("musicColorAt(cellIndex) * strength"))
assert.ok(shader.includes("mc * strength"))

const main = fs.readFileSync(path.join(contents, "ui", "main.qml"), "utf8")
const start = main.indexOf("    function clampMusicColor(")
const end = main.indexOf("    function clampHexColor", start)
const context = { Math, Number, isFinite }
vm.createContext(context)
vm.runInContext(main.slice(start, end), context)
assert.strictEqual(context.clampMusicColor(3), 3)
assert.strictEqual(context.clampMusicColor(4), 4)
assert.strictEqual(context.clampMusicColor(7), 7)
assert.strictEqual(context.clampMusicColor(8), 8)
assert.strictEqual(context.clampMusicColor(9), 8)
assert.strictEqual(context.clampMusicColor(2), 2)
console.log("Bands weighting, proximity falloff, silence, single sensitivity and clamp OK")
