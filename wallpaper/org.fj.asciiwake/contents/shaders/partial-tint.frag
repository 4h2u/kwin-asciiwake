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

vec3 partialSource(vec2 cell) {
    vec3 c = texture(partialTexture, (cell + 0.5) / max(grid, vec2(1.0))).rgb;
    return blackAndWhiteEnabled > 0.5 ? blackAndWhite(c) : c;
}

vec3 glowScreen(vec3 base, vec3 blurred) {
    vec3 source = clamp(blurred, 0.0, 1.0); // fixed vkpaint intensity = 1
    return clamp(vec3(1.0) - (vec3(1.0) - base) * (vec3(1.0) - source), 0.0, 1.0);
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
    if (colorGlowEnabled > 0.5) {
        vec2 cellIndex = floor(qt_TexCoord0 * grid);
        vec3 blur = partialSource(cellIndex) * 0.25;
        for (int k = 0; k < 4; ++k) {
            vec2 dir = k == 0 ? vec2(1.0, 0.0) : k == 1 ? vec2(-1.0, 0.0)
                     : k == 2 ? vec2(0.0, 1.0) : vec2(0.0, -1.0);
            blur += partialSource(clamp(cellIndex + dir, vec2(0.0), grid - vec2(1.0))) * 0.125;
        }
        for (int k = 0; k < 4; ++k) {
            vec2 dir = k == 0 ? vec2(1.0, 1.0) : k == 1 ? vec2(-1.0, 1.0)
                     : k == 2 ? vec2(1.0, -1.0) : vec2(-1.0, -1.0);
            blur += partialSource(clamp(cellIndex + dir, vec2(0.0), grid - vec2(1.0))) * 0.0625;
        }
        rgb = glowScreen(rgb, blur);
    }
    if (tintHue >= 0.0) {
        float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
        float ink = step(0.004, luma);
        rgb = mix(rgb, neonHue(tintHue) * (0.55 + 0.45 * luma), 0.55 * ink);
    }
    fragColor = vec4(clamp(rgb, 0.0, 1.0), src.a) * qt_Opacity;
}
