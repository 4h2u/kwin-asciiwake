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
    float mosaicEnabled;
    float effectHue;
    float atlasMode;
    float atlasLevels;
    vec2 atlasSize;
    float displaceScale;
};
layout(binding = 1) uniform sampler2D maskTexture;
layout(binding = 2) uniform sampler2D videoTexture;
layout(binding = 3) uniform sampler2D mosaicTexture;
layout(binding = 4) uniform sampler2D atlasTexture;
layout(binding = 5) uniform sampler2D displaceTexture;

vec3 hueRotate(vec3 c, float deg) {
    float a = radians(deg);
    vec3 k = vec3(0.57735026919);
    return c * cos(a) + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - cos(a));
}
vec3 graded(vec3 c) {
    c = (c - 0.5) * (1.0 + contrast / 100.0) + 0.5;
    float l = dot(c, vec3(0.299, 0.587, 0.114));
    c = mix(vec3(l), c, 1.0 + saturation / 100.0);
    if (gradeHue != 0.0)
        c = hueRotate(c, gradeHue);
    return clamp(c, 0.0, 1.0);
}
float atlasInkLocal(vec2 local, float luma) {
    float levels = max(atlasLevels, 2.0);
    float d = pow(clamp(luma, 0.0, 1.0), 0.45);
    float g = clamp(floor(d * (levels - 1.0) + 0.5), 0.0, levels - 1.0);
    vec2 cellPx = vec2(atlasSize.x / levels, atlasSize.y);
    vec2 localPx = clamp(local, vec2(0.0), vec2(1.0)) * cellPx;
    localPx = clamp(localPx, vec2(0.5), cellPx - vec2(0.5));
    vec2 auv = (vec2(g * cellPx.x, 0.0) + localPx) / atlasSize;
    vec2 texel = 1.0 / max(atlasSize, vec2(1.0));
    float x0 = (g * cellPx.x + 0.5) / atlasSize.x;
    float x1 = ((g + 1.0) * cellPx.x - 0.5) / atlasSize.x;
    float ink = 0.0;
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            vec2 s = auv + vec2(float(x), float(y)) * texel;
            s.x = clamp(s.x, x0, x1);
            s.y = clamp(s.y, 0.5 * texel.y, 1.0 - 0.5 * texel.y);
            ink = max(ink, texture(atlasTexture, s).r);
        }
    }
    return ink;
}
vec2 cellOffset(vec2 src) {
    vec4 dtex = texture(displaceTexture, (src + 0.5) / grid);
    if (dtex.b < 0.1)
        return vec2(0.0);
    return (dtex.rg - 0.5) * (2.0 * max(displaceScale, 0.001));
}
void main() {
    vec2 cell = (floor(qt_TexCoord0 * grid) + 0.5) / grid;
    vec4 mask = texture(maskTexture, qt_TexCoord0);
    vec4 video = texture(videoTexture, cell);
    vec3 gradedVideo = graded(video.rgb);
    float luma = dot(gradedVideo, vec3(0.299, 0.587, 0.114));
    float coverage = max(mask.r, max(mask.g, mask.b));
    vec3 inkColor = gradedVideo;
    if (atlasMode > 0.5) {
        vec2 pix = qt_TexCoord0 * grid;
        vec2 home = floor(pix);
        float best = 0.0;
        vec3 bestColor = gradedVideo;
        for (int j = -3; j <= 3; ++j) {
            for (int i = -3; i <= 3; ++i) {
                vec2 src = home + vec2(float(i), float(j));
                if (src.x < 0.0 || src.y < 0.0 || src.x >= grid.x || src.y >= grid.y)
                    continue;
                vec2 local = pix - src - cellOffset(src);
                if (local.x < 0.0 || local.y < 0.0 || local.x >= 1.0 || local.y >= 1.0)
                    continue;
                vec3 col = graded(texture(videoTexture, (src + 0.5) / grid).rgb);
                float ink = atlasInkLocal(local, dot(col, vec3(0.299, 0.587, 0.114)));
                if (ink > best) {
                    best = ink;
                    bestColor = col;
                }
            }
        }
        coverage = best;
        inkColor = bestColor;
        luma = dot(bestColor, vec3(0.299, 0.587, 0.114));
    }
    vec3 ascii = inkColor * coverage;
    if (effectHue >= 0.0)
        ascii = hueRotate(vec3(0.85, 0.25, 0.15), effectHue) * (0.12 + 0.88 * luma) * coverage;
    vec3 real = texture(videoTexture, qt_TexCoord0).rgb;
    float m = mosaicEnabled > 0.5 ? texture(mosaicTexture, qt_TexCoord0).r : 1.0;
    fragColor = vec4(mix(real, ascii, m), 1.0) * qt_Opacity;
}
