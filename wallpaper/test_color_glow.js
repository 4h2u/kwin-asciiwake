#!/usr/bin/env node
/* Smooth, roundish white background glow behind crisp glyphs. */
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

function smoothstep(edge0, edge1, x) {
    const t = Math.max(0, Math.min(1, (x - edge0) / (edge1 - edge0)))
    return t * t * (3 - 2 * t)
}
function radialGlowAt(px, py, sampleLuma) {
    const cx = Math.floor(px), cy = Math.floor(py)
    const lx = px - cx, ly = py - cy
    let sum = 0, wsum = 0
    for (let dy = -2; dy <= 2; ++dy) {
        for (let dx = -2; dx <= 2; ++dx) {
            const rx = lx - 0.5 - dx, ry = ly - 0.5 - dy
            const d2 = rx * rx + ry * ry
            if (d2 >= 6.25) continue
            const w = Math.exp(-d2 * 0.72) * smoothstep(6.25, 3.2, d2)
            sum += sampleLuma(cx + dx, cy + dy) * w
            wsum += w
        }
    }
    return wsum > 0 ? Math.max(0, Math.min(0.48, (sum / wsum) * 0.48)) : 0
}
function compositeGlyphOverWhiteGlow(ink, coverage, bgGlow) {
    return ink.map(ch => Math.max(0, Math.min(1, ch * coverage + bgGlow * (1 - coverage))))
}

// 1. Roundish & smooth (no cell-boundary staircase jump, circular falloff).
const singleCell = (x, y) => (x === 5 && y === 5 ? 1.0 : 0.0)
let maxJump = 0
for (let y = 3.0; y <= 8.0; y += 0.2) {
    for (const bx of [4, 5, 6, 7]) {
        maxJump = Math.max(maxJump,
            Math.abs(radialGlowAt(bx - 0.0005, y, singleCell) - radialGlowAt(bx + 0.0005, y, singleCell)))
    }
}
assert.ok(maxJump < 0.001, `cell boundary jump too large: ${maxJump}`)
const axial = radialGlowAt(5.5 + 1.2, 5.5, singleCell)
const diag = radialGlowAt(5.5 + 1.2 * Math.SQRT1_2, 5.5 + 1.2 * Math.SQRT1_2, singleCell)
assert.ok(axial > 0.02 && Math.abs(axial - diag) < 0.001, "glow must be roundish/circular")

// 2. White background glow behind glyphs: glyphs stay 100% crisp and visible.
const bgGlow = radialGlowAt(5.5, 5.5, () => 1.0)
assert.ok(Math.abs(bgGlow - 0.48) < 1e-6)
const bgOnly = compositeGlyphOverWhiteGlow([0.9, 0.2, 0.4], 0.0, bgGlow)
assert.strictEqual(bgOnly[0], bgOnly[1])
assert.strictEqual(bgOnly[1], bgOnly[2])
assert.ok(Math.abs(bgOnly[0] - bgGlow) < 1e-12, "background glow must be pure white")
const fullGlyph = compositeGlyphOverWhiteGlow([0.9, 0.2, 0.4], 1.0, bgGlow)
assert.deepStrictEqual(fullGlyph, [0.9, 0.2, 0.4], "glyph ink must never be washed out")
const darkGlyph = compositeGlyphOverWhiteGlow([0.1, 0.1, 0.1], 1.0, bgGlow)
assert.deepStrictEqual(darkGlyph, [0.1, 0.1, 0.1], "dark glyph must remain visible against white glow")

// 3. Shader and QML wiring checks.
assert.match(shader, /float colorGlowEnabled;/)
assert.match(shader, /float radialBackgroundGlow\(vec2 cellIndex, vec2 localCoord, vec2 invGrid, float centerLuma\)/)
assert.match(shader, /vec2 d = localCoord - vec2\(0\.5\) - vec2\(float\(dx\), float\(dy\)\);/)
assert.match(shader, /ascii = clamp\(ascii \+ vec3\(bgGlow\) \* \(1\.0 - coverage\), 0\.0, 1\.0\);/)
assert.ok(shader.indexOf("if (tintHue >= 0.0)") < shader.indexOf("radialBackgroundGlow(cellIndex"),
          "white background glow must stay white after ImageTint")
assert.ok(!shader.includes("vividGlow"), "old white/saturation halo must be gone")
assert.match(video, /property bool glow: false/)
assert.match(video, /property real colorGlowEnabled: root\.glow \? 1\.0 : 0\.0/)
assert.strictEqual((glyph.match(/\bglow: root\.glow\b/g) || []).length, 2)
assert.match(main, /glow: \{ root\.configEpoch; return root\.configuration\.Glow === true \}/)
assert.match(config, /property bool cfg_Glow: false/)
assert.match(config, /text: "Color glow"/)
assert.match(settings, /objectName: "ColorGlowCheck"/)
assert.match(xml, /<entry name="Glow" type="Bool">[\s\S]*?<default>false<\/default>/)

// Line-art supports smooth radial background glow behind crisp line glyphs.
const lineStart = shader.indexOf("    if (lineArt > 0.5)")
const lineEnd = shader.indexOf("    // Whole-image tint", lineStart)
const lineBlock = shader.slice(lineStart, lineEnd)
assert.match(shader, /float radialLineArtGlow\(vec2 cellIndex, vec2 localCoord, vec2 invGrid\)/)
assert.match(lineBlock, /if \(colorGlowEnabled > 0\.5 && atlasMode > 0\.5\)/)
assert.match(lineBlock, /float bgGlow = radialLineArtGlow\(cellIndex, localCoord, invGrid\);/)
assert.match(lineBlock, /vec3 lineResult = mix\(bgColor, edgeColor, edge\);/)

// Partial conversion uses continuous UV radial white glow behind foreground glyphs.
assert.match(partial, /float colorGlowEnabled;/)
assert.match(partial, /vec2 grid;/)
assert.match(partial, /float partialRadialGlow\(vec2 uv\)/)
assert.ok(!partial.includes("floor(qt_TexCoord0 * grid)"),
          "partial glow must not snap to blocky cells")
assert.match(partial, /rgb = clamp\(rgb \+ vec3\(bgGlow \* src\.a\) \* \(1\.0 - fgMask\), 0\.0, 1\.0\);/)
assert.ok(partial.indexOf("rgb = blackAndWhite(rgb);") < partial.indexOf("if (tintHue >= 0.0)"))
assert.ok(partial.indexOf("if (tintHue >= 0.0)") < partial.indexOf("partialRadialGlow(qt_TexCoord0)"))
assert.match(partial, /vec4\(clamp\(rgb, 0\.0, 1\.0\), src\.a\) \* qt_Opacity/)
assert.match(main, /property real colorGlowEnabled: \{[\s\S]*?root\.configuration\.Glow === true[\s\S]*?Style\) !== 3/)
assert.match(main, /property vector2d grid: Qt\.vector2d\(field\.columns, field\.rows\)/)
assert.match(glyph, /property real colorGlowEnabled: root\.glow \? 1\.0 : 0\.0/)
assert.match(glyph, /property vector2d grid: Qt\.vector2d\(root\.columns, root\.rows\)/)

for (const name of ["recolor.frag.qsb", "partial-tint.frag.qsb"]) {
    const hashes = [`shaders/${name}`, `ui/shaders/${name}`].map(file =>
        crypto.createHash("sha256").update(fs.readFileSync(path.join(contents, file))).digest("hex"))
    assert.strictEqual(hashes[0], hashes[1], `${name} copies must match`)
}
console.log("Smooth roundish white background glow behind crisp glyphs and wiring OK")
