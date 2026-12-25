#pragma once
#include "Light.h"

// Woods too far for single trees: crowns painted on the slope, each with its own shape and green.

struct Canopy {
    float3 lean; // which way the side of the crown faces, added to the ground's normal
    float open;  // to the sky
    float3 leaf;
};

constant float3 spruceGreen = float3(.011, .021, .012);
constant float crownSize = 7.5;

// One layer of crowns `size` metres across. `firs` is the share of conifers.
inline Canopy crownLayer(float2 at, float3 n, float size, float firs, constant Frame &f) {
    float2 p = at / size + (valueNoise(at / size * 2.5) - .5) * .4, corner = floor(p - .5);
    // Seen from across the valley, a spruce hides the slope above its foot and its tip points uphill.
    float2 down = normalize(n.xz + 1e-4), side = float2(-down.y, down.x);
    Canopy c = {0., .3, spruceGreen};
    float highest = -9.;
    for (int k = 0; k < 4; ++k) {
        float2 cell = corner + float2(k & 1, k >> 1), o = p - cell - .5 - (hash2(cell) - .5) * .9;
        float seed = hash(cell + 31.7), across = dot(o, side), below = dot(o, down);
        bool fir = hash(cell + 3.7) < firs;
        float wide = max(.06, .10 + .40 * (below + .55));
        float top = fir ? min(1. - abs(across) / wide, 1.6 - abs(below) * 1.7) + .12 : 1. - dot(o, o) * 2.4;
        top += seed * .25;
        if (top < highest)
            continue;
        highest = top;
        float2 lean = fir ? side * clamp(across / wide, -1., 1.) * .9 + down * .35 : o * 1.7;
        c.lean = float3(lean.x, 0., lean.y);
        c.open = mix(.28, 1.2, saturate(top));
        c.leaf = fir ? spruceGreen * mix(.75, 1.5, seed)
                     : mix(float3(.019, .041, .009), float3(.060, .082, .014), seed * seed);
        if (!fir) {
            float own = hash(cell + 57.1);
            float3 deep = mix(float3(.150, .098, .012), float3(.082, .042, .011), own) * mix(.6, 1.1, seed);
            c.leaf = mix(c.leaf * mix(float3(1.), float3(1.3, 1.2, .85), f.year.y), deep,
                         smoothstep(0., .3, f.year.x - .25 - .62 * own));
        }
    }
    return c;
}

// Share of conifers: whole stands of them, more with height, and wherever the photograph is darkest.
inline float firShare(float3 world, float3 seen) {
    return saturate(.10 + .65 * smoothstep(350., 950., world.y) +
                    .35 * smoothstep(.055, .025, luminance(seen)) + (brokenNoise(world.xz / 260.) - .47) * 1.7);
}

// Crowns grow with the size of a pixel, `footprint` metres. From far off, groups of trees show instead of
// trees.
inline Canopy canopyAt(float3 world, float3 n, float3 seen, float footprint, constant Frame &f) {
    float firs = firShare(world, seen), octave = log2(max(1., footprint * 2.6 / crownSize)),
          whole = floor(octave), size = crownSize * exp2(whole);
    Canopy c = crownLayer(world.xz, n, size, firs, f);
    if (octave > 0.) {
        Canopy wider = crownLayer(world.xz + 511., n, size * 2., firs, f);
        float t = octave - whole;
        c.lean = mix(c.lean, wider.lean, t);
        c.open = mix(c.open, wider.open, t);
        c.leaf = mix(c.leaf, wider.leaf, t);
    }
    return c;
}

// Where the photograph beyond the lidar shows woods: dark, below the tree line and not under water.
inline float darkWoods(float3 seen, float height, float3 n) {
    return smoothstep(.105, .06, luminance(seen)) * smoothstep(1420., 1200., height) *
           smoothstep(6., 16., height) * smoothstep(.45, .6, n.y);
}
