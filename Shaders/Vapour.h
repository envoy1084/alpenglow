#pragma once
#include "Sky.h"

// Cumulus lies between these heights above the sea, in kilometres. Cirrus is a thin sheet far above.
constant float cloudBase = 2.45, cloudTop = 4.6, cirrusHeight = 9.2;
constant float cloudLoss = 62.; // extinction of dense cumulus, per kilometre

// Water in the air at p: kilometres from the origin across, altitude separately.
inline float vapour(float3 p, float altitude, bool detail, constant Frame &f, texture3d<float> noise) {
    constexpr sampler wrap(filter::linear, address::repeat);
    float rise = (altitude - cloudBase) / (cloudTop - cloudBase);
    if (rise <= 0. || rise >= 1.)
        return 0.;
    p.xz -= f.wind.xy * f.wind.w * .001;
    float broad = noise.sample(wrap, float3(p.x, 2.3, p.z) / 26., level(0)).r;
    float cover = saturate((broad - (.84 - f.air.y)) * 2.6);
    if (cover <= 0.)
        return 0.;
    // Fair weather cumulus: a flat base and crowns that climb where the air rises fastest.
    float top = mix(.12, 1., cover * cover);
    float profile = smoothstep(0., .05, rise) * (1. - smoothstep(top * .35, top, rise));
    float4 n = noise.sample(wrap, p / 4.6, level(0));
    float lumps = noise.sample(wrap, p.zyx / 1.7 + .3, level(0)).g;
    float body = (n.r * .34 + n.g * .46 + lumps * .36) * profile - (1. - cover * .80);
    if (body <= 0.)
        return 0.;
    if (!detail)
        return saturate(body * 3.2);
    float fine =
        noise.sample(wrap, p / .83, level(0)).b * .62 + noise.sample(wrap, p.zxy / .23, level(0)).b * .38;
    // Wisps below, cauliflower above.
    float bite = mix(fine, 1. - fine, saturate(rise * 9.));
    return saturate((body - bite * .20) * 5.) * (.5 + .9 * rise);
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
