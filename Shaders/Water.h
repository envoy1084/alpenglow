#pragma once
#include "Light.h"

constant float swellSpan = 64.;
constant float2 rippleSpan = float2(9.7, 2.3);
// What the lake does to light. Glacier flour scatters blue-green and swallows red.
constant float3 waterLoss = float3(.62, .205, .195);
constant float3 waterGlow = float3(.020, .092, .100);

// Gusts drift down the lake as darker patches with glassy lanes between them.
inline float gustiness(float2 p, constant Frame &f) {
    float2 q = p - f.wind.xy * f.eye.w * f.wind.z * .6;
    float2 along = float2(dot(q, f.wind.xy), dot(q, float2(-f.wind.y, f.wind.x)));
    float broad = brokenNoise(along * float2(.0042, .011) + 11.),
          fine = brokenNoise(along * float2(.024, .055));
    return smoothstep(.22, .68, broad * .72 + fine * .28);
}

inline float4 wakeAt(float2 p, constant Frame &f, texture2d<float> wake) {
    constexpr sampler wrap(filter::linear, mip_filter::linear, address::repeat);
    float2 rim = abs(p - f.wake.xy) / (f.wake.z * .5);
    float inside = 1. - smoothstep(.86, .97, max(rim.x, rim.y));
    return inside > 0. ? wake.sample(wrap, p / f.wake.z, level(0)) * inside : 0.;
}
