// Stable-fluids smoke adapted from https://github.com/excepterr/asciifluid
// (wlp-ng/wallpaper.js and src/fluid.rs), copyright (c) 2026 excepterr.
//
// MIT License: Permission is hereby granted, free of charge, to any person
// obtaining a copy of this software and associated documentation files (the
// "Software"), to deal in the Software without restriction, including without
// limitation the rights to use, copy, modify, merge, publish, distribute,
// sublicense, and/or sell copies of the Software, and to permit persons to whom
// the Software is furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software. THE SOFTWARE IS PROVIDED
// "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT
// LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR
// PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
// HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN
// ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
// WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

var DT = 1 / 60
var VORT = 16.0
var BUOY = 6.0
var DENSITY_DIFF = 0.8
var VELOCITY_DIFF = 0.12
var DECAY = 0.990
var FADE = 0.001
var DMAX = 1.8
var EMIT = 22.0
var DAMP = 0.995
var COUPLE = 0.9
var PROJ_ITERS = 10
var DIFF_ITERS = 3
var MAX_CELLS = 4800
var ACTIVE_THRESHOLD = 0.025

function createSolver() {
    var columns = 0, rows = 0, scale = 1
    var w = 0, h = 0, stride = 0, size = 0
    var u, v, u0, v0, d, d0, pressure, divergence, curl, simMask
    var frame = 0
    var out = {
        columns: 0, rows: 0, scale: 1, width: 0, height: 0,
        stride: 0, density: null, active: [], bounds: null,
        maxDensity: 0, steps: 0
    }

    function index(x, y) { return x + y * stride }

    function clear() {
        var arrays = [u, v, u0, v0, d, d0, pressure, divergence, curl, simMask]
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
        for (i = 1; i <= w; ++i) {
            x[i] = b === 2 ? -x[i + stride] : x[i + stride]
            x[i + (h + 1) * stride] = b === 2 ? -x[i + h * stride] : x[i + h * stride]
        }
        for (j = 1; j <= h; ++j) {
            x[j * stride] = b === 1 ? -x[1 + j * stride] : x[1 + j * stride]
            x[w + 1 + j * stride] = b === 1 ? -x[w + j * stride] : x[w + j * stride]
        }
        x[0] = 0.5 * (x[1] + x[stride])
        x[(h + 1) * stride] = 0.5 * (x[1 + (h + 1) * stride] + x[h * stride])
        x[w + 1] = 0.5 * (x[w] + x[1 + stride])
        x[w + 1 + (h + 1) * stride] = 0.5 * (x[w + (h + 1) * stride] + x[w + 1 + h * stride])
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

    function advect(b, target, source, uu, vv) {
        for (var j = 1; j <= h; ++j) {
            var k = j * stride + 1
            for (var i = 1; i <= w; ++i, ++k) {
                var x = i - DT * uu[k]
                var y = j - DT * vv[k]
                if (x < 0.5) x = 0.5
                else if (x > w + 0.5) x = w + 0.5
                if (y < 0.5) y = 0.5
                else if (y > h + 0.5) y = h + 0.5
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
        linearSolve(0, pressure, divergence, 1, 4, PROJ_ITERS)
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
        var radius = Math.max(2.5, 8 / scale)
        var cx = gx / scale, cy = gy / scale
        var svx = Math.max(-240, Math.min(240, vx / scale))
        var svy = Math.max(-240, Math.min(240, vy / scale))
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
        for (var j = 1; j <= h; ++j) {
            var k = j * stride + 1
            for (var i = 1; i <= w; ++i, ++k) {
                var total = 0, count = 0
                var y0 = (j - 1) * scale
                var x0 = (i - 1) * scale
                for (var yy = 0; yy < scale; ++yy) {
                    var py = y0 + yy
                    if (py >= jelly.height) break
                    for (var xx = 0; xx < scale; ++xx) {
                        var px = x0 + xx
                        if (px >= jelly.width) break
                        var sourceIndex = px + 1 + (py + 1) * sourceStride
                        total += source[sourceIndex] * (1 - holes[sourceIndex])
                        ++count
                    }
                }
                simMask[k] = count ? total / count : 0
            }
        }
    }

    function forces(time, jelly) {
        for (var j = 1; j <= h; ++j) {
            var k = j * stride + 1
            for (var i = 1; i <= w; ++i, ++k)
                curl[k] = 0.5 * (v[k + 1] - v[k - 1]
                                - u[k + stride] + u[k - stride])
        }
        for (var j2 = 2; j2 < h; ++j2) {
            var k2 = j2 * stride + 2
            for (var i2 = 2; i2 < w; ++i2, ++k2) {
                if (simMask[k2] > 0.22) {
                    u[k2] *= 0.6
                    v[k2] *= 0.6
                    continue
                }
                var nx = 0.5 * (Math.abs(curl[k2 + 1]) - Math.abs(curl[k2 - 1]))
                var ny = 0.5 * (Math.abs(curl[k2 + stride]) - Math.abs(curl[k2 - stride]))
                var length = Math.sqrt(nx * nx + ny * ny) + 0.00001
                var c = curl[k2]
                u[k2] += VORT * (ny / length) * c * DT
                v[k2] -= VORT * (nx / length) * c * DT
                v[k2] -= BUOY * d[k2] * DT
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
                u[k2] += Math.sin(time * 0.6 + j2 * 0.08) * 2 * DT
                v[k2] += Math.cos(time * 0.5 + i2 * 0.07) * 2 * DT
                u[k2] += (hash01(i2, j2, frame) - 0.5) * 12 * DT
                v[k2] += (hash01(j2, i2, frame * 7919) - 0.5) * 12 * DT
                u[k2] = Math.max(-240, Math.min(240, u[k2] * DAMP))
                v[k2] = Math.max(-240, Math.min(240, v[k2] * DAMP))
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
        // The web/Rust reference advects and projects velocity. This port also
        // includes the stable-fluids viscosity pass explicitly (three Jacobi
        // iterations), keeping fast pointer strokes from becoming grainy.
        u0.set(u)
        v0.set(v)
        var viscosity = DT * VELOCITY_DIFF
        linearSolve(1, u, u0, viscosity, 1 + 4 * viscosity, DIFF_ITERS)
        linearSolve(2, v, v0, viscosity, 1 + 4 * viscosity, DIFF_ITERS)
        project()
        u0.set(u)
        v0.set(v)
        advect(1, u, u0, u0, v0)
        advect(2, v, v0, u0, v0)
        project()
        d0.set(d)
        var diffusion = DT * DENSITY_DIFF
        linearSolve(0, d, d0, diffusion, 1 + 4 * diffusion, DIFF_ITERS)
        d0.set(d)
        advect(0, d, d0, u, v)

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
