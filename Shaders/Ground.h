#pragma once
#include "Light.h"

struct Survey {
    float4 basin; // lowest height, range, width, texel
    float4 shore;
    float4 falls; // centre XZ, width, texel
};

// The three height maps: the whole basin, and two squares at half a metre.
struct Land {
    texture2d<float> basin;
    texture2d<float> shore;
    texture2d<float> falls;
};

// Ground height in metres above the lake. `spacing` is how far apart the samples lie.
inline float groundHeight(float2 at, float spacing, constant Survey &s, Land land) {
    float h = land.basin.sample(smooth_, at / s.basin.z + .5, level(log2(max(1., spacing / s.basin.w)))).r *
                  s.basin.y +
              s.basin.x;
    float edge = max(abs(at.x), abs(at.y)) / (s.shore.z * .5);
    if (edge < 1.) {
        float fine =
            land.shore.sample(smooth_, at / s.shore.z + .5, level(log2(max(1., spacing / s.shore.w)))).r;
        h = mix(h, fine, smoothstep(1., .9, edge));
    }
    float2 there = at - s.falls.xy;
    edge = max(abs(there.x), abs(there.y)) / (s.falls.z * .5);
    if (edge < 1.) {
        float fine =
            land.falls.sample(smooth_, there / s.falls.z + .5, level(log2(max(1., spacing / s.falls.w)))).r;
        h = mix(h, fine, smoothstep(1., .94, edge));
    }
    return h;
}

inline float3 groundNormal(float2 at, float spacing, constant Survey &s, Land land) {
    float2 there = abs(at - s.falls.xy);
    bool fine = max(abs(at.x), abs(at.y)) < s.shore.z * .47 || max(there.x, there.y) < s.falls.z * .48;
    float e = max(spacing, fine ? s.shore.w : s.basin.w);
    float dx = groundHeight(at + float2(e, 0.), e, s, land) - groundHeight(at - float2(e, 0.), e, s, land);
    float dz = groundHeight(at + float2(0., e), e, s, land) - groundHeight(at - float2(0., e), e, s, land);
    return normalize(float3(-dx, 2. * e, -dz));
}

// How thickly trees stand here, and how wet the streams keep the ground.
inline float2 standing(float2 at, constant Survey &s, texture2d<float> cover, texture2d<float> fallsCover) {
    float2 there = at - s.falls.xy;
    if (max(abs(there.x), abs(there.y)) < s.falls.z * .47)
        return fallsCover.sample(smooth_, there / s.falls.z + .5).rg;
    return max(abs(at.x), abs(at.y)) < 2040. ? cover.sample(smooth_, at / 4096. + .5).rg : 0.;
}

// Layers of the ground arrays, in the order of Art/Materials/ground.py.
enum Matter {
    litter = 0,
    grass = 1,
    shingle = 2,
    rock = 3,
    scree = 4,
    soil = 5,
    path = 6,
    face = 7,
    lichen = 8,
    mould = 9
};

struct Sample {
    float3 color;
    float3 relief; // slope XY and height
    float roughness;
};

// Two offset, rotated reads blended by noise hide the repeat.
inline Sample matter(int layer, float2 p, float2 seed, texture2d_array<float> colors,
                     texture2d_array<float> reliefs) {
    float pick = smoothstep(.35, .65, brokenNoise(seed * .13 + float(layer) * 5.1));
    float2 q = float2x2(.8, .6, -.6, .8) * p * .87 + 3.7;
    float4 a = colors.sample(tiled, p, layer), b = colors.sample(tiled, q, layer);
    float4 ra = reliefs.sample(tiled, p, layer), rb = reliefs.sample(tiled, q, layer);
    float w = saturate(pick + (rb.b - ra.b) * .8 * (1. - abs(pick * 2. - 1.)));
    Sample s;
    s.color = mix(a.rgb, b.rgb, w);
    float2 sa = ra.rg * 2. - 1., sb = float2x2(.8, -.6, .6, .8) * (rb.rg * 2. - 1.);
    s.relief = float3(mix(sa, sb, w), mix(ra.b, rb.b, w));
    s.roughness = mix(ra.a, rb.a, w);
    return s;
}

// The higher of two materials shows first where they meet.
inline float meet(float share, float over, float under) {
    return saturate(share + (over - under) * 4. * share * (1. - share));
}

inline Sample blend(Sample a, Sample b, float share) {
    float w = meet(share, b.relief.z, a.relief.z);
    a.color = mix(a.color, b.color, w);
    a.relief = mix(a.relief, b.relief, w);
    a.roughness = mix(a.roughness, b.roughness, w);
    return a;
}

// How far limestone stands out from the smooth survey: beds of uneven thickness, broken into blocks by joints.
inline float ledges(float3 p) {
    float bend = (brokenNoise(p.xz * .021) - .5) * 9.;
    float up = p.y + dot(p.xz, float2(.13, .09)) + bend;
    float along = dot(p.xz, float2(.83, -.56)), out = 0.;
    for (int i = 0; i < 2; ++i) {
        float thick = i == 0 ? 2.3 : .62, wide = i == 0 ? 3.9 : 1.15, deep = i == 0 ? .62 : .2;
        float bed = up / thick + (valueNoise(float2(along * .11, up * .4)) - .5) * .5;
        float layer = floor(bed), t = fract(bed);
        float block = along / wide + hash(float2(layer, 3.7)) * 7. + (valueNoise(p.xz * .6) - .5) * .4;
        float side = fract(block);
        float stands = hash(float2(layer, floor(block)));
        float crack = smoothstep(0., .09, t) * smoothstep(1., .93, t) * smoothstep(0., .05, side) *
                      smoothstep(1., .95, side);
        // Each bed wears back towards its top.
        out += deep * (stands * (1. - .35 * t) * mix(.55, 1., crack) - .25);
    }
    return out;
}
