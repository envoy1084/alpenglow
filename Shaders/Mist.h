#pragma once
#include "Light.h"

constexpr sampler wrapped(filter::linear, address::repeat);

// Mist lying on the lake: thick at the water, torn at the top, drifting slower than the wind.
inline float mistAt(float3 p, constant Frame &f, texture3d<float> noise) {
    float2 drift = f.wind.xy * f.eye.w * max(.25, f.wind.z * .35);
    float2 q = p.xz - drift;
    float bank = noise.sample(wrapped, float3(q / 1400., .4), level(0)).r;
    float roll = noise.sample(wrapped, float3(q / 190., p.y / 120. + f.eye.w * .004), level(0)).r;
    float wisp = noise.sample(wrapped, float3(q / 46., p.y / 30. + f.eye.w * .012), level(0)).b;
    float top = mix(1.5, 26., saturate(bank * 1.5 - .2)) * (.35 + 1.1 * roll);
    float body = exp(-max(0., p.y) / max(top * .42, .4));
    return body * saturate((bank * 1.4 + roll * .7 - .55) * 1.6) * mix(.55, 1.25, wisp);
}

inline float3 mistGlow(float3 way, float sunny, float light, constant Frame &f, device const float4 *sh) {
    const float g = .72, g2 = g * g;
    float phase =
        .7 * (1. - g2) / (4. * pi * powr(1. + g2 - 2. * g * dot(way, f.sun.xyz), 1.5)) + .3 / (4. * pi);
    // Light from the sunlit slopes and the rest of the mist greys the blue of the open sky.
    float3 open = skylight(float3(0., 1., 0.), sh);
    open = mix(open, float3(dot(open, float3(.30, .59, .11))), .5);
    return f.sunlight.rgb * sunny * phase * 1.5 + open / pi * light * .8;
}

// Mist on a short way through the bank, for what the water mirrors. Light in rgb, share that gets through in
// alpha.
inline float4 mistAlong(float3 from, float3 way, float reach, float amount, float start, constant Frame &f,
                        device const float4 *sh, texture3d<float> noise, texture2d<float> ridges) {
    // Mist thins with height, so the places to look at stand close together above the water. Even steps along
    // the ray met thick and thin air by chance, and the dither showed as a weave.
    const float thins = 11.;
    float rise = max(way.y, .004) / thins, end = min(reach, 60. / max(way.y, .01));
    float whole = 1. - exp(-end * rise), sum = 0.;
    for (int i = 0; i < 5; ++i) {
        float left = 1. - whole * (float(i) + start) / 5.;
        sum += mistAt(from + way * (-log(left) / rise), f, noise) / left;
    }
    float pass = exp(-sum / 5. * whole / rise * amount * .022), light = 1. - pass;
    return float4(mistGlow(way, light * farShadow(from + way * min(end, 40.), ridges).x, light, f, sh), pass);
}
