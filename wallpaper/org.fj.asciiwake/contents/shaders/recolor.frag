#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 grid;
    float contrast;
    float gradeHue;
    float gradeHueCos;
    float gradeHueSin;
    float saturation;
    float brightness;
    float mosaicEnabled;
    float effectHue;
    float atlasMode;
    float atlasLevels;
    vec2 atlasSize;
    float displaceScale;
    float edgeBoost;
    float dither;
    float glyphMode;
    float tintHue;
    float randomSeed;
    float holeMode;
    float lineArt;
    vec4 lineBackground;
    vec4 lineEdge;
    float audioLevel;
    float audioLow;
    float audioMid;
    float audioHigh;
    float audioPulse;
    float audioVoiceActive;
    float audioTransient;
    float audioBrightness;
    float audioTonal;
    float audioTime;
    float audioOrigin;
    float musicColorMode;
    float musicGradient;
    vec4 musicColor1;
    vec4 musicColor2;
    vec4 musicColor3;
    vec4 musicColor4;
    vec4 musicBlastFlameColor1;
    vec4 musicBlastFlameColor2;
    vec4 musicBlastFlameColor3;
    float musicMode;
    float canvasDisplacementActive;
    float searchRadius;
    float occupancyEnabled;
    float tileOccupancyEnabled;
    vec2 tileGrid;
    // 1 only while the QML music ticker is actually running. Battery-stop and
    // fullscreen pause leave stale audio uniforms; those must not move or tint.
    float musicActive;
    float motionLevel;
    float motionLow;
    float motionPulse;
    float musicColorSensitivity;
    float musicColorStrength;
    float musicBlastEnabled;
    float audioBlast;
    float musicBlastFlameGradient;
    float colorGlowEnabled;
    float blackAndWhiteEnabled;
    float musicVibrationStrength;
    float musicVibrateSpeed;
    float musicRepelSway;
    float musicRepelFalloff;
    float musicRippleSpeed;
    float musicRippleSpacing;
    float musicSwirlSpeed;
    float musicSwirlRadial;
    float musicShakeSpeed;
    float musicShakeBeat;
    float musicWaveSpeed;
    float musicWaveSpacing;
    float musicMosaicSize;
};
layout(binding = 1) uniform sampler2D maskTexture;
layout(binding = 2) uniform sampler2D videoTexture;
layout(binding = 3) uniform sampler2D mosaicTexture;
layout(binding = 4) uniform sampler2D atlasTexture;
layout(binding = 5) uniform sampler2D displaceTexture;
layout(binding = 6) uniform sampler2D lutTexture;
layout(binding = 7) uniform sampler2D glyphIndexTexture;
layout(binding = 8) uniform sampler2D occupancyTexture;
layout(binding = 9) uniform sampler2D tileOccupancyTexture;

vec3 hueRotate(vec3 c) {
    vec3 k = vec3(0.57735026919);
    return c * gradeHueCos + cross(k, c) * gradeHueSin
           + k * dot(k, c) * (1.0 - gradeHueCos);
}

// vkpaint Glow: screen the blurred RGB over the original, with no bright-pass
// threshold and no saturation weighting. Alpha never enters the blur/blend.
vec3 glowScreen(vec3 base, vec3 blurred) {
    vec3 source = clamp(blurred, 0.0, 1.0); // fixed vkpaint intensity = 1
    return clamp(vec3(1.0) - (vec3(1.0) - base) * (vec3(1.0) - source), 0.0, 1.0);
}
// Fully saturated hue: the neon palette for moved glyphs.
vec3 neonHue(float deg) {
    float h = mod(deg, 360.0) / 60.0;
    return clamp(abs(mod(h + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
}
float fastSin(float x) {
    // Native GPU SFU sin/cos is faster and uses fewer registers than a
    // 15th-order Taylor polynomial while preserving exact music field bounds.
    return sin(x);
}
float fastCos(float x) {
    return cos(x);
}
float fastExpNeg(float x) {
    // exp(-x) == exp2(-x * log2(e)); exp2 is the native GPU primitive.
    return exp2(-x * 1.4426950408889634);
}
vec3 cavaGradient(float t) {
    t = fract(t);
    // Deliberately separated teal/green/blue/pink stops. The old cyan-heavy
    // middle made additive ink collapse into one apparent tint over cyan or
    // other already-bright source colours.
    vec3 c0 = musicColor1.rgb;
    vec3 c1 = musicColor2.rgb;
    vec3 c2 = musicColor3.rgb;
    vec3 c3 = musicColor4.rgb;
    if (t < 0.333) return mix(c0, c1, t / 0.333);
    if (t < 0.666) return mix(c1, c2, (t - 0.333) / 0.333);
    return mix(c2, c3, (t - 0.666) / 0.334);
}
float musicDistance(vec2 cell);
vec3 musicColorAt(vec2 cell) {
    if (musicColorMode > 2.5 && musicColorMode < 3.5) {
        // Bands: raw Bass/Mid/High/Beat palette. Color sensitivity and strength
        // are applied once by the shared additive light path.
        float bandLow = clamp(audioLow, 0.0, 1.0);
        float bandMid = clamp(audioMid, 0.0, 1.0);
        float bandHigh = clamp(audioHigh, 0.0, 1.0);
        float bandPulse = clamp(audioPulse, 0.0, 1.0);
        return musicColor1.rgb * bandLow + musicColor2.rgb * bandMid
             + musicColor3.rgb * bandHigh + musicColor4.rgb * bandPulse;
    }
    if (musicColorMode > 3.5 && musicColorMode < 4.5) {
        // Dominant: squared, normalized band weights form a convex palette.
        float low = clamp(audioLow, 0.0, 1.0);
        float mid = clamp(audioMid, 0.0, 1.0);
        float high = clamp(audioHigh, 0.0, 1.0);
        float pulse = clamp(audioPulse, 0.0, 1.0);
        vec4 weights = vec4(low * low, mid * mid, high * high, pulse * pulse);
        float total = dot(weights, vec4(1.0));
        if (total < 0.0001)
            return vec3(0.0);
        return (musicColor1.rgb * weights.x + musicColor2.rgb * weights.y
              + musicColor3.rgb * weights.z + musicColor4.rgb * weights.w) / total;
    }
    vec2 uv = clamp(cell / max(grid - vec2(1.0), vec2(1.0)), 0.0, 1.0);
    float nx = uv.x;
    float ny = uv.y;
    float h = fract(fastSin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
    float colorPulse = clamp(audioPulse * musicColorSensitivity, 0.0, 1.0);
    float colorHigh = clamp(audioHigh * musicColorSensitivity, 0.0, 1.0);
    if (musicColorMode > 1.5 && musicColorMode < 2.5) {
        float grad = clamp(musicGradient, 0.25, 3.0);
        float hue = 190.0 + (160.0 * nx + 70.0 * ny) * grad
                  + audioTime * 100.0 + colorPulse * 80.0
                  + 18.0 * fastSin(audioTime * 5.0 + h * 6.283);
        return neonHue(mod(hue, 360.0));
    }
    if (musicColorMode > 4.5 && musicColorMode < 5.5) {
        // Aurora: two slow domain-warp waves, with gradient-controlled density.
        float density = clamp(musicGradient, 0.25, 3.0);
        float w1 = fastSin((nx * 2.3 + ny * 1.4) * density
                          + audioTime * 0.70 + audioLow * 1.8);
        float w2 = fastCos((nx * -1.6 + ny * 2.1) * density
                          - audioTime * 0.55 + audioMid * 2.0);
        float field = (nx * 1.2 + ny * 1.4) * density
                    + 0.22 * (w1 + w2) + audioTime * 0.18
                    + audioHigh * 0.35 + audioPulse * 0.50;
        return cavaGradient(fract(field));
    }
    if (musicColorMode > 6.5) {
        // Voice Aura: voiceActive drives a soft organic aura, transient
        // triggers a crisp expanding spark/ring from audioOrigin, and
        // brightness/tonal modulate the palette from warm to brilliant.
        float bright = clamp(audioBrightness, 0.0, 1.0);
        float tonal = clamp(audioTonal, 0.0, 1.0);
        float grad = clamp(musicGradient, 0.25, 3.0);
        float wave = 0.5 + 0.5 * fastSin((nx * 1.4 + ny * 1.1) * grad + audioTime * 1.2);
        vec3 warm = mix(musicColor1.rgb, musicColor2.rgb, wave);
        vec3 cool = mix(musicColor3.rgb, musicColor4.rgb, 1.0 - wave);
        vec3 palette = mix(warm, cool, bright);
        vec3 auraColor = mix(palette * 0.85 + vec3(0.15), palette, tonal);
        float dist = musicDistance(cell);
        float maxSpan = max(12.0, max(grid.x, grid.y) * 0.55);
        float ringPos = fract(audioTime * 1.15) * maxSpan;
        float ring = fastExpNeg(abs(dist - ringPos) * 0.45);
        float spark = clamp(audioTransient, 0.0, 1.0) * ring;
        return clamp(auraColor + vec3(1.0) * spark * 0.55, 0.0, 1.0);
    }
    if (musicColorMode > 5.5) {
        // Pulse: spatial palette/shift only. Brightness and activation are
        // pulse-only in colorActive/musicStrength; no level/low leakage.
        float grad = clamp(musicGradient, 0.25, 3.0);
        float g = fract((nx * 1.35 + ny * 0.90) * grad
                      + colorPulse * 0.45 + 0.035 * h);
        return cavaGradient(g);
    }
    float grad = clamp(musicGradient, 0.25, 3.0);
    float g = fract((nx * 1.35 + ny * 0.90) * grad
                  + 0.08 * fastSin(audioTime * 1.6) + colorPulse * 0.22
                  + 0.035 * h + colorHigh * 0.12);
    return cavaGradient(g);
}
float musicDistance(vec2 cell) {
    float cx = (grid.x - 1.0) * 0.5;
    float cy = (grid.y - 1.0) * 0.5;
    float nx = cell.x / max(grid.x - 1.0, 1.0);
    float ny = cell.y / max(grid.y - 1.0, 1.0);
    if (audioOrigin < 0.5)
        return abs(cell.y - cy);
    if (audioOrigin < 1.5)
        return cell.y;
    if (audioOrigin < 2.5)
        return grid.y - 1.0 - cell.y;
    if (audioOrigin < 3.5)
        return cell.x;
    if (audioOrigin < 4.5)
        return grid.x - 1.0 - cell.x;
    if (audioOrigin < 5.5)
        return abs(nx - ny) * max(grid.x, grid.y);
    return length(vec2(cell.x - cx, cell.y - cy));
}
float musicAttenuation(vec2 cell) {
    float falloff = max(8.0, max(grid.x, grid.y) * 0.28);
    return fastExpNeg(musicDistance(cell) / falloff);
}
float musicStrength(vec2 cell) {
    float falloff = max(7.0, max(grid.x, grid.y) * 0.22);
    float atten = fastExpNeg(musicDistance(cell) / falloff);
    // x^1.25 = x * fourth-root(x), using the GPU's native sqrt path.
    atten = atten * sqrt(sqrt(atten));
    float h = fract(fastSin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
    if (musicColorMode > 6.5) {
        float voiceDrive = clamp(audioVoiceActive, 0.0, 1.0);
        float transDrive = clamp(audioTransient * musicColorSensitivity, 0.0, 1.0);
        float levelDrive = clamp(audioLevel * musicColorSensitivity, 0.0, 1.0);
        float breathe = 0.80 + 0.20 * fastSin(audioTime * 3.5 + h * 6.283185);
        float aura = (0.18 * levelDrive + 0.62 * voiceDrive) * breathe + 0.75 * transDrive;
        return atten * clamp(aura, 0.0, 1.35) * clamp(musicColorStrength, 0.2, 2.5);
    }
    if (musicColorMode > 5.5) {
        float pulseDrive = clamp(audioPulse * musicColorSensitivity, 0.0, 1.0);
        float pulseFlicker = 0.85 + 0.15 * fastSin(audioTime * 17.0 + h * 17.0);
        return atten * pulseDrive * pulseFlicker * clamp(musicColorStrength, 0.2, 2.5);
    }
    float colorLevel = clamp(audioLevel * musicColorSensitivity, 0.0, 1.0);
    float colorLow = clamp(audioLow * musicColorSensitivity, 0.0, 1.0);
    float colorPulse = clamp(audioPulse * musicColorSensitivity, 0.0, 1.0);
    float drive = clamp(0.045 + 0.52 * colorLevel + 0.58 * colorLow
                        + 0.72 * colorPulse, 0.0, 1.25);
    float flicker = 0.60 + 0.40 * fastSin(audioTime * (5.0 + 5.0 * colorLevel)
                                       + h * 6.283185);
    // A second, faster per-cell shimmer is beat-driven, not a global flash.
    flicker += 0.12 * colorPulse * fastSin(audioTime * 17.0 + h * 17.0);
    flicker = clamp(flicker, 0.15, 1.15);
    return atten * drive * flicker * clamp(musicColorStrength, 0.2, 2.5);
}
vec3 edgeFireColor(float heat) {
    vec3 c = mix(musicBlastFlameColor1.rgb, musicBlastFlameColor2.rgb,
                 clamp(heat, 0.0, 1.0));
    return mix(c, musicBlastFlameColor3.rgb, 0.25 * heat * heat);
}
vec3 graded(vec3 c) {
    if (contrast == 0.0 && brightness == 0.0 && saturation == 0.0 && gradeHue == 0.0)
        return clamp(c, 0.0, 1.0);
    c = (c - 0.5) * (1.0 + contrast * 0.01) + 0.5 + brightness * 0.01;
    float l = dot(c, vec3(0.299, 0.587, 0.114));
    c = mix(vec3(l), c, 1.0 + saturation * 0.01);
    if (gradeHue != 0.0)
        c = hueRotate(c);
    return clamp(c, 0.0, 1.0);
}
// vkpaint BlackAndWhite semantics: replace RGB with the normalized weighted
// luma, never blend part of the original chroma back in. The screenshot preset
// is fixed here; source alpha is not read or modified by this function.
vec3 blackAndWhite(vec3 c) {
    const vec3 weights = vec3(2.000, 0.300, 0.110);
    const float weightSum = 2.410;
    return vec3(clamp(dot(c, weights) / weightSum, 0.0, 1.0));
}
vec3 blackAndWhiteSource(vec3 c) {
    return blackAndWhiteEnabled > 0.5 && lineArt < 0.5 ? blackAndWhite(c) : c;
}
float glowLuma(vec2 cell, vec2 invGrid) {
    vec3 c = graded(blackAndWhiteSource(texture(videoTexture, (cell + 0.5) * invGrid).rgb));
    return dot(c, vec3(0.299, 0.587, 0.114));
}
// Smooth, roundish white background glow: continuous sub-cell Euclidean
// distance prevents cell-grid blocking and vanishes cleanly at r = 2.5 cells.
float radialBackgroundGlow(vec2 cellIndex, vec2 localCoord, vec2 invGrid, float centerLuma) {
    if (tileOccupancyEnabled > 0.5) {
        vec4 packed = texture(tileOccupancyTexture,
                              (floor(cellIndex / 4.0) + 0.5) / tileGrid);
        if (packed.g <= 0.001)
            return 0.0;
    }
    vec2 maxCell = grid - vec2(1.0);
    float glowSum = 0.0;
    float weightSum = 0.0;
    for (int dy = -2; dy <= 2; ++dy) {
        for (int dx = -2; dx <= 2; ++dx) {
            vec2 d = localCoord - vec2(0.5) - vec2(float(dx), float(dy));
            float d2 = dot(d, d);
            if (d2 >= 6.25)
                continue;
            float w = fastExpNeg(d2 * 0.72) * smoothstep(6.25, 3.2, d2);
            float sampleLuma = (dx == 0 && dy == 0)
                ? centerLuma
                : glowLuma(clamp(cellIndex + vec2(float(dx), float(dy)),
                                 vec2(0.0), maxCell), invGrid);
            glowSum += sampleLuma * w;
            weightSum += w;
        }
    }
    return weightSum > 0.0 ? clamp((glowSum / weightSum) * 0.48, 0.0, 0.48) : 0.0;
}
float lineArtGlowSource(vec2 cell, vec2 invGrid) {
    return step(0.001, texture(glyphIndexTexture, (cell + 0.5) * invGrid).r);
}
// Smooth, roundish background glow for Line Art: uses occupied line-art cells
// from glyphIndexTexture with the same continuous sub-cell circular falloff.
float radialLineArtGlow(vec2 cellIndex, vec2 localCoord, vec2 invGrid) {
    vec2 maxCell = grid - vec2(1.0);
    float glowSum = 0.0;
    float weightSum = 0.0;
    for (int dy = -2; dy <= 2; ++dy) {
        for (int dx = -2; dx <= 2; ++dx) {
            vec2 d = localCoord - vec2(0.5) - vec2(float(dx), float(dy));
            float d2 = dot(d, d);
            if (d2 >= 6.25)
                continue;
            float w = fastExpNeg(d2 * 0.72) * smoothstep(6.25, 3.2, d2);
            float occupied = lineArtGlowSource(
                clamp(cellIndex + vec2(float(dx), float(dy)),
                      vec2(0.0), maxCell), invGrid);
            glowSum += occupied * w;
            weightSum += w;
        }
    }
    return weightSum > 0.0 ? clamp((glowSum / weightSum) * 0.48, 0.0, 0.48) : 0.0;
}
float bayer4(vec2 p) {
    vec2 q = floor(mod(p, 4.0));
    float v = mod(q.x, 2.0) * 0.5;
    v += mod(q.y, 2.0) * 0.25;
    v += mod(floor(q.x * 0.5), 2.0) * 0.125;
    v += mod(floor(q.y * 0.5), 2.0) * 0.0625;
    return v;
}
float cellLuma(vec2 src) {
    if (src.x < 0.0 || src.y < 0.0 || src.x >= grid.x || src.y >= grid.y)
        return 0.0;
        vec3 col = graded(blackAndWhiteSource(texture(videoTexture, (src + 0.5) / grid).rgb));
    return dot(col, vec3(0.299, 0.587, 0.114));
}
float fireLuma(vec2 src) {
    if (src.x < 0.0 || src.y < 0.0 || src.x >= grid.x || src.y >= grid.y)
        return 0.0;
    return dot(texture(videoTexture, (src + 0.5) / grid).rgb,
               vec3(0.299, 0.587, 0.114));
}
float figureDistance(vec2 cellIndex) {
    float best = 4.0;
    for (int r = 1; r <= 3; ++r) {
        float fr = float(r);
        float m = 0.0;
        m = max(m, fireLuma(cellIndex + vec2(fr, 0.0)));
        m = max(m, fireLuma(cellIndex - vec2(fr, 0.0)));
        m = max(m, fireLuma(cellIndex + vec2(0.0, fr)));
        m = max(m, fireLuma(cellIndex - vec2(0.0, fr)));
        m = max(m, fireLuma(cellIndex + vec2(fr, fr)));
        m = max(m, fireLuma(cellIndex + vec2(fr, -fr)));
        m = max(m, fireLuma(cellIndex + vec2(-fr, fr)));
        m = max(m, fireLuma(cellIndex - vec2(fr, fr)));
        if (m > 0.08)
            return fr;
    }
    return best;
}
// Figure-edge fire: tongues extend from black cells near the bright figure
// contour into the black (or dark dress) interior; the gradient setting
// controls how far they reach. No beat; no loop at the caller.
float edgeFire(vec2 cellIndex, float centerLuma) {
    if (musicBlastEnabled < 0.5 || musicActive < 0.5)
        return 0.0;
    float drive = clamp(audioBlast, 0.0, 1.0);
    if (drive <= 0.0)
        return 0.0;
    float c = centerLuma >= 0.0 ? centerLuma : fireLuma(cellIndex);
    float black = 1.0 - smoothstep(0.02, 0.12, c);
    if (black <= 0.0)
        return 0.0;
    float best = figureDistance(cellIndex);
    if (best > 3.2)
        return 0.0;
    float gradient = clamp(musicBlastFlameGradient, 0.0, 1.0);
    float reach = mix(1.25, 3.6, gradient);
    float h = fract(fastSin(dot(cellIndex, vec2(12.9898, 78.233))) * 43758.5453);
    float lick = 0.5 + 0.5 * fastSin(cellIndex.x * 0.9 + cellIndex.y * 0.5
                                     + audioTime * 9.0 + h * 6.283185);
    float height = reach * (0.30 + 0.70 * lick);
    float body = fastExpNeg(best / max(0.25, height));
    float flicker = 0.72 + 0.28 * fastSin(audioTime * 17.0 + h * 6.283185
                                         + cellIndex.y * 0.2);
    return drive * black * body * (0.65 + 0.35 * lick) * flicker;
}
float atlasInkLocal(vec2 local, float luma, vec2 src) {
    float levels = max(atlasLevels, 2.0);
    float rank = texture(lutTexture, vec2((clamp(luma, 0.0, 1.0) * 255.0 + 0.5) / 256.0, 0.5)).r;
    if (dither > 0.001)
        rank += (bayer4(src) - 0.5) * dither / (levels - 1.0);
    rank = clamp(rank, 0.0, 1.0);
    float g = clamp(floor(rank * (levels - 1.0) + 0.5), 0.0, levels - 1.0);
    vec2 cellPx = vec2(atlasSize.x / levels, atlasSize.y);
    vec2 localPx = clamp(local, vec2(0.0), vec2(1.0)) * cellPx;
    localPx = clamp(localPx, vec2(0.5), cellPx - vec2(0.5));
    vec2 auv = (vec2(g * cellPx.x, 0.0) + localPx) / atlasSize;
    return texture(atlasTexture, auv).r;
}
// Style 1: the cell's glyph id is a byte in glyphIndexTexture, not a luma rank.
// glyphMode 0 does not use this. The id is the PNG byte, same as the LUT path.
float atlasInkIndexed(vec2 local, vec2 src) {
    float levels = max(atlasLevels, 2.0);
    float id = texture(glyphIndexTexture, (src + 0.5) / grid).r;
    float g = clamp(floor(id * 255.0 + 0.5), 0.0, levels - 1.0);
    vec2 cellPx = vec2(atlasSize.x / levels, atlasSize.y);
    vec2 localPx = clamp(local, vec2(0.0), vec2(1.0)) * cellPx;
    localPx = clamp(localPx, vec2(0.5), cellPx - vec2(0.5));
    vec2 auv = (vec2(g * cellPx.x, 0.0) + localPx) / atlasSize;
    return texture(atlasTexture, auv).r;
}
float randomHash(vec2 src) {
    vec3 p = fract(vec3(src.xyx) * 0.1031 + randomSeed);
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}
// Random video glyphs use the same ten equal-count coverage bands as Python.
// Static random images use glyphMode 1 so their ids exactly match glyphcells.js.
float atlasInkRandom(vec2 local, float luma, vec2 src) {
    float levels = max(atlasLevels, 2.0);
    float rank = texture(lutTexture, vec2((clamp(luma, 0.0, 1.0) * 255.0 + 0.5) / 256.0, 0.5)).r;
    rank = clamp(rank, 0.0, 1.0);
    float band = clamp(floor(rank * 9.0 + 0.5), 0.0, 9.0);
    float start = floor(band * levels / 10.0);
    float end = max(start + 1.0, floor((band + 1.0) * levels / 10.0));
    float g = min(end - 1.0, start + floor(randomHash(src) * (end - start)));
    vec2 cellPx = vec2(atlasSize.x / levels, atlasSize.y);
    vec2 localPx = clamp(local, vec2(0.0), vec2(1.0)) * cellPx;
    localPx = clamp(localPx, vec2(0.5), cellPx - vec2(0.5));
    vec2 auv = (vec2(g * cellPx.x, 0.0) + localPx) / atlasSize;
    return texture(atlasTexture, auv).r;
}
vec2 musicOffset(vec2 cell) {
    if (musicActive < 0.5)
        return vec2(0.0);
    float level = clamp(motionLevel, 0.0, 1.0);
    float low = clamp(motionLow, 0.0, 1.0);
    float pulse = clamp(motionPulse, 0.0, 1.0);
    if (level <= 0.005 && low <= 0.005 && pulse <= 0.01)
        return vec2(0.0);
    bool repel = musicMode > 0.5;
    float power = clamp(musicVibrationStrength, 0.2, 2.5);
    float intensity = (repel
        ? 0.035 + 0.22 * level + 0.30 * low + 0.65 * pulse
        : 0.06 + 0.26 * level + 0.34 * low + 0.38 * pulse) * power;
    if (intensity < 0.012)
        return vec2(0.0);
    float falloff = max(8.0, max(grid.x, grid.y) * (repel ? 0.24 : 0.28));
    if (musicMode > 0.5 && musicMode < 1.5)
        falloff *= musicRepelFalloff;
    float dist = musicDistance(cell);
    float attenuation = fastExpNeg(dist / falloff);
    if (attenuation < 0.015)
        return vec2(0.0);
    float h = mod(cell.x * 37.0 + cell.y * 91.0 + 17.0, 1000.0) / 1000.0;
    float phase = audioTime * (8.0 + 10.0 * level) + h * 6.283185;
    float amp = intensity * attenuation;
    if (!repel) {
        float vibratePhase = audioTime * (8.0 + 10.0 * level) * musicVibrateSpeed + h * 6.283185;
        return clamp(vec2(fastSin(vibratePhase), fastCos(vibratePhase * 0.83 + h * 9.1)) * amp,
                     vec2(-1.0), vec2(1.0)) * max(displaceScale, 0.001);
    }

    vec2 outDir = vec2(0.0);
    float cx = (grid.x - 1.0) * 0.5;
    float cy = (grid.y - 1.0) * 0.5;
    if (audioOrigin < 0.5) {
        outDir.y = cell.y >= cy ? 1.0 : -1.0;
    } else if (audioOrigin < 1.5) {
        outDir.y = 1.0;
    } else if (audioOrigin < 2.5) {
        outDir.y = -1.0;
    } else if (audioOrigin < 3.5) {
        outDir.x = 1.0;
    } else if (audioOrigin < 4.5) {
        outDir.x = -1.0;
    } else if (audioOrigin < 5.5) {
        float diff = cell.x / max(grid.x - 1.0, 1.0)
                   - cell.y / max(grid.y - 1.0, 1.0);
        outDir.x = (abs(diff) < 0.0001 || diff > 0.0) ? 0.70710678 : -0.70710678;
        outDir.y = -outDir.x;
    } else {
        vec2 radial = cell - vec2(cx, cy);
        float len2 = dot(radial, radial);
        outDir = len2 < 0.000001 ? vec2(0.70710678) : radial * inversesqrt(len2);
    }
    if (musicMode > 1.5 && musicMode < 2.5) {
        // Ripple: distance/time rings traveling along the outward normal.
        float ring = audioTime * (10.0 + 8.0 * level) * musicRippleSpeed
                   - dist * 0.90 * musicRippleSpacing + h * 0.12;
        return clamp(outDir * amp * fastSin(ring), vec2(-1.0), vec2(1.0))
               * max(displaceScale, 0.001);
    }
    if (musicMode > 2.5 && musicMode < 3.5) {
        // Swirl: tangent-led orbit, with a small breathing radial component.
        vec2 tangent = vec2(-outDir.y, outDir.x);
        float swirlPhase = phase * musicSwirlSpeed;
        vec2 orbit = tangent * (0.85 + 0.15 * fastSin(swirlPhase * 0.7))
                   + outDir * (0.18 * musicSwirlRadial * fastSin(swirlPhase * 0.5));
        return clamp(orbit * amp, vec2(-1.0), vec2(1.0))
               * max(displaceScale, 0.001);
    }
    if (musicMode > 3.5 && musicMode < 4.5) {
        // Shake: deterministic fast jitter with a strong beat envelope.
        float shakePhase = audioTime * (24.0 + 18.0 * level) * musicShakeSpeed
                         + h * 6.283185;
        vec2 jitter = vec2(fastSin(shakePhase * 1.7 + h * 9.0),
                           fastCos(shakePhase * 1.3 + h * 5.0));
        return clamp(jitter * amp * (0.35 + 0.65 * pulse * musicShakeBeat),
                     vec2(-1.0), vec2(1.0)) * max(displaceScale, 0.001);
    }
    if (musicMode > 4.5 && musicMode < 5.5) {
        // Wave: a traveling phase along the tangent, distinct from Vibrate.
        vec2 tangent = vec2(-outDir.y, outDir.x);
        float travel = audioTime * (9.0 + 8.0 * level) * musicWaveSpeed
                     - dist * 0.55 * musicWaveSpacing + h * 0.15;
        return clamp(tangent * amp * fastSin(travel), vec2(-1.0), vec2(1.0))
               * max(displaceScale, 0.001);
    }
    if (musicMode > 6.5) {
        // Spectrum Bloom: band- and beat-driven radial petals & expanding crest.
        // Low expands the radial bloom, Mid rotates/shapes petals tangentially,
        // High+Brightness add tip shimmer, and Pulse+Transient fire an outward ring.
        vec2 tangent = vec2(-outDir.y, outDir.x);
        vec2 radial = cell - vec2(cx, cy);
        float rlen2 = dot(radial, radial);
        vec2 rdir = rlen2 < 0.000001
            ? vec2(1.0, 0.0)
            : (audioOrigin >= 5.5 ? outDir : radial * inversesqrt(rlen2));
        float c2 = rdir.x * rdir.x - rdir.y * rdir.y;
        float s2 = 2.0 * rdir.x * rdir.y;
        float c6 = c2 * (4.0 * c2 * c2 - 3.0);
        float s6 = s2 * (3.0 - 4.0 * s2 * s2);
        float mid = clamp(audioMid, 0.0, 1.0);
        float high = clamp(audioHigh, 0.0, 1.0);
        float bright = clamp(audioBrightness, 0.0, 1.0);
        float burst = clamp(max(pulse, audioTransient), 0.0, 1.0);
        float spin = audioTime * (1.2 + 2.4 * mid);
        float cs = fastCos(spin);
        float ss = fastSin(spin);
        float cos6 = c6 * cs - s6 * ss;
        float sin6 = s6 * cs + c6 * ss;
        float lobe = 0.5 + 0.5 * cos6;
        float maxSpan = max(12.0, max(grid.x, grid.y) * 0.55);
        float ringPos = fract(audioTime * 1.15) * maxSpan;
        float crest = fastExpNeg(abs(dist - ringPos) * 0.45) * burst;
        float radialPush = (0.35 + 0.65 * low) * (0.45 + 0.55 * lobe) + 0.85 * crest;
        float petalSpin = (0.25 + 0.65 * mid) * sin6;
        float tipSpark = (0.12 * high + 0.10 * bright) * lobe * fastSin(phase * 1.9 + h * 6.283185);
        vec2 bloomOffset = (outDir * (radialPush + tipSpark) + tangent * petalSpin) * amp;
        return clamp(bloomOffset, vec2(-1.0), vec2(1.0)) * max(displaceScale, 0.001);
    }
    if (musicMode > 5.5 && musicMode < 6.5) {
        // Mosaic: one of eight directions per coarse block. Origin distance
        // controls only amplitude, so no separator line is introduced.
        vec2 block = floor(cell / max(musicMosaicSize, 2.0));
        float blockHash = mod(block.x * 37.0 + block.y * 91.0 + 17.0, 1000.0) / 1000.0;
        const vec2 mosaicDirs[8] = vec2[8](
            vec2(1.0, 0.0), vec2(0.70710678, 0.70710678),
            vec2(0.0, 1.0), vec2(-0.70710678, 0.70710678),
            vec2(-1.0, 0.0), vec2(-0.70710678, -0.70710678),
            vec2(0.0, -1.0), vec2(0.70710678, -0.70710678)
        );
        int dirIdx = clamp(int(floor(blockHash * 8.0)), 0, 7);
        vec2 direction = mosaicDirs[dirIdx];
        float pulseShape = 0.85 + 0.15 * fastSin(phase);
        return clamp(direction * amp * pulseShape, vec2(-1.0), vec2(1.0))
               * max(displaceScale, 0.001);
    }
    float sway = 0.06 * musicRepelSway * fastSin(phase * 0.35 + h * 6.283185);
    vec2 offset = vec2(outDir.x - outDir.y * sway, outDir.y + outDir.x * sway) * amp;
    return clamp(offset, vec2(-1.0), vec2(1.0)) * max(displaceScale, 0.001);
}
vec2 pointerOffset(vec2 src) {
    if (canvasDisplacementActive < 0.5)
        return vec2(0.0);
    vec4 dtex = texture(displaceTexture, (src + 0.5) / grid);
    if (dtex.b < 0.1)
        return vec2(0.0);
    return (dtex.rg - 0.5) * (2.0 * max(displaceScale, 0.001));
}
vec2 cellOffset(vec2 src, vec2 pointer) {
    // Active Fluid owns its field, including currently stationary cells. Hole
    // sampling remains separate and unchanged. Normal nonzero pointer offsets
    // replace music exactly as the old Canvas overpaint did. Avoid the music
    // math entirely when the pointer/Fluid field already wins.
    if (holeMode > 0.5 && canvasDisplacementActive > 0.5)
        return pointer;
    if (dot(pointer, pointer) > 0.01)
        return pointer;
    return musicOffset(src);
}
bool tileCanReach(vec2 home) {
    if (tileOccupancyEnabled < 0.5)
        return true;
    // A moved black source can become neon even without occupied source ink.
    if (effectHue >= 0.0 && canvasDisplacementActive > 0.5)
        return true;
    // R is current-tile occupancy; G is conservatively dilated by one tile.
    // Radii 1..3 are all smaller than a four-cell tile, so one tap covers them.
    vec4 packed = texture(tileOccupancyTexture,
                          (floor(home / 4.0) + 0.5) / tileGrid);
    return (searchRadius < 0.5 ? packed.r : packed.g) > 0.001;
}
float cellHole(vec2 src) {
    float b = texture(displaceTexture, (src + 0.5) / grid).b;
    // Neutral displacement is #808080; old active effects use blue 255.
    if (b >= 0.5)
        return 0.0;
    return clamp((0.5 - b) * 2.0, 0.0, 1.0);
}
void main() {
    vec2 invGrid = 1.0 / grid;
    float scaleSafe = max(displaceScale, 0.001);
    vec2 cellIndex = floor(qt_TexCoord0 * grid);
    vec2 cell = (cellIndex + 0.5) * invGrid;
    vec2 localCoord = qt_TexCoord0 * grid - cellIndex;
    vec4 video = vec4(0.0);
    vec3 gradedVideo = vec3(0.0);
    if (lineArt < 0.5) {
        video = texture(videoTexture, cell);
        gradedVideo = graded(blackAndWhiteSource(video.rgb));
    }
    float luma = dot(gradedVideo, vec3(0.299, 0.587, 0.114));
    float coverage = 0.0;
    if (atlasMode < 0.5) {
        vec4 mask = texture(maskTexture, qt_TexCoord0);
        coverage = max(mask.r, max(mask.g, mask.b));
    }
    vec3 inkColor = gradedVideo;
    vec3 halo = vec3(0.0);
    bool occupancyActive = occupancyEnabled > 0.5 && lineArt < 0.5 && brightness <= 0.0;
    bool idleBlack = lineArt < 0.5 && searchRadius < 0.5
        && (occupancyActive
            ? texture(occupancyTexture, cell).r <= 0.001
            : luma <= 0.0001);
    if (atlasMode > 0.5 && !idleBlack && tileCanReach(cellIndex)) {
        vec2 pix = qt_TexCoord0 * grid;
        vec2 home = floor(pix);
        float best = 0.0;
        vec3 bestColor = gradedVideo;
        vec3 neon = effectHue >= 0.0 ? neonHue(effectHue) : vec3(0.0);
        float glow = 0.0;
        // Idle uses only the home cell. Active pointer effects keep ±3;
        // Fluid retains its existing ±2 hole search.
        int radius = int(searchRadius + 0.5);
        if (canvasDisplacementActive < 0.5 && radius > 0) {
            if (musicActive < 0.5) {
                radius = 0;
            } else {
                float mLevel = clamp(motionLevel, 0.0, 1.0);
                float mLow = clamp(motionLow, 0.0, 1.0);
                float mPulse = clamp(motionPulse, 0.0, 1.0);
                bool repel = musicMode > 0.5;
                float power = clamp(musicVibrationStrength, 0.2, 2.5);
                float intensity = (repel
                    ? 0.035 + 0.22 * mLevel + 0.30 * mLow + 0.65 * mPulse
                    : 0.06 + 0.26 * mLevel + 0.34 * mLow + 0.38 * mPulse) * power;
                if ((mLevel <= 0.005 && mLow <= 0.005 && mPulse <= 0.01) || intensity < 0.012) {
                    radius = 0;
                } else {
                    float falloff = max(8.0, max(grid.x, grid.y) * (repel ? 0.24 : 0.28));
                    if (musicMode > 0.5 && musicMode < 1.5)
                        falloff *= musicRepelFalloff;
                    float homeDist = musicDistance(home);
                    float maxDelta = audioOrigin < 4.5
                        ? float(radius)
                        : (audioOrigin < 5.5
                            ? float(radius) * max(grid.x, grid.y)
                              * (1.0 / max(grid.x - 1.0, 1.0) + 1.0 / max(grid.y - 1.0, 1.0))
                            : 1.41421356 * float(radius));
                    float maxAtten = fastExpNeg(max(0.0, homeDist - maxDelta) / falloff);
                    if (maxAtten < 0.015) {
                        radius = 0;
                    } else {
                        float modeGain = musicMode > 6.5 ? 3.0
                            : (musicMode > 2.5 && musicMode < 3.5 ? max(1.1, 1.0 + 0.18 * abs(musicSwirlRadial))
                            : (musicMode > 0.5 && musicMode < 1.5 ? max(1.02, 1.0 + 0.06 * abs(musicRepelSway))
                            : 1.0));
                        float maxReach = min(1.0, intensity * maxAtten * modeGain) * scaleSafe;
                        radius = maxReach <= 0.0 ? 0 : min(radius, int(ceil(maxReach + 0.0001)));
                    }
                }
            }
        }
        for (int j = -radius; j <= radius; ++j) {
            for (int i = -radius; i <= radius; ++i) {
                if (holeMode > 0.5 && (i < -2 || i > 2 || j < -2 || j > 2))
                    continue;
                vec2 src = home + vec2(float(i), float(j));
                if (src.x < 0.0 || src.y < 0.0 || src.x >= grid.x || src.y >= grid.y)
                    continue;
                vec2 srcUv = (src + 0.5) * invGrid;
                float hole = 0.0;
                vec2 pointer = vec2(0.0);
                if (canvasDisplacementActive > 0.5) {
                    vec4 dtex = texture(displaceTexture, srcUv);
                    if (holeMode > 0.5) {
                        hole = dtex.b >= 0.5 ? 0.0 : clamp((0.5 - dtex.b) * 2.0, 0.0, 1.0);
                        if (hole > 0.985)
                            continue;
                        pointer = (dtex.rg - 0.5) * (2.0 * scaleSafe);
                    } else {
                        pointer = dtex.b < 0.1 ? vec2(0.0) : (dtex.rg - 0.5) * (2.0 * scaleSafe);
                    }
                }
                // Check pointer/music offset and local cell bounds before
                // sampling videoTexture or running graded(). Moved cells still
                // accumulate halo glow across the search radius, and never hit
                // the black+no-pointer cull because dot(pointer, pointer) > 0.01.
                bool moved = holeMode < 0.5 && effectHue >= 0.0
                             && canvasDisplacementActive > 0.5
                             && dot(pointer, pointer) > 0.01;
                if (moved)
                    glow += fastExpNeg(0.45 * float(i * i + j * j));
                vec2 off = cellOffset(src, pointer);
                vec2 local = pix - src - off;
                if (local.x < 0.0 || local.y < 0.0 || local.x >= 1.0 || local.y >= 1.0)
                    continue;
                // Static images can know source occupancy without sampling
                // color. Reuse already-sampled home video/gradedVideo for (0,0).
                bool isHome = (i == 0 && j == 0);
                vec4 sourceColor = lineArt < 0.5
                    ? (isHome ? video : texture(videoTexture, srcUv))
                    : vec4(0.0);
                bool black = occupancyActive && sourceColor.a <= 0.001;
                vec3 col = vec3(0.0);
                if (!black && lineArt < 0.5) {
                    if (isHome)
                        col = gradedVideo;
                    else
                        col = graded(blackAndWhiteSource(sourceColor.rgb));
                    black = lineArt < 0.5
                            && dot(col, vec3(0.299, 0.587, 0.114)) <= 0.0001;
                }
                if (black && dot(pointer, pointer) <= 0.01)
                    continue;
                // Only glyphs the pointer actually moves turn neon. A resting
                // cell has a zero offset, so the glow clears itself.
                if (moved) {
                    float movedLuma = dot(col, vec3(0.299, 0.587, 0.114));
                    float clampedLuma = clamp(movedLuma, 0.0, 1.0);
                    float core = clampedLuma * clampedLuma;
                    col = neon * (0.55 + 0.45 * movedLuma) + vec3(0.55) * core;
                }
                float inkLuma = dot(col, vec3(0.299, 0.587, 0.114));
                if (i == 0 && j == 0 && edgeBoost > 0.001
                        && (glyphMode < 0.5 || glyphMode > 1.5)) {
                    float e = abs(cellLuma(src + vec2(1.0, 0.0)) - cellLuma(src + vec2(-1.0, 0.0)));
                    e += abs(cellLuma(src + vec2(0.0, 1.0)) - cellLuma(src + vec2(0.0, -1.0)));
                    inkLuma = clamp(inkLuma + min(e * edgeBoost, 0.35), 0.0, 1.0);
                }
                // Ramp mode must not sample the index texture.
                float ink;
                if (glyphMode > 1.5)
                    ink = atlasInkRandom(local, inkLuma, src);
                else if (glyphMode > 0.5)
                    ink = atlasInkIndexed(local, src);
                else
                    ink = atlasInkLocal(local, inkLuma, src);
                ink *= 1.0 - hole;
                if (ink > best) {
                    best = ink;
                    bestColor = col;
                }
            }
        }
        coverage = best;
        inkColor = bestColor;
        if (effectHue >= 0.0)
            halo = neon * min(glow, 2.0) * 0.30;
    }
    vec3 ascii = clamp(inkColor * coverage + halo, 0.0, 1.0);
    bool pulseOnly = musicColorMode > 5.5 && musicColorMode < 6.5;
    bool colorActive = musicActive > 0.5 && musicColorMode > 0.5
        && (pulseOnly ? audioPulse > 0.01
            : (audioLevel > 0.01 || audioPulse > 0.01
                || audioVoiceActive > 0.5 || audioTransient > 0.01
                || (musicColorMode > 2.5
                    && (audioLow > 0.01 || audioMid > 0.01 || audioHigh > 0.01))));
    if (lineArt > 0.5) {
        float edge = step(0.5, coverage);
        vec3 edgeColor = lineEdge.rgb;
        if (colorActive && edge > 0.5) {
            float strength = musicStrength(cellIndex);
            edgeColor = clamp(edgeColor + musicColorAt(cellIndex) * strength, 0.0, 1.0);
        }
        vec3 bgColor = lineBackground.rgb;
        if (colorGlowEnabled > 0.5 && atlasMode > 0.5) {
            float bgGlow = radialLineArtGlow(cellIndex, localCoord, invGrid);
            float bgLuma = dot(bgColor, vec3(0.299, 0.587, 0.114));
            vec3 glowTarget = bgLuma < 0.5 ? vec3(1.0) : lineEdge.rgb;
            float glowAmount = bgLuma < 0.5 ? bgGlow : bgGlow * 0.55;
            bgColor = mix(bgColor, glowTarget, glowAmount);
        }
        vec3 lineResult = mix(bgColor, edgeColor, edge);
        if (musicBlastEnabled > 0.5 && musicActive > 0.5) {
            float fire = edgeFire(cellIndex, -1.0);
            if (fire > 0.004) {
                float fireGlyph = atlasInkRandom(
                    localCoord, clamp(0.12 + fire * 0.90, 0.0, 1.0), cellIndex);
                vec3 flame = edgeFireColor(fire);
                lineResult = clamp(lineResult + flame * fire
                                   * 1.80 * fireGlyph, 0.0, 1.0);
            }
        }
        fragColor = vec4(lineResult, 1.0) * qt_Opacity;
        return;
    }
    // Whole-image tint: only the glyph ink takes the hue, the black stays black.
    if (tintHue >= 0.0) {
        float tintLuma = dot(ascii, vec3(0.299, 0.587, 0.114));
        // Only ink takes the hue; empty cells keep their black.
        float ink = step(0.004, tintLuma);
        // Full shader ink is already multiplied by coverage and is therefore
        // darker than the partial PNG. A stronger mix gives the same visible
        // cyan strength at the same ImageTint hue; empty black stays black.
        ascii = mix(ascii, neonHue(tintHue) * (0.55 + 0.45 * tintLuma), 0.73 * ink);
        ascii = clamp(ascii, 0.0, 1.0);
    }
    if (colorActive) {
        float asciiLuma = dot(ascii, vec3(0.299, 0.587, 0.114));
        if (asciiLuma >= 0.004) {
            vec3 mc = musicColorAt(cellIndex);
            // Music colors and flames are effects, not image content. Keep them
            // colored while the source image/ASCII remains weighted monochrome.
            float inkMask = step(0.004, asciiLuma);
            float strength = musicStrength(cellIndex);
            // Additive colour: keep the existing photo/ink colour and add the
            // music light on top. Black background cells stay black. After the
            // old magenta test was removed this needs enough presence to stay
            // visible against a tinted base without replacing that base colour.
            ascii = clamp(ascii + mc * strength * (1.00 + 0.45 * asciiLuma) * inkMask,
                          0.0, 1.0);
        }
    }
    // Smooth, roundish white glow behind the glyphs. Porter-Duff over
    // (premultiplied glyph + bg * (1 - coverage)) keeps glyphs always crisp.
    if (colorGlowEnabled > 0.5 && lineArt < 0.5 && atlasMode > 0.5) {
        float bgGlow = radialBackgroundGlow(cellIndex, localCoord, invGrid, luma);
        ascii = clamp(ascii + vec3(bgGlow) * (1.0 - coverage), 0.0, 1.0);
    }
    if (musicBlastEnabled > 0.5 && musicActive > 0.5) {
        // Glyph flames burn on black cells near the figure contour; the glyph
        // mask supplies the flame detail instead of filled pixel blocks.
        float fire = edgeFire(cellIndex, dot(video.rgb, vec3(0.299, 0.587, 0.114)));
        if (fire > 0.004) {
            float fireGlyph = atlasInkRandom(
                localCoord, clamp(0.12 + fire * 0.90, 0.0, 1.0), cellIndex);
            vec3 flame = edgeFireColor(fire);
            ascii = clamp(ascii + flame * fire * 1.80
                          * fireGlyph, 0.0, 1.0);
        }
    }
    vec3 real = vec3(0.0);
    float m = 1.0;
    if (mosaicEnabled > 0.5) {
        real = blackAndWhiteSource(texture(videoTexture, qt_TexCoord0).rgb);
        m = texture(mosaicTexture, qt_TexCoord0).r;
    }
    fragColor = vec4(mix(real, ascii, m), 1.0) * qt_Opacity;
}
