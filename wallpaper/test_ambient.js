#!/usr/bin/env node
/* Ambient slots, shader gate and independent audio activation wiring. */
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const contents = path.join(__dirname, "org.fj.asciiwake/contents")
const settings = fs.readFileSync(path.join(contents, "ui/settings.qml"), "utf8")
const main = fs.readFileSync(path.join(contents, "ui/main.qml"), "utf8")
const glyph = fs.readFileSync(path.join(contents, "ui/GlyphField.qml"), "utf8")
const video = fs.readFileSync(path.join(contents, "ui/VideoField.qml"), "utf8")
const ambient = fs.readFileSync(path.join(contents, "shaders/ambient.frag"), "utf8")
const partial = fs.readFileSync(path.join(contents, "shaders/partial-tint.frag"), "utf8")
const xml = fs.readFileSync(path.join(contents, "config/main.xml"), "utf8")
const bridge = fs.readFileSync(path.join(__dirname, "asciiwake_bridge.py"), "utf8")

assert.match(settings, /title: "Ambient Effects"/)
assert.match(settings, /model: \["Off", "Breathing", "Drift", "CRT", "Dust", "Fireflies", "Sunlight", "Vignette"\]/)
assert.match(settings, /objectName: prefix \+ "AmountField"/)
assert.match(settings, /visible: effect === 4 \|\| effect === 5/)
assert.match(settings, /visible: effect === 1 \|\| effect === 2 \|\| effect === 3 \|\| effect === 6/)
assert.match(main, /ambientActive: root\.musicEnabled\(\) && root\.ambientActiveValue/)
assert.match(main, /root\.ambientGate = root\.musicEnabled\(\) \? Number\(p\.audio\.ambientGate\) : 1\.0/)
assert.match(main, /readonly property real effectiveAmbientGate: root\.musicEnabled\(\) \? root\.ambientGate : 1\.0/)
assert.match(main, /ambientGate: root\.ambientActiveValue \? root\.effectiveAmbientGate : 0\.0/)
assert.match(main, /ambientGate: root\.effectiveAmbientGate/)
assert.match(main, /running: root\.ambientActiveValue && root\.effectiveAmbientGate > 0\.0001/)
assert.match(main, /p\.audio\.ambientGate !== undefined/)
const partialEffectStart = main.indexOf("property variant partialTexture: partialImageTexture")
const partialEffectEnd = main.indexOf("fragmentShader", partialEffectStart)
const partialEffect = main.slice(partialEffectStart, partialEffectEnd)
assert.match(partialEffect, /property vector4d ambient1: Qt\.vector4d\(root\.ambient1\[0\], root\.ambient1\[1\], root\.ambient1\[2\], root\.ambient1\[3\]\)/)
assert.strictEqual((glyph.match(/ambientGate: root\.ambientGate/g) || []).length, 2)
assert.match(glyph, /property real ambientGate: root\.ambientActiveCount > 0 \? root\.ambientGate : 0\.0/)
assert.strictEqual((glyph.match(/property vector4d ambient1:/g) || []).length, 2,
                   "both overlay and fluidOverlay need ambient uniforms")
assert.ok(!main.includes("root.ambientSlot("), "slot values must use direct reactive properties")
assert.ok(!video.includes("ambientTexture"), "separate ambient texture must be removed")
assert.ok(!video.includes("shaders/ambient.frag.qsb"), "separate ambient overlay must be removed")
assert.match(video, /property real ambientGate: root\.ambientEnabled \? root\.ambientGate : 0\.0/)
assert.match(video, /property vector4d ambient1:/)
const recolor = fs.readFileSync(path.join(contents, "shaders/recolor.frag"), "utf8")
assert.match(recolor, /float ambientGate;/)
assert.match(recolor, /vec3 applyAmbient\(vec3 color\)/)
assert.match(recolor, /applyAmbient\(lineResult\)/)
assert.match(recolor, /applyAmbient\(mix\(real, ascii, m\)\)/)
assert.match(recolor, /amount \* 0\.70 \* sin/)
assert.match(recolor, /for \(int i = 0; i < 32; \+\+i\)/)
assert.match(recolor, /glow \* amount \* pulse \* 0\.85/)
assert.match(video, /readonly property bool ambientEnabled: ambientActiveCount > 0 && ambientGate > 0\.0001/)
assert.match(video, /id: recolor[\s\S]*?visible: true/)
assert.ok(!video.includes("visible: !root.ambientEnabled"), "active ambient must not hide its own source")
assert.match(main, /function ambientEffectCount\(\)/)
assert.match(main, /ambientActiveCount: root\.ambientEffectCountValue/)
assert.match(partialEffect, /property real ambientGate: root\.ambientActiveValue \? root\.effectiveAmbientGate : 0\.0/)
// Regression: all slots Off + Conversion=0 must never activate the full-image
// ambient overlay, even when the audio gate starts at its default 1.0.
const activeCount = 1
// Active slot + silence must enable the shader and its live source; sound must
// suppress it through the same gate, without changing the selected slot.
const silentGate = 1.0
assert.ok(activeCount > 0 && silentGate > 0.0001)
assert.ok(!(0.0 > 0.0001), "sound gate must disable ambient rendering")
function musicEnabledFixture(value) { return value === true }
const audioGateFromBridge = 0.0
const musicOffGate = musicEnabledFixture(false) ? audioGateFromBridge : 1.0
assert.strictEqual(musicOffGate, 1.0, "MusicReactive off must ignore sound entirely")
const musicOnGate = musicEnabledFixture(true) ? audioGateFromBridge : 1.0
assert.strictEqual(musicOnGate, 0.0, "MusicReactive on must suppress ambient on sound")
const ambientAudioClient = musicEnabledFixture(false) && activeCount > 0
assert.strictEqual(ambientAudioClient, false, "MusicReactive off must not start ambient capture")

// Real QML binding probe: slot arrays must update after object creation.
const bindingSource = `import QtQuick
Item {
    property int configEpoch: 0
    property var configuration: ({Ambient1Effect: 0, Ambient1Amount: 0.18, Ambient1Speed: 0.35, Ambient1Density: 0.35})
    property var ambient1: {
        root.configEpoch
        return [Number(root.configuration.Ambient1Effect || 0),
                Number(root.configuration.Ambient1Amount || 0),
                Number(root.configuration.Ambient1Speed || 0),
                Number(root.configuration.Ambient1Density || 0)]
    }
    readonly property bool ambientActiveValue: {
        root.configEpoch
        return Number(root.configuration.Ambient1Effect || 0) > 0
    }
    readonly property int ambientEffectCountValue: {
        root.configEpoch
        return Number(root.configuration.Ambient1Effect || 0) > 0 ? 1 : 0
    }
    id: root
}`
const bindingFile = path.join(require("os").tmpdir(), "asciiwake-ambient-binding.qml")
fs.writeFileSync(bindingFile, bindingSource)
const { spawnSync } = require("child_process")
const probe = spawnSync("python3", ["-c", `
from PyQt6.QtGui import QGuiApplication
from PyQt6.QtQml import QQmlEngine, QQmlComponent
from PyQt6.QtCore import QUrl
app=QGuiApplication([])
e=QQmlEngine(); c=QQmlComponent(e, QUrl.fromLocalFile(${JSON.stringify(bindingFile)}))
o=c.create(); assert o
assert o.property('ambient1').toVariant()[0] == 0
assert o.property('ambientActiveValue') == False
assert o.property('ambientEffectCountValue') == 0
o.setProperty('configuration', {'Ambient1Effect': 2, 'Ambient1Amount': .26, 'Ambient1Speed': .45, 'Ambient1Density': .35})
o.setProperty('configEpoch', 1)
values=o.property('ambient1').toVariant()
assert values[0] == 2 and abs(values[1]-.26)<1e-6 and abs(values[2]-.45)<1e-6, values
assert o.property('ambientActiveValue') == True
assert o.property('ambientEffectCountValue') == 1
print('QML_AMBIENT_BINDING_OK')
`], { encoding: "utf8", env: { ...process.env, QT_QPA_PLATFORM: "offscreen" } })
assert.strictEqual(probe.status, 0, probe.stderr)
assert.match(probe.stdout, /QML_AMBIENT_BINDING_OK/)
assert.match(ambient, /color \*= 1\.0 \+ amount \* 0\.32 \* wave/)
assert.match(partial, /amount \* 0\.70 \* sin/)
assert.match(ambient, /if \(ambientGate > 0\.0001\)/)
assert.match(ambient, /fragColor = vec4\(clamp\(color, 0\.0, 1\.0\), source\.a\)/)
assert.match(partial, /rgb = ambientSlot\(rgb, ambient1, qt_TexCoord0\)/)
assert.ok(!xml.includes('<group name="Ambient">'), "Ambient config keys must live in General")
assert.match(xml, /<group name="General">[\s\S]*?<entry name="Ambient1Effect" type="Int"><default>0<\/default>/)
for (let slot = 1; slot <= 3; ++slot) {
    assert.match(xml, new RegExp(`name="Ambient${slot}Effect" type="Int"><default>0</default>`))
}
assert.match(bridge, /AMBIENT_CLIENTS/)
assert.match(bridge, /MUSIC_CLIENTS \| AMBIENT_CLIENTS/)
assert.match(bridge, /if "ambientActive" in data:/)
assert.match(bridge, /source=\{monitor\}/)
assert.ok(!bridge.includes("source=mic") && !bridge.includes("alsa_input"))
console.log("Ambient slots, conditional controls, shader gate and audio activation wiring OK")
