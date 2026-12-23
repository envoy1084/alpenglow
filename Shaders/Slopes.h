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

// Steep ground where the photograph shows no green is rock.
inline float stony(float3 seen, float3 n) {
    float green = (2. * seen.g - seen.r - seen.b) / (seen.r + seen.g + seen.b + 1e-4);
    return smoothstep(.10, .02, green) * smoothstep(.14, .24, 1. - n.y);
}

// The photograph looks straight down and smears over a wall. Rock scans laid on its face take over there.
inline float3 limestone(float3 seen, float3 world, float3 n, float footprint, texture2d_array<float> colors) {
    float2 side = float2(dot(world.xz, normalize(float2(-n.z, n.x) + 1e-4)), world.y);
    // The strike turns from place to place, so the scan keeps to the nearest of two upright planes.
    side.x = abs(n.x) > abs(n.z) ? world.z : world.x;
    float detail = log2(max(1., footprint / .02));
    float broad =
        luminance(colors.sample(tiled, side / 47. + .37, uint(face), level(max(0., detail - 1.2))).rgb);
    float close = luminance(colors.sample(tiled, side.yx / 15., uint(rock), level(max(0., detail + .5))).rgb);
    float stone = .26 * mix(1., broad / .19, .8) * mix(1., close / .215, .6);
    float bend = 14. * valueNoise(world.xz / 90.);
    float bed = (world.y + dot(world.xz, float2(.10, -.07)) + bend) / 5.5;
    stone *= mix(.72, 1.12,
                 smoothstep(.10, .38, abs(fract(bed) - .5) * 2.) * .7 + .3 * hash(float2(floor(bed), 3.)));
    float stain = smoothstep(.50, .70, brokenNoise(float2(side.x / 9., world.y / 70.)));
    float3 c = stone * mix(float3(1.02, 1., .95), float3(.42, .43, .45), stain * .75);
    c = mix(c, stone * float3(1.12, .98, .74), .5 * smoothstep(.55, .75, brokenNoise(side / 31. + 9.)));
    // Bushes hold on to ledges and wherever the wall leans back.
    float green = smoothstep(.0, .06, seen.g - seen.r) * .25;
    float held = smoothstep(.50, .62, brokenNoise(side / float2(13., 7.)) + green + (n.y - .55) * .7);
    return mix(c, float3(.026, .046, .012) * (.6 + close * 2.), held);
}
