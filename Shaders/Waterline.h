#pragma once
#include "Water.h"

// What the lake leaves on everything that stands in it, from the bed upwards: a black-green skin of algae, a
// dark band that never dries, and a pale crust of lime where the highest waves dry off.
//
// `drinks` is the brightness a wet surface keeps: .6 for limestone, .4 for soil, .5 for wood and moss.
struct Foot {
    float wet, algae, crust;
};

// `line` is the height over the still lake. `grain` and `relief` from 0 to 1 make the bands ragged.
inline Foot waterline(float2 at, float line, float grain, float relief, constant Frame &f) {
    float ragged = line + (grain - .5) * .20 + (brokenNoise(at * .9 + 3.) - .5) * .16 + (relief - .5) * .07;
    Foot foot;
    float climb = .34 + .5 * waveHeight(f);
    foot.wet = max(smoothstep(climb + .10, climb - .06, ragged) * .95, smoothstep(.05, -.01, line));
    if (line < .6)
        foot.wet = max(foot.wet, swashFilm(at, line, f));
    foot.algae = smoothstep(-1.4, -.25, ragged) * smoothstep(.30, .10, ragged);
    foot.crust = smoothstep(climb + .06, climb + .18, ragged) * smoothstep(1.0, .66, ragged);
    return foot;
}

inline float3 stained(float3 albedo, Foot foot, float drinks, float y) {
    float bright = luminance(albedo);
    albedo = mix(albedo, float3(.40, .41, .385) * (.55 + 1.6 * bright),
                 foot.crust * .42 * smoothstep(.04, .14, bright));
    albedo = mix(albedo, albedo * float3(.24, .29, .17) + float3(.0025, .0045, .0015), foot.algae * .92);
    // Under water nothing gets wetter, so the film ends where the lake begins.
    return albedo * mix(1., drinks, foot.wet * smoothstep(-.7, -.05, y));
}
