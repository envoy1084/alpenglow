#include "FarShore.h"

// The shade a distant house throws on the ground beside it, laid over the finished meadow.
struct Shade {
    float4 clip [[position]];
    float3 offset;
    float3 spot; // from the foot of the house, world axes
    uint id [[flat]];
};

vertex Shade layHouseShade(uint v [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                           constant Survey &survey [[buffer(2)]], device const House *houses [[buffer(5)]],
                           texture2d<float> basin [[texture(0)]], texture2d<float> shore [[texture(1)]],
                           texture2d<float> falls [[texture(4)]]) {
    House h = houses[id];
    Land land{basin, shore, falls};
    Shade out;
    out.clip = float4(0., 0., -1., 1.);
    float level_ = length(f.sun.xz);
    if (f.sun.y < .03 || length(h.foot.xyz - f.eye.xyz) * f.up.w > 4.)
        return out;
    float2 away = -f.sun.xz / max(level_, .001), aside = float2(-away.y, away.x);
    float reach = length(h.size.xy) * .5, long_ = min(h.size.w * level_ / f.sun.y, 70.);
    float2 at =
        h.foot.xz + away * mix(-reach, reach + long_, float(v & 1)) + aside * reach * (float(v >> 1) * 2. - 1.);
    float ground = groundHeight(at, 6., survey, land) + settle(at, f, survey, land);
    float foot = h.foot.y + settle(h.foot.xz, f, survey, land);
    out.spot = float3(at.x - h.foot.x, ground - foot, at.y - h.foot.z);
    out.offset = float3(at.x, ground + .5, at.y) - f.eye.xyz;
    out.offset.y -= sunk(length(out.offset.xz));
    out.offset *= .998;
    out.clip = f.clip * float4(out.offset, 1.);
    out.id = id;
    return out;
}

fragment float4 paintHouseShade(Shade in [[stage_in]], constant Frame &f [[buffer(0)]],
                                device const float4 *sh [[buffer(3)]], device const House *houses [[buffer(5)]],
                                texture3d<float> air [[texture(1)]], texture2d<float> ridges [[texture(2)]],
                                depth2d_array<float> shadow [[texture(7)]]) {
    House h = houses[in.id];
    float2 along = float2(cos(h.foot.w), sin(h.foot.w)), across = float2(-along.y, along.x);
    // The way to the sun, met by a box as high as the middle of the roof.
    float3 p = float3(dot(in.spot.xz, across), in.spot.y, dot(in.spot.xz, along)),
           d = float3(dot(f.sun.xz, across), f.sun.y, dot(f.sun.xz, along)) + 1e-4;
    float3 half_ = float3(h.size.x, h.size.z + h.size.w, h.size.y) * .5;
    half_.y *= .5;
    p.y -= half_.y;
    float3 near = (-half_ - p) / d, far = (half_ - p) / d, low = min(near, far), high = max(near, far);
    float inside = min3(high.x, high.y, high.z) - max(0., max3(low.x, low.y, low.z));
    float shade = saturate(inside / max(.6, length(in.offset) * f.up.w));
    if (shade <= 0.)
        discard_fragment();
    float lit = farShadow(in.offset + f.eye.xyz, ridges).x *
                nearShadow(in.offset, float3(0., 1., 0.), in.clip.xy, f, shadow);
    float3 sun = f.sunlight.rgb * f.sun.y * lit, soft = skylight(float3(0., 1., 0.), sh);
    float range = length(in.offset);
    float clear = air.sample(around, airSpot(in.offset / range, range * .001), level(0)).a;
    return float4(1. - shade * clear * .92 * sun / (sun + soft), 1.);
}
