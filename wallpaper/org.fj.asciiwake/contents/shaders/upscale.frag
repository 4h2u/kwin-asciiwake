#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 sourceSize;
};
layout(binding = 1) uniform sampler2D glyphTexture;

void main() {
    // Explicit nearest sampling: no linear blur from the half-resolution field.
    vec2 uv = (floor(qt_TexCoord0 * sourceSize) + vec2(0.5)) / sourceSize;
    fragColor = texture(glyphTexture, uv) * qt_Opacity;
}
