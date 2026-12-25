#include "Light.h"

// The floating lanterns of the guided day.
struct LanternVertex {
    packed_float3 place;
    packed_float3 normal;
    float part; // 0 wood, 1 brass, 2 glass, 3 the pennant, laid out flat
};

struct LanternPlace {
    float4x4 now, before; // to metres relative to the eye, now and a frame ago
    float4 glow;          // brightness of the flame, size of the halo in metres, seconds, height of the flame
    float4 wind;          // where the pennant points on XZ, how far the wind lifts it, how fast it beats
};

struct LanternPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float3 local;
    float part;
};

constant float3 flame = float3(1., .50, .19);

// The pennant hangs from the pole in still air and streams out in wind.
inline float3 pennant(float2 at, constant LanternPlace &place, float lag) {
    float lift = place.wind.z, beat = (place.glow.z - lag) * place.wind.w;
    float sway = sin(at.x * 7. - beat) * .35 + sin(at.x * 12. - beat * 1.7) * .12;
    float droop = mix(1.35, .12, lift) + .10 * sin(beat * .6);
    float2 along = place.wind.xy, side = float2(-along.y, along.x);
    float out = at.x * .34 * cos(droop), down = at.x * .34 * sin(droop);
    float2 flat_ = along * (out + .02) + side * sway * at.x * mix(.03, .10, lift);
    return float3(flat_.x, .80 - down + at.y * .045 * (1. - at.x * .92), flat_.y);
}

vertex LanternPoint placeLantern(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                                 const device LanternVertex *points [[buffer(1)]],
                                 constant LanternPlace &place [[buffer(2)]]) {
    LanternVertex v = points[id];
    LanternPoint out;
    out.local = v.place;
    float3 last = out.local, normal = v.normal;
    if (v.part > 2.5) {
        float2 at = out.local.xy;
        out.local = pennant(at, place, 0.);
        last = pennant(at, place, .017);
        normal = normalize(cross(pennant(at + float2(.05, 0.), place, 0.) - out.local, float3(0., 1., 0.)));
    }
    out.offset = (place.now * float4(out.local, 1.)).xyz;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4((place.before * float4(last, 1.)).xyz, 1.);
    out.normal = (place.now * float4(normal, 0.)).xyz;
    out.part = v.part;
    return out;
}

fragment Shaded paintLantern(LanternPoint in [[stage_in]], constant Frame &f [[buffer(0)]],
                             constant LanternPlace &place [[buffer(2)]], device const float4 *sh [[buffer(3)]],
                             texture2d<float> sky [[texture(0)]], texture3d<float> air [[texture(1)]],
                             texture2d<float> ridges [[texture(2)]],
                             depth2d_array<float> shadow [[texture(3)]]) {
    if (f.air.z > 0. && in.offset.y + f.eye.y < -.01)
        discard_fragment();
    float3 n = normalize(in.normal), toEye = normalize(-in.offset), world = in.offset + f.eye.xyz;
    Surface s;
    s.normal = n;
    s.metal = 0.;
    s.open = 1.;
    s.leaf = 0.;
    s.coat = 0.;
    float3 light = 0.;
    float2 p = in.local.xz;
    if (in.part < .5) {
        // Rings and rays of a sawn larch log.
        float r = length(p), ring = brokenNoise(float2(r * 90. + valueNoise(p * 9.) * 5., 3.));
        float ray = brokenNoise(float2(atan2(p.y, p.x) * 14., r * 5.));
        s.albedo = mix(float3(.20, .115, .062), float3(.40, .27, .165), saturate(ring * .8 + ray * .4 - .1));
        s.roughness = .62;
        float wet = smoothstep(.045, .02, in.local.y + (ray - .5) * .03);
        s.albedo *= mix(1., .45, wet);
        s.coat = wet * .8;
        // The flame lights the wood around its foot.
        float3 to = float3(0., place.glow.w, 0.) - in.local;
        light = s.albedo * flame * place.glow.x * .0016 * saturate(dot(n, normalize(to)) + .25) /
                max(.004, dot(to, to));
    } else if (in.part < 1.5) {
        s.albedo = float3(.62, .43, .22);
        s.metal = 1.;
        s.roughness = .34 + .2 * brokenNoise(in.local.xy * 60. + in.local.z * 40.);
    } else if (in.part > 2.5) {
        s.albedo = float3(.55, .10, .05) * (.85 + .3 * brokenNoise(in.local.xy * 40.));
        s.roughness = .8;
        s.leaf = .5;
        s.normal = n * (dot(n, toEye) < 0. ? -1. : 1.);
    } else {
        s.albedo = float3(.10, .08, .06);
        s.roughness = .12;
        s.coat = .7;
        float h = (in.local.y - place.glow.w) / .075, facing = saturate(dot(n, toEye));
        light = flame * place.glow.x * (.16 + exp(-h * h) * pow(facing, 3.));
    }
    float lit = farShadow(world, ridges).x * nearShadow(in.offset, n, in.clip.xy, f, shadow);
    Shaded out;
    out.color = float4(throughAir(shade(s, toEye, lit, f, sh, sky) + light, in.offset, air), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}

struct HaloPoint {
    float4 clip [[position]];
    float2 at;
};

vertex HaloPoint placeHalo(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                           constant LanternPlace &place [[buffer(2)]]) {
    float2 corner = float2(id & 1, id >> 1) * 2. - 1.;
    float3 centre = (place.now * float4(0., place.glow.w, 0., 1.)).xyz;
    float3 right = normalize(f.right.xyz), up = normalize(f.up.xyz);
    HaloPoint out;
    out.at = corner;
    float3 p = centre + (right * corner.x + up * corner.y) * place.glow.y;
    // Step towards the eye so the lantern itself does not cut its halo.
    out.clip = f.clip * float4(p * (1. - min(.9, .35 / length(centre))), 1.);
    return out;
}

fragment float4 paintHalo(HaloPoint in [[stage_in]], constant LanternPlace &place [[buffer(2)]]) {
    float r = dot(in.at, in.at);
    float glow = exp(-r * 26.) + .10 * exp(-r * 5.) * saturate(1. - r);
    return float4(flame * glow * place.glow.x * .16, 0.);
}
