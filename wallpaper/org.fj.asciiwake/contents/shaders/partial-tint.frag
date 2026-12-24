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
    float ambientGate;
    float ambientTime;
    vec4 ambient1;
    vec4 ambient2;
    vec4 ambient3;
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

float ambientHash(float n) { return fract(sin(n * 12.9898) * 43758.5453); }
vec3 ambientSlot(vec3 color, vec4 slot, vec2 uv) {
    int effect = int(slot.x + 0.5);
    float amount = slot.y * ambientGate;
    if (effect == 0 || amount <= 0.0001) return color;
    float time = ambientTime * slot.z;
    if (effect == 1) { float b = sin(time * 1.7); color *= 1.0 + amount * 0.45 * b; color += vec3(0.10) * amount * (0.5 + 0.5 * b); }
    else if (effect == 2) { float w = sin((uv.x * 1.3 + uv.y * 0.7 + time * 0.18) * 6.2831853); color *= 1.0 + amount * 0.70 * w; color += vec3(0.14, 0.12, 0.10) * amount * (0.5 + 0.5 * w); }
    else if (effect == 3) { float scan = 0.5 + 0.5 * sin(uv.y * 900.0); float flicker = 0.5 + 0.5 * sin(time * 19.0); color *= 1.0 - amount * (0.30 * scan + 0.10 * flicker); color += vec3(0.10, 0.12, 0.10) * amount * (0.5 + 0.5 * scan) * (0.55 + 0.45 * flicker); }
    else if (effect == 4 || effect == 5) {
        for (int i = 0; i < 32; ++i) {
            float id = float(i + 1);
            if (ambientHash(id * 7.13) > slot.w) continue;
            vec2 p = vec2(ambientHash(id * 3.17), ambientHash(id * 9.31));
            p.y = fract(p.y + time * (effect == 4 ? 0.025 : 0.055));
            p.x += 0.025 * sin(time * 0.7 + id);
            vec2 d = (uv - p) * vec2(1.0, 1.4);
            float glow = exp(-dot(d, d) * (effect == 4 ? 9000.0 : 5000.0));
            float pulse = effect == 5 ? 0.55 + 0.45 * sin(time * 2.0 + id) : 0.90;
            color += vec3(0.65, 0.72, 0.62) * glow * amount * pulse * 0.85;
        }
    } else if (effect == 6) {
        float beam = exp(-pow((uv.x + uv.y * 0.35 - fract(time * 0.06) * 1.6) * 5.0, 2.0));
        color += vec3(0.65, 0.50, 0.28) * beam * amount * 0.85;
    } else if (effect == 7) {
        vec2 p = (uv - 0.5) * vec2(1.15, 1.0);
        float edge = smoothstep(0.22, 0.72, dot(p, p)); color *= 1.0 - edge * amount * 0.80; color += vec3(0.06, 0.06, 0.08) * amount * edge;
    }
    return color;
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
    if (ambientGate > 0.0001) {
        rgb = ambientSlot(rgb, ambient1, qt_TexCoord0);
        rgb = ambientSlot(rgb, ambient2, qt_TexCoord0);
        rgb = ambientSlot(rgb, ambient3, qt_TexCoord0);
    }
    fragColor = vec4(clamp(rgb, 0.0, 1.0), src.a) * qt_Opacity;
}
