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
};
layout(binding = 1) uniform sampler2D maskTexture;
layout(binding = 2) uniform sampler2D videoTexture;
layout(binding = 3) uniform sampler2D mosaicTexture;
layout(binding = 4) uniform sampler2D atlasTexture;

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
float atlasInk(vec2 uv, float luma) {
    float levels = max(atlasLevels, 2.0);
    float d = pow(clamp(luma, 0.0, 1.0), 0.45);
    float g = clamp(floor(d * (levels - 1.0) + 0.5), 0.0, levels - 1.0);
    vec2 cellPx = vec2(atlasSize.x / levels, atlasSize.y);
    vec2 local = fract(uv * grid) * cellPx;
    local = clamp(local, vec2(0.5), cellPx - vec2(0.5));
    vec2 auv = (vec2(g * cellPx.x, 0.0) + local) / atlasSize;
    vec2 texel = 1.0 / max(atlasSize, vec2(1.0));
    float ink = 0.0;
    for (int y = -1; y <= 1; ++y)
        for (int x = -1; x <= 1; ++x)
            ink = max(ink, texture(atlasTexture, auv + vec2(float(x), float(y)) * texel).r);
    return ink;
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
        coverage = mix(0.22, 1.0, atlasInk(qt_TexCoord0, luma));
        inkColor = graded(texture(videoTexture, qt_TexCoord0).rgb);
    }
    vec3 ascii = inkColor * coverage;
    if (effectHue >= 0.0)
        ascii = hueRotate(vec3(0.85, 0.25, 0.15), effectHue) * (0.12 + 0.88 * luma) * coverage;
    vec3 real = texture(videoTexture, qt_TexCoord0).rgb;
    float m = mosaicEnabled > 0.5 ? texture(mosaicTexture, qt_TexCoord0).r : 1.0;
    fragColor = vec4(mix(real, ascii, m), 1.0) * qt_Opacity;
}
