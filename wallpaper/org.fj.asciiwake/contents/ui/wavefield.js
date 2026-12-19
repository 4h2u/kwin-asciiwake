// Flat height/velocity field for the Wave mouse mode.
// Missing cells are zero. Live cells sit in a dense id list so a step does
// not walk a dictionary or allocate a cell object. Neighbour reads use the
// previous step's heights, matching the old object map.
//
// Grid change is an explicit reset. The old dictionary kept its keys, but
// those keys were strides of the previous grid and were wrong after a video
// convert or applyCells resize. Remapping them would invent motion. Callers
// that change columns or rows must treat ensure()'s true return as "wave
// cleared".

function createWave(cap) {
    var limit = cap > 0 ? cap : 900
    var cols = 0
    var rows = 0
    var h = null
    var v = null
    var mark = null
    var nh = null
    var nv = null
    var nextMark = null
    var ids = []
    var nextIds = []
    var expand = []
    var count = 0
    function byIndex(a, b) { return a - b }
    var off = [0, 0]

    function alloc(n) {
        h = new Float32Array(n)
        v = new Float32Array(n)
        mark = new Uint8Array(n)
        nh = new Float32Array(n)
        nv = new Float32Array(n)
        nextMark = new Uint8Array(n)
        ids = []
        nextIds = []
        expand = []
        count = 0
    }

    function ensure(c, r) {
        c = c | 0
        r = r | 0
        if (c < 1) c = 1
        if (r < 1) r = 1
        if (h && c === cols && r === rows)
            return false
        // Explicit reset. Do not remap stale indices onto the new stride.
        cols = c
        rows = r
        alloc(c * r)
        return true
    }

    function clear() {
        if (h) {
            h.fill(0)
            v.fill(0)
            mark.fill(0)
        }
        ids.length = 0
        nextIds.length = 0
        expand.length = 0
        count = 0
    }

    function heightAt(i) {
        return mark && mark[i] ? h[i] : 0
    }

    function velocityAt(i) {
        return mark && mark[i] ? v[i] : 0
    }

    function impulse(col, row, amount) {
        if (!h || col < 0 || row < 0 || col >= cols || row >= rows)
            return false
        var i = row * cols + col
        if (!mark[i]) {
            if (count >= limit)
                return false
            mark[i] = 1
            h[i] = 0
            v[i] = 0
            ids.push(i)
            count++
        }
        v[i] += amount
        return true
    }

    function writeOffset(col, row, out) {
        var i = row * cols + col
        var hL = col > 0 ? heightAt(i - 1) : 0
        var hR = col < cols - 1 ? heightAt(i + 1) : 0
        var hU = row > 0 ? heightAt(i - cols) : 0
        var hD = row < rows - 1 ? heightAt(i + cols) : 0
        out[0] = (hR - hL) * 1.6
        out[1] = (hD - hU) * 1.6
        return out
    }

    function step() {
        if (!h || count <= 0)
            return 0
        var ncells = cols * rows
        var tension = 0.08
        var damp = 0.86
        nextMark.fill(0)
        nextIds.length = 0
        expand.length = 0
        var nlive = 0
        for (var s = 0; s < count; ++s) {
            var i = ids[s]
            var col = i % cols
            var row = (i / cols) | 0
            var hh = h[i]
            var vv = v[i]
            var hL = col > 0 ? heightAt(i - 1) : 0
            var hR = col < cols - 1 ? heightAt(i + 1) : 0
            var hU = row > 0 ? heightAt(i - cols) : 0
            var hD = row < rows - 1 ? heightAt(i + cols) : 0
            var nvx = (vv + (hL + hR + hU + hD - 4 * hh) * tension) * damp
            var nhx = (hh + nvx) * 0.985
            if (Math.abs(nhx) + Math.abs(nvx) < 0.03)
                continue
            nextMark[i] = 1
            nh[i] = nhx
            nv[i] = nvx
            nextIds.push(i)
            nlive++
            if (Math.abs(nhx) > 0.08)
                expand.push(i)
        }
        // Integer for-in walked keys in numeric order. Sort so the cap drops
        // the same neighbours the old map dropped.
        expand.sort(byIndex)
        var expandCap = limit - 16
        for (var e = 0; e < expand.length && nlive < expandCap; ++e) {
            var ei = expand[e]
            var erow = (ei / cols) | 0
            var left = ei - 1
            var right = ei + 1
            var up = ei - cols
            var down = ei + cols
            if (nlive < expandCap && left >= 0 && ((left / cols) | 0) === erow
                    && !nextMark[left]) {
                nextMark[left] = 1
                nh[left] = 0
                nv[left] = 0
                nextIds.push(left)
                nlive++
            }
            if (nlive < expandCap && right < ncells && ((right / cols) | 0) === erow
                    && !nextMark[right]) {
                nextMark[right] = 1
                nh[right] = 0
                nv[right] = 0
                nextIds.push(right)
                nlive++
            }
            if (nlive < expandCap && up >= 0 && !nextMark[up]) {
                nextMark[up] = 1
                nh[up] = 0
                nv[up] = 0
                nextIds.push(up)
                nlive++
            }
            if (nlive < expandCap && down < ncells && !nextMark[down]) {
                nextMark[down] = 1
                nh[down] = 0
                nv[down] = 0
                nextIds.push(down)
                nlive++
            }
        }
        for (var old = 0; old < count; ++old) {
            var gone = ids[old]
            if (!nextMark[gone]) {
                h[gone] = 0
                v[gone] = 0
                mark[gone] = 0
            }
        }
        for (var k = 0; k < nextIds.length; ++k) {
            var keep = nextIds[k]
            h[keep] = nh[keep]
            v[keep] = nv[keep]
            mark[keep] = 1
        }
        var swap = ids
        ids = nextIds
        nextIds = swap
        nextIds.length = 0
        count = nlive
        return count
    }

    return {
        ensure: ensure,
        clear: clear,
        impulse: impulse,
        heightAt: heightAt,
        velocityAt: velocityAt,
        writeOffset: writeOffset,
        step: step,
        ids: function() { return ids },
        scratch: function() { return off },
        get count() { return count },
        get columns() { return cols },
        get rows() { return rows }
    }
}
