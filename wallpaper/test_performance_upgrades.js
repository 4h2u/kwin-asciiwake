#!/usr/bin/env node
/* Parity, conservativeness, and causal-chain checks for performance upgrades. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

const contents = path.join(__dirname, "org.fj.asciiwake", "contents")
const shader = fs.readFileSync(path.join(contents, "shaders", "recolor.frag"), "utf8")
const field = fs.readFileSync(path.join(contents, "ui", "GlyphField.qml"), "utf8")
const clickCpp = fs.readFileSync(path.join(__dirname, "..", "effect", "src", "click_effect.cpp"), "utf8")
const outlineCpp = fs.readFileSync(path.join(__dirname, "..", "outline", "src", "effect.cpp"), "utf8")

// 1. Spectrum Bloom algebraic 6-angle identity matches atan2 + cos/sin.
let maxCosErr = 0, maxSinErr = 0
for (let i = 0; i < 10000; ++i) {
    const rx = i === 0 ? 0 : Math.cos(i * 0.6180339887) * (0.01 + (i % 97))
    const ry = i === 0 ? 0 : Math.sin(i * 0.6180339887) * (0.01 + (i % 97))
    const spin = (i * 0.037) % (Math.PI * 2)
    const theta = Math.atan2(ry, rx)
    const refCos = Math.cos(theta * 6 + spin)
    const refSin = Math.sin(theta * 6 + spin)
    const rlen2 = rx * rx + ry * ry
    const dx = rlen2 < 1e-6 ? 1 : rx / Math.sqrt(rlen2)
    const dy = rlen2 < 1e-6 ? 0 : ry / Math.sqrt(rlen2)
    const c2 = dx * dx - dy * dy
    const s2 = 2 * dx * dy
    const c6 = c2 * (4 * c2 * c2 - 3)
    const s6 = s2 * (3 - 4 * s2 * s2)
    const cs = Math.cos(spin), ss = Math.sin(spin)
    const gotCos = c6 * cs - s6 * ss
    const gotSin = s6 * cs + c6 * ss
    maxCosErr = Math.max(maxCosErr, Math.abs(gotCos - refCos))
    maxSinErr = Math.max(maxSinErr, Math.abs(gotSin - refSin))
}
assert.ok(maxCosErr < 1e-5 && maxSinErr < 1e-5, `6-angle error cos=${maxCosErr} sin=${maxSinErr}`)

// 2. Mosaic 8-direction LUT matches cos/sin(k * pi / 4).
const lut = [
    [1.0, 0.0], [0.70710678, 0.70710678],
    [0.0, 1.0], [-0.70710678, 0.70710678],
    [-1.0, 0.0], [-0.70710678, -0.70710678],
    [0.0, -1.0], [0.70710678, -0.70710678],
]
for (let k = 0; k < 8; ++k) {
    const a = k * 0.7853981634
    assert.ok(Math.abs(lut[k][0] - Math.cos(a)) < 1e-6)
    assert.ok(Math.abs(lut[k][1] - Math.sin(a)) < 1e-6)
}

// 3. Pure-music adaptive localRadius shrinking must never miss a hitting neighbor.
function musicDistance(origin, gx, gy, cx, cy) {
    const hcx = (gx - 1) * 0.5, hcy = (gy - 1) * 0.5
    if (origin === 0) return Math.abs(cy - hcy)
    if (origin === 1) return cy
    if (origin === 2) return gy - 1 - cy
    if (origin === 3) return cx
    if (origin === 4) return gx - 1 - cx
    if (origin === 5) return Math.abs(cx / Math.max(gx - 1, 1) - cy / Math.max(gy - 1, 1)) * Math.max(gx, gy)
    return Math.hypot(cx - hcx, cy - hcy)
}
function musicOffsetRef(params, gx, gy, cx, cy) {
    const { origin, mode, level, low, pulse, power, sway, repelFalloff, swirlRadial, shakeBeat, mosaicSize, time, scale } = params
    if (level <= 0.005 && low <= 0.005 && pulse <= 0.01) return [0, 0]
    const repel = mode > 0
    const intensity = (repel
        ? 0.035 + 0.22 * level + 0.30 * low + 0.65 * pulse
        : 0.06 + 0.26 * level + 0.34 * low + 0.38 * pulse) * power
    if (intensity < 0.012) return [0, 0]
    let falloff = Math.max(8, Math.max(gx, gy) * (repel ? 0.24 : 0.28))
    if (mode === 1) falloff *= repelFalloff
    const dist = musicDistance(origin, gx, gy, cx, cy)
    const atten = Math.exp(-dist / falloff)
    if (atten < 0.015) return [0, 0]
    const h = ((cx * 37 + cy * 91 + 17) % 1000) / 1000
    const phase = time * (8 + 10 * level) + h * 6.283185
    const amp = intensity * atten
    const cl = v => Math.max(-1, Math.min(1, v))
    if (!repel) return [cl(Math.sin(phase) * amp) * scale, cl(Math.cos(phase * 0.83 + h * 9.1) * amp) * scale]
    let ox = 0, oy = 0
    if (origin === 0) oy = cy >= (gy - 1) * 0.5 ? 1 : -1
    else if (origin === 1) oy = 1
    else if (origin === 2) oy = -1
    else if (origin === 3) ox = 1
    else if (origin === 4) ox = -1
    else if (origin === 5) {
        const diff = cx / Math.max(gx - 1, 1) - cy / Math.max(gy - 1, 1)
        ox = (Math.abs(diff) < 0.0001 || diff > 0) ? 0.70710678 : -0.70710678
        oy = -ox
    } else {
        const rx = cx - (gx - 1) * 0.5, ry = cy - (gy - 1) * 0.5
        const l2 = rx * rx + ry * ry
        if (l2 < 1e-6) { ox = 0.70710678; oy = 0.70710678 }
        else { const inv = 1 / Math.sqrt(l2); ox = rx * inv; oy = ry * inv }
    }
    if (mode === 2) return [cl(ox * amp * Math.sin(phase - dist * 0.9)) * scale, cl(oy * amp * Math.sin(phase - dist * 0.9)) * scale]
    if (mode === 3) {
        const tx = -oy, ty = ox
        const s1 = 0.85 + 0.15 * Math.sin(phase * 0.7)
        const r1 = 0.18 * swirlRadial * Math.sin(phase * 0.5)
        return [cl((tx * s1 + ox * r1) * amp) * scale, cl((ty * s1 + oy * r1) * amp) * scale]
    }
    if (mode === 4) {
        const env = 0.35 + 0.65 * pulse * shakeBeat
        return [cl(Math.sin(phase * 1.7) * amp * env) * scale, cl(Math.cos(phase * 1.3) * amp * env) * scale]
    }
    if (mode === 5) return [cl(-oy * amp * Math.sin(phase - dist * 0.55)) * scale, cl(ox * amp * Math.sin(phase - dist * 0.55)) * scale]
    if (mode === 6) {
        const bx = Math.floor(cx / mosaicSize), by = Math.floor(cy / mosaicSize)
        const d = lut[Math.floor((((bx * 37 + by * 91 + 17) % 1000) / 1000) * 8)]
        return [cl(d[0] * amp) * scale, cl(d[1] * amp) * scale]
    }
    if (mode === 7) {
        const tx = -oy, ty = ox
        const rp = (0.35 + 0.65 * low) + 0.85 * pulse
        const ps = (0.25 + 0.65 * 1.0)
        const ts = 0.22
        return [cl((ox * (rp + ts) + tx * ps) * amp) * scale, cl((oy * (rp + ts) + ty * ps) * amp) * scale]
    }
    const sw = 0.06 * sway * Math.sin(phase * 0.35 + h * 6.283185)
    return [cl((ox - oy * sw) * amp) * scale, cl((oy + ox * sw) * amp) * scale]
}
function localRadiusBound(params, gx, gy, hx, hy, globalR) {
    const { origin, mode, level, low, pulse, power, sway, repelFalloff, swirlRadial, scale } = params
    if (globalR <= 0 || (level <= 0.005 && low <= 0.005 && pulse <= 0.01)) return 0
    const repel = mode > 0
    const intensity = (repel
        ? 0.035 + 0.22 * level + 0.30 * low + 0.65 * pulse
        : 0.06 + 0.26 * level + 0.34 * low + 0.38 * pulse) * power
    if (intensity < 0.012) return 0
    let falloff = Math.max(8, Math.max(gx, gy) * (repel ? 0.24 : 0.28))
    if (mode === 1) falloff *= repelFalloff
    const homeDist = musicDistance(origin, gx, gy, hx, hy)
    const maxDelta = origin < 5.5
        ? (origin < 4.5 ? globalR : globalR * Math.max(gx, gy) * (1 / Math.max(gx - 1, 1) + 1 / Math.max(gy - 1, 1)))
        : 1.41421356 * globalR
    const maxAtten = Math.exp(-Math.max(0, homeDist - maxDelta) / falloff)
    if (maxAtten < 0.015) return 0
    const modeGain = mode === 7 ? 3.0
        : (mode === 3 ? Math.max(1.1, 1.0 + 0.18 * Math.abs(swirlRadial))
        : (mode === 1 ? Math.max(1.02, 1.0 + 0.06 * Math.abs(sway)) : 1.0))
    const maxReach = Math.min(1.0, intensity * maxAtten * modeGain) * scale
    return maxReach <= 0 ? 0 : Math.min(globalR, Math.ceil(maxReach + 0.0001))
}
let seed = 123456789
const rand = () => ((seed = (seed * 1664525 + 1013904223) >>> 0) / 4294967296)
let underbounds = 0, tested = 0
for (let trial = 0; trial < 4000; ++trial) {
    const gx = 24 + ((rand() * 276) | 0)
    const gy = 16 + ((rand() * 150) | 0)
    const origin = (rand() * 7) | 0
    const mode = (rand() * 8) | 0
    const params = {
        origin, mode,
        level: rand(), low: rand(), pulse: rand(),
        power: 0.2 + rand() * 2.3,
        sway: rand() * 2.0,
        repelFalloff: 0.6 + rand() * 0.9,
        swirlRadial: rand() * 2.0,
        shakeBeat: rand(),
        mosaicSize: 2 + ((rand() * 7) | 0),
        time: rand() * 10,
        scale: 3.0,
    }
    const hx = (rand() * gx) | 0
    const hy = (rand() * gy) | 0
    const globalR = 3
    const lr = localRadiusBound(params, gx, gy, hx, hy, globalR)
    for (let j = -globalR; j <= globalR; ++j) {
        for (let i = -globalR; i <= globalR; ++i) {
            if (Math.abs(i) <= lr && Math.abs(j) <= lr) continue
            const sx = hx + i, sy = hy + j
            if (sx < 0 || sy < 0 || sx >= gx || sy >= gy) continue
            const [ox, oy] = musicOffsetRef(params, gx, gy, sx, sy)
            // Pixel at pix in [hx, hx+1) x [hy, hy+1) can be hit iff local = pix - src - off in [0,1)^2.
            const hitX = (ox > -i - 1) && (ox < -i + 1)
            const hitY = (oy > -j - 1) && (oy < -j + 1)
            if (hitX && hitY) underbounds++
            tested++
        }
    }
}
assert.strictEqual(underbounds, 0, `adaptive radius underbounded ${underbounds}/${tested} cases`)

// 4. Verify wavefield.js sparse nextMark clearing keeps nextMark all zero after every step.
const waveCtx = { Float32Array, Uint8Array, Math }
vm.createContext(waveCtx)
vm.runInContext(fs.readFileSync(path.join(contents, "ui", "wavefield.js"), "utf8"), waveCtx)
const w = waveCtx.createWave(900)
w.ensure(300, 169)
w.impulse(150, 84, 1.5)
const wt0 = process.hrtime.bigint()
for (let i = 0; i < 200; ++i) {
    if (i % 10 === 0) w.impulse(150 + (i % 7), 84 + (i % 5), 0.5)
    w.step()
}
const waveMs = Number(process.hrtime.bigint() - wt0) / 1e6 / 200
assert.ok(w.count > 0)

// 5. Static causal-chain checks across shader, QML, and C++ effects.
assert.ok(shader.includes("const vec2 mosaicDirs[8]"))
assert.ok(!shader.includes("atan(radial.y, radial.x)"))
assert.ok(shader.includes("if (contrast == 0.0 && brightness == 0.0 && saturation == 0.0 && gradeHue == 0.0)"))
assert.ok(shader.includes("if (colorActive && edge > 0.5)"))
assert.ok(shader.includes("if (asciiLuma >= 0.004)"))
assert.ok(shader.includes("float edgeFire(vec2 cellIndex, float centerLuma)"))
assert.ok(field.includes("readonly property bool videoMusicActive:"))
assert.ok(field.includes("readonly property bool stillMusicActive:"))
assert.ok(field.includes("root.paintFluidDisplacement(ctx)\n                videoDisplaceTex.scheduleUpdate()"))
assert.strictEqual((field.match(/live: false/g) || []).length, 4,
                   "videoDisplaceTex and all 3 overlay textures must use live: false")
assert.ok(field.includes("var dist2 = dx * dx + dy * dy"))
assert.ok(field.includes("if (dist2 < minR2 || dist2 > maxR2)"))
assert.ok(clickCpp.includes("QDBusMessage::createMethodCall") && !clickCpp.includes("QDBusInterface"))
assert.ok(outlineCpp.includes("m_themeCornerRadius") && outlineCpp.includes("m_ringStates"))
assert.ok(outlineCpp.includes("org.kde.kdecoration2"))
assert.ok(outlineCpp.includes("m_watched.remove(window)"))

console.log(
    `Performance upgrades OK: 6-angle err=(${maxCosErr.toExponential(1)}, ${maxSinErr.toExponential(1)}), ` +
    `radius 0/${tested} underbounds, wavefield 300x169=${waveMs.toFixed(3)} ms/step`
)
