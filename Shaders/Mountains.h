#pragma once
#include "Light.h"
#include "Vapour.h"

// What stands past the finely surveyed square around the lake. Baked by Art/FarShore/horizon.py.
constant float mountainSpan = 98304.;
// Beyond this distance from the eye Mountains.mesh takes over from the rings of ground.
constant float ringReach = 6100.;

struct Mountains {
    texture2d<float> photo;
    texture2d<float> normals;
    texture2d<float> shade;
};

// 0 inside the square around the lake, 1 where only the wide survey reaches.
inline float outsideBasin(float2 at) {
    return smoothstep(11600., 12200., max(abs(at.x), abs(at.y)));
}

// Metres that woods add to the ground. Close to the eye each tree stands for itself.
inline float woodsLift(float2 at, float spacing, float range, texture2d<float> woods) {
    return 40. * woods.sample(smooth_, at / farSpan + .5, level(log2(max(1., spacing / 6.)))).r *
           smoothstep(900., 2200., range);
}

// The ground's normal where woods seen from afar cover it.
inline float3 woodsNormal(float3 n, float2 at, float footprint, float range, texture2d<float> woods) {
    if (range <= 900.)
        return n;
    float e = max(footprint, 6.);
    float2 rise =
        float2(woodsLift(at + float2(e, 0.), e, range, woods) - woodsLift(at - float2(e, 0.), e, range, woods),
               woodsLift(at + float2(0., e), e, range, woods) - woodsLift(at - float2(0., e), e, range, woods));
    return normalize(n - float3(rise.x, 0., rise.y) * n.y / (2. * e));
}

inline float3 mountainNormal(float2 at, float footprint, texture2d<float> normals) {
    float2 n =
        normals.sample(smooth_, at / mountainSpan + .5, level(log2(max(1., footprint / 12.)))).rg * 2. - 1.;
    return float3(n.x, sqrt(max(.01, 1. - dot(n, n))), n.y);
}

// Clouds that hang between the eye and a summit behind them.
inline float3 behindClouds(float3 color, float3 offset, texture2d<float> older, texture2d<float> newer,
                           constant Frame &f) {
    float range = length(offset);
    float3 d = offset / range;
    float share = smoothstep(.9, 1.4, range * .001 * d.y / (f.veil.w - lakeHeight));
    if (share <= 0.)
        return color;
    float4 cloud = cloudAt(d, older, newer, f);
    return mix(color, color * cloud.a + cloud.rgb, share);
}
