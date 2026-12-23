#include "FarShore.h"

// Smoke, steam, cloud on the slopes, contrails and lightning.
struct Puff {
    float4 place; // metres, radius
    float4 look;  // how much it hides, seed, height over width, whiteness
};

struct Ball {
    float4 clip [[position]];
    float3 offset;
    float2 q;
    float4 look [[flat]];
    float2 lit [[flat]];  // sun past the ridges, open sky
    float cloud [[flat]]; // 1 for a part of a wider cloud
};

vertex Ball placePuff(uint v [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                      device const Puff *puffs [[buffer(1)]], constant Survey &survey [[buffer(2)]],
                      texture2d<float> basin [[texture(0)]], texture2d<float> shore [[texture(1)]],
                      texture2d<float> falls [[texture(4)]], texture2d<float> ridges [[texture(3)]]) {
    Puff p = puffs[id];
    float2 q = float2(v & 1, v >> 1) * 2. - 1.;
    float3 middle = p.place.xyz - f.eye.xyz;
    middle.y += settle(p.place.xz, f, survey, Land{basin, shore, falls});
    middle.y -= sunk(length(middle.xz));
    float3 right = normalize(float3(-middle.z, 0., middle.x));
    Ball out;
    out.offset = middle + (right * q.x + float3(0., q.y * p.look.z, 0.)) * p.place.w;
    out.clip = f.clip * float4(out.offset, 1.);
    out.q = q;
    out.look = p.look;
    out.cloud = step(40., p.place.w);
    out.lit = farShadow(p.place.xyz, ridges);
    return out;
}

fragment float4 paintPuff(Ball in [[stage_in]], constant Frame &f [[buffer(0)]],
                          device const float4 *sh [[buffer(3)]], texture3d<float> air [[texture(1)]],
                          texture3d<float> noise [[texture(4)]], constant Survey &survey [[buffer(2)]],
                          texture2d<float> basin [[texture(3)]]) {
    float r = dot(in.q, in.q);
    if (r >= 1.)
        discard_fragment();
    float3 at = float3(in.q * .32 + in.look.y * float2(.37, .61), in.look.y * .173 + f.eye.w * .0025);
    // Parts of one cloud share its shapes and so grow together.
    if (in.cloud > 0.)
        at = (in.offset + f.eye.xyz) * float3(1., 1.6, 1.) / 900. + float3(f.eye.w * .0003, 0., 0.);
    float4 n = noise.sample(tiled, at, level(0)), m = noise.sample(tiled, at * 2.7 + .31, level(0));
    float body = (1. - r) * (1. - r) * 1.15 + (n.r - .5) * .9 + (m.b - .5) * .55 - .12;
    if (in.cloud > 0.)
        body = (1. - r) * .95 + (n.r - .5) * 1.5 + (m.b - .5) * .9 +
               (noise.sample(tiled, at * 6.7 + .13, level(0)).g - .5) * .5 - .20;
    float hides = saturate(body * 1.7) * smoothstep(1., .55, r) * in.look.x;
    if (in.cloud > 0.) {
        // Cloud thins out to nothing at its rim and where it touches the slope behind it.
        float3 world = in.offset + f.eye.xyz;
        float ground = groundHeight(world.xz, 12., survey, Land{basin, basin, basin});
        hides = (1. - exp(-max(0., body) * 2.6)) * smoothstep(1., .25, r) *
                smoothstep(-10., 45., world.y - ground) * in.look.x;
    }
    float3 d = normalize(in.offset);
    float3 out = normalize(float3(-d.z, 0., d.x) * in.q.x + float3(0., in.q.y, 0.) - d * sqrt(1. - r) +
                           (m.gbr - .5) * .7);
    float towards = dot(d, f.sun.xyz);
    float forward = .6 + 1.6 * pow(saturate(towards), 6.);
    float wrap = saturate(dot(out, f.sun.xyz) * .5 + .5);
    float3 c = f.sunlight.rgb * in.lit.x * wrap * forward * .24;
    c += skylight(float3(0., .8, 0.) + out * .3, sh) * in.lit.y * .30 * (.75 + .25 * out.y);
    // Thin wood smoke scatters the blue. Steam and cloud, all white, do not.
    c *= in.look.w * mix(float3(.82, .97, 1.2), 1., step(.99, in.look.w));
    return float4(throughAir(c, in.offset, air) * hides, hides);
}

struct Airliner {
    float4 place;    // metres, seconds of trail
    float4 velocity; // metres a second, w: how long ice lasts, 0 to 1
};

struct Trail {
    float4 clip [[position]];
    float3 offset;
    float2 q; // seconds old, across
    float lasts [[flat]];
    float width;
};

constant int trailSteps = 64;

vertex Trail placeTrail(uint v [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                        constant Airliner *liners [[buffer(1)]], constant Life &life [[buffer(4)]]) {
    Airliner a = liners[id];
    float t = float(v / 2) / float(trailSteps - 1), old = .25 + a.place.w * t * t, across = v & 1 ? 1. : -1.;
    // Air aloft carries the ice sideways while the wake spreads it.
    float3 middle =
        a.place.xyz - a.velocity.xyz * old + float3(life.aloft.x, 0., life.aloft.y) * old - f.eye.xyz;
    middle.y -= sunk(length(middle.xz)) + min(old * 1.5, 90.);
    float width = 9. + old * mix(1.1, 2.3, a.velocity.w);
    float3 aside = normalize(cross(a.velocity.xyz, middle));
    Trail out;
    out.offset = middle + aside * across * width;
    out.clip = f.clip * float4(out.offset, 1.);
    out.q = float2(old, across);
    out.lasts = a.velocity.w;
    out.width = width;
    return out;
}

fragment float4 paintTrail(Trail in [[stage_in]], constant Frame &f [[buffer(0)]],
                           device const float4 *sh [[buffer(3)]], texture3d<float> air [[texture(1)]],
                           texture3d<float> noise [[texture(4)]], texture2d<float> older [[texture(5)]],
                           texture2d<float> newer [[texture(6)]]) {
    float old = in.q.x;
    float lump = noise.sample(tiled, float3(old * .11, in.q.y * .12, .3), level(0)).r;
    float curl = noise.sample(tiled, float3(old * .43, in.q.y * .3, .6), level(0)).g;
    float edge = abs(in.q.y) + (lump - .5) * .9 * smoothstep(3., 40., old);
    // Two fresh ropes from two engines grow into one.
    float rope = mix(1., smoothstep(.1, .35, abs(in.q.y)), smoothstep(9., 2., old));
    float body = smoothstep(1., .25, edge) * rope * (.55 + .8 * curl);
    float thick = 1.5 * exp(-old / mix(16., 150., in.lasts)) * smoothstep(.25, .8, old) / (1. + old * .012);
    float3 d = normalize(in.offset);
    float clear = cloudAt(d, older, newer, f).a;
    float hides = (1. - exp(-body * thick)) * clear * smoothstep(.01, .08, d.y);
    float c = dot(d, f.sun.xyz);
    float3 light = f.sunlight.rgb * heightLight(9000., f) * (.075 + .22 * pow(saturate(c), 8.));
    light += skylight(float3(0., 1., 0.), sh) * .20;
    return float4(throughAir(light, in.offset, air) * hides, hides);
}

// Lightning seen through rain cloud: the cloud glows around the channel, brighter where it is thin.
fragment float4 paintFlash(Screen in [[stage_in]], constant Frame &f [[buffer(0)]],
                           constant Life &life [[buffer(4)]], constant float &share [[buffer(5)]],
                           texture3d<float> noise [[texture(4)]]) {
    float3 d = normalize(cameraRay(in.uv, f)), way = normalize(life.strike.xyz);
    if (f.air.z > 0.)
        d.y = -d.y;
    float2 q = d.xz / max(d.y + .12, .06);
    float lumps = noise.sample(tiled, float3(q * .11, .5), level(0)).r * .7 +
                  noise.sample(tiled, float3(q * .37, .2), level(0)).g * .5;
    float near = exp(-(1. - dot(d, way)) * 22.), wide = exp(-(1. - dot(d, way)) * 3.5);
    float power = life.lights.w * mix(1100., 240., f.night.x) / (1200. + length(life.strike.xyz));
    float glow = (near * 1.7 * lumps * lumps + wide * .35 * lumps + .06) * power;
    return float4(float3(.66, .74, 1.) * glow * share, 0.);
}
