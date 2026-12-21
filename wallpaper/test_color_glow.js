#!/usr/bin/env node
/* Optional vivid-colour bloom: no extra pass, no cost while disabled. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const contents = path.join(__dirname, "org.fj.asciiwake", "contents")
const shader = fs.readFileSync(path.join(contents, "shaders", "recolor.frag"), "utf8")
const glyph = fs.readFileSync(path.join(contents, "ui", "GlyphField.qml"), "utf8")
const video = fs.readFileSync(path.join(contents, "ui", "VideoField.qml"), "utf8")
const main = fs.readFileSync(path.join(contents, "ui", "main.qml"), "utf8")
const config = fs.readFileSync(path.join(contents, "ui", "config.qml"), "utf8")
const settings = fs.readFileSync(path.join(contents, "ui", "settings.qml"), "utf8")
const xml = fs.readFileSync(path.join(contents, "config", "main.xml"), "utf8")

assert.match(shader, /float colorGlowEnabled;/)
assert.match(shader, /vec3 vividGlow\(vec3 col\)/)
assert.match(shader, /brightness \* \(0\.25 \+ 0\.75 \* saturation\)/)
assert.match(shader, /smoothstep\(0\.25, 0\.85, brightness\)/)
assert.match(shader, /if \(colorGlowEnabled > 0\.5 && lineArt < 0\.5 && atlasMode > 0\.5\)/)
assert.match(shader, /const float glowRadius = 0\.45;/)
assert.match(shader, /for \(int k = 0; k < 4; \+\+k\)/)
assert.match(shader, /atlasInkIndexed\(nlocal, ncell\)/)
assert.match(shader, /vividGlow\(graded\(source\.rgb\)\) \* ink/)
assert.match(shader, /glowColor \* 0\.25 \* 0\.85 \* exterior/)
assert.match(shader, /1\.0 - clamp\(coverage, 0\.0, 1\.0\)/)
assert.ok(!shader.includes("cos(angle)") && !shader.includes("sin(angle)"))
assert.ok(!shader.includes("colorGlow += vividGlow(col)"))
assert.match(video, /property bool glow: false/)
assert.match(video, /property real colorGlowEnabled: root\.glow \? 1\.0 : 0\.0/)
assert.strictEqual((glyph.match(/\bglow: root\.glow\b/g) || []).length, 2)
assert.match(main, /glow: \{ root\.configEpoch; return root\.configuration\.Glow === true \}/)
assert.match(config, /property bool cfg_Glow: false/)
assert.match(config, /text: "Color glow"/)
assert.match(settings, /objectName: "ColorGlowCheck"/)
assert.ok(!settings.includes("Bright, saturated glyph colors gain a soft glow"))
assert.ok(!config.includes("Bright, saturated glyph colors gain a soft glow"))
assert.match(xml, /<entry name="Glow" type="Bool">[\s\S]*?<default>false<\/default>/)

// Line-art intentionally bypasses colour glow to preserve its flat palette.
const lineStart = shader.indexOf("    if (lineArt > 0.5)")
const lineEnd = shader.indexOf("    // Whole-image tint", lineStart)
assert.ok(!shader.slice(lineStart, lineEnd).includes("colorGlow"))

function smoothstep(a, b, x) {
    const t = Math.max(0, Math.min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}
function vivid(rgb) {
    const high = Math.max(...rgb), low = Math.min(...rgb)
    const chroma = high - low
    const saturation = high > .001 ? chroma / high : 0
    const brightness = Math.max(0, Math.min(1, high))
    return brightness * (.25 + .75 * saturation) * smoothstep(.25, .85, brightness)
}
assert.strictEqual(vivid([0, 0, 0]), 0)
assert.ok(vivid([.8, .8, .8]) > 0)
assert.strictEqual(vivid([.20, .05, .05]), 0)
assert.ok(vivid([1, .05, .05]) > .90)
assert.ok(vivid([.05, .2, 1]) > .90)
assert.ok(vivid([0, 1, 1]) > .90)
assert.ok(vivid([1, .05, .05]) > vivid([.5, .05, .05]))
assert.ok(vivid([.5, .05, .05]) > vivid([.2, .05, .05]))
assert.ok(vivid([.8, .8, .1]) > vivid([.8, .8, .8]))
console.log("Color glow defaults, shader gates, vivid math and QML bindings OK")
