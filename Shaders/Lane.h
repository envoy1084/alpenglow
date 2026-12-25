#pragma once
#include "Frame.h"

// The lane of quiet water that leads to the next lantern. Mirrors `Lane` in Swift.
struct Lane {
    float4 points[4]; // two places in each
    float4 look;      // metres to the end, strength, how far the wind tears its edges, middle radius
    float4 round;     // a circle around all of it
};

// How far the ripples lie down at a place, 0 to 1.
inline float laneAt(float2 at, constant Lane &lane) {
    float2 off = at - lane.round.xy;
    if (lane.look.y <= 0. || dot(off, off) > lane.round.z * lane.round.z)
        return 0.;
    float nearest = 1e6, along = 0., past = 0.;
    for (int i = 1; i < 8; ++i) {
        float2 a = i & 1 ? lane.points[i / 2].xy : lane.points[i / 2 - 1].zw;
        float2 b = i & 1 ? lane.points[i / 2].zw : lane.points[i / 2].xy;
        float2 leg = b - a;
        float size = max(length(leg), .01), share = saturate(dot(at - a, leg) / (size * size));
        float away = distance(at, a + leg * share);
        if (away < nearest) {
            nearest = away;
            along = past + share * size;
        }
        past += size;
    }
    // Wind frays the edges and breaks holes into it.
    float torn = (valueNoise(at * .55) - .5) * 1.1 + (valueNoise(at * .13 + 9.) - .5) * 1.4;
    float edge = nearest + torn * (.5 + lane.look.z);
    float band = smoothstep(2.7, 1.2, edge);
    return lane.look.y * band * smoothstep(5., 14., along) * smoothstep(0., 9., lane.look.x - along);
}
