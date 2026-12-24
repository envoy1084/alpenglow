#pragma once
#include "Frame.h"

// Drops on smooth shell. `at` is metres on the surface with y up the slope, `amount` how much of it they cover.
// Returns the lean of the drop's own surface in xy and its share of the pixel in z.
inline float3 dropletsOn(float2 at, float amount, float pixel) {
    float3 all = 0.;
    for (int layer = 0; layer < 2; ++layer) {
        float size = layer == 0 ? .0125 : .0052;
        float2 p = at / size + float(layer) * 37.3, cell = floor(p), seed = hash2(cell + float(layer) * 11.);
        // Drops drain together, so they stand in crowds.
        float crowd = brokenNoise(at * float2(16., 11.) + float(layer) * 5.);
        float chance = hash(cell + 5.1), wide = .16 + .24 * hash(cell + 9.7);
        if (chance > amount * smoothstep(.30, .62, crowd))
            continue;
        float2 d = p - cell - .5 - (seed - .5) * (1. - 2. * wide);
        // Weight pulls the big ones down into pears.
        d.x *= 1. + (layer == 0 ? .9 : .2) * smoothstep(-.1, .3, d.y);
        d.y *= layer == 0 ? .78 : 1.;
        float r = length(d) / wide, soft = clamp(pixel / (size * wide), .06, 1.);
        float share = 1. - smoothstep(1. - soft, 1. + soft * .4, r);
        // Too small to see one by one, they only make the shell shine unevenly.
        share *= saturate(1.6 - pixel / (size * wide) * 1.1);
        if (share > all.z)
            all = float3(d / wide * smoothstep(0., 1., r) * 1.1, share);
    }
    return all;
}
