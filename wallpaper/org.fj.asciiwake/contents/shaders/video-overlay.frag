#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float contrast;
    float gradeHue;
    float saturation;
    float effectHue;
};
layout(binding = 1) uniform sampler2D overlayTexture;
layout(binding = 2) uniform sampler2D videoTexture;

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
    if (gradeHue != 0.0) c = hueRotate(c, gradeHue);
    return clamp(c, 0.0, 1.0);
}
void main() {
    vec4 o = texture(overlayTexture, qt_TexCoord0);
    vec4 v = texture(videoTexture, qt_TexCoord0);
    float glyph = max(o.r, max(o.g, o.b));
    // Keep the actual per-cell video colour; only EffectHue may override it.
    vec3 tint = graded(v.rgb);
    if (effectHue >= 0.0) tint = hueRotate(vec3(1.0, 0.3, 0.15), effectHue);
    fragColor = vec4(tint * glyph, o.a) * qt_Opacity;
}
