#!/usr/bin/env node
/* Battery cadence, video frame pacing, letterbox and poll dedup. No Plasma. */
const assert = require("assert")
const fs = require("fs")
const vm = require("vm")
const path = require("path")

const ui = path.join(__dirname, "org.fj.asciiwake", "contents", "ui")
const field = fs.readFileSync(path.join(ui, "GlyphField.qml"), "utf8")
const video = fs.readFileSync(path.join(ui, "VideoField.qml"), "utf8")
const main = fs.readFileSync(path.join(ui, "main.qml"), "utf8")

const start = field.indexOf("    function musicTickInterval(")
const end = field.indexOf("    function syncMusicBattery(")
assert.ok(start >= 0 && end > start)
const context = { Math, Number, isFinite }
vm.createContext(context)
vm.runInContext(field.slice(start, end), context)
const interval = context.musicTickInterval

assert.strictEqual(interval(false, 0), 33, "AC ignores a zero battery rate")
assert.strictEqual(interval(false, 30), 33)
assert.strictEqual(interval(true, 100), 33)
assert.strictEqual(interval(true, 0), 0, "battery rate 0 stops the ticker")
assert.strictEqual(interval(true, 30), 110)
assert.ok(Math.abs(33 / interval(true, 30) - 0.3) < 0.01)
assert.ok(interval(true, 30) > 33, "30% must not wake at the 33 ms rate")

const ticker = field.slice(field.indexOf("id: musicTicker"), field.indexOf("Rectangle {", field.indexOf("id: musicTicker")))
assert.ok(ticker.includes("musicTickInterval(root.battery, root.batteryRate)"))
assert.ok(!ticker.includes("musicBatteryAccum"))
assert.ok(ticker.includes("Math.max(0.05, interval / 1000)"), "decay must follow the stretched interval")
assert.ok(field.includes("Do not stop music"))
assert.ok(field.includes("HOOK wallpaperOccluded"))
assert.ok(field.includes("stageReady"))
assert.ok(!field.includes("anchors.fill: parent\n        // Letterbox bars"))

const colour = video.slice(video.indexOf("id: colourTexture"), video.indexOf("id: mosaicMask"))
assert.ok(colour.includes("live: false"))
assert.ok(colour.includes("root.sourceColumns"))
assert.ok(video.includes("onFrameChanged: if (playing) colourTexture.scheduleUpdate()"))
assert.ok(video.includes("onFrameChanged: if (playing) glyphIndexTex.scheduleUpdate()"))
assert.ok(!video.includes("live: root.playing && !root.paused && root.visible"))
assert.ok(!video.includes("live: root.glyphIndexAnimated && root.playing"))

assert.ok(main.includes("payload === root.lastPollPayload"))
assert.ok(main.includes("root.lastPollPayload = \"\""))
assert.ok(main.includes("p.covered is cursor-over-window"))

console.log("Battery interval, video frame pacing, letterbox and poll dedup OK")
