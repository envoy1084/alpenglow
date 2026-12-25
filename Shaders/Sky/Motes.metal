#include "Water.h"

// Specks in the air that the low sun picks out: pollen, seed fluff and dancing midges.

// Mirrors `MoteRenderer.Air` in Swift.
struct MoteAir {
    int pollen, fluff, dancers; // how many of each, dancers for one swarm
    float amount;
};

struct MotePlace {
    float4 clip [[position]];
    float2 corner, uv;
    float3 offset;
    float share, kind, seed; // part of a pixel it covers; 0 pollen, 1 fluff, 2 midge
};

// Keep a drifting point inside a box around the eye.
inline float3 wrapped(float3 p, float box, constant Frame &f) {
    return (fract((p - f.eye.xyz) / box) - .5) * box;
}

vertex MotePlace placeMote(uint corner [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                           constant MoteAir &air [[buffer(1)]], constant float4 *swarms [[buffer(2)]]) {
    MotePlace out;
    out.corner = float2(corner & 1, corner >> 1) * 2. - 1.;
    float i = float(id), time = f.eye.w;
    float3 seed = float3(hash2(float2(i, 3.1)), hash(float2(i, 7.7)));
    out.seed = seed.x;
    float size, fade = 1.;
    int free = air.pollen + air.fluff;
    if (int(id) < free) {
        bool fluff = int(id) >= air.pollen;
        out.kind = fluff ? 1. : 0.;
        float box = fluff ? 20. : 7.;
        float3 sway = float3(sin(time * .5 + seed.x * 40.), sin(time * .37 + seed.y * 40.) * .7,
                             cos(time * .43 + seed.z * 40.)) *
                      (fluff ? .30 : .10);
        // Specks ride slower near the lake than the wind that carries clouds.
        float3 drift = float3(f.night.z, -.012 * time, f.night.w) * float3(.35, 1., .35);
        out.offset = wrapped(seed * box + sway + drift, box, f);
        size = fluff ? mix(.003, .006, seed.z) : mix(.00025, .0006, seed.y * seed.y);
        fade = smoothstep(.5, .38, length(out.offset) / box);
    } else {
        // Midges rise and drop in place over a landmark, each on a beat of its own.
        int n = int(id) - free;
        float4 swarm = swarms[n / air.dancers];
        float beat = time * mix(4.5, 7.5, seed.x) + seed.y * 40.;
        float3 p = float3(seed.x - .5, 0., seed.z - .5) * mix(.5, 1.3, seed.y);
        p += float3(sin(time * .9 + seed.y * 50.), 0., cos(time * 1.1 + seed.x * 50.)) * .16;
        p.y = seed.y * 1.3 + .16 * sin(beat) + .12 * sin(time * .6 + seed.z * 30.);
        out.offset = swarm.xyz + p - f.eye.xyz;
        out.kind = 2.;
        size = .003;
        fade = swarm.w;
    }
    float range = length(out.offset), drawn = max(size, range * f.up.w * 1.7);
    out.offset += (normalize(f.right.xyz) * out.corner.x + normalize(f.up.xyz) * out.corner.y) * drawn;
    float4 clip = f.clip * float4(out.offset, 1.);
    clip.xy -= f.jitter.xy * clip.w;
    out.uv = clip.xy / max(clip.w, .001) * float2(.5, -.5) + .5;
    out.share = size * size / (drawn * drawn) * fade * (out.kind < 2. ? air.amount : 1.);
    bool lost = range < .25 || out.offset.y + f.eye.y < .02 || out.share < .003;
    out.clip = lost ? float4(0., 0., -1., 1.) : clip;
    return out;
}

fragment float4 paintSpeck(MotePlace in [[stage_in]], constant Frame &f [[buffer(0)]],
                           device const float4 *sh [[buffer(3)]], depth2d<float> depth [[texture(0)]],
                           texture2d<float> ridges [[texture(1)]], depth2d_array<float> shadow [[texture(2)]]) {
    float r = length(in.corner);
    float shape = 1. - smoothstep(.5, 1., r);
    if (in.kind == 1.) {
        // A tuft: fine hairs round a small dark seed.
        float turn = atan2(in.corner.y, in.corner.x);
        shape = saturate(.35 + .65 * abs(sin(turn * 7. + in.seed * 50.))) * smoothstep(1., .3, r) * .55;
    }
    float room = .05 / max(depth.sample(smooth_, in.uv), 1e-6) - dot(in.offset, normalize(f.forward.xyz));
    float cover = shape * in.share * step(0., room);
    if (cover < .002)
        discard_fragment();
    float sun =
        farShadow(in.offset + f.eye.xyz, ridges).x * nearShadow(in.offset, float3(0.), in.clip.xy, f, shadow);
    // Small things throw most of the light on, so they blaze only with the sun behind them.
    float c = dot(normalize(in.offset), f.sun.xyz);
    const float g = .72;
    float ahead = (1. - g * g) / (4. * pi * pow(1. + g * g - 2. * g * c, 1.5)) + .06;
    float3 albedo = in.kind == 2.   ? float3(.30, .26, .20)
                    : in.kind == 1. ? float3(.9, .88, .84)
                                    : float3(.9, .78, .48);
    float3 light = f.sunlight.rgb * sun * ahead + skylight(float3(0., 1., 0.), sh) * .25;
    return float4(albedo * light * cover, cover);
}
