#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float tintHue;
    float blackAndWhiteEnabled;
    float colorGlowEnabled;
    vec2 grid;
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

float partialRadialGlow(vec2 uv) {
    vec2 cellStep = 1.0 / max(grid, vec2(1.0));
    float glowSum = 0.0;
    float weightSum = 0.0;
    for (int dy = -2; dy <= 2; ++dy) {
        for (int dx = -2; dx <= 2; ++dx) {
            vec2 d = vec2(float(dx), float(dy));
            float d2 = dot(d, d);
            if (d2 >= 6.25)
                continue;
            float w = exp2(-d2 * 0.72 * 1.4426950408889634) * smoothstep(6.25, 3.2, d2);
            vec2 sampleUv = clamp(uv + d * 0.65 * cellStep, vec2(0.0), vec2(1.0));
            vec3 sc = texture(partialTexture, sampleUv).rgb;
            if (blackAndWhiteEnabled > 0.5)
                sc = blackAndWhite(sc);
            glowSum += dot(sc, vec3(0.299, 0.587, 0.114)) * w;
            weightSum += w;
        }
    }
    return weightSum > 0.0 ? clamp((glowSum / weightSum) * 0.48, 0.0, 0.48) : 0.0;
}

void main() {
    vec4 src = texture(partialTexture, qt_TexCoord0);
    vec3 rgb = src.rgb;
    if (blackAndWhiteEnabled > 0.5)
        rgb = blackAndWhite(rgb);
    float fgMask = smoothstep(0.02, 0.18, dot(rgb, vec3(0.299, 0.587, 0.114)));
    if (tintHue >= 0.0) {
        float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
        float ink = step(0.004, luma);
        rgb = mix(rgb, neonHue(tintHue) * (0.55 + 0.45 * luma), 0.55 * ink);
    }
    if (colorGlowEnabled > 0.5 && src.a > 0.001) {
        float bgGlow = partialRadialGlow(qt_TexCoord0);
        rgb = clamp(rgb + vec3(bgGlow * src.a) * (1.0 - fgMask), 0.0, 1.0);
    }
    fragColor = vec4(clamp(rgb, 0.0, 1.0), src.a) * qt_Opacity;
}
