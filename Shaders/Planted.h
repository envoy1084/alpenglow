#pragma once
#include "Ground.h"

// One stone, plant or dead trunk. Mirrors the records of Art/Shore/scatter.py.
struct Planted {
    packed_float3 place;
    float size;
    packed_short4 turn; // quaternion
    ushort kind;
    ushort seed;
    float brushed;
};

enum Sort { stone = 0, wood = 1, leaf = 2, weed = 3 };

// Mirrors `ScatterRenderer.Kind` in Swift.
struct Kind {
    float4 shape; // height of its middle, radius around it, how far it is drawn, how much it sways
    int4 use;     // sort, whether it casts shade, bedded limestone
};

inline float3 spin(float4 q, float3 v) {
    return v + 2. * cross(q.xyz, cross(q.xyz, v) + q.w * v);
}

inline float4 turnOf(Planted p) {
    return normalize(float4(short4(p.turn)) / 32767.);
}
