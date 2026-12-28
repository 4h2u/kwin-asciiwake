// True SoA pointer/burst storage with a dense active-id list.
// Float64 keeps the old JS-number physics; Set stores only primitive ids.
// Arrays are indexed by source cell id; ids are dense for iteration.
// Removal swaps the last id, so reverse scans can remove safely.

function createList() {
    var ids = []
    var present = new Uint8Array(0)
    var x = new Float64Array(0)
    var y = new Float64Array(0)
    var vx = new Float64Array(0)
    var vy = new Float64Array(0)
    var burst = new Uint8Array(0)
    var chars = []
    var capacity = 0
    var live = 0

    function grow(needed) {
        if (needed <= capacity)
            return
        var nextCapacity = Math.max(16, capacity * 2, needed)
        var nx = new Float64Array(nextCapacity)
        var ny = new Float64Array(nextCapacity)
        var nvx = new Float64Array(nextCapacity)
        var nvy = new Float64Array(nextCapacity)
        var nb = new Uint8Array(nextCapacity)
        var np = new Uint8Array(nextCapacity)
        nx.set(x); ny.set(y); nvx.set(vx); nvy.set(vy); nb.set(burst); np.set(present)
        x = nx; y = ny; vx = nvx; vy = nvy; burst = nb; present = np
        var nextChars = new Array(nextCapacity)
        for (var n = 0; n < capacity; ++n)
            nextChars[n] = chars[n]
        chars = nextChars
        capacity = nextCapacity
    }

    function put(i, cell) {
        // Runtime calls put(i) with no object. The optional shape keeps the
        // helper compatible with older tests/callers without changing storage.
        grow(i + 1)
        if (!present[i]) {
            ids.push(i)
            present[i] = 1
            live++
        }
        x[i] = cell && Number(cell.x) || 0
        y[i] = cell && Number(cell.y) || 0
        vx[i] = cell && Number(cell.vx) || 0
        vy[i] = cell && Number(cell.vy) || 0
        chars[i] = cell && cell.ch !== undefined ? cell.ch : ""
        burst[i] = cell && cell.burst ? 1 : 0
        return i
    }

    function removeSlot(slot) {
        var last = ids.length - 1
        var id = ids[slot]
        present[id] = 0
        if (slot !== last) {
            ids[slot] = ids[last]
        }
        ids.pop()
        live--
        return id
    }

    function clear() {
        for (var n = 0; n < ids.length; ++n)
            present[ids[n]] = 0
        ids.length = 0
        live = 0
    }

    return {
        ids: ids,
        get live() { return live },
        get x() { return x },
        get y() { return y },
        get vx() { return vx },
        get vy() { return vy },
        get ch() { return chars },
        get burst() { return burst },
        has: function(i) { return i >= 0 && i < capacity && present[i] === 1 },
        put: put,
        removeSlot: removeSlot,
        clear: clear
    }
}
