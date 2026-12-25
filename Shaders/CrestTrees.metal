#include "DistantWoods.h"
#include "FarShore.h"
#include "Mountains.h"

// Spruces that stand against the sky on ridges, one triangle each.
struct Spire {
    float4 clip [[position]];
    float3 offset;
    float across; // -1 to 1
    float4 before;
    float3 leaf [[flat]];
    float2 lit [[flat]]; // sun past the ridges, open sky
};

vertex Spire raiseSpire(uint corner [[vertex_id]], constant Frame &f [[buffer(0)]],
                        constant Survey &survey [[buffer(2)]], device const float4 *spots [[buffer(5)]],
                        texture2d<float> basin [[texture(0)]], texture2d<float> shore [[texture(1)]],
                        texture2d<float> ridges [[texture(3)]], texture2d<float> falls [[texture(4)]],
                        texture2d<float> woods [[texture(5)]]) {
    // One long list: a draw of many small instances takes the GPU longer.
    uint v = corner % 3;
    float4 spot = spots[corner / 3];
    float2 at = spot.xz;
    Spire out;
    out.clip = float4(0., 0., -1., 1.);
    float range = distance(at, f.eye.xz), grown = smoothstep(2200., 3200., range);
    float tall = 40. * woods.sample(smooth_, at / farSpan + .5, level(0)).r;
    if (grown <= 0. || tall < 7. || dot(at - f.eye.xz, f.forward.xz) < 0.)
        return out;
    float cell = .1 * exp2(max(0., ceil(log2(range / 10.6))));
    float roof = spot.y + settle(at, f, survey, Land{basin, shore, falls}) + woodsLift(at, cell, range, woods);
    float high = (8. + 13. * spot.w) * grown, side = v == 2 ? 0. : float(v) * 2. - 1.;
    // Never thinner than a pixel, so that a row of them does not flicker.
    float wide = max(.14 * high + 1.3, range * f.up.w * .7);
    float3 middle = float3(at.x, roof, at.y) - f.eye.xyz;
    middle.y -= sunk(range);
    float3 right = normalize(float3(-middle.z, 0., middle.x));
    out.offset = middle + right * side * wide + float3(0., v == 2 ? high : -9., 0.);
    out.across = side;
    float hue = mix(-.08, .08, fract(spot.w * 13.));
    float3 needles = fract(spot.w * 37.) < .03 ? float3(.050, .025, .010) : spruceGreen * float3(1., 1., 1.3);
    out.leaf = needles * float3(1. + hue, 1., 1. - hue) * mix(.75, 1.25, fract(spot.w * 7.));
    out.lit = farShadow(float3(at.x, roof, at.y), ridges);
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(out.offset, 1.);
    return out;
}

fragment Shaded paintSpire(Spire in [[stage_in]], constant Frame &f [[buffer(0)]],
                           device const float4 *sh [[buffer(3)]], texture2d<float> sky [[texture(0)]],
                           texture3d<float> air [[texture(1)]], texture2d<float> older [[texture(5)]],
                           texture2d<float> newer [[texture(6)]]) {
    float3 toEye = normalize(-in.offset), right = normalize(float3(-in.offset.z, 0., in.offset.x));
    Surface s;
    s.albedo = in.leaf;
    s.normal = normalize(right * in.across + toEye * .6 + float3(0., .5, 0.));
    s.roughness = .92;
    s.metal = 0.;
    s.open = .8 * in.lit.y;
    s.leaf = in.leaf * .4;
    s.coat = 0.;
    float3 c = shade(s, toEye, in.lit.x * heightLight(in.offset.y + f.eye.y, f), f, sh, sky);
    c += s.albedo / pi * secondGlow(s.normal, in.offset.y + f.eye.y, f, sh) * s.open;
    Shaded out;
    out.color = float4(behindClouds(throughAir(c, in.offset, air), in.offset, older, newer, f), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}
