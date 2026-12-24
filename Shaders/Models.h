#pragma once
#include "Light.h"
#include "Normals.h"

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
    float4 glow;     // rgb: emitted light, w: signed coverage
    float2x4 film;   // metres of water on the kayak's fore deck, bow first
    float2x4 damp;   // how wet the deck there still is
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

// Both meshes must use the same sample. The reflection has only the distant shell.
inline void modelCoverage(float share, float2 pixel, constant Frame &f) {
    if (share < 1. && f.air.z <= 0.) {
        float sample = dither(pixel, f.jitter.w);
        if (share < 0. ? sample < -share : sample >= share)
            discard_fragment();
    }
}
