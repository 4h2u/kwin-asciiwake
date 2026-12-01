#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
};
layout(binding = 1) uniform sampler2D overlayTexture;
layout(binding = 2) uniform sampler2D videoTexture;

void main() {
    vec4 o = texture(overlayTexture, qt_TexCoord0);
    vec4 v = texture(videoTexture, qt_TexCoord0);
    float glyph = max(o.r, max(o.g, o.b));
    // active cells must stay visible even when the video frame is dark
    vec3 tint = mix(v.rgb, vec3(1.0), 0.35);
    fragColor = vec4(tint * glyph, o.a) * qt_Opacity;
}
