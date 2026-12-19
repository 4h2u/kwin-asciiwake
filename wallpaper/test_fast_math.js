#!/usr/bin/env node
/* Numeric fast-math bounds and Center-normalization checks. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")

function fastSin(x) {
    const pi = Math.PI, tau = Math.PI * 2
    const wrapped = x - tau * Math.floor((x + pi) / tau)
    const z = wrapped * wrapped
    return wrapped * (1 + z * (-0.1666666666667 + z * (0.0083333333333
        + z * (-0.0001984126984 + z * (0.0000027557319
        + z * (-0.0000000250521085 + z * (0.0000000001605904384
        + z * -0.0000000000007647163732)))))))
}
function fastCos(x) { return fastSin(x + Math.PI / 2) }
function fastExpNeg(x) { return 2 ** (-x * 1.4426950408889634) }

let maxSin = 0, maxCos = 0
for (let i = 0; i <= 40000; ++i) {
    const x = -Math.PI * 20 + i * Math.PI / 1000
    maxSin = Math.max(maxSin, Math.abs(fastSin(x) - Math.sin(x)))
    maxCos = Math.max(maxCos, Math.abs(fastCos(x) - Math.cos(x)))
}
assert.ok(maxSin < 0.00001 && maxCos < 0.00001)
let maxExpRelative = 0
for (let i = 0; i <= 20000; ++i) {
    const x = i / 1000
    const expected = Math.exp(-x)
    maxExpRelative = Math.max(maxExpRelative,
        Math.abs(fastExpNeg(x) - expected) / Math.max(1e-30, expected))
}
assert.ok(maxExpRelative < 1e-12)
for (const [x, y] of [[1, 0], [3, 4], [-7, 2], [0, -9]]) {
    const scale = 1 / Math.sqrt(x * x + y * y)
    assert.ok(Math.abs(Math.hypot(x * scale, y * scale) - 1) < 1e-12)
}

const source = fs.readFileSync(path.join(__dirname,
    "org.fj.asciiwake", "contents", "shaders", "recolor.frag"), "utf8")
assert.ok(source.includes("float fastSin(float x)"))
assert.ok(source.includes("radial * inversesqrt(len2)"))
assert.ok(source.includes("return exp2(-x * 1.4426950408889634);"))
assert.ok(!source.includes("pow(atten, 1.25)"))
console.log("Fast sine/cosine max errors", maxSin, maxCos,
            "max exp relative error", maxExpRelative, "and radial normalization OK")
