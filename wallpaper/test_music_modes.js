#!/usr/bin/env node
/* Fixed numeric fixtures for Ripple/Swirl/Shake/Wave and shared radius policy. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

function mosaicDirection(col, row, size = 4) {
    const bx = Math.floor(col / Math.max(2, size))
    const by = Math.floor(row / Math.max(2, size))
    const hash = ((bx * 37 + by * 91 + 17) % 1000) / 1000
    const angle = Math.floor(hash * 8) * Math.PI / 4
    return [Math.cos(angle), Math.sin(angle)]
}

function modeOffset(mode, origin, col, row, strength = 1, sensitivity = 1, controls = {}) {
    const c = Object.assign({
        vibrateSpeed: 1, repelSway: 1, repelFalloff: 1,
        rippleSpeed: 1, rippleSpacing: 1, swirlSpeed: 1.5, swirlRadial: 0.55,
        shakeSpeed: 1, shakeBeat: 1, waveSpeed: 1, waveSpacing: 1, mosaicSize: 8,
    }, controls)
    const level = Math.min(1, 0.4 * sensitivity)
    const low = Math.min(1, 0.3 * sensitivity)
    const pulse = Math.min(1, 0.25 * sensitivity)
    const intensity = (mode === 0
        ? 0.06 + 0.26 * level + 0.34 * low + 0.38 * pulse
        : 0.035 + 0.22 * level + 0.30 * low + 0.65 * pulse) * strength
    const dist = [Math.abs(row - 4), row, 8 - row, col, 8 - col,
                  Math.abs(col / 8 - row / 8) * 9, Math.hypot(col - 4, row - 4)][origin]
    const attenuation = Math.exp(-dist / (9 * (mode === 0 ? 0.28 : 0.24)
        * (mode === 1 ? c.repelFalloff : 1)))
    const h = ((col * 37 + row * 91 + 17) % 1000) / 1000
    const phase = 1.2 * (8 + 10 * level) + h * Math.PI * 2
    const amp = intensity * attenuation
    let ox = 0, oy = 0
    if (origin === 0) oy = row >= 4 ? 1 : -1
    else if (origin === 1) oy = 1
    else if (origin === 2) oy = -1
    else if (origin === 3) ox = 1
    else if (origin === 4) ox = -1
    else if (origin === 5) {
        const diff = col / 8 - row / 8
        ox = Math.abs(diff) < 0.0001 || diff > 0 ? 0.70710678 : -0.70710678
        oy = -ox
    } else {
        const dx = col - 4, dy = row - 4, len = Math.hypot(dx, dy)
        if (len < 0.001) { ox = 0.70710678; oy = 0.70710678 }
        else { ox = dx / len; oy = dy / len }
    }
    let dx, dy
    if (mode === 0) {
        const vibratePhase = 1.2 * (8 + 10 * level) * c.vibrateSpeed + h * Math.PI * 2
        dx = Math.sin(vibratePhase) * amp
        dy = Math.cos(vibratePhase * 0.83 + h * 9.1) * amp
    } else if (mode === 1) {
        const sway = 0.06 * c.repelSway * Math.sin(phase * 0.35 + h * Math.PI * 2)
        dx = (ox - oy * sway) * amp; dy = (oy + ox * sway) * amp
    } else if (mode === 2) {
        const ring = 1.2 * (10 + 8 * level) * c.rippleSpeed - dist * 0.90 * c.rippleSpacing + h * 0.12
        dx = ox * amp * Math.sin(ring); dy = oy * amp * Math.sin(ring)
    } else if (mode === 3) {
        const tx = -oy, ty = ox
        const swirlPhase = phase * c.swirlSpeed
        const orbitX = tx * (0.85 + 0.15 * Math.sin(swirlPhase * 0.7)) + ox * (0.18 * c.swirlRadial * Math.sin(swirlPhase * 0.5))
        const orbitY = ty * (0.85 + 0.15 * Math.sin(swirlPhase * 0.7)) + oy * (0.18 * c.swirlRadial * Math.sin(swirlPhase * 0.5))
        dx = orbitX * amp; dy = orbitY * amp
    } else if (mode === 4) {
        const shakePhase = 1.2 * (24 + 18 * level) * c.shakeSpeed + h * Math.PI * 2
        dx = Math.sin(shakePhase * 1.7 + h * 9) * amp * (0.35 + 0.65 * pulse * c.shakeBeat)
        dy = Math.cos(shakePhase * 1.3 + h * 5) * amp * (0.35 + 0.65 * pulse * c.shakeBeat)
    } else if (mode === 5) {
        const tx = -oy, ty = ox
        const travel = 1.2 * (9 + 8 * level) * c.waveSpeed - dist * 0.55 * c.waveSpacing + h * 0.15
        dx = tx * amp * Math.sin(travel); dy = ty * amp * Math.sin(travel)
    } else {
        const direction = mosaicDirection(col, row, c.mosaicSize)
        const pulseShape = 0.85 + 0.15 * Math.sin(phase)
        dx = direction[0] * amp * pulseShape
        dy = direction[1] * amp * pulseShape
    }
    return [Math.max(-1, Math.min(1, dx)) * 3, Math.max(-1, Math.min(1, dy)) * 3]
}
function close(actual, expected) {
    assert.ok(Math.abs(actual - expected) <= 0.00001, `${actual} != ${expected}`)
}
const positions = [[0, 4, 0], [1, 4, 0], [2, 4, 8], [3, 0, 4], [4, 8, 4], [5, 0, 0], [6, 8, 8]]
const expected = {
    2: [[0.000000, 0.053357], [0.000000, -0.170388], [0.000000, 0.266893], [-0.199190, 0.000000], [0.238439, 0.000000], [-0.106480, 0.106480], [-0.056365, -0.056365]],
    3: [[0.137552, 0.014622], [-0.876425, -0.093165], [1.097832, -0.071828], [0.003239, 0.799076], [-0.110323, -1.071069], [0.653469, 0.810137], [-0.057812, 0.046317]],
    4: [[-0.072198, 0.075829], [-0.460020, 0.483150], [-0.255221, -0.425995], [0.517118, -0.554529], [0.577328, 0.293171], [0.527139, 0.115361], [0.042020, 0.020805]],
    5: [[-0.017936, 0.000000], [-0.973326, 0.000000], [0.905720, 0.000000], [0.000000, 0.954443], [0.000000, -0.926944], [0.696978, 0.696978], [0.049815, -0.049815]],
}
for (let mode = 2; mode <= 5; ++mode) {
    for (let i = 0; i < positions.length; ++i) {
        const actual = modeOffset(mode, ...positions[i])
        close(actual[0], expected[mode][i][0]); close(actual[1], expected[mode][i][1])
    }
}
const normal = modeOffset(2, 6, 8, 8)
const strong = modeOffset(2, 6, 8, 8, 2, 1)
assert.ok(Math.abs(strong[0] / normal[0] - 2) < 0.01)
const identity = { vibrateSpeed: 1, repelSway: 1, repelFalloff: 1,
    rippleSpeed: 1, rippleSpacing: 1, swirlSpeed: 1.5, swirlRadial: 0.55,
    shakeSpeed: 1, shakeBeat: 1, waveSpeed: 1, waveSpacing: 1, mosaicSize: 8 }
for (let mode = 0; mode <= 6; ++mode) {
    const base = modeOffset(mode, 6, 8, 8)
    const withDefaults = modeOffset(mode, 6, 8, 8, 1, 1, identity)
    close(base[0], withDefaults[0]); close(base[1], withDefaults[1])
}
for (const [mode, controls] of [
    [0, { vibrateSpeed: 1.3 }], [1, { repelSway: 0 }], [1, { repelFalloff: 1.2 }],
    [2, { rippleSpeed: 1.3 }], [2, { rippleSpacing: 0.8 }],
    [3, { swirlSpeed: 1.4 }], [3, { swirlRadial: 0 }],
    [4, { shakeSpeed: 1.6 }], [4, { shakeBeat: 0 }],
    [5, { waveSpeed: 1.7 }], [5, { waveSpacing: 0.9 }], [6, { mosaicSize: 2 }],
]) {
    const changed = modeOffset(mode, 6, 8, 8, 1, 1, controls)
    const base = modeOffset(mode, 6, 8, 8)
    assert.ok(Math.abs(changed[0] - base[0]) + Math.abs(changed[1] - base[1]) > 0.0001,
              `mode ${mode} control must affect motion: ${JSON.stringify(controls)}`)
}

assert.deepStrictEqual(mosaicDirection(4, 4), mosaicDirection(7, 7),
                       "all cells in one mosaic block share a direction")
const directions = []
for (let y = 0; y < 4; ++y) for (let x = 0; x < 4; ++x)
    directions.push(mosaicDirection(x * 4, y * 4))
assert.ok(new Set(directions.map(d => d.map(v => v.toFixed(4)).join(","))).size >= 3,
          "neighboring mosaic blocks must vary instead of forming a separator")
assert.ok(directions.some(d => Math.abs(d[0]) > 0.1 && Math.abs(d[1]) > 0.1),
          "mosaic must include diagonal maze directions")
const size2 = directions.map((_, i) => mosaicDirection((i % 4) * 4, ((i / 4) | 0) * 4, 2))
assert.notDeepStrictEqual(size2, directions, "Mosaic size must change block assignment")
const originPairs = [
    [[4, 4], [4, 8]], [[4, 0], [4, 8]], [[4, 8], [4, 0]],
    [[0, 4], [8, 4]], [[8, 4], [0, 4]], [[0, 0], [8, 0]], [[4, 4], [8, 8]],
]
for (let origin = 0; origin < originPairs.length; ++origin) {
    const [near, far] = originPairs[origin]
    const a = modeOffset(6, origin, ...near, 1, 1, { mosaicSize: 8 })
    const b = modeOffset(6, origin, ...far, 1, 1, { mosaicSize: 8 })
    assert.ok(Math.hypot(...a) > Math.hypot(...b), `Mosaic falloff at origin ${origin}`)
}

const field = fs.readFileSync(path.join(__dirname, "org.fj.asciiwake/contents/ui/GlyphField.qml"), "utf8")
for (const prop of ["musicVibrateSpeed", "musicRepelSway", "musicRepelFalloff",
                    "musicRippleSpeed", "musicRippleSpacing", "musicSwirlSpeed",
                    "musicSwirlRadial", "musicShakeSpeed", "musicShakeBeat",
                    "musicWaveSpeed", "musicWaveSpacing", "musicMosaicSize"]) {
    const pattern = new RegExp("\\b" + prop + ": root\\." + prop + "\\b", "g")
    assert.strictEqual((field.match(pattern) || []).length, 2,
                       prop + " must be bound in both stillBase and videoBase")
}
const start = field.indexOf("    function musicSearchRadius(")
const end = field.indexOf("    // Pass the inputs explicitly", start)
const context = { Math, Number }
vm.createContext(context)
vm.runInContext(field.slice(start, end), context)
for (let mode = 1; mode <= 7; ++mode)
    assert.strictEqual(context.musicSearchRadius(0.6, 0.4, 0.4, 1.0, mode, 1.0),
                       context.musicSearchRadius(0.6, 0.4, 0.4, 1.0, 1, 1.0),
                       "all beat-led modes must share the Repel drive/radius")
const main = fs.readFileSync(path.join(__dirname, "org.fj.asciiwake/contents/ui/main.qml"), "utf8")
const modeStart = main.indexOf("    function clampMusicMode(")
const modeEnd = main.indexOf("    function clampMusicColor", modeStart)
vm.runInContext(main.slice(modeStart, modeEnd), context)
assert.strictEqual(context.clampMusicMode(6), 6)
assert.strictEqual(context.clampMusicMode(7), 7)
assert.strictEqual(context.clampMusicMode(8), 7)
const shader = fs.readFileSync(path.join(__dirname, "org.fj.asciiwake/contents/shaders/recolor.frag"), "utf8")
assert.ok(shader.includes("if (musicMode > 6.5)"), "Spectrum Bloom motion mode 7 must exist in musicOffset")
assert.ok(!shader.includes("if (musicColorMode > 7.5)"), "Spectrum Bloom must not be a MusicColor mode")
assert.strictEqual(context.clampMosaicSize(1), 2)
assert.strictEqual(context.clampMosaicSize(4), 4)
assert.strictEqual(context.clampMosaicSize(9), 8)
assert.strictEqual(context.clampMosaicSize("invalid"), 8)
console.log("All music-mode fixtures plus Mosaic block, falloff, size and clamp checks OK")
