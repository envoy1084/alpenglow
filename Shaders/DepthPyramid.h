#pragma once
#include "Frame.h"

// Nothing nearer than this hides anything from the next frame: paddle, hands and boat move with the eye, and
// past the edge of so close a thing even a small step of the eye uncovers a wide strip.
constant float nearestCover = 12.;

// Project an enclosing sphere onto the previous frame. A positive test requires a nearer surface in every
// pixel under it. Depth is reversed, with sky at zero.
inline bool hidden(float3 centre, float radius, constant Frame &f, texture2d<float> pyramid) {
    if (f.forward.w == 0. || pyramid.get_width() <= 1)
        return false;
    float4 q = f.previous * float4(centre, 1.);
    if (q.w <= radius)
        return false;
    float2 ndc = q.xy / q.w;
    float2 scale = float2(length(float3(f.previous[0].x, f.previous[1].x, f.previous[2].x)),
                          length(float3(f.previous[0].y, f.previous[1].y, f.previous[2].y)));
    float2 span = radius * (scale + abs(ndc)) / (q.w - radius);
    float2 size = f.lens.yz, mid = (.5 + float2(.5, -.5) * ndc) * size;
    // What hid it then may have moved aside since: by the step of the eye, and by 5 cm of its own. The nearest
    // cover shifts the farthest across the picture. Two more pixels are for the jitter and a moving share.
    float step = length(float3(f.previous[3].xy / scale, f.previous[3].w)) + .05;
    float2 extent = .5 * (span + scale * step / nearestCover) * size + 2.;
    float2 low = mid - extent, high = mid + extent;
    if (any(low < 0.) || any(high >= size))
        return false;
    uint mip = uint(max(0., ceil(log2(max(extent.x, extent.y) * .5))));
    if (mip > 6 || mip >= pyramid.get_num_mip_levels())
        return false;
    uint2 a = uint2(low) >> (2 + mip), b = uint2(high) >> (2 + mip);
    // An odd last row or column is omitted by reduction. Treat those pixels as visible.
    if (b.x >= pyramid.get_width(mip) || b.y >= pyramid.get_height(mip))
        return false;
    float d = min(pyramid.read(a, mip).r, pyramid.read(b, mip).r);
    d = min(d, min(pyramid.read(uint2(a.x, b.y), mip).r, pyramid.read(uint2(b.x, a.y), mip).r));
    return d > q.z / (q.w - radius) * 1.025;
}
