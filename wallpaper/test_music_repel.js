#!/usr/bin/env node
/* Offline direction/magnitude checks for the actual GlyphField music painter. */
const assert = require("assert")
const fs = require("fs")
const vm = require("vm")
const path = require("path")

const qml = fs.readFileSync(path.join(
    __dirname, "org.fj.asciiwake/contents/ui/GlyphField.qml"), "utf8")
const start = qml.indexOf("    function paintMusicDisplacement(ctx)")
const next = /^    (?:FrameAnimation|Timer)\s*\{/m.exec(qml.slice(start))
const end = next ? start + next.index : -1
assert.ok(start >= 0 && end > start)

function harness(origin = 2, strength = 1) {
    const cells = new Map()
    const context = {
        Math, Number,
        musicReactive: true, columns: 9, rows: 9,
        musicOrigin: origin, musicMode: 1,
        musicLevel: 0.4, musicLow: 0.3, musicPulse: 0.25,
        musicStrength: strength, musicAge: 1.2,
    }
    vm.createContext(context)
    context.paint = vm.runInContext("(" + qml.slice(start, end).trim() + ")", context)
    const ctx = {
        fillStyle: "#808080",
        fillRect(col, row) { cells.set(col + "," + row, ctx.fillStyle) },
    }
    return { context, cells, paint: () => context.paint(ctx) }
}

function channels(css) {
    const parts = css.match(/\d+/g).map(Number)
    return { x: parts[0], y: parts[1] }
}
function near(h, col, row) {
    const key = col + "," + row
    assert.ok(h.cells.has(key), "near-origin cell must be displaced: " + key)
    return channels(h.cells.get(key))
}

for (let origin = 0; origin <= 6; ++origin) {
    const h = harness(origin)
    h.paint()
    if (origin === 0) {
        assert.ok(near(h, 4, 0).y < 128 && near(h, 4, 8).y > 128)
    } else if (origin === 1) {
        assert.ok(near(h, 4, 0).y > 128)
    } else if (origin === 2) {
        assert.ok(near(h, 4, 8).y < 128)
    } else if (origin === 3) {
        assert.ok(near(h, 0, 4).x > 128)
    } else if (origin === 4) {
        assert.ok(near(h, 8, 4).x < 128)
    } else if (origin === 5) {
        const topLeft = near(h, 0, 0)
        assert.ok(topLeft.x > 128 && topLeft.y < 128)
        const other = near(h, 1, 2)
        assert.ok(other.x < 128 && other.y > 128)
    } else {
        const topLeft = near(h, 0, 0)
        const bottomRight = near(h, 8, 8)
        assert.ok(topLeft.x < 128 && topLeft.y < 128)
        assert.ok(bottomRight.x > 128 && bottomRight.y > 128)
    }
}

{
    const weak = harness(2, 0.5), strong = harness(2, 1.5)
    weak.paint(); strong.paint()
    const a = 128 - near(weak, 4, 8).y
    const b = 128 - near(strong, 4, 8).y
    assert.ok(Math.abs(b / a - 3) <= 1, "MusicStrength must scale displacement clearly")
}
{
    const h = harness(2)
    h.context.musicLevel = 0
    h.context.musicLow = 0
    h.context.musicPulse = 0
    h.paint()
    assert.strictEqual(h.cells.size, 0, "audio reset must leave a neutral canvas")
}
{
    // The original vibration branch remains sinusoidal and distinct from Repel.
    const h = harness(2)
    h.context.musicMode = 0
    h.paint()
    const first = near(h, 4, 8)
    h.context.musicAge += 0.1
    h.paint()
    const second = near(h, 4, 8)
    assert.notDeepStrictEqual(first, second)
}

console.log("Music Repel: all origins, strength scaling, neutral reset and Vibrate OK")
