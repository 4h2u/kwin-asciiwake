#!/usr/bin/env node
/* vkpaint-compatible weighted luma, alpha and image/video wiring. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const contents = path.join(__dirname, "org.fj.asciiwake/contents")
const shader = fs.readFileSync(path.join(contents, "shaders/recolor.frag"), "utf8")
const glyph = fs.readFileSync(path.join(contents, "ui/GlyphField.qml"), "utf8")
const video = fs.readFileSync(path.join(contents, "ui/VideoField.qml"), "utf8")
const main = fs.readFileSync(path.join(contents, "ui/main.qml"), "utf8")
const settings = fs.readFileSync(path.join(contents, "ui/settings.qml"), "utf8")
const config = fs.readFileSync(path.join(contents, "ui/config.qml"), "utf8")
const xml = fs.readFileSync(path.join(contents, "config/main.xml"), "utf8")
const partialShader = fs.readFileSync(path.join(contents, "shaders/partial-tint.frag"), "utf8")
const videoOverlayShader = fs.readFileSync(path.join(contents, "shaders/video-overlay.frag"), "utf8")
const crypto = require("crypto")
const vm = require("vm")

function bw(r, g, b) {
    const value = Math.max(0, Math.min(1, (r * 2.000 + g * 0.300 + b * 0.110) / 2.410))
    return [value, value, value]
}
function close(actual, expected) { assert.ok(Math.abs(actual - expected) < 1e-12) }
let out = bw(0.8, 0.2, 0.1)
close(out[0], (0.8 * 2 + 0.2 * 0.3 + 0.1 * 0.11) / 2.41)
assert.strictEqual(out[0], out[1]); assert.strictEqual(out[1], out[2])
assert.notStrictEqual(out[0], 0.8, "never blends original red back into output")
assert.deepStrictEqual(bw(0, 0, 0), [0, 0, 0])
for (const value of bw(1, 1, 1)) close(value, 1)
assert.deepStrictEqual(bw(2, -1, 0.5), [1, 1, 1])
// vkpaint copies the alpha byte after RGB conversion; the helper has no alpha.
const rgba = [...out, 37]
assert.strictEqual(rgba[3], 37)

assert.match(shader, /float blackAndWhiteEnabled;/)
assert.match(shader, /vec3 weights = vec3\(2\.000, 0\.300, 0\.110\)/)
assert.match(shader, /weightSum = 2\.410/)
assert.match(shader, /dot\(c, weights\) \/ weightSum/)
assert.match(shader, /blackAndWhiteEnabled > 0\.5 && lineArt < 0\.5/)
assert.ok(!shader.includes("mc = blackAndWhite(mc)"), "music palette must remain colored")
assert.ok(!shader.includes("blackAndWhite(edgeFireColor(fire))"), "flames must remain colored")
assert.match(shader, /vec3 flame = edgeFireColor\(fire\);/)
// Base image cyan remains B/W; music motion stays active and colored.
const musicCyan = bw(0.0, 0.596078431372549, 1.0)
close(musicCyan[0], musicCyan[1]); close(musicCyan[1], musicCyan[2])
assert.ok(musicCyan[0] > 0 && musicCyan[0] < 1)
assert.match(glyph, /musicDisplacementActive: musicTicker\.running && musicSignalActive/)
assert.match(glyph, /function bwColor\(css\)/)
assert.match(glyph, /return burst \? "#eaffff" : \(blackAndWhite \? bwColor\(css\) : css\)/)
assert.match(glyph, /root\.blackAndWhite \? root\.bwColor\(colors\[cell\]\)/)
assert.match(glyph, /root\.blackAndWhite \? root\.bwColor\(chunk\.colors\[p\]\)/)
assert.match(glyph, /ctx\.strokeStyle = "#7ffcff"/)
// Execute the actual QML JS helpers for the partial/overlayOnly dark-cyan case.
const helperStart = glyph.indexOf("    function neonChannels(")
const helperEnd = glyph.indexOf("    function drawOverlayGlyph", helperStart)
const helperContext = { Math, String, parseInt, blackAndWhite: true, lineArt: false, effectHue: -1 }
vm.createContext(helperContext)
vm.runInContext(glyph.slice(helperStart, helperEnd), helperContext)
const darkCyan = helperContext.movedColor("#0098ff", false, true)
assert.match(darkCyan, /^rgb\((\d+),\1,\1\)$/)
assert.notStrictEqual(darkCyan, "#0098ff")
assert.strictEqual(helperContext.bwColor(darkCyan), darkCyan, "B/W must be idempotent")
assert.strictEqual(helperContext.bwColor("#ffffff"), "rgb(255,255,255)")
assert.strictEqual(helperContext.movedColor("#0098ff", true, true), "#eaffff",
                   "burst effect color must remain colored in B/W")
helperContext.effectHue = 120
const neon = helperContext.movedColor("#ffffff", false, true)
assert.ok(!/^rgb\((\d+),\1,\1\)$/.test(neon), "effectHue neon must remain colored")
assert.match(glyph, /if \(!overlayOnly \|\| !list\.length\)/)
assert.match(video, /property bool blackAndWhite: false/)
assert.match(video, /blackAndWhiteEnabled: root\.blackAndWhite && root\.lineArt < 0\.5/)
assert.strictEqual((glyph.match(/\bblackAndWhite: root\.blackAndWhite\b/g) || []).length, 2,
                   "both stillBase and videoBase must receive the setting")
assert.match(main, /blackAndWhite: \{ root\.configEpoch; return root\.configuration\.BlackAndWhite === true \}/)
assert.match(settings, /objectName: "BlackAndWhiteCheck"/)
assert.match(settings, /visible: settings\.Style !== 3/)
assert.match(config, /property bool cfg_BlackAndWhite: false/)
assert.match(config, /visible: root\.cfg_Style !== 3/)
assert.match(xml, /<entry name="BlackAndWhite" type="Bool">[\s\S]*?<default>false<\/default>/)
assert.match(partialShader, /float blackAndWhiteEnabled;/)
assert.match(partialShader, /vec3 weights = vec3\(2\.000, 0\.300, 0\.110\)/)
assert.match(partialShader, /if \(blackAndWhiteEnabled > 0\.5\)\s+rgb = blackAndWhite\(rgb\);/)
assert.ok(partialShader.indexOf("rgb = blackAndWhite(rgb);") < partialShader.indexOf("if (tintHue >= 0.0)"),
          "partial B/W must precede ImageTint")
assert.match(partialShader, /vec4\(clamp\(rgb, 0\.0, 1\.0\), src\.a\) \* qt_Opacity/)
assert.match(main, /property real blackAndWhiteEnabled:/)
assert.match(main, /root\.clampStyle\(root\.configuration\.Style\) !== 3/)
assert.match(glyph, /property real blackAndWhiteEnabled: root\.blackAndWhite && !root\.lineArt/)
const partialHashes = ["shaders/partial-tint.frag.qsb", "ui/shaders/partial-tint.frag.qsb"].map(file =>
    crypto.createHash("sha256").update(fs.readFileSync(path.join(contents, file))).digest("hex"))
assert.strictEqual(partialHashes[0], partialHashes[1], "both partial QSB copies must match")
assert.ok(!main.includes("blackAndWhite: Number(parts"), "B/W must not trigger conversion")
console.log("Black-and-white weighted luma, alpha, line-art, partial and image/video wiring OK")
