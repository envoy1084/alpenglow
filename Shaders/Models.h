#pragma once
#include "Light.h"

struct ModelVertex {
    packed_float3 place;
    packed_short2 normal;
    packed_float2 uv;
};

// Mirrors `ModelRenderer.Item` in Swift.
struct Item {
    float4x4 now;    // to metres relative to the eye
    float4x4 before; // last frame, relative to this frame's eye
    float4 tint;     // w: metal
    float4 finish;   // coat, wet line height, roughness scale, normal strength
};

struct ShadowView {
    float4 right, up, sun, centre;
};

struct ModelPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
    float above [[clip_distance]][1];
};

struct ModelIn {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
};

inline float3 unfold(short2 packed) {
    float2 e = max(float2(packed) / 32767., -1.);
    float3 n = float3(e, 1. - abs(e.x) - abs(e.y));
    float t = max(-n.z, 0.);
    n.xy += select(float2(t), float2(-t), n.xy >= 0.);
    return normalize(n);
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
