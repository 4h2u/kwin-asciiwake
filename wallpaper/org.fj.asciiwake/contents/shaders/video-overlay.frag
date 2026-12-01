#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float hue;
};
layout(binding = 1) uniform sampler2D overlayTexture;
layout(binding = 2) uniform sampler2D videoTexture;

vec3 hueRotate(vec3 c, float degrees) {
    float a = radians(degrees);
    vec3 k = vec3(0.57735026919);
    return c * cos(a) + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - cos(a));
}

void main() {
    vec4 o = texture(overlayTexture, qt_TexCoord0);
    vec4 v = texture(videoTexture, qt_TexCoord0);
    float glyph = max(o.r, max(o.g, o.b));
    vec3 tint = mix(v.rgb, vec3(1.0), 0.35);
    if (hue >= 0.0)
        tint = hueRotate(tint, hue);
    fragColor = vec4(tint * glyph, o.a) * qt_Opacity;
}
