#!/usr/bin/env node
/* Loudness blast is level/threshold driven, shader-only and beat-independent. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const root = path.join(__dirname, "org.fj.asciiwake", "contents")
const shader = fs.readFileSync(path.join(root, "shaders", "recolor.frag"), "utf8")
const glyph = fs.readFileSync(path.join(root, "ui", "GlyphField.qml"), "utf8")
const video = fs.readFileSync(path.join(root, "ui", "VideoField.qml"), "utf8")
const main = fs.readFileSync(path.join(root, "ui", "main.qml"), "utf8")

assert.match(shader, /float musicBlastEnabled;/)
assert.match(shader, /float audioBlast;/)
const blastStart = shader.indexOf("float loudnessBlast(")
const blastEnd = shader.indexOf("vec3 loudnessBlastColor", blastStart)
const blast = shader.slice(blastStart, blastEnd)
assert.ok(blast.length > 0)
assert.ok(!/audioPulse/.test(blast), "blast must not depend on beat pulse")
assert.match(blast, /audioBlast/)
assert.ok(!/musicBlastThreshold/.test(blast))
assert.match(blast, /audioTime/)
assert.match(shader, /musicActive < 0\.5/)

for (const prop of ["musicBlast", "musicBlastDrive"]) {
    const pattern = new RegExp("\\b" + prop + ": root\\." + prop + "\\b", "g")
    assert.strictEqual((glyph.match(pattern) || []).length, 2,
                       prop + " must be bound in both stillBase and videoBase")
}
assert.match(video, /property real musicBlastEnabled: root\.musicBlast \? 1\.0 : 0\.0/)
assert.match(video, /property real audioBlast: root\.musicBlastDrive/)
assert.match(main, /musicBlast: \{ root\.configEpoch; return root\.configuration\.MusicBlast === true \}/)
assert.match(main, /clampMusicBlastThreshold/)
assert.match(glyph, /musicBlastBaseline/)
assert.match(glyph, /var jump = delta \/ baseline/)
assert.match(glyph, /nextBlastLevel/)
assert.match(glyph, /musicBlastWarmupUntil/)
assert.match(glyph, /Number\(audio\.levelRaw\)/)
console.log("Loudness blast shader/uniform/binding checks OK")
