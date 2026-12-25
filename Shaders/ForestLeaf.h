#pragma once
#include "Forest.h"
#include "DepthPyramid.h"

// Mirrors `ForestRenderer.Sight`.
struct Sight {
    float4 planes[4]; // facing in, from the eye
    float4 near;      // distances at which levels 1, 2, 3 and the picture take over
    float4 far;       // least size over distance, first level, last level, share of a band spent fading
    float4 depth;     // towards the sun
    float2 span;      // metres along it between which plants count
    float lens;       // how much larger this view shows things than the one the distances are for
    float share;      // of the plants that stand
};

struct LeafIn {
    float4 clip [[position]];
    float3 before;
    float3 offset;
    half3 normal;
    half3 tint;
    float2 uv;
    half3 light;
    float share [[flat]];
    ushort layer [[flat]];
    uint plant [[flat]];
};

// The lower fork bends from its socket. Its wood, twigs, loose drops and shadow move together.
inline float3 giveWay(float3 local, Stance t, Plant p, constant Frame &f, thread float3 &past) {
    float3 aboard = (f.boat * float4(t.offset + t.out(local), 1.)).xyz;
    float reach = length(float2(aboard.x, max(0., abs(aboard.z) - .55) * .62));
    float push = 1. - smoothstep(.58, 1.94, reach);
    float free = smoothstep(.34, 2.4, local.x) * (1. - smoothstep(1.18, 3.9, local.y));
    float slope, wave = sincos(f.eye.w * 1.63 + float(p.hue) + .21 * local.x, slope);
    float3 bow = float3(.12 * t.c, 1.18, -.12 * t.s) * (free * push);
    float3 swing = float3(f.wind.x, .65, f.wind.y) * (free * .012 * min(10., f.wind.z));
    past += bow + swing * (wave - 1.63 * f.wake.w * slope);
    return bow + swing * wave;
}

inline float3 windOnTwig(TreeVertex v, float3 local, Stance t, Plant p, constant Frame &f,
                         thread float3 &past) {
    float3 moved = sway(local, float(v.tag.z) / 255., p, f, past);
    if (p.spare && p.bank != 3)
        moved += giveWay(local, t, p, f, past);
    if (v.tag.y == bladeLayer) {
        // The petiole shares the shoot's motion. The free end twists faster in a gust.
        float2 cell = fract(float2(v.uv) * 4.);
        float phase = dot(local, float3(2.3, 3.7, 5.1)) + float(v.tag.w) * .18;
        float slope, wave = sincos(phase + f.eye.w * 13.2, slope);
        float3 tip = float3(.3, 1., -.2) * (min(f.wind.z, 12.) * .00095 * (1. - cell.y) * (cell.x + .5));
        moved += tip * wave;
        past += tip * (wave - slope * 13.2 * f.wake.w);
    }
    return moved;
}

inline LeafIn leafVertex(TreeVertex v, Seen one, Plant p, Kind k, constant Frame &f) {
    Stance t = stand(p, k, f);
    float3 local = float3(v.place) * t.scale.xyx, spot = t.at(local);
    float limb = float(v.tag.z) / 255.;
    LeafIn out;
    float3 past, moved = windOnTwig(v, local, t, p, f, past);
    out.offset = spot + moved;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = (f.previous * float4(spot + past, 1.)).xyw;
    out.normal = half3(t.out(unfold(short2(v.normal))));
    out.uv = float2(v.uv);
    out.layer = v.tag.y;
    out.light = half3(float(v.tag.x) / 255., seeOut(float4(v.view) / 255., t.in(f.sun.xyz)),
                      float(v.place.y) / k.height);
    out.tint = half3(isLeaf(v.tag.y) ? leafTint(p, f) * sprayTint(v)
                                     : barkTint(limb, k.conifer, float(v.place.y) / k.height));
    if (p.bank == 2 && isLeaf(v.tag.y)) {
        float fresh = float(v.tag.w) / 255.;
        out.tint *= mix(half3(.69h, .81h, 1.11h), half3(1.45h, 1.10h, .85h), half(fresh));
    }
    out.share = one.share;
    out.plant = one.plant;
    return out;
}
