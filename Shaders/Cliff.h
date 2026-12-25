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

// Where a wall stands: its origin with the height of its lowest row, and the first place along it.
struct CliffPlace {
    float4 corner;
    float4 turn; // the way along the wall, east and south
};

// From along the wall and into it to east and south.
inline float2 outOfWall(float2 p, float2 along) {
    return p.x * along + p.y * float2(-along.y, along.x);
}

// A wall turns back into unmodified terrain around the rim. Move only what lies under the shell.
inline float3 behindCliff(float3 place, float2 at, float h, constant CliffPlace *walls, int count,
                          device const CliffPoint *points) {
    const uint columns = 1025, rows = 385;
    float cover = 0.;
    float2 back = at;
    for (int i = 0; i < count; ++i) {
        float2 away = at - walls[i].corner.xz, along = walls[i].turn.xy;
        float2 p = float2(dot(away, along) - walls[i].corner.w, h - walls[i].corner.y);
        if (p.x < 0. || p.x > 64. || p.y < 0. || p.y > 54. || abs(dot(away, float2(-along.y, along.x))) > 48.)
            continue;
        uint row = uint(round(min(p.y, 14.) * 16. + max(0., p.y - 14.) * 4.));
        uint index = (uint(i) * rows + row) * columns + uint(round(p.x * 16.));
        float here = float(uchar(points[index].normal.w)) / 255.;
        if (here <= cover)
            continue;
        cover = here;
        back = at + outOfWall(float2(0., .5), along);
    }
    return mix(place, float3(back.x, h, back.y), cover);
}

// Ground offsets never reach 32 m along X. Use the exact integers above that for the four rock marks.
constant float cliffTag = 32.;

inline float4 cliffMarks(float value) {
    uint bits = uint(value - cliffTag);
    return float4(bits & 127, (bits >> 7) & 31, bits >> 16, (bits >> 12) & 15) / float4(127., 31., 255., 15.);
}
