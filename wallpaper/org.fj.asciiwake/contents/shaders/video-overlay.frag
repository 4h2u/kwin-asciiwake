#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float contrast;
    float gradeHue;
    float gradeHueCos;
    float gradeHueSin;
    float saturation;
    float brightness;
    float effectHue;
    float blackAndWhiteEnabled;
};
layout(binding = 1) uniform sampler2D overlayTexture;
layout(binding = 2) uniform sampler2D videoTexture;

vec3 hueRotate(vec3 c, float deg) {
    float a = radians(deg);
    vec3 k = vec3(0.57735026919);
    return c * cos(a) + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - cos(a));
}
vec3 gradeHueRotate(vec3 c) {
    vec3 k = vec3(0.57735026919);
    return c * gradeHueCos + cross(k, c) * gradeHueSin
           + k * dot(k, c) * (1.0 - gradeHueCos);
}
vec3 blackAndWhite(vec3 c) {
    const vec3 weights = vec3(2.000, 0.300, 0.110);
    const float weightSum = 2.410;
    return vec3(clamp(dot(c, weights) / weightSum, 0.0, 1.0));
}
vec3 graded(vec3 c) {
    c = (c - 0.5) * (1.0 + contrast / 100.0) + 0.5 + brightness / 100.0;
    float l = dot(c, vec3(0.299, 0.587, 0.114));
    c = mix(vec3(l), c, 1.0 + saturation / 100.0);
    if (gradeHue != 0.0) c = gradeHueRotate(c);
    return clamp(c, 0.0, 1.0);
}
void main() {
    vec4 o = texture(overlayTexture, qt_TexCoord0);
    float glyph = max(o.r, max(o.g, o.b));
    if (glyph <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }
    vec4 v = texture(videoTexture, qt_TexCoord0);
    vec3 source = blackAndWhiteEnabled > 0.5 ? blackAndWhite(v.rgb) : v.rgb;
    vec3 tint = mix(graded(source), vec3(1.0), 0.35);
    if (effectHue >= 0.0) tint = hueRotate(vec3(1.0, 0.3, 0.15), effectHue);
    fragColor = vec4(tint * glyph, glyph) * qt_Opacity;
}
