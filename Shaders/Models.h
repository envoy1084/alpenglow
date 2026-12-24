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
    float4 glow;     // light it gives off, times its colour
    float2x4 film;   // metres of water on the kayak's fore deck, bow first
    float2x4 damp;   // how wet the deck there still is
    float4 paint;    // w: what makes the skin's brightest channel 1, 0 without paint
    float4 accent;   // w: pattern, as in Outfit.Pattern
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
