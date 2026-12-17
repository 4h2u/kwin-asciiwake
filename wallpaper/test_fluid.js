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

for (const [columns, rows, expectedScale] of [[135, 76, 2], [300, 169, 4]]) {
    const solver = context.createSolver()
    solver.resize(columns, rows)
    assert.strictEqual(solver.scale, expectedScale)
    assert.ok(solver.width * solver.height <= 4800)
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
