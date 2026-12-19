#!/usr/bin/env node
/* Old multi-tap vs conservative one-tap packed tile reachability. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")

function oldTileCanReach(mask, homeX, homeY, radius, tileW = 2, tileH = 2) {
    const x0 = Math.max(0, Math.floor((homeX - radius) / 4))
    const x1 = Math.min(tileW - 1, Math.floor((homeX + radius) / 4))
    const y0 = Math.max(0, Math.floor((homeY - radius) / 4))
    const y1 = Math.min(tileH - 1, Math.floor((homeY + radius) / 4))
    for (let y = y0; y <= y1; ++y)
        for (let x = x0; x <= x1; ++x)
            if (mask[y * tileW + x]) return true
    return false
}
function pack(mask, w, h) {
    const out = []
    for (let y = 0; y < h; ++y) for (let x = 0; x < w; ++x) {
        let near = 0
        for (let yy = Math.max(0, y - 1); yy < Math.min(h, y + 2); ++yy)
            for (let xx = Math.max(0, x - 1); xx < Math.min(w, x + 2); ++xx)
                near |= mask[yy * w + xx]
        out.push([mask[y * w + x] ? 1 : 0, near ? 1 : 0])
    }
    return out
}
function packedReach(packed, x, y, radius) {
    return radius === 0 ? packed[0] !== 0 : packed[1] !== 0
}

const occupiedFar = [1, 0, 0, 0]
assert.strictEqual(oldTileCanReach(occupiedFar, 4, 4, 0), false)
assert.strictEqual(oldTileCanReach(occupiedFar, 4, 4, 3), true)
assert.strictEqual(oldTileCanReach(occupiedFar, 0, 0, 0), true)
assert.strictEqual(oldTileCanReach([1, 0, 0, 0], 3, 3, 0), true,
                   "same-tile occupancy is intentionally conservative")
assert.strictEqual(oldTileCanReach([0, 0, 0, 0], 3, 3, 3), false)

// Exhaustive home/radius checks over deterministic randomized tile masks.
let seed = 0x12345678
function random01() {
    seed = (seed * 1664525 + 1013904223) >>> 0
    return seed < 0x80000000 ? 0 : 1
}
for (let trial = 0; trial < 100; ++trial) {
    const mask = Array.from({length: 12}, random01)
    const packed = pack(mask, 4, 3)
    for (let y = 0; y < 12; ++y) for (let x = 0; x < 16; ++x)
        for (let radius = 0; radius <= 3; ++radius) {
            const oldValue = oldTileCanReach(mask, x, y, radius, 4, 3)
            const newValue = packedReach(packed[Math.floor(y / 4) * 4 + Math.floor(x / 4)], x, y, radius)
            if (oldValue)
                assert.ok(newValue, "packed mask must never cull a reachable cell")
            if (radius === 0)
                assert.strictEqual(newValue, oldValue)
        }
}

const source = fs.readFileSync(path.join(__dirname,
    "org.fj.asciiwake", "contents", "shaders", "recolor.frag"), "utf8")
assert.ok(source.includes("searchRadius < 0.5 ? packed.r : packed.g"))
assert.ok(source.includes("effectHue >= 0.0 && canvasDisplacementActive > 0.5"))
const field = fs.readFileSync(path.join(__dirname,
    "org.fj.asciiwake", "contents", "ui", "GlyphField.qml"), "utf8")
assert.ok(field.includes('Qt.resolvedUrl("cell-tile-reach.png")'),
          "applyCells must load the packed RGBA reach texture")
assert.ok(!field.includes('Qt.resolvedUrl("cell-tiles.png")'),
          "the legacy R8 tile mask must not overwrite the reach texture")
console.log("Packed one-tap tile reach is conservative across 76,800 randomized cases")
