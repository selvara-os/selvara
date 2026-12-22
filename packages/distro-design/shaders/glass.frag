// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The surface of Selvara Glass in one pass, over whatever is blurred
// behind it: the neutral fill; a rim of light all around, strongest where
// the edge faces up; a soft glow just inside the edge, the thickness of
// the glass; a sheen that fades down from the top; a slight shade at the
// bottom; an even veil of light, so the glass reads over a dark backdrop;
// and a fine still grain. The shape is a rounded rectangle, drawn
// with its own soft edge.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float radius;
    vec4 fill;
    vec4 light;
    float rimTop;
    float rimSide;
    float rimBottom;
    float glow;
    float sheen;
    float shade;
    float veil;
    float grain;
};

layout(binding = 1) uniform sampler2D noise;

float roundedBox(vec2 p, vec2 half_size, float r)
{
    vec2 q = abs(p) - half_size + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main()
{
    vec2 p = qt_TexCoord0 * size - size * 0.5;
    float r = min(radius, min(size.x, size.y) * 0.5);
    float d = roundedBox(p, size * 0.5, r);
    float edge = max(fwidth(d), 0.0001);
    float inside = clamp(0.5 - d / edge, 0.0, 1.0);

    // Which way the edge faces: up, down or sideways. From the shape
    // itself, not from screen derivatives, whose sign depends on the way
    // up of the surface being drawn to.
    vec2 q = abs(p) - size * 0.5 + r;
    vec2 n = max(q.x, q.y) > 0.0 ? normalize(max(q, 0.0) + vec2(0.00001)) : (q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
    n *= vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
    float up = clamp(-n.y, 0.0, 1.0);
    float down = clamp(n.y, 0.0, 1.0);
    float facing = rimTop * up * up + rimBottom * down * down + rimSide * n.x * n.x;

    // The rim: one logical pixel just inside the edge.
    float rim = clamp(0.5 - (abs(d + 0.5) - 0.5) / edge, 0.0, 1.0) * facing;
    // The thickness of the glass: light that falls off within a few pixels.
    float inner = glow * exp(d / 3.5) * (0.3 + 0.7 * up + 0.25 * down);
    // The sheen from the top.
    float fromTop = (p.y + size.y * 0.5) / max(1.0, min(size.y * 0.5, 56.0));
    float gloss = sheen * pow(clamp(1.0 - fromTop, 0.0, 1.0), 2.0);
    // The shade at the bottom.
    float fromBottom = (size.y * 0.5 - p.y) / max(1.0, min(size.y * 0.35, 28.0));
    float dark = shade * pow(clamp(1.0 - fromBottom, 0.0, 1.0), 2.0);

    float lit = clamp(veil + rim + inner + gloss, 0.0, 1.0);

    // Fill, then the shade over it, then the light over both.
    vec3 colour = fill.rgb;
    float alpha = fill.a;
    colour = colour * (1.0 - dark);
    alpha = alpha + (1.0 - alpha) * dark;
    colour = mix(colour, light.rgb, lit * light.a);
    alpha = alpha + (1.0 - alpha) * lit * light.a;

    // The grain: a nearest-filtered sample from the same screen-aligned tile.
    float speck = texture(noise, gl_FragCoord.xy / 128.0).r - 0.5;
    colour += speck * grain;

    fragColor = vec4(clamp(colour, 0.0, 1.0) * alpha, alpha) * inside * qt_Opacity;
}
