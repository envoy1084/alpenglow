#pragma once
#include "Planted.h"

// Coordinates relative to the hull and the centre of the paddle, including the
// previous frame so a moving blade leaves a clean silhouette in the upscaler.
struct Brush {
    float4x4 lastHull, paddle, lastPaddle;
};

// How far the wind, or the slow water, carries a point `up` metres above the root.
inline float3 swayed(float3 root, float up, float seed, Kind kind, float time, constant Frame &f) {
    up = abs(up);
    if (kind.shape.w == 0.)
        return 0.;
    float bend = kind.shape.w * up * (.4 + up);
    if (kind.use.x == weed) {
        float a = time * .55 + dot(root.xz, float2(.21, .34));
        return float3(sin(a), 0., cos(a * .83 + 1.)) * bend + float3(f.wind.x, 0., f.wind.y) * bend * .5;
    }
    float2 way = f.wind.xy;
    float along = dot(root.xz, way);
    float gust =
        .5 + .5 * sin(along * .23 - time * (.8 + f.wind.z * .22) + sin(root.x * .11 + root.z * .07) * 2.);
    float shiver = sin(time * (5. + seed * 3.) + seed * 40.) * .22 + sin(time * 2.3 + seed * 90. + along) * .35;
    float push = bend * min(f.wind.z * .32, 2.4);
    float2 side = float2(-way.y, way.x);
    float2 move = way * push * (.35 + gust * .8 + shiver * .4) + side * push * shiver * .4;
    return float3(move.x, -dot(move, move) * .5 / max(up, .05), move.y);
}

// Let a stem slip round the gunwale or the nearer blade. Displacement dies
// away before it reaches the root, even for grasses that hang below the bank.
inline float3 partStems(float3 at, float height, float4x4 boat, float4x4 paddle) {
    float3 p = (boat * float4(at, 1.)).xyz;
    float width = .285 * powr(saturate(1. - p.z * p.z / 3.8), .9);
    float gap = max(0., width + .055 - abs(p.x)) * smoothstep(.38, .09, abs(p.y - .05));
    float side = gap * smoothstep(2.04, 1.91, abs(p.z)) * clamp(p.x * 17., -1., 1.);
    float3 push = (float4(side, 0., 0., 0.) * boat).xyz;
    float3 tip = (paddle * float4(at, 1.)).xyz;
    tip.x -= sign(tip.x) * clamp(abs(tip.x), .66, 1.12);
    float reach = length(tip);
    float3 bend = tip * (max(0., .14 - reach) / max(reach, .024));
    push += (float4(bend, 0.) * paddle).xyz;
    return push * smoothstep(0., .18, abs(height));
}
