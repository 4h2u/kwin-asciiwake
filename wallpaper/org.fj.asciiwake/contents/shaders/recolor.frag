#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 grid;
    float contrast;
    float gradeHue;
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
    float audioTime;
    float audioOrigin;
    float musicColorMode;
    float musicGradient;
    float musicPower;
    vec4 musicColor1;
    vec4 musicColor2;
    vec4 musicColor3;
    vec4 musicColor4;
    float displacementActive;
};
layout(binding = 1) uniform sampler2D maskTexture;
layout(binding = 2) uniform sampler2D videoTexture;
layout(binding = 3) uniform sampler2D mosaicTexture;
layout(binding = 4) uniform sampler2D atlasTexture;
layout(binding = 5) uniform sampler2D displaceTexture;
layout(binding = 6) uniform sampler2D lutTexture;
layout(binding = 7) uniform sampler2D glyphIndexTexture;

vec3 hueRotate(vec3 c, float deg) {
    float a = radians(deg);
    vec3 k = vec3(0.57735026919);
    return c * cos(a) + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - cos(a));
}
// Fully saturated hue: the neon palette for moved glyphs.
vec3 neonHue(float deg) {
    float h = mod(deg, 360.0) / 60.0;
    return clamp(abs(mod(h + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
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
vec3 musicColorAt(vec2 cell) {
    vec2 uv = clamp(cell / max(grid - vec2(1.0), vec2(1.0)), 0.0, 1.0);
    float nx = uv.x;
    float ny = uv.y;
    float h = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
    if (musicColorMode > 1.5) {
        float grad = clamp(musicGradient, 0.25, 3.0);
        float hue = 190.0 + (160.0 * nx + 70.0 * ny) * grad
                  + audioTime * 100.0 + audioPulse * 80.0
                  + 18.0 * sin(audioTime * 5.0 + h * 6.283);
        return neonHue(mod(hue, 360.0));
    }
    float grad = clamp(musicGradient, 0.25, 3.0);
    float g = fract((nx * 1.35 + ny * 0.90) * grad
                  + 0.08 * sin(audioTime * 1.6) + audioPulse * 0.22
                  + 0.035 * h + audioHigh * 0.12);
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
    return exp(-musicDistance(cell) / falloff);
}
float musicStrength(vec2 cell) {
    float falloff = max(7.0, max(grid.x, grid.y) * 0.22);
    float atten = exp(-musicDistance(cell) / falloff);
    atten = pow(atten, 1.25);
    float drive = clamp(0.045 + 0.50 * audioLevel + 0.38 * audioLow
                        + 0.65 * audioPulse, 0.0, 1.10);
    float h = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
    float flicker = 0.60 + 0.40 * sin(audioTime * (5.0 + 5.0 * audioLevel)
                                       + h * 6.283185);
    // A second, faster per-cell shimmer is beat-driven, not a global flash.
    flicker += 0.12 * audioPulse * sin(audioTime * 17.0 + h * 17.0);
    flicker = clamp(flicker, 0.15, 1.15);
    return atten * drive * flicker * clamp(musicPower, 0.2, 2.5);
}
vec3 graded(vec3 c) {
    c = (c - 0.5) * (1.0 + contrast / 100.0) + 0.5 + brightness / 100.0;
    float l = dot(c, vec3(0.299, 0.587, 0.114));
    c = mix(vec3(l), c, 1.0 + saturation / 100.0);
    if (gradeHue != 0.0)
        c = hueRotate(c, gradeHue);
    return clamp(c, 0.0, 1.0);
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
    vec3 col = graded(texture(videoTexture, (src + 0.5) / grid).rgb);
    return dot(col, vec3(0.299, 0.587, 0.114));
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
vec2 cellOffset(vec2 src) {
    if (displacementActive < 0.5)
        return vec2(0.0);
    vec4 dtex = texture(displaceTexture, (src + 0.5) / grid);
    if (dtex.b < 0.1)
        return vec2(0.0);
    return (dtex.rg - 0.5) * (2.0 * max(displaceScale, 0.001));
}
float cellHole(vec2 src) {
    float b = texture(displaceTexture, (src + 0.5) / grid).b;
    // Neutral displacement is #808080; old active effects use blue 255.
    if (b >= 0.5)
        return 0.0;
    return clamp((0.5 - b) * 2.0, 0.0, 1.0);
}
void main() {
    vec2 cellIndex = floor(qt_TexCoord0 * grid);
    vec2 cell = (cellIndex + 0.5) / grid;
    vec4 mask = texture(maskTexture, qt_TexCoord0);
    vec4 video = texture(videoTexture, cell);
    vec3 gradedVideo = graded(video.rgb);
    float luma = dot(gradedVideo, vec3(0.299, 0.587, 0.114));
    float coverage = max(mask.r, max(mask.g, mask.b));
    vec3 inkColor = gradedVideo;
    vec3 halo = vec3(0.0);
    if (atlasMode > 0.5) {
        vec2 pix = qt_TexCoord0 * grid;
        vec2 home = floor(pix);
        float best = 0.0;
        vec3 bestColor = gradedVideo;
        vec3 neon = effectHue >= 0.0 ? neonHue(effectHue) : vec3(0.0);
        float glow = 0.0;
        // Idle uses only the home cell. Active pointer effects keep ±3;
        // Fluid retains its existing ±2 hole search.
        int radius = displacementActive < 0.5 ? 0 : (holeMode > 0.5 ? 2 : 3);
        for (int j = -radius; j <= radius; ++j) {
            for (int i = -radius; i <= radius; ++i) {
                if (holeMode > 0.5 && (i < -2 || i > 2 || j < -2 || j > 2))
                    continue;
                vec2 src = home + vec2(float(i), float(j));
                if (src.x < 0.0 || src.y < 0.0 || src.x >= grid.x || src.y >= grid.y)
                    continue;
                float hole = holeMode > 0.5 ? cellHole(src) : 0.0;
                if (hole > 0.985)
                    continue;
                vec2 off = cellOffset(src);
                bool moved = holeMode < 0.5 && effectHue >= 0.0 && dot(off, off) > 0.01;
                if (moved)
                    glow += exp(-0.45 * float(i * i + j * j));
                vec2 local = pix - src - off;
                if (local.x < 0.0 || local.y < 0.0 || local.x >= 1.0 || local.y >= 1.0)
                    continue;
                vec3 col = graded(texture(videoTexture, (src + 0.5) / grid).rgb);
                // Only glyphs the pointer actually moves turn neon. A resting
                // cell has a zero offset, so the glow clears itself.
                if (moved) {
                    float movedLuma = dot(col, vec3(0.299, 0.587, 0.114));
                    float core = pow(clamp(movedLuma, 0.0, 1.0), 2.0);
                    col = neon * (0.55 + 0.45 * movedLuma) + vec3(0.55) * core;
                }
                // Black source ink cannot contribute to ASCII or additive
                // music color. Keep line art and neon-moved black cells intact.
                if (lineArt < 0.5 && !moved
                        && dot(col, vec3(0.299, 0.587, 0.114)) <= 0.0001)
                    continue;
                float inkLuma = dot(col, vec3(0.299, 0.587, 0.114));
                if (i == 0 && j == 0 && edgeBoost > 0.001) {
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
        luma = dot(bestColor, vec3(0.299, 0.587, 0.114));
        if (effectHue >= 0.0)
            halo = neon * min(glow, 2.0) * 0.30;
    }
    vec3 ascii = clamp(inkColor * coverage + halo, 0.0, 1.0);
    if (lineArt > 0.5) {
        // Strict two-colour output: existing edge id + solid background only.
        float edge = step(0.5, coverage);
        vec3 edgeColor = lineEdge.rgb;
        if (musicColorMode > 0.5 && (audioLevel > 0.01 || audioPulse > 0.01)) {
            float strength = musicStrength(cellIndex);
            edgeColor = clamp(edgeColor + musicColorAt(cellIndex) * strength, 0.0, 1.0);
        }
        fragColor = vec4(mix(lineBackground.rgb, edgeColor, edge), 1.0) * qt_Opacity;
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
    if (musicColorMode > 0.5 && (audioLevel > 0.01 || audioPulse > 0.01)) {
        vec3 mc = musicColorAt(cellIndex);
        float asciiLuma = dot(ascii, vec3(0.299, 0.587, 0.114));
        float inkMask = step(0.004, asciiLuma);
        float strength = musicStrength(cellIndex);
        // Additive colour: keep the existing photo/ink colour and add the
        // music light on top. Black background cells stay black. After the
        // old magenta test was removed this needs enough presence to stay
        // visible against a tinted base without replacing that base colour.
        ascii = clamp(ascii + mc * strength * (1.00 + 0.45 * asciiLuma) * inkMask,
                      0.0, 1.0);
    }
    vec3 real = texture(videoTexture, qt_TexCoord0).rgb;
    float m = mosaicEnabled > 0.5 ? texture(mosaicTexture, qt_TexCoord0).r : 1.0;
    fragColor = vec4(mix(real, ascii, m), 1.0) * qt_Opacity;
}
