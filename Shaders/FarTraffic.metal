#include "FarShore.h"

// Trains, cars, paragliders and airliners across the lake.
struct Body {
    float4x4 now, before; // to metres in the world
    float4 size;          // width, height, length, w: 1 when it stands on the ground
    float4 look;          // kind, number
};

enum Kind { car = 0, carriage = 1, cab = 2, steamer = 3, coach = 4, glider = 5, liner = 6 };

struct BodyPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 spot; // in units of its size
    float part [[flat]];
    float2 look [[flat]];
};

vertex BodyPoint placeBody(uint v [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                           constant float4 *shape [[buffer(1)]], constant Survey &survey [[buffer(2)]],
                           device const Body *bodies [[buffer(5)]], texture2d<float> basin [[texture(0)]],
                           texture2d<float> shore [[texture(1)]], texture2d<float> falls [[texture(4)]]) {
    Body b = bodies[id];
    float4 p = float4(shape[v].xyz * b.size.xyz, 1.);
    float3 now = (b.now * p).xyz, last = (b.before * p).xyz;
    float lift = b.size.w > 0. ? settle(now.xz, f, survey, Land{basin, shore, falls}) + .3 : 0.;
    BodyPoint out;
    out.offset = now - f.eye.xyz;
    lift -= sunk(length(out.offset.xz));
    out.offset.y += lift;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(last + float3(0., lift, 0.) - f.eye.xyz, 1.);
    out.spot = shape[v].xyz;
    out.part = shape[v].w;
    out.look = b.look.xy;
    return out;
}

inline float3 dye(float seed) {
    return saturate(.5 + .5 * cos(2. * pi * (seed + float3(0., .33, .67))));
}

fragment Shaded paintBody(BodyPoint in [[stage_in]], constant Frame &f [[buffer(0)]],
                          device const float4 *sh [[buffer(3)]], constant Life &life [[buffer(4)]],
                          texture2d<float> sky [[texture(0)]], texture3d<float> air [[texture(1)]],
                          texture2d<float> ridges [[texture(2)]]) {
    int kind = int(in.look.x);
    float number = in.look.y, y = in.spot.y;
    float3 world = in.offset + f.eye.xyz, glow = 0.;
    float wide = max(fwidth(y), .002);
    Surface s;
    s.normal = facet(in.offset);
    s.roughness = .4;
    s.metal = 0.;
    s.leaf = 0.;
    s.coat = 0.;
    s.open = .9;
    if (kind == car) {
        const float3 paints[6] = {float3(.62),           float3(.30),           float3(.04),
                                  float3(.30, .03, .02), float3(.04, .09, .22), float3(.5, .5, .48)};
        s.albedo = mix(paints[int(number) % 6], float3(.03), smoothstep(.55, .62, y) * step(y, .93));
    } else if (kind == carriage || kind == cab) {
        // Deep red with a cream line under a band of dark glass.
        float band = covers(y - .60, .15, wide), line = covers(y - .33, .045, wide);
        s.albedo = mix(float3(.36, .018, .014), float3(.60, .54, .42), line);
        s.albedo = mix(s.albedo, float3(.17), smoothstep(.86, .9, y));
        s.albedo = mix(s.albedo, float3(.05), step(y, .16));
        s.albedo = mix(s.albedo, float3(.022, .025, .03), band);
        s.roughness = mix(.4, .15, band);
        float post = .75 + .25 * step(.18, abs(fract(in.spot.z * 7.) - .5));
        glow = float3(1., .80, .55) * band * post * life.lights.x * .045 * step(in.part, .5);
    } else if (kind == steamer) {
        s.albedo = y > .55 ? float3(.022, .024, .022) : float3(.03, .055, .035);
        s.roughness = .35;
    } else if (kind == coach) {
        s.albedo = mix(float3(.36, .03, .02), float3(.55, .47, .33), smoothstep(.42, .46, y));
        s.albedo = mix(s.albedo, float3(.03), covers(y - .64, .11, wide));
        s.albedo = mix(s.albedo, float3(.30), smoothstep(.88, .92, y));
    } else if (kind == glider) {
        float3 a = dye(number * .37 + .02) * .7 + .02, b = dye(number * .37 + .45) * .7 + .02;
        s.albedo = in.part > .5 ? float3(.05) : mix(a, b, smoothstep(.22, .27, abs(in.spot.x)));
        // Cloth lets the sun through.
        s.leaf = in.part > .5 ? float3(0.) : s.albedo * .7;
        s.roughness = .7;
    } else {
        s.albedo = float3(.70, .71, .73);
        s.roughness = .3;
    }
    float2 far = farShadow(world, ridges);
    s.open *= far.y;
    float3 c = shade(s, normalize(-in.offset), far.x * heightLight(world.y, f), f, sh, sky) + glow;
    Shaded out;
    out.color = float4(throughAir(c, in.offset, air), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}
