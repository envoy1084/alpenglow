#pragma once
#include "Sky.h"

// Cumulus lies between these heights above the sea, in kilometres. Cirrus is a thin sheet far above.
constant float cloudBase = 2.45, cloudTop = 4.6, cirrusHeight = 9.2;
constant float cloudLoss = 62.; // extinction of dense cumulus, per kilometre

// Water in the air at p: kilometres from the origin across, altitude separately. A cloud is a rounded
// profile, solid at heart and thin at the rim, that noise eats into from outside, as in Schneider's Nubis.
inline float vapour(float3 p, float altitude, bool detail, constant Frame &f, texture3d<float> noise) {
    constexpr sampler wrap(filter::linear, address::repeat);
    float rise = (altitude - cloudBase) / (cloudTop - cloudBase);
    if (rise <= 0. || rise >= 1.)
        return 0.;
    p.xz -= f.wind.xy * f.wind.w * .001;
    // Whole fields drift by; inside a field each cell of rising air carries its own cloud.
    float field = noise.sample(wrap, float3(p.x, 9.3, p.z) / 41., level(0)).r;
    float cell = noise.sample(wrap, float3(p.x, 3.1, p.z) / 13., level(0)).g;
    float cover = saturate((field * .62 + cell * .62 - (.72 - f.air.y * .51)) * 2.4);
    if (cover <= 0.)
        return 0.;
    // Sheets of stratocumulus between, towers where the air climbs fastest.
    float climb = noise.sample(wrap, float3(p.z, 6.7, p.x) / 29., level(0)).r;
    float top = mix(.16, .34 + .66 * climb, cover);
    float profile = smoothstep(0., .07, rise) * (1. - smoothstep(top * .25, top, rise)) * sqrt(cover);
    float4 n = noise.sample(wrap, p / 5.3, level(0));
    float lumps = noise.sample(wrap, p.zyx / 1.9 + .3, level(0)).g;
    float eaten = 1. - (n.r * .16 + n.g * .38 + lumps * .46);
    float body = (profile - eaten * .94) / (1. - eaten * .94);
    if (body <= 0.)
        return 0.;
    if (!detail)
        return saturate(body * 2.2);
    float fine =
        noise.sample(wrap, p / .83, level(0)).b * .62 + noise.sample(wrap, p.zxy / .23, level(0)).b * .38;
    // Wisps below, cauliflower above. The heart is too thick to show either.
    float bite = mix(fine, 1. - fine, saturate(rise * 9.)) * .52 * (1. - .7 * body);
    return saturate((body - bite) * 3.2) * (.5 + .7 * rise);
}

// Share of sunlight that passes the clouds on its way to a place, in metres and at `height` above the lake.
inline float cloudShade(float2 at, float height, constant Frame &f, texture3d<float> noise) {
    float3 p = float3(at.x * .001, height * .001 + lakeHeight, at.y * .001);
    float climb = max(f.sun.y, .06), depth = 0.;
    const int steps = 10;
    float reach = (cloudTop - cloudBase) / climb / float(steps);
    for (int i = 0; i < steps; ++i) {
        float t = (cloudBase - p.y) / climb + (float(i) + .5) * reach;
        if (t < 0.)
            continue;
        float3 q = p + f.sun.xyz * t;
        depth += vapour(q, q.y, false, f, noise) * reach;
    }
    // Light still leaks through the thickest cloud.
    return mix(.10, 1., exp(-depth * cloudLoss * .22));
}
