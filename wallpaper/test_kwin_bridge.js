#!/usr/bin/env node
/* Offline tests for KWin coverage/recovery; no compositor or DBus is touched. */
const assert = require("assert")
const fs = require("fs")
const vm = require("vm")
const path = require("path")

function harness() {
    const calls = []
    const windows = []
    let now = 0
    function QTimer() {
        this.stop = () => {}
        this.start = () => {}
        this.timeout = { connect: () => {} }
    }
    const context = {
        Math, console, Date: { now: () => now },
        workspace: {
            cursorPos: { x: 100, y: 100 },
            currentDesktop: "desktop-a",
            activeScreen: { name: "screen-0" },
            activeWindow: null,
            FullScreenArea: 4,
            clientArea: (option, output, desktop) => {
                assert.strictEqual(option, 4)
                assert.ok(output)
                assert.strictEqual(desktop, "desktop-a")
                return { x: 0, y: 0, width: 1920, height: 1080 }
            },
            windowList: () => windows,
            mouseButtons: () => false,
        },
        QTimer,
        callDBus: (...args) => calls.push(args),
    }
    vm.createContext(context)
    vm.runInContext(fs.readFileSync(path.join(
        __dirname, "asciiwake-bridge.js"), "utf8"), context)
    const poll = context.asciiwakePoll
    context.asciiwakePoll = function() { now += 8; poll() }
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

{
    const h = harness()
    for (let i = 0; i < 40; ++i) h.context.asciiwakePoll()
    assert.strictEqual(h.context.asciiwakeTimer.interval, 16, "idle mouse uses 16 ms")
    h.context.workspace.cursorPos = { x: 101, y: 100 }
    h.context.asciiwakePoll()
    assert.strictEqual(h.context.asciiwakeTimer.interval, 8, "mouse activity restores 8 ms")
}

{
    const h = harness()
    h.context.workspace.activeWindow = window({
        frameGeometry: { x: 0, y: 0, width: 990, height: 707 },
    })
    assert.strictEqual(h.context.activeWindowCoversOutput(), false,
                       "990x707 must not count as screen covering")
    h.context.workspace.activeWindow.frameGeometry = { x: 0, y: 0, width: 1920, height: 1080 }
    assert.strictEqual(h.context.activeWindowCoversOutput(), true,
                       "maximized/borderless geometry must count")
    h.context.workspace.activeWindow.normalWindow = false
    assert.strictEqual(h.context.activeWindowCoversOutput(), false, "panels are excluded")
    h.context.workspace.activeWindow.normalWindow = true
    h.context.workspace.activeWindow.onCurrentDesktop = false
    assert.strictEqual(h.context.activeWindowCoversOutput(), false, "other desktop is excluded")
    h.context.workspace.activeWindow.onCurrentDesktop = true
    h.context.workspace.clientArea = () => { throw new Error("unsupported") }
    assert.strictEqual(h.context.activeWindowCoversOutput(), false,
                       "geometry errors fail closed without recurring exceptions")
    h.context.workspace.activeWindow = null
    assert.strictEqual(h.context.activeWindowCoversOutput(), false)
}

{
    // Covering and fullscreen remain separate DBus states.
    const h = harness()
    h.context.workspace.activeWindow = window({
        frameGeometry: { x: 0, y: 0, width: 1920, height: 1080 },
    })
    for (let i = 0; i < 32; ++i) h.context.asciiwakePoll()
    assert.strictEqual(h.calls.filter(c => c[3] === "SetCovering" && c[4] === true).length, 1)
    assert.strictEqual(h.calls.filter(c => c[3] === "SetPaused").length, 0)
    h.context.workspace.activeWindow.frameGeometry = { x: 0, y: 0, width: 990, height: 707 }
    for (let i = 0; i < 32; ++i) h.context.asciiwakePoll()
    assert.strictEqual(h.calls.filter(c => c[3] === "SetCovering" && c[4] === false).length, 1)
}

console.log("KWin coverage: visibility, desktop, debounce, cursor resend and timer OK")
