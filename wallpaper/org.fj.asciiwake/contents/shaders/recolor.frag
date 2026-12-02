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
};
layout(binding = 1) uniform sampler2D maskTexture;
layout(binding = 2) uniform sampler2D videoTexture;
layout(binding = 3) uniform sampler2D mosaicTexture;

vec3 hueRotate(vec3 c, float deg) {
    float a = radians(deg);
    vec3 k = vec3(0.57735026919);
    return c * cos(a) + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - cos(a));
}
vec3 inkColor(vec3 c) {
    c = clamp(c, 0.0, 1.0);
    c = pow(c, vec3(0.88));
    c = (c - 0.5) * 1.25 + 0.5;
    float l = dot(c, vec3(0.299, 0.587, 0.114));
    if (l < 0.82) {
        c = vec3(l) + (c - vec3(l)) * 1.90;
    }
    return clamp(c, 0.0, 1.0);
}
vec3 graded(vec3 c) {
    c = (c - 0.5) * (1.0 + contrast / 100.0) + 0.5;
    float l = dot(c, vec3(0.299, 0.587, 0.114));
    c = mix(vec3(l), c, 1.0 + saturation / 100.0);
    if (gradeHue != 0.0)
        c = hueRotate(c, gradeHue);
    return inkColor(c);
}
void main() {
    vec2 cell = (floor(qt_TexCoord0 * grid) + 0.5) / grid;
    vec4 mask = texture(maskTexture, qt_TexCoord0);
    vec4 video = texture(videoTexture, cell);
    float coverage = max(mask.r, max(mask.g, mask.b));
    vec3 ascii = graded(video.rgb) * coverage;
    if (effectHue >= 0.0) {
        float luma = dot(graded(video.rgb), vec3(0.299, 0.587, 0.114));
        ascii = hueRotate(vec3(0.85, 0.25, 0.15), effectHue) * (0.12 + 0.88 * luma) * coverage;
    }
    vec3 real = texture(videoTexture, qt_TexCoord0).rgb;
    // full mode = pure ASCII; mosaic mode = white mask regions stay ASCII
    float m = mosaicEnabled > 0.5 ? texture(mosaicTexture, qt_TexCoord0).r : 1.0;
    fragColor = vec4(mix(real, ascii, m), 1.0) * qt_Opacity;
}
