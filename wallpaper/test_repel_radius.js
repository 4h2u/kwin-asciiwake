#!/usr/bin/env node
/* QML neighbor search radius must match the shader musicOffset intensity. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

const root = path.join(__dirname, "org.fj.asciiwake", "contents")
const glyph = fs.readFileSync(path.join(root, "ui", "GlyphField.qml"), "utf8")
const shader = fs.readFileSync(path.join(root, "shaders", "recolor.frag"), "utf8")

const start = glyph.indexOf("    function musicSearchRadius(")
const end = glyph.indexOf("    readonly property real searchRadius", start)
assert.ok(start >= 0 && end > start)
const context = { Math, Number, isFinite }
vm.createContext(context)
vm.runInContext(glyph.slice(start, end), context)

// Keep the two shader intensity branches in sync with the QML function.
const repel = ".035 + 0.22 * level + 0.30 * low + 0.65 * pulse"
const normal = ".06 + 0.26 * level + 0.34 * low + 0.38 * pulse"
assert.ok(shader.includes(repel), "shader repel weights changed")
assert.ok(shader.includes(normal), "shader normal weights changed")

let underbound = 0
for (const mode of [0, 1, 2, 6]) {
    for (const power of [0.2, 1, 2, 2.5]) {
        for (const sens of [0.25, 0.85, 1, 3]) {
            for (let i = 0; i <= 20; ++i) {
                for (let j = 0; j <= 20; ++j) {
                    const level = i / 20
                    const low = j / 20
                    for (const pulse of [0, 0.21, 0.5, 1]) {
                        const radius = context.musicSearchRadius(
                            level, low, pulse, power, mode, sens)
                        const intensity = (mode > 0
                            ? 0.035 + 0.22 * Math.min(1, level * sens)
                                + 0.30 * Math.min(1, low * sens)
                                + 0.65 * Math.min(1, pulse * sens)
                            : 0.06 + 0.26 * Math.min(1, level * sens)
                                + 0.34 * Math.min(1, low * sens)
                                + 0.38 * Math.min(1, pulse * sens))
                            * Math.max(0.2, Math.min(2.5, power))
                        const needed = Math.max(1, Math.min(3,
                            Math.ceil(Math.min(1, intensity) * 3)))
                        if (radius < needed)
                            ++underbound
                    }
                }
            }
        }
    }
}
assert.strictEqual(underbound, 0, "QML search radius underbounds shader displacement")
console.log("Repel search radius matches shader displacement weights OK")
