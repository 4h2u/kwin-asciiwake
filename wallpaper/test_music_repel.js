#!/usr/bin/env node
/* Numerical legacy-Canvas parity fixtures plus shader/QML wiring checks. */
const assert = require("assert")
const crypto = require("crypto")
const fs = require("fs")
const path = require("path")

function legacy(origin, col, row, age = 1.2, level = 0.4, low = 0.3,
                pulse = 0.25, mode = 1, strength = 1) {
    if (level <= 0.005 && low <= 0.005 && pulse <= 0.01) return [0, 0]
    const power = Math.max(0.2, Math.min(2.5, strength))
    const intensity = (mode
        ? 0.035 + 0.20 * level + 0.12 * low + 0.60 * pulse
        : 0.06 + 0.24 * level + 0.18 * low + 0.34 * pulse) * power
    if (intensity < 0.012) return [0, 0]
    const falloff = Math.max(8, 9 * (mode ? 0.24 : 0.28))
    const cx = 4, cy = 4, nx = col / 8, ny = row / 8
    const dist = [Math.abs(row - cy), row, 8 - row, col, 8 - col,
                  Math.abs(nx - ny) * 9, Math.hypot(col - cx, row - cy)][origin]
    const attenuation = Math.exp(-dist / falloff)
    if (attenuation < 0.015) return [0, 0]
    const h = ((col * 37 + row * 91 + 17) % 1000) / 1000
    const phase = age * (8 + 10 * level) + h * Math.PI * 2
    const amp = intensity * attenuation
    let dx, dy
    if (!mode) {
        dx = Math.sin(phase) * amp
        dy = Math.cos(phase * 0.83 + h * 9.1) * amp
    } else {
        let ox = 0, oy = 0
        if (origin === 0) oy = row >= cy ? 1 : -1
        else if (origin === 1) oy = 1
        else if (origin === 2) oy = -1
        else if (origin === 3) ox = 1
        else if (origin === 4) ox = -1
        else if (origin === 5) {
            const diff = nx - ny
            ox = Math.abs(diff) < 0.0001 || diff > 0 ? 0.70710678 : -0.70710678
            oy = -ox
        } else {
            const dcx = col - cx, dcy = row - cy, len = Math.hypot(dcx, dcy)
            if (len < 0.001) { ox = 0.70710678; oy = 0.70710678 }
            else { ox = dcx / len; oy = dcy / len }
        }
        const sway = 0.06 * Math.sin(phase * 0.35 + h * Math.PI * 2)
        dx = (ox - oy * sway) * amp
        dy = (oy + ox * sway) * amp
    }
    const rv = Math.round(128 + Math.max(-1, Math.min(1, dx)) * 127)
    const gv = Math.round(128 + Math.max(-1, Math.min(1, dy)) * 127)
    return [(rv / 255 - 0.5) * 6, (gv / 255 - 0.5) * 6]
}
function close(actual, expected) {
    assert.ok(Math.abs(actual - expected) <= 0.00001, `${actual} != ${expected}`)
}
function closeQuantized(actual, expected) {
    assert.ok(Math.abs(actual - expected) <= 0.03,
              `${actual} != ${expected} outside 8-bit parity tolerance`)
}

// Independent shader-side reference: same formulas, no 8-bit round trip.
function shaderReference(origin, col, row, age = 1.2, level = 0.4, low = 0.3,
                         pulse = 0.25, mode = 1, strength = 1) {
    if (level <= 0.005 && low <= 0.005 && pulse <= 0.01) return [0, 0]
    const intensity = (mode ? 0.035 + 0.20 * level + 0.12 * low + 0.60 * pulse
                            : 0.06 + 0.24 * level + 0.18 * low + 0.34 * pulse)
        * Math.max(0.2, Math.min(2.5, strength))
    if (intensity < 0.012) return [0, 0]
    const nx = col / 8, ny = row / 8
    const dist = [Math.abs(row - 4), row, 8 - row, col, 8 - col,
                  Math.abs(nx - ny) * 9, Math.hypot(col - 4, row - 4)][origin]
    const attenuation = Math.exp(-dist / Math.max(8, 9 * (mode ? 0.24 : 0.28)))
    if (attenuation < 0.015) return [0, 0]
    const h = ((col * 37 + row * 91 + 17) % 1000) / 1000
    const phase = age * (8 + 10 * level) + h * Math.PI * 2
    const amp = intensity * attenuation
    let dx, dy
    if (!mode) {
        dx = Math.sin(phase) * amp
        dy = Math.cos(phase * 0.83 + h * 9.1) * amp
    } else {
        let ox = 0, oy = 0
        if (origin === 0) oy = row >= 4 ? 1 : -1
        else if (origin === 1) oy = 1
        else if (origin === 2) oy = -1
        else if (origin === 3) ox = 1
        else if (origin === 4) ox = -1
        else if (origin === 5) {
            ox = nx - ny >= 0 ? 0.70710678 : -0.70710678
            oy = -ox
        } else {
            const len = Math.hypot(col - 4, row - 4)
            if (len < 0.001) { ox = 0.70710678; oy = 0.70710678 }
            else { ox = (col - 4) / len; oy = (row - 4) / len }
        }
        const sway = 0.06 * Math.sin(phase * 0.35 + h * Math.PI * 2)
        dx = (ox - oy * sway) * amp
        dy = (oy + ox * sway) * amp
    }
    return [Math.max(-1, Math.min(1, dx)) * 3,
            Math.max(-1, Math.min(1, dy)) * 3]
}

const fixtures = [
    [[0, 4, 0], [0.011765, -0.529412]],
    [[1, 4, 0], [0.011765, 0.905882]],
    [[2, 4, 8], [0.011765, -0.882353]],
    [[3, 0, 4], [0.905882, 0.058824]],
    [[4, 8, 4], [-0.882353, 0.058824]],
    [[5, 0, 0], [0.623529, -0.647059]],
    [[6, 0, 0], [-0.317647, -0.294118]],
    [[6, 8, 8], [0.341176, 0.317647]],
]
for (const [args, expected] of fixtures) {
    const actual = legacy(...args)
    const analytic = shaderReference(...args)
    close(actual[0], expected[0]); close(actual[1], expected[1])
    closeQuantized(analytic[0], actual[0]); closeQuantized(analytic[1], actual[1])
}
close(legacy(2, 4, 8, 1.2, 0.4, 0.3, 0.25, 0)[0], 0.811765)
close(legacy(2, 4, 8, 1.2, 0.4, 0.3, 0.25, 0)[1], 0.835294)
closeQuantized(shaderReference(2, 4, 8, 1.2, 0.4, 0.3, 0.25, 0)[0], 0.811765)
closeQuantized(shaderReference(2, 4, 8, 1.2, 0.4, 0.3, 0.25, 0)[1], 0.835294)
assert.deepStrictEqual(legacy(2, 4, 8, 1.2, 0, 0, 0), [0, 0])
const weak = legacy(2, 4, 8, 1.2, 0.4, 0.3, 0.25, 1, 0.5)
const strong = legacy(2, 4, 8, 1.2, 0.4, 0.3, 0.25, 1, 1.5)
close(weak[1], -0.435294)
close(strong[1], -1.329412)
assert.ok(Math.abs(strong[1] / weak[1] - 3) < 0.06)
const loud = legacy(2, 4, 8, 1.2, 1, 1, 1, 1, 2.5)
assert.ok(Math.abs(loud[0]) <= 3 && Math.abs(loud[1]) <= 3)

const contents = path.join(__dirname, "org.fj.asciiwake", "contents")
const shaderPath = path.join(contents, "shaders", "recolor.frag")
const shader = fs.readFileSync(shaderPath, "utf8")
const field = fs.readFileSync(path.join(contents, "ui", "GlyphField.qml"), "utf8")
assert.ok(shader.includes("vec2 musicOffset(vec2 cell)"))
assert.ok(shader.includes("bool repel = musicMode > 0.5;"))
assert.ok(shader.includes("clamp(offset, vec2(-1.0), vec2(1.0)) * max(displaceScale, 0.001)"))
assert.ok(shader.includes("if (dot(pointer, pointer) > 0.01)\n        return pointer;"))
assert.ok(shader.includes("return musicOffset(src);"))
assert.ok(shader.includes("holeMode > 0.5 && canvasDisplacementActive > 0.5"))
assert.ok(shader.includes("&& canvasDisplacementActive > 0.5\n                             && dot(pointer, pointer) > 0.01"))
assert.ok(shader.includes("int radius = int(searchRadius + 0.5);"))
assert.ok(!field.includes("paintMusicDisplacement"))
assert.ok(field.includes("videoDisplaceTex.scheduleUpdate()"))
assert.ok(field.includes("live: false"))
assert.ok(field.includes("musicDisplacementActive: musicTicker.running"))
const musicTimer = field.slice(field.indexOf("id: musicTicker"), field.indexOf("Rectangle {", field.indexOf("id: musicTicker")))
assert.ok(!musicTimer.includes("videoDisplace.requestPaint()"))

const qsbs = [path.join(contents, "shaders", "recolor.frag.qsb"),
              path.join(contents, "ui", "shaders", "recolor.frag.qsb")]
const sourceMtime = fs.statSync(shaderPath).mtimeMs
for (const qsb of qsbs) {
    assert.ok(fs.statSync(qsb).mtimeMs >= sourceMtime, "QSB predates shader source")
}
const hashes = qsbs.map(file => crypto.createHash("sha256").update(fs.readFileSync(file)).digest("hex"))
assert.strictEqual(hashes[0], hashes[1])
console.log("Legacy numerical parity, all origins, scale/clamp, silence, pointer override and QSB freshness OK")
