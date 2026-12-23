#pragma once
#include "Frame.h"

// Mirrors `Grade` in Game/Session/Picture.swift.
struct Grade {
    float exposure, contrast, saturation, warmth, split, grain, fade, light;
};

// Works on the developed picture, 0 to 1, the way a print is toned.
inline float3 tone(float3 c, constant Grade &g, float2 pixel, float frame) {
    c *= 1. + g.warmth * float3(.10, .012, -.13);
    float l = luminance(c);
    c = max(l + (c - l) * g.saturation, 0.);
    c = (c - .42) * g.contrast + .42;
    float3 cool = float3(-.022, -.004, .040), rose = float3(.050, -.006, .012);
    c += g.split * (cool * (1. - smoothstep(0., .45, l)) + rose * smoothstep(.35, .85, l));
    c = c * (1. - g.fade) + g.fade * float3(1.05, .98, .9);
    // Grain is coarser than a pixel and strongest in the middle tones.
    float2 q = pixel * .62 + fmod(frame, 61.) * 17.3;
    c += (valueNoise(q) + valueNoise(q * 1.9) - 1.) * g.grain * .11 * (.25 + saturate(4. * l * (1. - l)));
    return saturate(c) * g.light;
}
