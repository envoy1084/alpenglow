#pragma once
#include "Mountains.h"

// Share of the sun that reaches a place in the air past mountains and clouds, in metres from the middle of the
// lake. `edge` is the least width of a shade's edge.
inline float beamShade(float3 at, float edge, constant Frame &f, texture2d<float> ridges,
                       texture2d<float> wide) {
    auto shadeAt = [&](float2 xz) {
        return mix(ridges.sample(smooth_, xz / farSpan + .5, level(0)),
                   wide.sample(smooth_, xz / mountainSpan + .5, level(0)), outsideBasin(xz));
    };
    float4 shade = shadeAt(at.xz);
    edge = max(shade.a, edge);
    // The shade of a cloud is known on the ground, so follow the beam down to it.
    float2 landing = at.xz - f.sun.xz / max(f.sun.y, .12) * max(0., at.y);
    return smoothstep(-edge, edge, at.y - shade.r) * shadeAt(landing).b;
}

// Light of the sun that air throws towards the eye, over the loss of the way there.
inline float3 beamLight(float3 clear, Medium m, float c) {
    return clear * (m.rayleigh * phaseRayleigh(c) + m.mie * phaseMie(c));
}
