#!/usr/bin/env node
/* Static wiring checks for the idle search and black-source-cell culling. */
const assert = require("assert")
const crypto = require("crypto")
const fs = require("fs")
const path = require("path")

const root = path.join(__dirname, "org.fj.asciiwake", "contents")
const source = fs.readFileSync(path.join(root, "shaders/recolor.frag"), "utf8")
assert.ok(source.includes("float canvasDisplacementActive;"))
assert.ok(source.includes("float searchRadius;"))
assert.ok(source.includes("int radius = int(searchRadius + 0.5);"))
assert.ok(source.includes("if (canvasDisplacementActive < 0.5)"))
assert.ok(source.includes("bool idleBlack = lineArt < 0.5 && searchRadius < 0.5"))
assert.ok(source.includes("black = lineArt < 0.5"))
assert.ok(source.includes("if (black && dot(pointer, pointer) <= 0.01)"))
assert.ok(source.includes("dot(col, vec3(0.299, 0.587, 0.114)) <= 0.0001"))
assert.ok(source.includes("float occupancyEnabled;"))
assert.ok(source.includes("bool occupancyActive = occupancyEnabled > 0.5 && lineArt < 0.5 && brightness <= 0.0;"))
assert.ok(source.includes("if (atlasMode < 0.5)"))
assert.ok(source.includes("&& (glyphMode < 0.5 || glyphMode > 1.5)"))
assert.ok(source.includes("if (mosaicEnabled > 0.5)"))

const hashes = ["shaders/recolor.frag.qsb", "ui/shaders/recolor.frag.qsb"].map(file =>
    crypto.createHash("sha256").update(fs.readFileSync(path.join(root, file))).digest("hex"))
assert.strictEqual(hashes[0], hashes[1], "both QML-visible shader copies must match")
console.log("Shader idle radius, black-cell culling and synchronized QSB artifacts OK")
