#pragma once
#include "Light.h"

struct Survey {
    float4 basin; // lowest height, range, width, texel
    float4 shore;
};

// Ground height in metres above the lake. `spacing` is how far apart the samples lie.
inline float groundHeight(float2 at, float spacing, constant Survey &s, texture2d<float> basin,
                          texture2d<float> shore) {
    float h =
        basin.sample(smooth_, at / s.basin.z + .5, level(log2(max(1., spacing / s.basin.w)))).r * s.basin.y +
        s.basin.x;
    float edge = max(abs(at.x), abs(at.y)) / (s.shore.z * .5);
    if (edge < 1.) {
        float fine = shore.sample(smooth_, at / s.shore.z + .5, level(log2(max(1., spacing / s.shore.w)))).r;
        h = mix(h, fine, smoothstep(1., .9, edge));
    }
    return h;
}
