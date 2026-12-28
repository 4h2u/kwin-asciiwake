#!/usr/bin/env node
/* Numeric Dominant/Aurora/Pulse references and mode clamp checks. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

const palette = [
    [1, 57 / 255, 57 / 255], [0, 152 / 255, 1],
    [1, 64 / 255, 134 / 255], [164 / 255, 51 / 255, 1],
]
function dominant(low, mid, high, pulse) {
    const weights = [low * low, mid * mid, high * high, pulse * pulse]
    const total = weights.reduce((a, b) => a + b, 0)
    if (total < 0.0001) return [0, 0, 0]
    return [0, 1, 2].map(c => palette.reduce((sum, color, i) => sum + color[c] * weights[i], 0) / total)
}
function gradient(t) {
    t = ((t % 1) + 1) % 1
    let a, b, f
    if (t < 0.333) { a = palette[0]; b = palette[1]; f = t / 0.333 }
    else if (t < 0.666) { a = palette[1]; b = palette[2]; f = (t - 0.333) / 0.333 }
    else { a = palette[2]; b = palette[3]; f = (t - 0.666) / 0.334 }
    return a.map((v, i) => v + (b[i] - v) * f)
}
function aurora(nx, ny, time, low, mid, high, pulse, density = 2) {
    const w1 = Math.sin((nx * 2.3 + ny * 1.4) * density + time * 0.70 + low * 1.8)
    const w2 = Math.cos((nx * -1.6 + ny * 2.1) * density - time * 0.55 + mid * 2)
    const field = (nx * 1.2 + ny * 1.4) * density + 0.22 * (w1 + w2)
                + time * 0.18 + high * 0.35 + pulse * 0.50
    return gradient(field)
}
function close(actual, expected, tolerance = 1e-9) {
    assert.ok(Math.abs(actual - expected) < tolerance, `${actual} != ${expected}`)
}

const lowDominant = dominant(0.9, 0.1, 0.1, 0)
assert.ok(lowDominant[0] > 0.95, "dominant bass must keep its palette color")
const equal = dominant(0.5, 0.5, 0.5, 0.5)
for (let c = 0; c < 3; ++c) {
    close(equal[c], palette.reduce((sum, color) => sum + color[c], 0) / 4)
    assert.ok(equal[c] <= 1, "normalized Dominant must not whiteout")
}
assert.deepStrictEqual(dominant(0, 0, 0, 0), [0, 0, 0])
assert.deepStrictEqual(dominant(0, 0, 0, 1), palette[3])

const auroraValue = aurora(0.3, 0.6, 1.2, 0.2, 0.3, 0.4, 0.5)
close(auroraValue[0], 0.8315127101621441)
close(auroraValue[1], 0.22691077932288334)
close(auroraValue[2], 0.7495227463023936)
assert.notDeepStrictEqual(aurora(0.3, 0.6, 2.2, 0.2, 0.3, 0.4, 0.5), auroraValue)
assert.notDeepStrictEqual(aurora(0.3, 0.6, 1.2, 0.8, 0.3, 0.4, 0.5), auroraValue)
assert.notDeepStrictEqual(aurora(0.3, 0.6, 1.2, 0.2, 0.3, 0.4, 0.5, 0.5), auroraValue)

function pulseDrive(level, low, pulse, sensitivity = 1) {
    return Math.max(0, Math.min(1, pulse * sensitivity))
}
function pulseColorActive(level, pulse) { return pulse > 0.01 }
assert.strictEqual(pulseDrive(1, 1, 0), 0, "level/low must not drive Pulse")
assert.strictEqual(pulseDrive(0, 0, 0), 0)
assert.strictEqual(pulseDrive(0.1, 0.9, 0.4), pulseDrive(0.9, 0.1, 0.4))
assert.strictEqual(pulseColorActive(1, 0), false, "Pulse gate ignores sustained level")
assert.strictEqual(pulseColorActive(0, 0.2), true)
assert.notDeepStrictEqual(gradient(0.2), gradient(0.2 + 0.45 * 0.4),
                         "pulse must shift the spatial palette")

const contents = path.join(__dirname, "org.fj.asciiwake", "contents")
const shader = fs.readFileSync(path.join(contents, "shaders", "recolor.frag"), "utf8")
assert.ok(shader.includes("musicColorMode > 3.5 && musicColorMode < 4.5"))
assert.ok(shader.includes("musicColorMode > 4.5 && musicColorMode < 5.5"))
assert.ok(shader.includes("pulseOnly ? audioPulse > 0.01"))
const strengthStart = shader.indexOf("float musicStrength")
const pulseStart = shader.indexOf("if (musicColorMode > 5.5)", strengthStart)
const pulseEnd = shader.indexOf("float colorLevel", pulseStart)
const pulseBranch = shader.slice(pulseStart, pulseEnd)
assert.ok(!pulseBranch.includes("colorLevel") && !pulseBranch.includes("colorLow"))
// Voice Aura: dead descriptors must be wired into a selectable mode.
assert.ok(shader.includes("Voice Aura"))
assert.ok(shader.includes("musicColorMode > 6.5"))
for (const uniform of ["audioVoiceActive", "audioTransient", "audioBrightness", "audioTonal"])
    assert.ok(shader.includes(uniform), "Voice Aura uniform missing: " + uniform)

const main = fs.readFileSync(path.join(contents, "ui", "main.qml"), "utf8")
const start = main.indexOf("    function clampMusicColor(")
const end = main.indexOf("    function clampHexColor", start)
const context = { Math, Number, isFinite }
vm.createContext(context)
vm.runInContext(main.slice(start, end), context)
for (let mode = 0; mode <= 8; ++mode) assert.strictEqual(context.clampMusicColor(mode), mode)
assert.strictEqual(context.clampMusicColor(9), 8)
console.log("Dominant normalization, Aurora flow fixtures, pulse-only drive/gate and clamps OK")
