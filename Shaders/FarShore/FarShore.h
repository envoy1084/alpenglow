#pragma once
#include "Ground.h"

// Shared by everything Game/Rendering/FarShore/FarShore.swift draws.
struct Life {
    float4 lights; // lamps on, windows lit, seconds, lightning now
    float4 strike; // where it flashes, from the eye
    float4 aloft;  // wind far up on XZ
};

struct House {
    float4 foot; // X, Y, Z, turn of the ridge
    float4 size; // width, length, eaves, ridge
    float4 roof; // colour, look
};

// Kinds of things on the meadows, as Art/FarShore/meadows.py writes them.
enum Thing { cow = 0, bale = 1, stack = 2, bush = 3, fruit = 4 };

// Half the width and the height in metres. `look` is the kind plus a seed below one.
inline float2 thingSize(float look) {
    const float2 sizes[5] = {{1.25, 1.45}, {.70, 1.30}, {1.4, 2.1}, {1.35, 1.8}, {2.8, 5.0}};
    return sizes[int(look)] * (.85 + .3 * fract(look * 17.));
}

struct Lamp {
    float4 place; // metres, w: 1 for one that moves
    float4 glow;  // colour times intensity, w: 1 comes on at dusk, 0 is always on, -1 is not on the ground
};

// Light of a lit window on the scale where the sun gives 12.
constant float3 lampWarm = float3(1., .50, .16);
constant float windowGlow = .085;

inline float sunk(float range) {
    return range * range / 1.272e7;
}

// The ground is drawn in cells that grow with distance and lies off the survey by metres.
// Things that stand on it move with it.
inline float settle(float2 at, constant Frame &f, constant Survey &s, Land land) {
    float2 away = abs(at - f.eye.xz);
    // Mountains.mesh takes over there and follows the survey closely.
    if (max(away.x, away.y) > 6300.)
        return 0.;
    float step = .1 * exp2(max(0., ceil(log2(max(away.x, away.y) / 10.6))));
    return max(groundHeight(at, step, s, land), .3) - max(groundHeight(at, 1., s, land), .3);
}

// Share of a pixel `wide` across that a bar of half width `half_` around zero covers.
inline float covers(float x, float half_, float wide) {
    return (clamp(x + wide * .5, -half_, half_) - clamp(x - wide * .5, -half_, half_)) / wide;
}

inline float3 facet(float3 offset) {
    float3 n = normalize(cross(dfdx(offset), dfdy(offset)));
    return dot(n, offset) > 0. ? -n : n;
}
