#pragma once
#include "Ground.h"

// Open slopes as they look from across the water: fields that farmers cut one by one, and bare limestone.

// `seen` is the photograph. Below the alps each field has its own age, and fresh cuts lie in stripes.
inline float3 fields(float3 seen, float3 world, float3 n, float range, float footprint) {
    float sum = seen.r + seen.g + seen.b + 1e-4;
    float lush = smoothstep(.10, .30, (2. * seen.g - seen.r - seen.b) / sum) * smoothstep(.03, .06, seen.g) *
                 smoothstep(.72, .84, n.y) * smoothstep(1300., 900., world.y) * smoothstep(120., 300., range) *
                 smoothstep(25., 6., footprint);
    if (lush <= 0.)
        return seen;
    const float size = 85.;
    float2 p = world.xz + 9. * float2(valueNoise(world.xz / 60.), valueNoise(world.zx / 60. + 7.)),
           cell = floor(p / size);
    float least = 9., second = 9.;
    float2 field = 0.;
    for (int k = 0; k < 9; ++k) {
        float2 c = cell + float2(k % 3 - 1, k / 3 - 1), o = p / size - c - .5 - (hash2(c + 3.1) - .5) * .8;
        float d = max(abs(o.x + o.y * .3), abs(o.y - o.x * .3));
        if (d < least) {
            second = least;
            least = d;
            field = c;
        } else
            second = min(second, d);
    }
    float age = hash(field + 17.3), side = hash(field + 5.9);
    // Standing grass is deep green, a fresh cut pale, and drying hay straw-coloured.
    float3 tint = mix(float3(.58, .74, .55), float3(1.15, 1.10, .95), smoothstep(.15, .75, age));
    tint = mix(tint, float3(1.75, 1.32, 1.25), step(.86, age));
    // Mowers follow the slope, and flat fields their long side.
    float2 fall = n.xz + .06 * float2(cos(side * 6.3), sin(side * 6.3));
    float row = dot(world.xz, normalize(fall));
    float stripe = sin(row * pi / 3.2) * smoothstep(3., .9, footprint) * smoothstep(.35, .5, age);
    tint *= 1. + .16 * stripe;
    tint *= mix(.55, 1., smoothstep(.0, .05, second - least));
    tint *= .86 + .28 * brokenNoise(world.xz / 11.);
    return seen * mix(float3(1.), tint, lush);
}

// Share of the ground where the photograph shows no green.
inline float barren(float3 seen) {
    return smoothstep(.10, .02, (2. * seen.g - seen.r - seen.b) / (seen.r + seen.g + seen.b + 1e-4));
}

// The photograph looks straight down and smears over a wall. Rock scans laid on its face take over there.
inline float3 limestone(float3 seen, float3 world, float3 n, float footprint, texture2d_array<float> colors) {
    float2 side = float2(abs(n.x) > abs(n.z) ? world.z : world.x, world.y);
    float detail = log2(max(1., footprint / .02));
    float broad =
        luminance(colors.sample(tiled, side / 47. + .37, uint(face), level(max(0., detail - 1.2))).rgb);
    float close = luminance(colors.sample(tiled, side.yx / 15., uint(rock), level(max(0., detail + .5))).rgb);
    float stone = .18 * mix(1., broad / .19, .9) * mix(1., close / .215, .7);
    // Layers dip across the face. Water picks out a few joints between them.
    float bend = 8. * valueNoise(side / 67.) + 1.6 * (broad - .19);
    float bed = (world.y + dot(world.xz, float2(.19, -.12)) + bend) / 4.7;
    float seam = smoothstep(.02, .16, abs(fract(bed) - .5));
    stone *= mix(.51, 1.17, seam * .56 + .44 * hash(float2(floor(bed + .5), 3.)));
    float stain = smoothstep(.40, .68, brokenNoise(float2(side.x / 8., world.y / 16.) + broad));
    float3 c = stone * mix(float3(1.02, 1., .96), float3(.34, .36, .37), stain);
    c = mix(c, stone * float3(1.12, .98, .74), .33 * smoothstep(.55, .75, brokenNoise(side / 31. + 9.)));
    float green = smoothstep(.0, .06, seen.g - seen.r) * .18 * smoothstep(.32, .68, n.y);
    float held = smoothstep(
        .53, .66, brokenNoise(side / float2(11., 6.)) + green + (n.y - .46) * .35 + .14 * (1. - seam));
    return mix(c, float3(.026, .046, .012) * (.6 + close * 2.), held);
}
