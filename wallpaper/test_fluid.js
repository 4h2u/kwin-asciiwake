#!/usr/bin/env node
/* Offline regression/performance checks for contents/ui/fluid.js. */
const assert = require("assert")
const fs = require("fs")
const vm = require("vm")
const path = require("path")

const source = fs.readFileSync(path.join(
    __dirname, "org.fj.asciiwake/contents/ui/fluid.js"), "utf8")
const context = { console, Float32Array, Math }
vm.createContext(context)
vm.runInContext(source, context)
vm.runInContext(fs.readFileSync(path.join(
    __dirname, "org.fj.asciiwake/contents/ui/jelly.js"), "utf8"), context)

for (const [columns, rows, expectedScale] of [[135, 76, 3], [300, 169, 6]]) {
    const solver = context.createSolver()
    solver.resize(columns, rows)
    assert.strictEqual(solver.scale, expectedScale)
    assert.ok(solver.width * solver.height <= 1600)
    for (let n = 0; n < 80; ++n) {
        const t = n / 79
        solver.splat(columns * (0.2 + 0.6 * t),
                     rows * (0.5 + 0.2 * Math.sin(t * Math.PI * 4)),
                     120, 40, 1.2)
        solver.step()
    }
    assert.ok(solver.active.length > 0)
    assert.ok(solver.maxDensity > 0.025)
    const snapshot = Array.from(solver.density)
    const repeat = context.createSolver()
    repeat.resize(columns, rows)
    for (let n = 0; n < 80; ++n) {
        const t = n / 79
        repeat.splat(columns * (0.2 + 0.6 * t),
                     rows * (0.5 + 0.2 * Math.sin(t * Math.PI * 4)),
                     120, 40, 1.2)
        repeat.step()
    }
    assert.deepStrictEqual(Array.from(repeat.density), snapshot)

    let frames = 0
    const started = process.hrtime.bigint()
    while (solver.active.length && frames < 600) {
        solver.step()
        ++frames
    }
    const elapsed = Number(process.hrtime.bigint() - started) / 1e6
    assert.strictEqual(solver.active.length, 0, "smoke must fade completely")
    assert.strictEqual(solver.bounds, null)
    solver.clear()
    assert.strictEqual(solver.steps, 0)
    console.log(`${columns}x${rows}: sim=${solver.width}x${solver.height}, ` +
                `fade=${frames} frames, ${(elapsed / Math.max(1, frames)).toFixed(2)} ms/step`)
}

for (const [columns, rows] of [[135, 76], [300, 169]]) {
    const jelly = context.createJelly()
    const fluid = context.createSolver()
    jelly.resize(columns, rows)
    fluid.resize(columns, rows)
    const count = columns * rows
    const chars = new Array(count).fill("@")
    const colors = new Array(count).fill("#77dfe8")
    jelly.source = { chars: chars.join(""), colors }
    for (let row = 0; row < rows; ++row)
        for (let col = 0; col < columns; ++col)
            jelly.mask[col + 1 + (row + 1) * jelly.stride]
                = col > columns * 0.2 && col < columns * 0.8
                  && row > rows * 0.2 && row < rows * 0.8 ? 0.8 : 0
    jelly.impact(columns / 2, rows / 2, 0, -1, 30, -40, 2.6, 0)
    assert.strictEqual(jelly.chunks.length, 1)
    assert.strictEqual(jelly.chunks[0].glyphs[12], "@")
    assert.strictEqual(jelly.chunks[0].colors[12], "#77dfe8")
    assert.ok(jelly.hole[(columns / 2 | 0) + (rows / 2 | 0) * jelly.stride] > 0)
    jelly.update()
    assert.ok(jelly.activeCells.length > 0)
    assert.strictEqual(jelly.hole[(columns / 2 | 0) + (rows / 2 | 0) * jelly.stride], 1,
                       "chunk home must stay hidden while the chunk is alive")

    const started = process.hrtime.bigint()
    for (let n = 0; n < 100; ++n) {
        if (n % 4 === 0)
            fluid.splat(columns * (0.3 + n / 500), rows / 2, 100, -20, 1.2)
        fluid.step(jelly)
        jelly.update()
    }
    const elapsed = Number(process.hrtime.bigint() - started) / 1e6

    let frames = 0
    while ((fluid.active.length || jelly.activeCells.length || jelly.chunks.length)
           && frames < 600) {
        fluid.step(jelly)
        jelly.update()
        ++frames
    }
    assert.strictEqual(fluid.active.length, 0)
    assert.strictEqual(jelly.activeCells.length, 0, "springs and holes must heal")
    assert.strictEqual(jelly.chunks.length, 0, "chunks must expire")
    assert.strictEqual(jelly.bounds, null)
    console.log(`${columns}x${rows} combined: ${(elapsed / 100).toFixed(2)} ms/step, ` +
                `settle=${frames} frames, chunks/healing OK`)
}

// Empty/photo/background cells never create velocity, holes or chunk glyphs.
const empty = context.createJelly()
empty.resize(32, 20)
empty.source = { chars: new Array(32 * 20).fill("@").join(""),
                 colors: new Array(32 * 20).fill("#ffffff") }
empty.impact(16, 10, 0, -1, 0, -15, 1.7, 0)
empty.update()
assert.strictEqual(empty.chunks.length, 0)
assert.strictEqual(empty.activeCells.length, 0)

const isolated = context.createJelly()
isolated.resize(32, 20)
isolated.source = empty.source
const visibleIndex = 16 + 10 * isolated.stride
isolated.mask[visibleIndex] = 1
isolated.impact(16, 10, 0, -1, 0, -15, 1.7, 0)
assert.strictEqual(isolated.chunks.length, 1)
assert.strictEqual(isolated.chunks[0].glyphs.filter(ch => ch !== " ").length, 1)
assert.strictEqual(isolated.chunks[0].glyphs[12], "@")
assert.strictEqual(isolated.hole[visibleIndex], 1)
console.log("empty clicks and visible-only chunk sources OK")
