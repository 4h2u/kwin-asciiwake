#!/usr/bin/env node
/* Conservative expanded-tile reachability reference checks. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")

function tileCanReach(mask, homeX, homeY, radius, tileW = 2, tileH = 2) {
    const x0 = Math.max(0, Math.floor((homeX - radius) / 4))
    const x1 = Math.min(tileW - 1, Math.floor((homeX + radius) / 4))
    const y0 = Math.max(0, Math.floor((homeY - radius) / 4))
    const y1 = Math.min(tileH - 1, Math.floor((homeY + radius) / 4))
    for (let y = y0; y <= y1; ++y)
        for (let x = x0; x <= x1; ++x)
            if (mask[y * tileW + x]) return true
    return false
}

const occupiedFar = [1, 0, 0, 0] // one occupied source in tile (0,0)
assert.strictEqual(tileCanReach(occupiedFar, 4, 4, 0), false)
assert.strictEqual(tileCanReach(occupiedFar, 4, 4, 3), true)
assert.strictEqual(tileCanReach(occupiedFar, 0, 0, 0), true)
assert.strictEqual(tileCanReach([1, 0, 0, 0], 3, 3, 0), true,
                   "same-tile occupancy is intentionally conservative")
assert.strictEqual(tileCanReach([0, 0, 0, 0], 3, 3, 3), false)

const source = fs.readFileSync(path.join(__dirname,
    "org.fj.asciiwake", "contents", "shaders", "recolor.frag"), "utf8")
assert.ok(source.includes("home.x - searchRadius"))
assert.ok(source.includes("home.x + searchRadius"))
assert.ok(source.includes("effectHue >= 0.0 && canvasDisplacementActive > 0.5"))
console.log("Tile occupancy radius expansion, conservative sharing and pointer guard OK")
