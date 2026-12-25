#pragma once
#include "Sight.h"

// The terrain and the new wall share tile memory. W is metres ahead of the eye, negative for leaves.
struct GroundPlace {
    float4 stray [[color(2)]];
    float2 facing [[color(3)]];
};

struct CliffPoint {
    short4 place; // local XYZ of the front and Z of the back in 1/512 m
    char4 normal; // the last byte, read unsigned, is coverage over the survey
    uchar4 marks; // openness, runoff, limestone value, and distance into the exposed rock
};

// The wall turns back into unmodified terrain around the rim. Move only what lies under the shell.
inline float3 behindCliff(float3 place, float2 at, float h, constant float4 &corner,
                          device const CliffPoint *points) {
    float2 p = float2(at.x, h) - corner.xy;
    if (p.x < 0. || p.x > 64. || p.y < 0. || p.y > 54. || abs(at.y - corner.z) > 48.)
        return place;
    uint row = uint(round(min(p.y, 14.) * 16. + max(0., p.y - 14.) * 4.));
    uint index = row * uint(corner.w) + uint(round(p.x * 16.));
    float cover = float(uchar(points[index].normal.w)) / 255.;
    return mix(place, float3(at.x, h, at.y + .5), cover);
}

// Ground offsets never reach 32 m along X. Use the exact integers above that for the four rock marks.
constant float cliffTag = 32.;

inline float4 cliffMarks(float value) {
    uint bits = uint(value - cliffTag);
    return float4(bits & 127, (bits >> 7) & 31, bits >> 16, (bits >> 12) & 15) / float4(127., 31., 255., 15.);
}
