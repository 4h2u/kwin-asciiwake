#!/usr/bin/env node
/* SoA wave field against the old object-map step, plus body-list invariants. */
const assert = require("assert")
const fs = require("fs")
const vm = require("vm")
const path = require("path")

function load(file, extra) {
    const context = Object.assign({ Float32Array, Uint8Array, Math }, extra || {})
    vm.createContext(context)
    vm.runInContext(fs.readFileSync(file, "utf8"), context)
    return context
}

const ui = path.join(__dirname, "org.fj.asciiwake/contents/ui")
const wave = load(path.join(ui, "wavefield.js"))
const bodiesMod = load(path.join(ui, "bodylist.js"))

function objectWave(cols, rows, cap) {
    var map = {}
    var live = 0
    function at(i) {
        var w = map[i]
        return w ? w.h : 0
    }
    return {
        impulse: function(col, row, amount) {
            if (col < 0 || row < 0 || col >= cols || row >= rows)
                return false
            var i = row * cols + col
            var w = map[i]
            if (!w) {
                if (live >= cap)
                    return false
                w = { h: 0, v: 0 }
                map[i] = w
                live++
            }
            w.v += amount
            return true
        },
        step: function() {
            var next = {}
            var nlive = 0
            var expand = []
            for (var key in map) {
                var i = +key
                var w = map[key]
                var col = i % cols
                var row = (i / cols) | 0
                var hL = col > 0 ? at(i - 1) : 0
                var hR = col < cols - 1 ? at(i + 1) : 0
                var hU = row > 0 ? at(i - cols) : 0
                var hD = row < rows - 1 ? at(i + cols) : 0
                var v = (w.v + (hL + hR + hU + hD - 4 * w.h) * 0.08) * 0.86
                var h = (w.h + v) * 0.985
                if (Math.abs(h) + Math.abs(v) < 0.03)
                    continue
                next[i] = { h: h, v: v }
                nlive++
                if (Math.abs(h) > 0.08)
                    expand.push(i)
            }
            expand.sort(function(a, b) { return a - b })
            var expandCap = cap - 16
            for (var e = 0; e < expand.length && nlive < expandCap; ++e) {
                var ei = expand[e]
                var erow = (ei / cols) | 0
                var nbs = [ei - 1, ei + 1, ei - cols, ei + cols]
                for (var n = 0; n < 4 && nlive < expandCap; ++n) {
                    var ni = nbs[n]
                    if (ni < 0 || ni >= cols * rows || next[ni])
                        continue
                    if (n < 2 && ((ni / cols) | 0) !== erow)
                        continue
                    next[ni] = { h: 0, v: 0 }
                    nlive++
                }
            }
            map = next
            live = nlive
        },
        height: function(i) {
            var w = map[i]
            return w ? w.h : 0
        },
        velocity: function(i) {
            var w = map[i]
            return w ? w.v : 0
        },
        get live() { return live }
    }
}

function expectMatch(field, ref, cols, rows, label) {
    assert.strictEqual(field.count, ref.live, label + " count")
    for (let i = 0; i < cols * rows; ++i) {
        assert.ok(Math.abs(field.heightAt(i) - ref.height(i)) < 1e-5, label + " h " + i)
        assert.ok(Math.abs(field.velocityAt(i) - ref.velocity(i)) < 1e-5, label + " v " + i)
    }
    const ids = field.ids()
    assert.strictEqual(ids.length, field.count, label + " id length")
    const seen = new Set(ids)
    assert.strictEqual(seen.size, ids.length, label + " duplicate ids")
}

const cols = 24
const rows = 16
const field = wave.createWave(900)
assert.strictEqual(field.ensure(cols, rows), true)
assert.strictEqual(field.ensure(cols, rows), false)
const ref = objectWave(cols, rows, 900)
for (let step = 0; step < 200; ++step) {
    const col = 4 + (step % 7)
    const row = 2 + (step % 5)
    assert.strictEqual(field.impulse(col, row, 0.45), ref.impulse(col, row, 0.45))
    field.step()
    ref.step()
    if (step % 20 === 0)
        expectMatch(field, ref, cols, rows, "drift " + step)
}
expectMatch(field, ref, cols, rows, "drift end")

const out = [0, 0]
field.writeOffset(6, 4, out)
const i = 4 * cols + 6
const hx = (field.heightAt(i + 1) - field.heightAt(i - 1)) * 1.6
const hy = (field.heightAt(i + cols) - field.heightAt(i - cols)) * 1.6
assert.ok(Math.abs(out[0] - hx) < 1e-6 && Math.abs(out[1] - hy) < 1e-6)

field.clear()
assert.strictEqual(field.count, 0)
assert.strictEqual(field.heightAt(i), 0)
assert.strictEqual(field.velocityAt(i), 0)
assert.strictEqual(field.impulse(3, 3, 1.2), true)
assert.ok(Math.abs(field.velocityAt(3 * cols + 3) - 1.2) < 1e-5)
field.step()
assert.ok(field.count > 1, "impulse must expand")
field.clear()
assert.strictEqual(field.impulse(1, 1, 0.2), true, "clear must be reusable")

const capped = wave.createWave(20)
capped.ensure(10, 10)
let accepted = 0
for (let n = 0; n < 40; ++n)
    if (capped.impulse(n % 10, (n / 10) | 0, 1))
        accepted++
assert.strictEqual(accepted, 20)
assert.strictEqual(capped.count, 20)
assert.strictEqual(capped.impulse(9, 9, 1), false)
capped.step()
assert.ok(capped.count <= 20)

const tiny = wave.createWave(20)
tiny.ensure(8, 8)
tiny.impulse(3, 3, 2)
tiny.step()
assert.ok(tiny.count <= 20 - 16, "expansion stops at cap-16, got " + tiny.count)

const resized = wave.createWave(900)
assert.strictEqual(resized.ensure(12, 9), true)
resized.impulse(2, 2, 1)
assert.strictEqual(resized.count, 1)
assert.strictEqual(resized.ensure(30, 18), true, "video/applyCells resize resets")
assert.strictEqual(resized.count, 0)
assert.strictEqual(resized.columns, 30)
assert.strictEqual(resized.rows, 18)
assert.strictEqual(resized.heightAt(2 * 12 + 2), 0)
assert.strictEqual(resized.ensure(30, 18), false)
assert.strictEqual(resized.impulse(4, 4, 0.7), true, "field is reusable after reset")

const bodies = bodiesMod.createList()
const listObject = bodies
const ids = bodies.ids
bodies.put(4, { x: 1, vx: 0, y: 0, vy: 0 })
bodies.put(11, { x: 0, vx: 0, y: 2, vy: 0, ch: "A", burst: true })
bodies.put(4, { x: 9, vx: 1, y: 0, vy: 0 })
assert.strictEqual(bodies.live, 2)
assert.strictEqual(Object.prototype.toString.call(bodies.x), "[object Float64Array]")
assert.strictEqual(Object.prototype.toString.call(bodies.vx), "[object Float64Array]")
assert.strictEqual(Object.prototype.toString.call(bodies.burst), "[object Uint8Array]")
assert.strictEqual(bodies.ids, ids)
assert.strictEqual(bodies.x[4], 9)
assert.strictEqual(bodies.ch[11], "A")
assert.strictEqual(bodies.burst[11], 1)
const removed = bodies.removeSlot(0)
assert.ok(removed === 4 || removed === 11)
assert.strictEqual(bodies.live, 1)
assert.strictEqual(bodies.ids.length, 1)
assert.strictEqual(bodies.ids, ids)
assert.ok(bodies.has(bodies.ids[0]))
assert.strictEqual(bodies.ch[bodies.ids[0]], removed === 4 ? "A" : "")
assert.strictEqual(bodies.burst[bodies.ids[0]], removed === 4 ? 1 : 0)
bodies.clear()
assert.strictEqual(bodies.live, 0)
assert.strictEqual(bodies.ids.length, 0)
assert.strictEqual(bodies, listObject, "clear must not replace the list")
assert.strictEqual(bodies.has(4), false)
for (let i = 0; i < 24; ++i)
    bodies.put(i, { x: i, y: -i, vx: i * 0.5, vy: 0 })
assert.ok(bodies.x.length >= 24, "SoA storage must grow without cell objects")
for (let i = 23; i >= 0; --i)
    bodies.removeSlot(0)
assert.strictEqual(bodies.live, 0)
bodies.put(7, { x: 3, vx: 0, y: 0, vy: 0, ch: "", burst: true })
assert.strictEqual(bodies.live, 1)

const qml = fs.readFileSync(path.join(ui, "GlyphField.qml"), "utf8")
assert.ok(qml.includes("property var body: bodies"))
assert.ok(qml.includes("property var bodyIds: bodies.ids"))
assert.ok(qml.includes("live = bodies.live"))
assert.ok(qml.includes("function resetBodies()"))
assert.ok(!qml.includes("property var wave:"))
assert.ok(!qml.includes("function waveAt("))
assert.ok(qml.includes("ctx.fillRect(col, row, 1, 1)"))
assert.ok(!qml.includes("putImageData"))
assert.ok(!qml.includes("for (var key in body)"))
assert.ok(!qml.includes("for (var key in root.body)"))
assert.ok(qml.includes("writeOffset"))
assert.ok(qml.includes("Explicit reset") || qml.includes("explicit reset") || qml.includes("video-grid or applyCells resize"))

const nearestStart = qml.indexOf("    function nearest(")
const nearestEnd = qml.indexOf("    property int mouseMode", nearestStart)
const nearestContext = { Math }
vm.createContext(nearestContext)
vm.runInContext(qml.slice(nearestStart, nearestEnd), nearestContext)
const nearestOut = [0, 0, 0]
assert.strictEqual(nearestContext.nearest(3, 4, 0, 0, 10, 0, nearestOut), nearestOut)
assert.ok(Math.abs(nearestOut[2] - 4) < 1e-12)
assert.strictEqual(nearestContext.nearest(0, 0, 0, 0, 10, 0, nearestOut), nearestOut)
assert.ok(Math.abs(nearestOut[2]) < 1e-12)

console.log("Wave parity, cap, resize, reuse, offsets and body aliases OK")
