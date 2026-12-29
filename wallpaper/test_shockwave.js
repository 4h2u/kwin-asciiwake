#!/usr/bin/env node
/* Regression tests for click shockwave & Shock-mode causal chains across settings. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

const uiDir = path.join(__dirname, "org.fj.asciiwake", "contents", "ui")
const glyphQml = fs.readFileSync(path.join(uiDir, "GlyphField.qml"), "utf8")
const mainQml = fs.readFileSync(path.join(uiDir, "main.qml"), "utf8")
const bodylistCode = fs.readFileSync(path.join(uiDir, "bodylist.js"), "utf8")
    .replace(/^\s*\.pragma\s+library\s*/m, "")

function extractFunction(src, name) {
    const marker = `function ${name}(`
    const start = src.indexOf(marker)
    assert.ok(start >= 0, `missing ${marker}`)
    let depth = 0
    let bodyStart = -1
    for (let i = start; i < src.length; ++i) {
        if (src[i] === "{") {
            if (bodyStart < 0) bodyStart = i
            depth++
        } else if (src[i] === "}") {
            depth--
            if (depth === 0 && bodyStart >= 0)
                return src.slice(start, i + 1)
        }
    }
    throw new Error(`unterminated ${marker}`)
}

function makeHarness(mouseMode) {
    const BodyList = vm.runInNewContext(`${bodylistCode}; ({ createList })`)
    const bodies = BodyList.createList()
    const ctx = {
        Math, Date,
        width: 800, height: 480,
        columns: 40, rows: 24,
        contentX: 0, contentY: 0, cw: 20, ch: 20,
        fit: 1, radius: 40, smoothMode: 1,
        activePool: 60, mouseMode,
        clickBurst: true, videoPaused: false, covered: false,
        videoMode: false, overlayOnly: false,
        pointerX: -1, pointerY: -1, aimX: -1, aimY: -1,
        lastInput: 0, lastTick: 0,
        live: 0, waveLive: 0, waveCap: 900,
        fluidFrame: 0, fluidActive: false,
        activeBursts: [], burstX: -1, burstY: -1, burstR: 0,
        burstSpeed: 18, burstLimit: 1600, burstLeft: 0,
        bodies, body: bodies,
        get bodyIds() { return bodies.ids },
        root: { glyphRamp: " .:-=+*#%@" },
        nearestResult: [0, 0, 0],
        nearest(px, py, x0, y0, x1, y1, out) {
            const dx = px - x1, dy = py - y1
            out[0] = dx; out[1] = dy; out[2] = Math.hypot(dx, dy)
            return out
        },
        cellAllowed: () => true,
        glitchPower: () => 1,
        scramblePower: () => 1,
        stepWave: () => {},
        resetWave: () => { ctx.waveLive = 0 },
        waveImpulse: () => {},
        stepFluid: () => {},
        emitFluid: () => {},
        fluidPower: () => 1,
        videoDisplace: { requestPaint: () => {} },
        paintItems: () => {},
        ticker: { running: false },
    }
    const code = [
        extractFunction(glyphQml, "click"),
        extractFunction(glyphQml, "burst"),
        extractFunction(glyphQml, "stepBurst"),
        extractFunction(glyphQml, "physics"),
    ].join("\n")
    vm.runInNewContext(code, ctx)
    return ctx
}

// 1. Glitch (4), Ripple (2), and Scramble (6) must integrate burst bodies AND settle to 0.
for (const mode of [2, 4, 6]) {
    const h = makeHarness(mode)
    h.click(400, 240)
    assert.strictEqual(h.activeBursts.length, 1)
    assert.ok(h.ticker.running)
    let maxDisp = 0
    const now0 = Date.now()
    h.lastInput = now0 - 500
    h.lastTick = now0 - 16
    for (let f = 0; f < 160; ++f) {
        h.lastTick = Date.now() - 16
        h.physics()
        for (let k = 0; k < h.bodyIds.length; ++k) {
            const id = h.bodyIds[k]
            maxDisp = Math.max(maxDisp, Math.hypot(h.body.x[id], h.body.y[id]))
        }
    }
    assert.ok(maxDisp > 5, `mode ${mode}: click shockwave must displace glyphs (got ${maxDisp})`)
    assert.strictEqual(h.burstLeft, 0, `mode ${mode}: burst must finish`)
    let stillMoving = 0
    let remainingBurst = 0
    for (let k = 0; k < h.bodyIds.length; ++k) {
        const id = h.bodyIds[k]
        if (h.body.burst[id]) remainingBurst++
        if (Math.abs(h.body.vx[id]) + Math.abs(h.body.vy[id]) > 0.08
                || Math.abs(h.body.x[id]) + Math.abs(h.body.y[id]) > 0.4)
            stillMoving++
    }
    assert.strictEqual(remainingBurst, 0, `mode ${mode}: burst bodies must settle & be removed`)
    assert.strictEqual(stillMoving, 0, `mode ${mode}: no moving bodies may remain so ticker stops`)
}

// 2. Crowded eviction must not kill active burst bodies between activePool and activePool+260.
{
    const h = makeHarness(0)
    h.activePool = 10
    h.click(400, 240)
    h.lastInput = Date.now() - 500
    h.lastTick = Date.now() - 16
    for (let f = 0; f < 4; ++f) {
        h.lastTick = Date.now() - 16
        h.physics()
    }
    const afterExpand = h.live
    assert.ok(afterExpand > h.activePool, `expected burst to exceed activePool (${afterExpand} <= ${h.activePool})`)
    h.lastTick = Date.now() - 16
    h.physics()
    assert.ok(h.live > h.activePool, "active burst bodies must not be evicted immediately by crowded check")
}

// 3. Multi-burst allows overlapping rings (capped at 4) and dt-scales radius advance.
{
    const h = makeHarness(0)
    h.click(200, 200)
    h.click(600, 240)
    assert.strictEqual(h.activeBursts.length, 2, "two quick clicks must keep both rings alive")
    const r0 = h.activeBursts[0].r
    h.stepBurst(0.5)
    const halfAdvance = h.activeBursts[0].r - r0
    const r1 = h.activeBursts[0].r
    h.stepBurst(1.0)
    const fullAdvance = h.activeBursts[0].r - r1
    assert.ok(Math.abs(fullAdvance - 2 * halfAdvance) < 1e-6, "burst radius advance must scale linearly with dt step")
    for (let i = 0; i < 6; ++i)
        h.burst(100 + i * 50, 200)
    assert.strictEqual(h.activeBursts.length, 4, "concurrent bursts must be capped at 4")
}

// 4. Static wiring checks: Shock dt scaling, Line Art contrast, covered before click in main.qml.
assert.match(glyphQml, /body\.vx\[i2\] \+= nx \* 7 \* fit \* step/)
assert.match(glyphQml, /if \(root\.lineArt\)\s+ctx\.strokeStyle = root\.lineEdge/)
assert.ok(mainQml.indexOf("root.covered = p.covered") < mainQml.indexOf("field.click(lx, ly)"),
          "main.qml must apply p.covered before field.click")
assert.ok(mainQml.indexOf("root.videoPaused = p.paused") < mainQml.indexOf("field.click(lx, ly)"),
          "main.qml must apply p.paused before field.click")

console.log("Shockwave physics, multi-burst, dt scaling and covered ordering OK")
