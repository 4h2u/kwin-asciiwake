#!/usr/bin/env node
/* Offline tests for KWin coverage/recovery; no compositor or DBus is touched. */
const assert = require("assert")
const fs = require("fs")
const vm = require("vm")
const path = require("path")

function harness() {
    const calls = []
    const windows = []
    function QTimer() {
        this.stop = () => {}
        this.start = () => {}
        this.timeout = { connect: () => {} }
    }
    const context = {
        Math, console,
        workspace: {
            cursorPos: { x: 100, y: 100 },
            currentDesktop: "desktop-a",
            windowList: () => windows,
            mouseButtons: () => false,
        },
        QTimer,
        callDBus: (...args) => calls.push(args),
    }
    vm.createContext(context)
    vm.runInContext(fs.readFileSync(path.join(
        __dirname, "asciiwake-bridge.js"), "utf8"), context)
    return { context, calls, windows }
}

function window(overrides) {
    return Object.assign({
        normalWindow: true, minimized: false, deleted: false,
        onAllDesktops: false, onCurrentDesktop: true,
        fullScreen: false,
        frameGeometry: { x: 0, y: 0, width: 200, height: 200 },
    }, overrides)
}

{
    const h = harness()
    h.windows.push(window({ onCurrentDesktop: false, fullScreen: true }))
    assert.strictEqual(h.context.windowUnder({ x: 100, y: 100 }, "desktop-a"), false)
    assert.strictEqual(h.context.anyFullscreen(), false)
    h.windows[0] = window({ onCurrentDesktop: true })
    assert.strictEqual(h.context.windowUnder({ x: 100, y: 100 }, "desktop-a"), true)
    h.windows[0].visible = false
    assert.strictEqual(h.context.windowUnder({ x: 100, y: 100 }, "desktop-a"), false)
    h.windows[0] = window({ onCurrentDesktop: undefined, desktops: [] })
    assert.strictEqual(h.context.windowUnder({ x: 100, y: 100 }, "desktop-a"), false)
    h.windows[0] = window({ normalWindow: false })
    assert.strictEqual(h.context.windowUnder({ x: 100, y: 100 }, "desktop-a"), false)
}

{
    const h = harness()
    const poll = () => h.context.asciiwakePoll()
    poll()
    h.calls.length = 0
    h.windows.push(window({}))
    for (let sample = 0; sample < 2; ++sample)
        for (let i = 0; i < 6; ++i) poll()
    assert.strictEqual(h.calls.filter(c => c[3] === "SetCovered").length, 0,
                       "cover must be debounced")
    for (let i = 0; i < 6; ++i) poll()
    assert.strictEqual(h.calls.filter(c => c[3] === "SetCovered" && c[4] === true).length, 1)

    h.windows.length = 0
    h.calls.length = 0
    for (let sample = 0; sample < 2; ++sample)
        for (let i = 0; i < 6; ++i) poll()
    assert.strictEqual(h.calls.length, 0, "uncover must also be debounced")
    for (let i = 0; i < 6; ++i) poll()
    assert.strictEqual(h.calls.filter(c => c[3] === "SetCovered" && c[4] === false).length, 1)
    assert.strictEqual(h.calls.filter(c => c[3] === "SetCursor").length, 1,
                       "uncover resends the stationary cursor")

    // No modulo-6 aliasing: exactly eight duplicate state resends in 1000 polls.
    h.calls.length = 0
    for (let i = 0; i < 1000; ++i) poll()
    assert.strictEqual(h.calls.filter(c => c[3] === "SetCovered").length, 8)
}

{
    // Fullscreen scanning is cadence-limited independently of cursor/cover.
    const h = harness()
    let full = false
    let fullscreenReads = 0
    const w = window({})
    Object.defineProperty(w, "fullScreen", {
        get() { ++fullscreenReads; return full }
    })
    h.windows.push(w)
    for (let i = 0; i < 31; ++i) h.context.asciiwakePoll()
    assert.strictEqual(fullscreenReads, 0)
    h.context.asciiwakePoll()
    assert.strictEqual(fullscreenReads, 1)
    full = true
    for (let i = 0; i < 31; ++i) h.context.asciiwakePoll()
    assert.strictEqual(h.calls.filter(c => c[3] === "SetPaused" && c[4] === true).length, 0)
    h.context.asciiwakePoll()
    assert.strictEqual(h.calls.filter(c => c[3] === "SetPaused" && c[4] === true).length, 1)
    full = false
    for (let i = 0; i < 32; ++i) h.context.asciiwakePoll()
    assert.strictEqual(h.calls.filter(c => c[3] === "SetPaused" && c[4] === false).length, 1)
}

console.log("KWin coverage: visibility, desktop, debounce, cursor resend and timer OK")
