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
float snapChannel(float v) {
    v = clamp(v, 0.0, 1.0);
    v = (v - 0.5) * 1.25 + 0.5;
    if (v >= 0.9) {
        float u = (min(v, 1.0) - 0.9) / 0.1;
        v = 0.9 + pow(u, 0.55) * 0.1;
    } else if (v <= 0.12) {
        // Video shadows: lift instead of the static image's black crush.
        float u = max(0.0, v) / 0.12;
        v = pow(u, 0.78) * 0.17;
    }
    return clamp(v, 0.0, 1.0);
}
vec3 inkColor(vec3 c) {
    c = vec3(snapChannel(c.r), snapChannel(c.g), snapChannel(c.b));
    float l = dot(c, vec3(0.299, 0.587, 0.114));
    if (l < 0.82) {
        c = vec3(l) + (c - vec3(l)) * 1.85;
        float peak = max(c.r, max(c.g, c.b));
        if (peak > 1.0)
            c /= peak;
    }
    float l2 = dot(c, vec3(0.299, 0.587, 0.114));
    if (l2 > 0.72)
        c = mix(c, vec3(1.0), (l2 - 0.72) / 0.28 * 0.22);
    return clamp(c, 0.0, 1.0);
}
vec3 chromaColorize(vec3 c) {
    float l = dot(c, vec3(0.299, 0.587, 0.114));
    float chroma = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
    if (chroma < 0.14) {
        // Split-tone: teal shadows, neutral midtones, amber highlights.
        vec3 shadow = vec3(0.03, 0.42, 0.55);
        vec3 mid = vec3(0.50, 0.50, 0.50);
        vec3 high = vec3(1.00, 0.52, 0.16);
        vec3 col = l < 0.5
            ? mix(shadow, mid, smoothstep(0.0, 0.5, l))
            : mix(mid, high, smoothstep(0.5, 1.0, l));
        // no flat fill: only glyph coverage carries this colour
        c = mix(c, col, 0.62);
    }
    return c;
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
    vec2 mpx = 0.55 / grid;
    vec4 mask = texture(maskTexture, qt_TexCoord0);
    vec4 maskL = texture(maskTexture, qt_TexCoord0 - vec2(mpx.x, 0.0));
    vec4 maskR = texture(maskTexture, qt_TexCoord0 + vec2(mpx.x, 0.0));
    vec4 maskU = texture(maskTexture, qt_TexCoord0 - vec2(0.0, mpx.y));
    vec4 maskD = texture(maskTexture, qt_TexCoord0 + vec2(0.0, mpx.y));
    vec4 video = texture(videoTexture, cell);
    float glyphMask = max(max(mask.r, max(mask.g, mask.b)), max(max(maskL.r, maskL.g), max(maskR.r, maskR.g)));
    glyphMask = max(glyphMask, max(max(maskU.r, maskU.g), max(maskD.r, maskD.g)));
    float coverage = clamp(glyphMask * 1.28, 0.0, 1.0);
    vec3 vcol = video.rgb;
    // ASCII only: colour the glyph strokes, never the cell background.
    vec3 ascii = graded(vcol) * coverage;
    if (effectHue >= 0.0) {
        float luma = dot(graded(video.rgb), vec3(0.299, 0.587, 0.114));
        ascii = hueRotate(vec3(0.85, 0.25, 0.15), effectHue) * (0.12 + 0.88 * luma) * coverage;
    }
    vec3 real = texture(videoTexture, qt_TexCoord0).rgb;
    // full mode = pure ASCII; mosaic mode = white mask regions stay ASCII
    float m = mosaicEnabled > 0.5 ? texture(mosaicTexture, qt_TexCoord0).r : 1.0;
    fragColor = vec4(mix(real, ascii, m), 1.0) * qt_Opacity;
}
