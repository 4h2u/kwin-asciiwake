// Local incompressible velocity/density field for picture-cell interactions.
// Density is an internal force only; it is never rendered as extra glyphs.

var DT = 1 / 30
var VORT = 16.0
var BUOY = 3.0
var DENSITY_DIFF = 0.8
var VELOCITY_DIFF = 0.12
var DECAY = 0.965
var FADE = 0.002
var DMAX = 1.0
var EMIT = 15.0
var DAMP = 0.95
var COUPLE = 0.95
var PROJ_ITERS = 6
var DIFF_ITERS = 2
var MAX_CELLS = 1600
var ACTIVE_THRESHOLD = 0.04

function createSolver() {
    var columns = 0, rows = 0, scale = 1
    var w = 0, h = 0, stride = 0, size = 0
    var u, v, u0, v0, d, d0, pressure, divergence, curl, absCurl, simMask
    var frame = 0
    var out = {
        columns: 0, rows: 0, scale: 1, width: 0, height: 0,
        stride: 0, density: null, active: [], bounds: null,
        maxDensity: 0, steps: 0
    }

    function index(x, y) { return x + y * stride }

    function clear() {
        var arrays = [u, v, u0, v0, d, d0, pressure, divergence, curl, absCurl, simMask]
        for (var n = 0; n < arrays.length; ++n)
            if (arrays[n]) arrays[n].fill(0)
        out.active.length = 0
        out.bounds = null
        out.maxDensity = 0
        out.steps = 0
        frame = 0
    }

    function resize(cols, rowsCount) {
        cols = Math.max(1, Math.round(cols))
        rowsCount = Math.max(1, Math.round(rowsCount))
        if (cols === columns && rowsCount === rows && d)
            return false
        columns = cols
        rows = rowsCount
        scale = Math.max(1, Math.ceil(Math.sqrt(cols * rowsCount / MAX_CELLS)))
        w = Math.ceil(cols / scale)
        h = Math.ceil(rowsCount / scale)
        stride = w + 2
        size = stride * (h + 2)
        u = new Float32Array(size)
        v = new Float32Array(size)
        u0 = new Float32Array(size)
        v0 = new Float32Array(size)
        d = new Float32Array(size)
        d0 = new Float32Array(size)
        pressure = new Float32Array(size)
        divergence = new Float32Array(size)
        curl = new Float32Array(size)
        absCurl = new Float32Array(size)
        simMask = new Float32Array(size)
        out.columns = cols
        out.rows = rowsCount
        out.scale = scale
        out.width = w
        out.height = h
        out.stride = stride
        out.density = d
        clear()
        return true
    }

    function setBoundary(b, x) {
        var i, j
        var bottomGhost = (h + 1) * stride
        var bottomInner = h * stride
        for (i = 1; i <= w; ++i) {
            x[i] = b === 2 ? -x[i + stride] : x[i + stride]
            x[i + bottomGhost] = b === 2 ? -x[i + bottomInner] : x[i + bottomInner]
        }
        var rowOff = stride
        for (j = 1; j <= h; ++j, rowOff += stride) {
            x[rowOff] = b === 1 ? -x[1 + rowOff] : x[1 + rowOff]
            x[w + 1 + rowOff] = b === 1 ? -x[w + rowOff] : x[w + rowOff]
        }
        x[0] = 0.5 * (x[1] + x[stride])
        x[bottomGhost] = 0.5 * (x[1 + bottomGhost] + x[bottomInner])
        x[w + 1] = 0.5 * (x[w] + x[1 + stride])
        x[w + 1 + bottomGhost] = 0.5 * (x[w + bottomGhost] + x[w + 1 + bottomInner])
    }

    function linearSolve(b, x, original, a, c, iterations) {
        var inv = 1 / c
        for (var it = 0; it < iterations; ++it) {
            for (var j = 1; j <= h; ++j) {
                var k = j * stride + 1
                for (var i = 1; i <= w; ++i, ++k)
                    x[k] = (original[k] + a * (x[k - 1] + x[k + 1]
                           + x[k - stride] + x[k + stride])) * inv
            }
            setBoundary(b, x)
        }
    }

    function solvePressure() {
        var j, i, k
        for (j = 1; j <= h; ++j) {
            k = j * stride + 1
            for (i = 1; i <= w; ++i, ++k)
                pressure[k] = (divergence[k] + pressure[k - 1] + pressure[k - stride]) * 0.25
        }
        setBoundary(0, pressure)
        for (var it = 1; it < PROJ_ITERS; ++it) {
            for (j = 1; j <= h; ++j) {
                k = j * stride + 1
                for (i = 1; i <= w; ++i, ++k)
                    pressure[k] = (divergence[k] + pressure[k - 1] + pressure[k + 1]
                                  + pressure[k - stride] + pressure[k + stride]) * 0.25
            }
            setBoundary(0, pressure)
        }
    }

    function advect(b, target, source, uu, vv) {
        var dt = DT
        var maxX = w + 0.5
        var maxY = h + 0.5
        for (var j = 1; j <= h; ++j) {
            var k = j * stride + 1
            for (var i = 1; i <= w; ++i, ++k) {
                var x = i - dt * uu[k]
                var y = j - dt * vv[k]
                if (x < 0.5) x = 0.5
                else if (x > maxX) x = maxX
                if (y < 0.5) y = 0.5
                else if (y > maxY) y = maxY
                var i0 = x | 0, j0 = y | 0
                var s1 = x - i0, s0 = 1 - s1
                var t1 = y - j0, t0 = 1 - t1
                var a = j0 * stride + i0, below = a + stride
                target[k] = s0 * (t0 * source[a] + t1 * source[below])
                          + s1 * (t0 * source[a + 1] + t1 * source[below + 1])
            }
        }
        setBoundary(b, target)
    }

    function project() {
        for (var j = 1; j <= h; ++j) {
            var k = j * stride + 1
            for (var i = 1; i <= w; ++i, ++k) {
                divergence[k] = -0.5 * (u[k + 1] - u[k - 1]
                                      + v[k + stride] - v[k - stride])
                pressure[k] = 0
            }
        }
        setBoundary(0, divergence)
        setBoundary(0, pressure)
        solvePressure()
        for (var j2 = 1; j2 <= h; ++j2) {
            var k2 = j2 * stride + 1
            for (var i2 = 1; i2 <= w; ++i2, ++k2) {
                u[k2] -= 0.5 * (pressure[k2 + 1] - pressure[k2 - 1])
                v[k2] -= 0.5 * (pressure[k2 + stride] - pressure[k2 - stride])
            }
        }
        setBoundary(1, u)
        setBoundary(2, v)
    }

    function hash01(x, y, f) {
        var n = Math.imul(x, 374761393) ^ Math.imul(y, 668265263)
              ^ Math.imul(f, 2246822519)
        n = Math.imul(n ^ (n >>> 13), 1274126177)
        n ^= n >>> 16
        return (n & 0xffff) / 65535
    }

    function splat(gx, gy, vx, vy, amount) {
        if (!d) return
        var radius = Math.max(1.6, 4.5 / scale)
        var cx = gx / scale, cy = gy / scale
        var svx = Math.max(-180, Math.min(180, vx / scale))
        var svy = Math.max(-180, Math.min(180, vy / scale))
        var i0 = Math.max(1, Math.floor(cx - radius))
        var i1 = Math.min(w, Math.ceil(cx + radius))
        var j0 = Math.max(1, Math.floor(cy - radius))
        var j1 = Math.min(h, Math.ceil(cy + radius))
        var inv = 1 / (radius * radius)
        amount = amount === undefined ? 1 : amount
        for (var j = j0; j <= j1; ++j) {
            for (var i = i0; i <= i1; ++i) {
                var dx = i - cx, dy = j - cy
                var q = (dx * dx + dy * dy) * inv
                if (q >= 1) continue
                var weight = (1 - q) * (1 - q)
                var k = j * stride + i
                d[k] += EMIT * DT * weight * amount
                u[k] += svx * weight * COUPLE
                v[k] += svy * weight * COUPLE
            }
        }
    }

    function buildSimMask(jelly) {
        if (!jelly || !jelly.mask) {
            simMask.fill(0)
            return
        }
        var source = jelly.mask, holes = jelly.hole
        var sourceStride = jelly.stride
        var jw = jelly.width, jh = jelly.height
        var hasHoles = jelly.activeCells.length > 0 || jelly.chunks.length > 0
        for (var j = 1; j <= h; ++j) {
            var k = j * stride + 1
            var y0 = (j - 1) * scale
            var yEnd = Math.min(scale, jh - y0)
            for (var i = 1; i <= w; ++i, ++k) {
                var total = 0, count = 0
                var x0 = (i - 1) * scale
                var xEnd = Math.min(scale, jw - x0)
                if (yEnd > 0 && xEnd > 0) {
                    var rowBase = (y0 + 1) * sourceStride + x0 + 1
                    for (var yy = 0; yy < yEnd; ++yy, rowBase += sourceStride) {
                        var si = rowBase
                        if (hasHoles) {
                            for (var xx = 0; xx < xEnd; ++xx, ++si)
                                total += source[si] * (1 - holes[si])
                        } else {
                            for (var xx2 = 0; xx2 < xEnd; ++xx2, ++si)
                                total += source[si]
                        }
                        count += xEnd
                    }
                }
                simMask[k] = count ? total / count : 0
            }
        }
    }

    function forces(time, jelly) {
        var vortDt = VORT * DT
        var buoyDt = BUOY * DT
        var damp = DAMP
        for (var j = 1; j <= h; ++j) {
            var k = j * stride + 1
            for (var i = 1; i <= w; ++i, ++k) {
                var c0 = 0.5 * (v[k + 1] - v[k - 1]
                                - u[k + stride] + u[k - stride])
                curl[k] = c0
                absCurl[k] = c0 < 0 ? -c0 : c0
            }
        }
        for (var j2 = 2; j2 < h; ++j2) {
            var k2 = j2 * stride + 2
            for (var i2 = 2; i2 < w; ++i2, ++k2) {
                if (simMask[k2] > 0.22) {
                    var iu = u[k2] * 0.88
                    var iv = v[k2] * 0.88
                    if (iu > 180) iu = 180
                    else if (iu < -180) iu = -180
                    else if (iu > -1e-12 && iu < 1e-12) iu = 0
                    if (iv > 180) iv = 180
                    else if (iv < -180) iv = -180
                    else if (iv > -1e-12 && iv < 1e-12) iv = 0
                    u[k2] = iu
                    v[k2] = iv
                    if (jelly && d[k2] > 0.14) {
                        var sp2 = iu * iu + iv * iv
                        if (sp2 > 16) {
                            var sp = Math.sqrt(sp2)
                            var cellXIn = (i2 - 0.5) * scale + 0.5
                            var cellYIn = (j2 - 0.5) * scale + 0.5
                            // Sub-1.35 impulse creates silky fluid ripples without punching holes.
                            var softImpulse = Math.min(1.15, sp * scale * d[k2] * 0.035)
                            jelly.impact(cellXIn, cellYIn, -iu / sp, -iv / sp,
                                         iu * scale, iv * scale, softImpulse, 1)
                        }
                    }
                    continue
                }
                var c = curl[k2]
                if (c !== 0) {
                    var nx = 0.5 * (absCurl[k2 + 1] - absCurl[k2 - 1])
                    var ny = 0.5 * (absCurl[k2 + stride] - absCurl[k2 - stride])
                    var length = Math.sqrt(nx * nx + ny * ny) + 0.00001
                    var factor = (vortDt * c) / length
                    u[k2] += ny * factor
                    v[k2] -= nx * factor
                }
                v[k2] -= buoyDt * d[k2]
                if (jelly && (simMask[k2 + 1] > 0.22 || simMask[k2 - 1] > 0.22
                        || simMask[k2 + stride] > 0.22 || simMask[k2 - stride] > 0.22)) {
                    var gx = simMask[k2 + 1] - simMask[k2 - 1]
                    var gy = simMask[k2 + stride] - simMask[k2 - stride]
                    var gradientLength = Math.sqrt(gx * gx + gy * gy) + 0.00001
                    var normalX = -gx / gradientLength, normalY = -gy / gradientLength
                    var normalVelocity = u[k2] * normalX + v[k2] * normalY
                    if (normalVelocity < 0) {
                        u[k2] -= normalVelocity * normalX * 0.9
                        v[k2] -= normalVelocity * normalY * 0.9
                    }
                    var toward = -normalVelocity * scale
                    if (toward > 2 && d[k2] > 0.10) {
                        var cellX = (i2 - 0.5) * scale + 0.5
                        var cellY = (j2 - 0.5) * scale + 0.5
                        jelly.impact(cellX, cellY, normalX, normalY,
                                     u[k2] * scale, v[k2] * scale,
                                     toward * d[k2], hash01(i2, j2, (frame / 2) | 0))
                    }
                }
                var nu = u[k2] * damp
                var nv = v[k2] * damp
                if (nu > 180) nu = 180
                else if (nu < -180) nu = -180
                else if (nu > -1e-12 && nu < 1e-12) nu = 0
                if (nv > 180) nv = 180
                else if (nv < -180) nv = -180
                else if (nv > -1e-12 && nv < 1e-12) nv = 0
                u[k2] = nu
                v[k2] = nv
            }
        }
    }

    function step(jelly) {
        if (!d) return 0
        ++frame
        out.steps = frame
        if (jelly)
            buildSimMask(jelly)
        forces(frame * DT, jelly)
        // Advect and project velocity, with a small explicit viscosity pass
        // (two Jacobi iterations) so fast pointer strokes stay coherent.
        u0.set(u)
        v0.set(v)
        var viscosity = DT * VELOCITY_DIFF
        linearSolve(1, u, u0, viscosity, 1 + 4 * viscosity, DIFF_ITERS)
        linearSolve(2, v, v0, viscosity, 1 + 4 * viscosity, DIFF_ITERS)
        project()
        var tmp = u; u = u0; u0 = tmp
        tmp = v; v = v0; v0 = tmp
        advect(1, u, u0, u0, v0)
        advect(2, v, v0, u0, v0)
        project()
        d0.set(d)
        var diffusion = DT * DENSITY_DIFF
        linearSolve(0, d, d0, diffusion, 1 + 4 * diffusion, DIFF_ITERS)
        tmp = d; d = d0; d0 = tmp
        advect(0, d, d0, u, v)
        out.density = d

        out.active.length = 0
        var minX = w + 1, minY = h + 1, maxX = 0, maxY = 0
        var maximum = 0
        for (var j = 1; j <= h; ++j) {
            var k = j * stride + 1
            for (var i = 1; i <= w; ++i, ++k) {
                var density = Math.max(0, Math.min(DMAX, d[k] * DECAY - FADE))
                d[k] = density
                if (density <= ACTIVE_THRESHOLD) continue
                out.active.push(k)
                if (i < minX) minX = i
                if (i > maxX) maxX = i
                if (j < minY) minY = j
                if (j > maxY) maxY = j
                if (density > maximum) maximum = density
            }
        }
        out.maxDensity = maximum
        out.bounds = out.active.length
            ? { minX: minX, minY: minY, maxX: maxX, maxY: maxY } : null
        return out.active.length
    }

    out.resize = resize
    out.clear = clear
    out.splat = splat
    out.step = step
    out.hash01 = hash01
    return out
}
