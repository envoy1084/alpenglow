#pragma once
#include <metal_stdlib>
using namespace metal;

// How much of a hand `outer` metres long lies at `at`, for a hand that has gone `turn` of a full circle.
inline float watchHand(float2 at, float turn, float outer, float width, float pixel) {
    float2 way = float2(sin(turn * 2. * M_PI_F), cos(turn * 2. * M_PI_F));
    float along = dot(at, way), across = abs(dot(at, float2(way.y, -way.x)));
    float apart = max(across - width / 2., max(-.002 - along, along - outer));
    return smoothstep(pixel * .5, -pixel * .5, apart);
}

// `dial` runs down the arm and round it, where twelve stands. `hour` is the local time.
inline float watchHands(float2 dial, float hour, float pixel) {
    return max(watchHand(dial, hour / 12., .0082, .0018, pixel), watchHand(dial, hour, .0128, .0013, pixel));
}
