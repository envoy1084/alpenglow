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

// How far crowns close the sky over a place, their edges included. Boughs reach out over the water.
inline float overhung(float2 at, constant Survey &s, texture2d<float> cover, texture2d<float> fallsCover) {
    float2 there = at - s.falls.xy;
    if (max(abs(there.x), abs(there.y)) < s.falls.z * .47)
        return saturate(fallsCover.sample(smooth_, there / s.falls.z + .5, level(2.3)).r * 1.4);
    return max(abs(at.x), abs(at.y)) < 2040.
               ? saturate(cover.sample(smooth_, at / 4096. + .5, level(2.3)).r * 1.4)
               : 0.;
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

// How far limestone stands out from the smooth survey, in metres: scanned rock at two sizes, worn beds that
// come and go along the wall, and gullies where water works on the joints.
inline float ledges(float3 p, float2 plan, float detail, texture2d_array<float> reliefs) {
    float2 side = abs(plan.x) > abs(plan.y) ? p.zy : p.xy;
    float along = dot(p.xz, float2(.83, -.56));
    float large = reliefs.sample(tiled, side / 19. + .31, uint(face), level(detail - 4.2)).b;
    float2 turned = float2x2(.8, .6, -.6, .8) * side;
    float medium = reliefs.sample(tiled, turned / 7.3, uint(rock), level(detail - 2.8)).b;
    float bend = (brokenNoise(p.xz * .021) - .5) * 9. + (valueNoise(float2(along * .16, p.y * .22)) - .5) * 1.6;
    float bed = (p.y + dot(p.xz, float2(.13, .09)) + bend) / 1.55;
    float layer = floor(bed), t = fract(bed);
    float step_ = mix(hash(float2(layer, 3.7)), hash(float2(layer + 1., 3.7)), smoothstep(.72, .97, t));
    float kept = smoothstep(.35, .7, brokenNoise(float2(along * .06, p.y * .11) + 5.));
    float joint = abs(valueNoise(float2(along * .19, p.y * .035)) - .5) * 2.;
    return (large - .5) * 1.7 + (medium - .5) * .5 + (step_ - .5) * .75 * kept -
           .55 * smoothstep(.16, .0, joint);
}
