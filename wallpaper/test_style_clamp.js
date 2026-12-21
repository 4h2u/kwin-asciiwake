#!/usr/bin/env node
/* Style 0 (Shaded) must not be coerced to 2 (Edges + shading). */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

const main = fs.readFileSync(
    path.join(__dirname, "org.fj.asciiwake", "contents", "ui", "main.qml"), "utf8")
const start = main.indexOf("    function clampStyle(")
const end = main.indexOf("\n    function", start + 1)
assert.ok(start >= 0 && end > start)
const context = { Number, isFinite }
vm.createContext(context)
vm.runInContext(main.slice(start, end), context)

for (const value of [0, 1, 2, 3])
    assert.strictEqual(context.clampStyle(value), value,
                       `style ${value} must be preserved`)
for (const value of [-1, 4, 99, "bad", undefined, null])
    assert.strictEqual(context.clampStyle(value), 2,
                       `invalid style ${value} must fall back to 2`)
console.log("Style clamp preserves Shaded (0) and the edge/line styles OK")
