#pragma once
#include "Frame.h"

// In the lee of the bank leaves drift with the lightest wind. Their centres
// stay inside each moving cell so a whole leaf passes from one pixel to the next.
inline float3 flotsam(float3 water, float2 at, float3 light, float ground, float range, constant Frame &f) {
    float calm = smoothstep(3., .8, f.wind.z) * smoothstep(-1.35, -.38, ground) * smoothstep(13., 7., range);
    if (calm <= 0.)
        return water;
    float2 drift = at - f.night.zw * .021;
    float2 cell = drift * 2.6, key = floor(cell);
    float2 seed = hash2(key);
    float gather = valueNoise(drift * .71 + 63.);
    float seen = max(.0008, range * f.up.w);
    float3 c = water;
    if (seed.y < .32 * gather) {
        float2 centre = .18 + .64 * hash2(key + 23.);
        float angle = seed.x * 2. * pi + .21 * sin(f.eye.w * .59 + seed.x);
        float2 along = float2(cos(angle), sin(angle));
        float2 p = (fract(cell) - centre) / 2.6;
        float x = dot(p, along), y = dot(p, float2(-along.y, along.x));
        float t = x / (.026 + .017 * seed.x);
        float rib = abs(y + .0018 * t * t);
        float side = (.011 + .008 * seed.x) * (1. - t * t) * (1. - .28 * clamp(t, -1., 1.));
        float leaf = smoothstep(-seen, seen, side - rib);
        float stalk = smoothstep(.001 + seen, .001 - seen, rib) * smoothstep(1.48, 1.18, -t) * step(t, .9);
        float3 dry = mix(float3(.12, .045, .009), float3(.28, .15, .034), fract(seed.x * 5.));
        c = mix(c, dry * (1. + .55 * stalk) * light / pi, max(leaf, stalk * .75));
    }
    // Fine pollen collects into broken streaks. It fades before the grains become subpixel.
    if (gather > .55 && seen < .008) {
        float vein = valueNoise(drift * 5. + gather * 6.);
        float dust = smoothstep(.51, .79, vein) * smoothstep(.55, .81, gather) * smoothstep(.008, .002, seen);
        float grain = smoothstep(.67, .88, valueNoise(drift * 190.));
        c = mix(c, float3(.34, .24, .068) * light / pi, dust * (.034 + .24 * grain));
    }
    return mix(water, c, calm);
}
