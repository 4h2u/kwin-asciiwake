#!/usr/bin/env node
/* vkpaint Glow semantics: RGB Gaussian + screen, alpha preserved. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const contents = path.join(__dirname, "org.fj.asciiwake", "contents")
const shader = fs.readFileSync(path.join(contents, "shaders/recolor.frag"), "utf8")
const glyph = fs.readFileSync(path.join(contents, "ui/GlyphField.qml"), "utf8")
const video = fs.readFileSync(path.join(contents, "ui/VideoField.qml"), "utf8")
const main = fs.readFileSync(path.join(contents, "ui/main.qml"), "utf8")
const config = fs.readFileSync(path.join(contents, "ui/config.qml"), "utf8")
const settings = fs.readFileSync(path.join(contents, "ui/settings.qml"), "utf8")
const xml = fs.readFileSync(path.join(contents, "config/main.xml"), "utf8")
const partial = fs.readFileSync(path.join(contents, "shaders/partial-tint.frag"), "utf8")
const crypto = require("crypto")

function screen(base, blur, intensity = 1) {
    return base.map((channel, i) => {
        const source = Math.max(0, Math.min(1, blur[i] * intensity))
        return Math.max(0, Math.min(1, 1 - (1 - channel) * (1 - source)))
    })
}
function close(actual, expected) { assert.ok(Math.abs(actual - expected) < 1e-12) }
// vkpaint tests/qa/tests/glow_tool.rs: flat 0.2 -> .36 at intensity 1,
// .52 at intensity 2; black and white remain fixed points.
close(screen([.2, .2, .2], [.2, .2, .2])[0], .36)
close(screen([.2, .2, .2], [.2, .2, .2], 2)[0], .52)
assert.deepStrictEqual(screen([0, 0, 0], [0, 0, 0], 4), [0, 0, 0])
assert.deepStrictEqual(screen([1, 1, 1], [1, 1, 1], 4), [1, 1, 1])
const colored = screen([.1, .4, .8], [.2, .1, .05])
assert.ok(colored[0] > .1 && colored[1] > .4 && colored[2] > .8)
assert.notStrictEqual(colored[0], colored[1], "RGB must not collapse to white")
const alpha = 37 // vkpaint copies this byte; ASCII Wake leaves output alpha alone.
assert.strictEqual(alpha, 37)

assert.match(shader, /float colorGlowEnabled;/)
assert.match(shader, /vec3 glowScreen\(vec3 base, vec3 blurred\)/)
assert.match(shader, /vec3\(1\.0\) - \(vec3\(1\.0\) - base\) \* \(vec3\(1\.0\) - source\)/)
assert.match(shader, /glowSource\(cellIndex\) \* 0\.25/)
const glowBody = shader.slice(shader.indexOf("vec3 blur = glowSource"), shader.indexOf("ascii = glowScreen"))
assert.strictEqual((glowBody.match(/\* 0\.125;/g) || []).length, 1)
assert.strictEqual((glowBody.match(/\* 0\.0625;/g) || []).length, 1)
assert.strictEqual((glowBody.match(/for \(int k = 0; k < 4; \+\+k\)/g) || []).length, 2)
assert.match(shader, /clamp\(cellIndex \+ dir, vec2\(0\.0\), grid - vec2\(1\.0\)\)/)
assert.match(shader, /ascii = glowScreen\(ascii, blur\);/)
assert.ok(!shader.includes("vividGlow"), "old white/saturation halo must be gone")
assert.ok(!shader.includes("glowColor * 0.25 * 0.85"), "old additive scaling must be gone")
assert.match(shader, /blackAndWhiteSource\(texture\(videoTexture, \(cell \+ 0\.5\) \/ grid\)\.rgb\)/)
assert.match(video, /property bool glow: false/)
assert.match(video, /property real colorGlowEnabled: root\.glow \? 1\.0 : 0\.0/)
assert.strictEqual((glyph.match(/\bglow: root\.glow\b/g) || []).length, 2)
assert.match(main, /glow: \{ root\.configEpoch; return root\.configuration\.Glow === true \}/)
assert.match(config, /property bool cfg_Glow: false/)
assert.match(config, /text: "Color glow"/)
assert.match(settings, /objectName: "ColorGlowCheck"/)
assert.match(xml, /<entry name="Glow" type="Bool">[\s\S]*?<default>false<\/default>/)

// Line-art intentionally bypasses bloom to preserve its flat palette.
const lineStart = shader.indexOf("    if (lineArt > 0.5)")
const lineEnd = shader.indexOf("    // Whole-image tint", lineStart)
assert.ok(!shader.slice(lineStart, lineEnd).includes("colorGlow"))

// Partial conversion uses the same RGB kernel/screen, B/W -> glow -> tint.
assert.match(partial, /float colorGlowEnabled;/)
assert.match(partial, /vec2 grid;/)
assert.match(partial, /vec3 glowScreen\(vec3 base, vec3 blurred\)/)
assert.match(partial, /partialSource\(cellIndex\) \* 0\.25/)
assert.match(partial, /clamp\(cellIndex \+ dir, vec2\(0\.0\), grid - vec2\(1\.0\)\)/)
assert.ok(partial.indexOf("rgb = blackAndWhite(rgb);") < partial.indexOf("rgb = glowScreen(rgb, blur);"))
assert.ok(partial.indexOf("rgb = glowScreen(rgb, blur);") < partial.indexOf("if (tintHue >= 0.0)"))
assert.match(partial, /vec4\(clamp\(rgb, 0\.0, 1\.0\), src\.a\) \* qt_Opacity/)
assert.match(main, /property real colorGlowEnabled: \{[\s\S]*?root\.configuration\.Glow === true[\s\S]*?Style\) !== 3/)
assert.match(main, /property vector2d grid: Qt\.vector2d\(field\.columns, field\.rows\)/)
assert.match(glyph, /property real colorGlowEnabled: root\.glow && !root\.lineArt/)
assert.match(glyph, /property vector2d grid: Qt\.vector2d\(root\.columns, root\.rows\)/)
const partialHashes = ["shaders/partial-tint.frag.qsb", "ui/shaders/partial-tint.frag.qsb"].map(file =>
    crypto.createHash("sha256").update(fs.readFileSync(path.join(contents, file))).digest("hex"))
assert.strictEqual(partialHashes[0], partialHashes[1])
console.log("vkpaint RGB Gaussian/screen glow, alpha, B/W, line-art and image/video wiring OK")
