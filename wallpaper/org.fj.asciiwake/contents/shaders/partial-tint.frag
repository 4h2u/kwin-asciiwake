#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float tintHue;
    float blackAndWhiteEnabled;
};
layout(binding = 1) uniform sampler2D partialTexture;

vec3 blackAndWhite(vec3 c) {
    const vec3 weights = vec3(2.000, 0.300, 0.110);
    const float weightSum = 2.410;
    return vec3(clamp(dot(c, weights) / weightSum, 0.0, 1.0));
}

vec3 neonHue(float deg) {
    float h = mod(deg, 360.0) / 60.0;
    return clamp(abs(mod(h + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
}

void main() {
    vec4 src = texture(partialTexture, qt_TexCoord0);
    vec3 rgb = src.rgb;
    if (blackAndWhiteEnabled > 0.5)
        rgb = blackAndWhite(rgb);
    if (tintHue >= 0.0) {
        float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
        float ink = step(0.004, luma);
        rgb = mix(rgb, neonHue(tintHue) * (0.55 + 0.45 * luma), 0.55 * ink);
    }
    fragColor = vec4(clamp(rgb, 0.0, 1.0), src.a) * qt_Opacity;
}
