#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 grid;
};
layout(binding = 1) uniform sampler2D maskTexture;
layout(binding = 2) uniform sampler2D videoTexture;
layout(binding = 3) uniform sampler2D fieldTexture;

void main() {
    vec2 cell = (floor(qt_TexCoord0 * grid) + 0.5) / grid;
    vec2 field = texture(fieldTexture, cell).rg;
    vec2 offset = (field * 2.0 - 1.0);
    vec4 mask = texture(maskTexture, qt_TexCoord0 - offset);
    vec4 video = texture(videoTexture, cell);
    float coverage = max(mask.r, max(mask.g, mask.b));
    fragColor = vec4(video.rgb * coverage, 1.0) * qt_Opacity;
}
