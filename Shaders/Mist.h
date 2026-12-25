#pragma once
#include "Light.h"

constexpr sampler wrapped(filter::linear, address::repeat);

// Mist lying on the lake: a thin veil over all of it, and in the veil sheets a few metres thick that tear, let
// one through and here and there stand up in the first warmth. It drifts slower than the wind, and the boat
// parts it.
// `stride` is the way from one look to the next. Looks far apart miss the sheets or hit them by chance, which
// shows as a weave, so to them it is all one even veil.
inline float mistAt(float3 p, constant Frame &f, texture3d<float> noise, float stride) {
    float2 drift = f.wind.xy * f.eye.w * max(.25, f.wind.z * .35);
    float2 q = p.xz - drift;
    float height = max(0., p.y);
    float bank = noise.sample(wrapped, float3(q / 1400., .4), level(0)).r;
    float roll = noise.sample(wrapped, float3(q / 190., p.y / 120. + f.eye.w * .004), level(0)).r;
    float top = mix(1.5, 26., saturate(bank * 1.5 - .2)) * (.35 + 1.1 * roll);
    float veil = exp(-height / max(top * .42, .4)) * saturate((bank * 1.4 + roll * .7 - .55) * 1.6);
    float even = veil * .6 + .5 * saturate(roll * 1.6 + bank - .6) * exp(-height / 2.);
    float clear = smoothstep(170., 50., stride);
    if (clear <= 0.)
        return even;
    // The noise comes back every 46 m. Turned and bent by the wider ones, it no longer lines up into a lattice.
    float2 bent = float2x2(.8, .6, -.6, .8) * q / 46. + float2(roll, bank) * float2(2.3, 5.1);
    float4 wisp = noise.sample(wrapped, float3(bent, p.y / 30. + f.eye.w * .012), level(0));
    float lifted = smoothstep(.55, .8, wisp.r) * smoothstep(.40, .62, roll);
    float sheet = mix(.8, 5., saturate(roll * 2. - .5)) * (.5 + wisp.g) + 11. * lifted;
    float torn = saturate((roll * .9 + wisp.b * .8 + bank * .5 - .98) * 3.2);
    float parted = mix(.2, 1., smoothstep(1.2, 5.5, length(p.xz - f.wake.xy)));
    float sheets = (veil * mix(.35, .85, wisp.b) + 1.9 * torn * smoothstep(sheet, sheet * .2, height)) * parted;
    return mix(even, sheets, clear);
}

// One look at the sharpest square of shadow that holds a place.
inline float thinShadow(float3 offset, constant Frame &f, depth2d_array<float> map) {
    constexpr sampler compare(filter::linear, compare_func::greater_equal, address::clamp_to_edge);
    for (int i = 1; i < 4; ++i) {
        float3 q = offset - f.cascade[i].xyz;
        float3 p = float3(dot(q, f.squareRight[i].xyz), dot(q, f.squareUp[i].xyz), dot(q, f.squareSun[i].xyz)) /
                   f.cascade[i].w;
        if (all(abs(p.xy) < .98))
            return map.sample_compare(compare, p.xy * float2(.5, -.5) + .5, uint(i),
                                      max(0., p.z * f.sunRight.w + .5));
    }
    return 1.;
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
        sum += mistAt(from + way * (-log(left) / rise), f, noise, 1e4) / left;
    }
    float pass = exp(-sum / 5. * whole / rise * amount * .022), light = 1. - pass;
    return float4(mistGlow(way, light * farShadow(from + way * min(end, 40.), ridges).x, light, f, sh), pass);
}
