#pragma once
#include "Frame.h"

// A unit vector on a square of -1 to 1 and back: the lower half folds out over the corners.
inline float2 folded(float3 n) {
    n /= abs(n.x) + abs(n.y) + abs(n.z);
    return n.y >= 0. ? n.xz : (1. - abs(n.zx)) * select(float2(-1.), float2(1.), n.xz >= 0.);
}

inline float3 unfolded(float2 p) {
    float3 n = float3(p.x, 1. - abs(p.x) - abs(p.y), p.y);
    n.xz -= saturate(-n.y) * select(float2(-1.), float2(1.), n.xz >= 0.);
    return normalize(n);
}

// Lines of sight: a place on the picture lies at `from` + way * metres ahead. The mirror looks up from below.
struct LineOfSight {
    float3 from, way, across, down;
};

inline LineOfSight lineOfSight(float2 uv, float2 pixel, constant Frame &f) {
    float2 step = float2(2., -2.) * pixel, ndc = uv * float2(2., -2.) - float2(1., -1.) - f.jitter.xy;
    float turn = 1.;
    LineOfSight s;
    s.from = 0.;
    if (f.air.z > 0.) {
        ndc.y = (ndc.y - f.wash.w) / f.wash.z;
        step.y /= f.wash.z;
        turn = -1.;
        s.from.y = -2. * f.eye.y;
    }
    s.way = f.forward.xyz + f.right.xyz * ndc.x + f.up.xyz * ndc.y;
    s.across = s.way + f.right.xyz * step.x;
    s.down = s.way + f.up.xyz * step.y;
    s.way.y *= turn;
    s.across.y *= turn;
    s.down.y *= turn;
    return s;
}
