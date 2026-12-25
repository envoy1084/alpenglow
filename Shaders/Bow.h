#pragma once
#include "Frame.h"

// Sunlight that round drops send back towards the eye, over the sunlight on them, for a look along `d`. The bow
// stands 42 degrees from the point opposite the sun, a fainter one with its colours turned round outside of it,
// and the inside is brighter than the band between them.
inline float3 rainbow(float3 d, constant Frame &f) {
    float away = acos(clamp(-dot(d, f.day.xyz), -1., 1.)) * 180. / pi;
    if (away > 56. || f.night.x > .5)
        return 0.;
    float3 first = (away - float3(42.1, 41.4, 40.6)) / .72, second = (away - float3(50.5, 51.5, 52.8)) / .95;
    return exp(-first * first) + .20 * exp(-second * second) + .16 * smoothstep(41.8, 39.5, away);
}
