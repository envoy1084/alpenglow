#pragma once
#include "Frame.h"

// Walls between rafts of bubbles: 0 on a wall, about 1 in the middle of a hole.
inline float foamHoles(float2 p) {
    float2 cell = floor(p), t = p - cell;
    float first = 9., second = 9.;
    for (int i = 0; i < 9; ++i) {
        float2 o = float2(i % 3, i / 3) - 1., d = o + .15 + .7 * hash2(cell + o) - t;
        float r = dot(d, d);
        second = r < first ? first : min(second, r);
        first = min(first, r);
    }
    return sqrt(second) - sqrt(first);
}

// Share of the lake that foam hides. Fresh foam is a white mat. As it ages holes open in it, until a net of
// thin threads is left and that breaks up. `seen` is the width of a pixel in metres.
inline float foamCover(float foam, float2 at, float seen) {
    float2 stir = float2(brokenNoise(at * 1.3), brokenNoise(at * 1.3 + 19.)) - .47;
    float2 curl = float2(brokenNoise(at * 7. + stir * 3.), brokenNoise(at * 7. + 31.)) - .47;
    float2 bent = at + stir * .7 + curl * .16;
    // Rafts of many sizes: what is low in this sum keeps its foam longest.
    float wide = seen > .3 ? .33 : mix(foamHoles(bent * 2.3), .33, smoothstep(.08, .3, seen));
    float middle = seen > .1 ? .33 : mix(foamHoles(bent * 6.7 + 3.), .33, smoothstep(.03, .1, seen));
    float fine = seen > .035 ? .33 : mix(foamHoles(bent * 21.), .33, smoothstep(.01, .035, seen));
    float age = brokenNoise(at * .9 + 7.) - .47;
    float field = wide * .42 + middle * .34 + fine * .24 + age * .55 + .1 +
                  (valueNoise(at * 95.) - .5) * .16 * smoothstep(.012, .004, seen);
    float level_ = mix(.02, .78, foam), soft = .05 + .1 * foam + smoothstep(.02, .3, seen) * .25;
    return smoothstep(level_ + soft, level_ - soft, field) * smoothstep(.015, .10, foam);
}

inline float3 foamed(float3 c, float foam, float2 at, float seen, float3 day, float2 sunward) {
    if (foam < .015)
        return c;
    float cover = foamCover(foam, at, seen);
    if (cover <= 0.)
        return c;
    // Thick foam stands up from the water, so one side of each raft is in shade.
    float2 from = at + sunward * (.02 + seen);
    float shade = saturate(1. - .8 * (foamCover(foam, from, seen) - cover));
    float grain = mix(.5, valueNoise(at * 150.), smoothstep(.01, .003, seen));
    // One layer of bubbles lets the lake through. Many layers are white.
    float3 white = day / pi * mix(.45, .82, foam) * (.8 + .4 * grain) * shade;
    return mix(c, white, cover * mix(.6, .97, foam) * mix(.75 + .5 * grain, 1., foam));
}
