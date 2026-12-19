import QtQuick
import "org.fj.asciiwake/contents/ui/wavefield.js" as Wave
import "org.fj.asciiwake/contents/ui/bodylist.js" as Bodies

// Offscreen timing of the Wave field near its cap and a full pointer/burst list.
Item {
    property var bodies: Bodies.createList()
    property var body: bodies.map
    property var bodyIds: bodies.ids
    property int live: 0

    Component.onCompleted: {
        if (body !== bodies.map || bodyIds !== bodies.ids)
            fail("alias")
        bodies.put(1, { x: 1, y: 0, vx: 0, vy: 0, ch: "", burst: false })
        bodies.put(2, { x: 0, y: 1, vx: 1, vy: 0, ch: "A", burst: true })
        live = bodies.live
        if (live !== bodies.live || body !== bodies.map || bodyIds !== bodies.ids)
            fail("after put")
        bodies.removeSlot(0)
        live = bodies.live
        if (live !== bodies.live || bodyIds.length !== 1 || body !== bodies.map)
            fail("after swap-remove")
        bodies.clear()
        live = bodies.live
        if (live !== 0 || body !== bodies.map || bodyIds.length !== 0)
            fail("after reset")

        var burst = 36 + 260
        for (var n = 0; n < burst; ++n)
            bodies.put(n, { x: n, y: 0, vx: 0.1, vy: 0, ch: "", burst: true })
        live = bodies.live
        var t0 = Date.now()
        var sum = 0
        for (var pass = 0; pass < 200; ++pass) {
            for (var slot = bodies.ids.length - 1; slot >= 0; --slot)
                sum += bodies.map[bodies.ids[slot]].x
        }
        var bodyMs = Date.now() - t0

        var wave = Wave.createWave(900)
        wave.ensure(84, 93)
        for (var k = 0; k < 900; ++k)
            wave.impulse(k % 84, (k / 84) | 0, 0.6)
        var t1 = Date.now()
        for (var step = 0; step < 60; ++step)
            wave.step()
        var waveMs = Date.now() - t1
        var off = wave.scratch()
        wave.writeOffset(10, 10, off)
        if (wave.count > 900)
            fail("cap")
        var mode = "both"
        var args = Qt.application.arguments
        for (var a = 0; a < args.length; ++a) {
            if (args[a] === "body" || args[a] === "wave")
                mode = args[a]
        }
        var reported = mode === "body" ? bodyMs : mode === "wave" ? waveMs : bodyMs + waveMs
        console.log("DOD_BENCH body_ms=" + bodyMs + " wave_ms=" + waveMs
                    + " mode=" + mode + " reported_ms=" + reported)
        Qt.exit(0)
    }

    function fail(msg) {
        console.log("FAIL", msg)
        Qt.exit(1)
    }
}
