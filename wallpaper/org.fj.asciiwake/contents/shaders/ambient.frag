#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float ambientGate;
    float ambientTime;
    vec4 ambient1; // effect, amount, speed, density
    vec4 ambient2;
    vec4 ambient3;
};
layout(binding = 1) uniform sampler2D sourceTexture;

float hash(float n) { return fract(sin(n * 12.9898) * 43758.5453); }

vec3 ambientSlot(vec3 color, vec4 slot, vec2 uv) {
    int effect = int(slot.x + 0.5);
    float amount = slot.y * ambientGate;
    if (effect == 0 || amount <= 0.0001)
        return color;
    float speed = slot.z;
    float density = slot.w;
    float time = ambientTime * speed;
    if (effect == 1) {
        // Breathing: a slow, low-amplitude exposure envelope.
        color *= 1.0 + amount * 0.22 * sin(time * 1.7);
    } else if (effect == 2) {
        // Drift: broad, slowly travelling illumination, not a texture readback.
        float wave = sin((uv.x * 1.3 + uv.y * 0.7 + time * 0.18) * 6.2831853);
        color *= 1.0 + amount * 0.32 * wave;
    } else if (effect == 3) {
        float scan = 0.5 + 0.5 * sin(uv.y * 900.0);
        float flicker = 0.5 + 0.5 * sin(time * 19.0);
        color *= 1.0 - amount * (0.10 * scan + 0.035 * flicker);
    } else if (effect == 4 || effect == 5) {
        // Fixed small candidate set; no allocations or full-frame readback.
        for (int i = 0; i < 8; ++i) {
            float id = float(i + 1);
            if (hash(id * 7.13) > density)
                continue;
            vec2 p = vec2(hash(id * 3.17), hash(id * 9.31));
            p.y = fract(p.y + time * (effect == 4 ? 0.025 : 0.055));
            p.x += 0.025 * sin(time * 0.7 + id);
            vec2 d = (uv - p) * vec2(1.0, 1.4);
            float glow = exp(-dot(d, d) * (effect == 4 ? 9000.0 : 5000.0));
            float pulse = effect == 5 ? 0.55 + 0.45 * sin(time * 2.0 + id) : 0.65;
            color += vec3(0.65, 0.72, 0.62) * glow * amount * pulse * 0.22;
        }
    } else if (effect == 6) {
        float beam = exp(-pow((uv.x + uv.y * 0.35 - fract(time * 0.06) * 1.6) * 5.0, 2.0));
        color += vec3(0.12, 0.10, 0.065) * beam * amount * 0.35;
    } else if (effect == 7) {
        vec2 p = (uv - 0.5) * vec2(1.15, 1.0);
        float edge = smoothstep(0.22, 0.72, dot(p, p));
        color *= 1.0 - edge * amount * 0.65;
    }
    return color;
}

void main() {
    vec4 source = texture(sourceTexture, qt_TexCoord0);
    vec3 color = source.rgb;
    if (ambientGate > 0.0001) {
        color = ambientSlot(color, ambient1, qt_TexCoord0);
        color = ambientSlot(color, ambient2, qt_TexCoord0);
        color = ambientSlot(color, ambient3, qt_TexCoord0);
    }
    fragColor = vec4(clamp(color, 0.0, 1.0), source.a) * qt_Opacity;
}
