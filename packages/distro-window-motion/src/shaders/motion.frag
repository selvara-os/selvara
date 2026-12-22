// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

// The same blur as motion_core.frag, for GLSL 1.10 (older OpenGL).

uniform sampler2D sampler;
uniform vec4 modulation;
uniform vec2 texelSize;
uniform float radius;

varying vec2 texcoord0;

#include "colormanagement.glsl"

vec4 blurred(vec2 uv)
{
    if (radius < 0.5) {
        return texture2D(sampler, uv);
    }
    float lod = max(log2(radius) - 1.5, 0.0);
    vec2 near = texelSize * radius * 0.5;
    vec2 far = texelSize * radius * 0.65;
    vec4 sum = texture2D(sampler, uv, lod) * 0.2;
    sum += texture2D(sampler, uv + vec2(near.x, 0.0), lod) * 0.12;
    sum += texture2D(sampler, uv - vec2(near.x, 0.0), lod) * 0.12;
    sum += texture2D(sampler, uv + vec2(0.0, near.y), lod) * 0.12;
    sum += texture2D(sampler, uv - vec2(0.0, near.y), lod) * 0.12;
    sum += texture2D(sampler, uv + far, lod) * 0.08;
    sum += texture2D(sampler, uv - far, lod) * 0.08;
    sum += texture2D(sampler, uv + vec2(far.x, -far.y), lod) * 0.08;
    sum += texture2D(sampler, uv - vec2(far.x, -far.y), lod) * 0.08;
    return sum;
}

void main(void)
{
    vec4 result = blurred(texcoord0);
    result = sourceEncodingToNitsInDestinationColorspace(result);
    result *= modulation;
    result = nitsToDestinationEncoding(result);
    gl_FragColor = result;
}
