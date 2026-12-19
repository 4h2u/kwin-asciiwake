#!/usr/bin/env node
/* Static wiring checks for the idle search and black-source-cell culling. */
const assert = require("assert")
const crypto = require("crypto")
const fs = require("fs")
const path = require("path")

const root = path.join(__dirname, "org.fj.asciiwake", "contents")
const source = fs.readFileSync(path.join(root, "shaders/recolor.frag"), "utf8")
assert.ok(source.includes("float displacementActive;"))
assert.ok(source.includes("int radius = displacementActive < 0.5 ? 0 : (holeMode > 0.5 ? 2 : 3);"))
assert.ok(source.includes("if (displacementActive < 0.5)"))
assert.ok(source.includes("if (lineArt < 0.5 && !moved"))
assert.ok(source.includes("dot(col, vec3(0.299, 0.587, 0.114)) <= 0.0001"))

const hashes = ["shaders/recolor.frag.qsb", "ui/shaders/recolor.frag.qsb"].map(file =>
    crypto.createHash("sha256").update(fs.readFileSync(path.join(root, file))).digest("hex"))
assert.strictEqual(hashes[0], hashes[1], "both QML-visible shader copies must match")
console.log("Shader idle radius, black-cell culling and synchronized QSB artifacts OK")
