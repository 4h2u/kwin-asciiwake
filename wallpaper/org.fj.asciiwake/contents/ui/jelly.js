// Local neighbour-spring cells, healing holes and picture-coloured chunks.

var DT = 1 / 30
var MAX_CHUNKS = 8
var MAX_REGION = 32

function createJelly() {
    var columns = 0, rows = 0, stride = 0, size = 0
    var jx, jy, jvx, jvy, holes, mask
    var region = null
    var out = {
        width: 0, height: 0, stride: 0,
        jx: null, jy: null, jvx: null, jvy: null,
        hole: null, mask: null, activeCells: [], chunks: [],
        bounds: null, latticeBounds: null, source: null
    }

    function resize(cols, rowsCount) {
        cols = Math.max(1, Math.round(cols))
        rowsCount = Math.max(1, Math.round(rowsCount))
        if (cols === columns && rowsCount === rows && jx)
            return false
        columns = cols
        rows = rowsCount
        stride = cols + 2
        size = stride * (rows + 2)
        jx = new Float32Array(size)
        jy = new Float32Array(size)
        jvx = new Float32Array(size)
        jvy = new Float32Array(size)
        holes = new Float32Array(size)
        mask = new Float32Array(size)
        out.width = cols
        out.height = rows
        out.stride = stride
        out.jx = jx
        out.jy = jy
        out.jvx = jvx
        out.jvy = jvy
        out.hole = holes
        out.mask = mask
        out.activeCells = []
        out.chunks = []
        out.bounds = null
        out.latticeBounds = null
        region = null
        return true
    }

    function clear() {
        if (!jx) return
        jx.fill(0)
        jy.fill(0)
        jvx.fill(0)
        jvy.fill(0)
        holes.fill(0)
        out.activeCells.length = 0
        out.chunks.length = 0
        out.bounds = null
        out.latticeBounds = null
        region = null
    }

    function impact(cx, cy, nx, ny, fvx, fvy, impulse, h) {
        if (!jx) return
        var xi = Math.floor(cx), yi = Math.floor(cy)
        var nextRegion = {
            minX: Math.max(1, xi - 5), minY: Math.max(1, yi - 5),
            maxX: Math.min(columns, xi + 5), maxY: Math.min(rows, yi + 5)
        }
        if (region && (nextRegion.maxX - region.minX > MAX_REGION
                || nextRegion.maxY - region.minY > MAX_REGION
                || region.maxX - nextRegion.minX > MAX_REGION
                || region.maxY - nextRegion.minY > MAX_REGION)) {
            for (var old = 0; old < out.activeCells.length; ++old) {
                var oldIndex = out.activeCells[old]
                jx[oldIndex] = 0; jy[oldIndex] = 0
                jvx[oldIndex] = 0; jvy[oldIndex] = 0; holes[oldIndex] = 0
            }
            out.activeCells.length = 0
            region = null
        }
        if (region) {
            nextRegion.minX = Math.min(nextRegion.minX, region.minX)
            nextRegion.minY = Math.min(nextRegion.minY, region.minY)
            nextRegion.maxX = Math.max(nextRegion.maxX, region.maxX)
            nextRegion.maxY = Math.max(nextRegion.maxY, region.maxY)
        }
        region = nextRegion
        for (var dy = -2; dy <= 2; ++dy) {
            for (var dx = -2; dx <= 2; ++dx) {
                var px = xi + dx, py = yi + dy
                if (px < 1 || px > columns || py < 1 || py > rows) continue
                var fall = Math.max(0, 1 - (dx * dx + dy * dy) / 10)
                if (fall <= 0) continue
                var k = px + py * stride
                if (mask[k] <= 0.03) continue
                jvx[k] += (-nx * impulse * 7.0 + fvx * 0.12) * fall
                jvy[k] += (-ny * impulse * 7.0 + fvy * 0.12) * fall
            }
        }
        if (impulse <= 1.35) return
        var holeGauss = [1.0, 0.6065306597126334, 0.36787944117144233]
        var holeScale = 0.5 * (Math.min(3, impulse) / 3)
        for (var dy2 = -1; dy2 <= 1; ++dy2) {
            var dy2Sq = dy2 * dy2
            for (var dx2 = -1; dx2 <= 1; ++dx2) {
                var px2 = xi + dx2, py2 = yi + dy2
                if (px2 < 1 || px2 > columns || py2 < 1 || py2 > rows) continue
                var g = holeGauss[dx2 * dx2 + dy2Sq]
                var k2 = px2 + py2 * stride
                if (mask[k2] <= 0.03) continue
                holes[k2] = Math.min(1, holes[k2] + g * holeScale)
            }
        }
        // Keep the actual glyph and its photo colour in a small local patch,
        // so the torn piece remains ASCII Wake content.
        if (h >= 0.12 || out.chunks.length >= MAX_CHUNKS || !out.source) return
        var glyphs = new Array(25), colors = new Array(25), visible = 0
        var chars = out.source.chars || "", palette = out.source.colors || []
        for (var py3 = 0; py3 < 5; ++py3) {
            for (var px3 = 0; px3 < 5; ++px3) {
                var sx = xi + px3 - 2, sy = yi + py3 - 2
                var p = py3 * 5 + px3
                if (sx < 1 || sx > columns || sy < 1 || sy > rows) {
                    glyphs[p] = " "
                    colors[p] = "#000000"
                    continue
                }
                var cell = (sy - 1) * columns + sx - 1
                var sourceIndex = sx + sy * stride
                var glyph = chars.charAt(cell) || " "
                if (mask[sourceIndex] <= 0.03 || glyph === " ") glyph = " "
                glyphs[p] = glyph
                colors[p] = palette[cell] || "#000000"
                if (glyph !== " ") {
                    ++visible
                    // Hide every real source cell for the whole chunk lifetime.
                    // Healing starts after the chunk expires, never duplicating it.
                    holes[sourceIndex] = 1
                }
            }
        }
        if (!visible) return
        var speed = 8 + impulse * 4
        out.chunks.push({
            x: cx, y: cy,
            vx: nx * speed + fvx * 0.22,
            vy: ny * speed + fvy * 0.22,
            rot: 0, vr: ((h * 37) % 1) * 5 - 2.5,
            life: 1.4, maxLife: 1.4, radius: 2.5,
            glyphs: glyphs, colors: colors
        })
    }

    function includeBounds(i, j, state) {
        if (i < state.minX) state.minX = i
        if (i > state.maxX) state.maxX = i
        if (j < state.minY) state.minY = j
        if (j > state.maxY) state.maxY = j
    }

    function update() {
        if (!jx) return 0
        out.activeCells.length = 0
        var lattice = { minX: columns + 1, minY: rows + 1, maxX: 0, maxY: 0 }
        if (region) {
            var dt = DT
            var kSpring = -60 * dt
            var kLap = 140 * dt
            var rx0 = Math.max(2, region.minX), rx1 = Math.min(columns - 1, region.maxX)
            var ry0 = Math.max(2, region.minY), ry1 = Math.min(rows - 1, region.maxY)
            for (var j = ry0; j <= ry1; ++j) {
                var k = j * stride + rx0
                for (var i = rx0; i <= rx1; ++i, ++k) {
                    var lx = jx[k - 1] + jx[k + 1] + jx[k - stride] + jx[k + stride] - 4 * jx[k]
                    var ly = jy[k - 1] + jy[k + 1] + jy[k - stride] + jy[k + stride] - 4 * jy[k]
                    jvx[k] = (jvx[k] + kSpring * jx[k] + kLap * lx) * 0.90
                    jvy[k] = (jvy[k] + kSpring * jy[k] + kLap * ly) * 0.90
                }
            }
            var x0 = Math.max(1, region.minX), x1 = Math.min(columns, region.maxX)
            var y0 = Math.max(1, region.minY), y1 = Math.min(rows, region.maxY)
            for (var j2 = y0; j2 <= y1; ++j2) {
                var k2 = j2 * stride + x0
                for (var i2 = x0; i2 <= x1; ++i2, ++k2) {
                    jx[k2] = Math.max(-5, Math.min(5, jx[k2] + jvx[k2] * dt))
                    jy[k2] = Math.max(-5, Math.min(5, jy[k2] + jvy[k2] * dt))
                    if (!out.chunks.length) holes[k2] *= 0.90
                    if (holes[k2] < 0.008) holes[k2] = 0
                    if (Math.abs(jx[k2]) < 0.006 && Math.abs(jy[k2]) < 0.006
                            && Math.abs(jvx[k2]) < 0.03 && Math.abs(jvy[k2]) < 0.03) {
                        jx[k2] = 0
                        jy[k2] = 0
                        jvx[k2] = 0
                        jvy[k2] = 0
                    }
                    if (jx[k2] === 0 && jy[k2] === 0 && holes[k2] === 0) continue
                    out.activeCells.push(k2)
                    includeBounds(i2, j2, lattice)
                }
            }
        }
        region = out.activeCells.length ? {
            minX: Math.max(1, lattice.minX - 3), minY: Math.max(1, lattice.minY - 3),
            maxX: Math.min(columns, lattice.maxX + 3), maxY: Math.min(rows, lattice.maxY + 3)
        } : null
        out.latticeBounds = out.activeCells.length ? lattice : null
        var bounds = {
            minX: lattice.minX, minY: lattice.minY,
            maxX: lattice.maxX, maxY: lattice.maxY
        }
        for (var n = out.chunks.length - 1; n >= 0; --n) {
            var c = out.chunks[n]
            c.x += c.vx * DT
            c.y += c.vy * DT
            c.vx *= 0.965
            c.vy = c.vy * 0.965 + 8 * DT
            c.rot += c.vr * DT
            c.life -= DT
            if (c.life <= 0) {
                out.chunks.splice(n, 1)
                continue
            }
            includeBounds(Math.floor(c.x - 4), Math.floor(c.y - 4), bounds)
            includeBounds(Math.ceil(c.x + 4), Math.ceil(c.y + 4), bounds)
        }
        out.bounds = out.activeCells.length || out.chunks.length ? bounds : null
        return out.activeCells.length + out.chunks.length
    }

    out.resize = resize
    out.clear = clear
    out.impact = impact
    out.update = update
    return out
}
