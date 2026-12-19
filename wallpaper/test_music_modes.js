#!/usr/bin/env node
/* Fixed numeric fixtures for Ripple/Swirl/Shake/Wave and shared radius policy. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

function modeOffset(mode, origin, col, row, strength = 1, sensitivity = 1, controls = {}) {
    const c = Object.assign({
        vibrateSpeed: 1, repelSway: 1, repelFalloff: 1,
        rippleSpeed: 1, rippleSpacing: 1, swirlSpeed: 1, swirlRadial: 1,
        shakeSpeed: 1, shakeBeat: 1, waveSpeed: 1, waveSpacing: 1,
    }, controls)
    const level = Math.min(1, 0.4 * sensitivity)
    const low = Math.min(1, 0.3 * sensitivity)
    const pulse = Math.min(1, 0.25 * sensitivity)
    const intensity = (mode === 0
        ? 0.06 + 0.24 * level + 0.18 * low + 0.34 * pulse
        : 0.035 + 0.20 * level + 0.12 * low + 0.60 * pulse) * strength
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
    } else {
        const tx = -oy, ty = ox
        const travel = 1.2 * (9 + 8 * level) * c.waveSpeed - dist * 0.55 * c.waveSpacing + h * 0.15
        dx = tx * amp * Math.sin(travel); dy = ty * amp * Math.sin(travel)
    }
    return [Math.max(-1, Math.min(1, dx)) * 3, Math.max(-1, Math.min(1, dy)) * 3]
}
function close(actual, expected) {
    assert.ok(Math.abs(actual - expected) <= 0.00001, `${actual} != ${expected}`)
}
const positions = [[0, 4, 0], [1, 4, 0], [2, 4, 8], [3, 0, 4], [4, 8, 4], [5, 0, 0], [6, 8, 8]]
const expected = {
    2: [[0, 0.042771], [0, -0.136582], [0, 0.213941], [-0.15967, 0], [0.191132, 0], [-0.085354, 0.085354], [-0.045182, -0.045182]],
    3: [[0.099588, -0.025276], [-0.634534, 0.161048], [0.901865, 0.089166], [0.139164, 0.669385], [-0.01589, -0.831443], [0.57369, 0.384048], [-0.027131, 0.041626]],
    4: [[-0.057874, 0.060784], [-0.368751, 0.387292], [-0.204585, -0.341476], [0.414521, -0.444509], [0.462785, 0.235005], [0.422554, 0.092473], [0.033683, 0.016677]],
    5: [[-0.014377, 0], [-0.780216, 0], [0.726024, 0], [0, 0.765079], [0, -0.743036], [0.558696, 0.558696], [0.039931, -0.039931]],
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
    rippleSpeed: 1, rippleSpacing: 1, swirlSpeed: 1, swirlRadial: 1,
    shakeSpeed: 1, shakeBeat: 1, waveSpeed: 1, waveSpacing: 1 }
for (let mode = 0; mode <= 5; ++mode) {
    const base = modeOffset(mode, 6, 8, 8)
    const withDefaults = modeOffset(mode, 6, 8, 8, 1, 1, identity)
    close(base[0], withDefaults[0]); close(base[1], withDefaults[1])
}
for (const [mode, controls] of [
    [0, { vibrateSpeed: 1.3 }], [1, { repelSway: 0 }], [1, { repelFalloff: 1.2 }],
    [2, { rippleSpeed: 1.3 }], [2, { rippleSpacing: 0.8 }],
    [3, { swirlSpeed: 1.4 }], [3, { swirlRadial: 0 }],
    [4, { shakeSpeed: 1.6 }], [4, { shakeBeat: 0 }],
    [5, { waveSpeed: 1.7 }], [5, { waveSpacing: 0.9 }],
]) {
    const changed = modeOffset(mode, 6, 8, 8, 1, 1, controls)
    const base = modeOffset(mode, 6, 8, 8)
    assert.ok(Math.abs(changed[0] - base[0]) + Math.abs(changed[1] - base[1]) > 0.0001,
              `mode ${mode} control must affect motion: ${JSON.stringify(controls)}`)
}

const field = fs.readFileSync(path.join(__dirname, "org.fj.asciiwake/contents/ui/GlyphField.qml"), "utf8")
const start = field.indexOf("    function musicSearchRadius(")
const end = field.indexOf("    // Pass the inputs explicitly", start)
const context = { Math, Number }
vm.createContext(context)
vm.runInContext(field.slice(start, end), context)
for (let mode = 1; mode <= 5; ++mode)
    assert.strictEqual(context.musicSearchRadius(0.6, 0.4, 0.4, 1.0, mode, 1.0),
                       context.musicSearchRadius(0.6, 0.4, 0.4, 1.0, 1, 1.0),
                       "all beat-led modes must share the Repel drive/radius")
console.log("All music-mode numeric origins, shared radius, identity defaults and per-mode controls OK")
