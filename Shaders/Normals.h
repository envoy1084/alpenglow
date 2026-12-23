#pragma once
#include <metal_stdlib>
using namespace metal;

// Octahedral unit vectors.
inline float3 unfold(float2 e) {
    float3 n = float3(e, 1. - abs(e.x) - abs(e.y));
    float t = max(-n.z, 0.);
    n.xy += select(float2(t), float2(-t), n.xy >= 0.);
    return normalize(n);
}

inline float3 unfold(short2 packed) {
    return unfold(max(float2(packed) / 32767., -1.));
}

inline float2 fold(float3 n) {
    n /= abs(n.x) + abs(n.y) + abs(n.z);
    float2 turned = (1. - abs(n.yx)) * select(float2(-1.), float2(1.), n.xy >= 0.);
    return n.z >= 0. ? n.xy : turned;
}

inline float3 mapNormal(float3 n, float3 p, float2 uv, float2 slope) {
    float3 dx = dfdx(p), dy = dfdy(p);
    float2 ux = dfdx(uv), uy = dfdy(uv);
    float3 a = cross(dy, n), b = cross(n, dx);
    float3 t = a * ux.x + b * uy.x, s = a * ux.y + b * uy.y;
    float scale = rsqrt(max(max(dot(t, t), dot(s, s)), 1e-20));
    // The game's V runs down the map, so the second axis turns over.
    return normalize(t * scale * slope.x - s * scale * slope.y + n * sqrt(max(.04, 1. - dot(slope, slope))));
}
