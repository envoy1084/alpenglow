#include "FarShore.h"

// Tracks, the lake road, the railway and what stands on the meadows. Baked by Art/FarShore/meadows.py.
struct Way {
    packed_float3 from;
    float width;
    packed_float3 to;
    float kind;
};

enum WayKind { track = 0, road = 1, rail = 2, mouth = 3 };

struct WayPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 across;       // metres from the middle, metres above the rail or road
    float kind [[flat]]; // negative on the walls beside it
};

vertex WayPoint layWay(uint v [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                       constant Survey &survey [[buffer(2)]], device const Way *ways [[buffer(5)]],
                       texture2d<float> basin [[texture(0)]], texture2d<float> shore [[texture(1)]],
                       texture2d<float> falls [[texture(4)]]) {
    const uchar corner[6] = {0, 1, 2, 2, 1, 3};
    Way w = ways[id];
    Land land{basin, shore, falls};
    int kind = int(w.kind), strip = int(v) / 6, c = corner[v % 6];
    WayPoint out;
    out.clip = float4(0., 0., -1., 1.);
    if ((kind == track || kind == mouth) && strip != 1)
        return out;
    float3 from = w.from, to = w.to, p = c & 1 ? to : from;
    float2 ahead = normalize(to.xz - from.xz), side = float2(-ahead.y, ahead.x);
    // Neighbours overlap, so that no gap opens in a bend.
    p.xz += ahead * (c & 1 ? .4 : -.4);
    float level_ = p.y, right = float(c >> 1) * 2. - 1.;
    out.kind = w.kind;
    if (kind == mouth) {
        // A stone front across the line.
        p = from;
        right = float(c & 1) * 2. - 1.;
        out.across = float2(right * 5., c >> 1 ? 8. : -1.);
        p.xz += side * out.across.x;
        p.y += out.across.y + settle(from.xz, f, survey, land);
        out.normal = float3(-ahead.x, 0., -ahead.y);
    } else {
        // The middle strip carries the traffic, the outer two are the walls that hold it up.
        float edge = strip == 1 ? right : strip == 0 ? -1. : 1.;
        p.xz += side * edge * w.width * .5;
        float ground = groundHeight(p.xz, 2., survey, land);
        out.across = float2(edge * w.width * .5, 0.);
        out.normal = float3(0., 1., 0.);
        p.y = kind == track ? ground + .15 : level_ + .35;
        if (strip != 1) {
            out.kind = -w.kind;
            out.normal = float3(side.x * edge, 0., side.y * edge);
            if (c >> 1) {
                p.y = min(ground, level_) - 1.;
                out.across.y = p.y - level_;
            }
        }
        p.y += settle(p.xz, f, survey, land);
    }
    out.offset = p - f.eye.xyz;
    out.offset.y -= sunk(length(out.offset.xz));
    // The coarse distant ground must not swallow it.
    out.offset *= .998;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(out.offset, 1.);
    return out;
}

inline Surface plain(float3 albedo, float3 normal) {
    Surface s;
    s.albedo = albedo;
    s.normal = normal;
    s.roughness = .9;
    s.metal = 0.;
    s.open = 1.;
    s.leaf = 0.;
    s.coat = 0.;
    return s;
}

inline Shaded finish(Surface s, float3 offset, float4 pixel, float4 before, constant Frame &f,
                     device const float4 *sh, texture2d<float> sky, texture3d<float> air,
                     texture2d<float> ridges, depth2d_array<float> shadow) {
    float3 world = offset + f.eye.xyz;
    float2 far = farShadow(world, ridges);
    s.open *= far.y;
    float lit = far.x * nearShadow(offset, s.normal, pixel.xy, f, shadow);
    float3 c = shade(s, normalize(-offset), lit * heightLight(world.y, f), f, sh, sky);
    Shaded out;
    out.color = float4(throughAir(c, offset, air), 1.);
    out.motion = screenMotion(f.clip * float4(offset, 1.), before, f);
    return out;
}

fragment Shaded paintWay(WayPoint in [[stage_in]], constant Frame &f [[buffer(0)]],
                         device const float4 *sh [[buffer(3)]], texture2d<float> sky [[texture(0)]],
                         texture3d<float> air [[texture(1)]], texture2d<float> ridges [[texture(2)]],
                         depth2d_array<float> shadow [[texture(7)]]) {
    float3 world = in.offset + f.eye.xyz, c;
    float pixel = length(in.offset) * f.up.w;
    float x = abs(in.across.x), wide = max(fwidth(in.across.x), .02), worn = brokenNoise(world.xz * .7);
    int kind = int(round(abs(in.kind)));
    if (kind == mouth) {
        float arch = length(float2(in.across.x, max(0., in.across.y - 3.4)));
        float block_ =
            hash(floor(float2(in.across.x / .9 + .5 * fmod(floor(in.across.y / .45), 2.), in.across.y / .45)));
        c = mix(float3(.24, .23, .21) * (.75 + .4 * block_), float3(.004), smoothstep(2.7, 2.6, arch));
    } else if (in.kind < 0.) {
        // Lake walls are limestone blocks, dark with moss lower down.
        float2 stone = float2(world.x + world.z, in.across.y) / float2(1.1, .5);
        float block_ = mix(hash(floor(stone)), .5, smoothstep(.12, .35, pixel));
        c = float3(.20, .19, .165) * (.62 + .35 * block_ + .55 * worn) *
            mix(.55, 1., smoothstep(-5., 0., in.across.y));
    } else if (kind == track) {
        // Two ruts of gravel with grass between them. Not every farmer drives there often.
        float ruts = covers(x - .75, .34, wide), used = smoothstep(.30, .62, brokenNoise(world.xz / 60.));
        c = mix(float3(.075, .098, .028), float3(.27, .245, .19) * (.8 + .4 * worn), ruts * used);
    } else if (kind == road) {
        c = float3(.105, .105, .11) * (.85 + .3 * worn);
        c = mix(c, float3(.55), max(covers(x - 3.1, .07, wide), covers(x, .06, wide)));
    } else {
        c = float3(.135, .115, .10) * (.75 + .5 * worn);
        c = mix(c, float3(.20, .16, .14), covers(x - .53, .04, wide));
    }
    return finish(plain(c, normalize(in.normal)), in.offset, in.clip, in.before, f, sh, sky, air, ridges,
                  shadow);
}

struct ThingPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float2 q; // -1 to 1 across, 0 to 1 up
    float3 right [[flat]];
    float2 look [[flat]]; // kind, seed
};

vertex ThingPoint standThing(uint v [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                             constant Survey &survey [[buffer(2)]], device const float4 *things [[buffer(5)]],
                             texture2d<float> basin [[texture(0)]], texture2d<float> shore [[texture(1)]],
                             texture2d<float> falls [[texture(4)]]) {
    float4 t = things[id];
    float2 size = thingSize(t.w);
    ThingPoint out;
    out.clip = float4(0., 0., -1., 1.);
    float3 foot = t.xyz - f.eye.xyz;
    float range = length(foot.xz);
    if (size.y < range * f.up.w * .5)
        return out;
    Land land{basin, shore, falls};
    foot.y = groundHeight(t.xz, 1., survey, land) + settle(t.xz, f, survey, land) - f.eye.y - sunk(range);
    out.q = float2(float(v & 1) * 2. - 1., float(v >> 1));
    out.right = normalize(float3(-foot.z, 0., foot.x));
    out.offset = (foot + out.right * out.q.x * size.x + float3(0., out.q.y * size.y - .1, 0.)) * .999;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(out.offset, 1.);
    out.look = float2(floor(t.w), fract(t.w));
    return out;
}

inline float block(float2 p, float2 middle, float2 half_) {
    float2 d = abs(p - middle) - half_;
    return max(d.x, d.y);
}

fragment Shaded paintThing(ThingPoint in [[stage_in]], constant Frame &f [[buffer(0)]],
                           device const float4 *sh [[buffer(3)]], texture2d<float> sky [[texture(0)]],
                           texture3d<float> air [[texture(1)]], texture2d<float> ridges [[texture(2)]],
                           depth2d_array<float> shadow [[texture(7)]]) {
    int kind = int(in.look.x);
    float seed = in.look.y, out_ = 0.; // above zero outside the shape
    float2 q = in.q, bulge = float2(q.x, q.y * 2. - 1.);
    float3 c, toEye = normalize(-in.offset);
    float lumps = brokenNoise(q * float2(3.1, 3.7) + seed * 91.);
    if (kind == cow) {
        float way = seed < .5 ? -1. : 1.;
        float2 p = float2(q.x * way, q.y), head = fract(seed * 7.) < .6 ? float2(.80, .20) : float2(.82, .86);
        out_ = min(block(p, float2(-.08, .66), float2(.64, .23)),
                   block(float2(abs(p.x + .08), p.y), float2(.54, .3), float2(.09, .34)));
        out_ = min(out_, min(length((p - head) * float2(1.2, 1.)) - .17,
                             block(p, mix(head, float2(.55, .7), .5), float2(.16, .16))));
        float3 coat = fract(seed * 13.) < .5 ? float3(.24, .095, .045) : float3(.19, .15, .115);
        c = mix(coat, float3(.62, .58, .52), step(.56, lumps) * step(fract(seed * 13.), .5));
        bulge.x *= .4;
    } else if (kind == bale) {
        out_ = length(bulge) - .96;
        c = seed < .4 ? float3(.55, .58, .56) : float3(.36, .29, .15) * (.8 + .4 * lumps);
    } else if (kind == stack) {
        out_ = q.y - (1. - pow(abs(q.x), 2.4)) + (lumps - .5) * .12;
        c = mix(float3(.30, .25, .13), float3(.17, .18, .07), seed) * (.65 + .6 * lumps);
    } else {
        float low = kind == fruit ? .15 : .0, up = (q.y - low) / (1. - low) * 2. - 1.;
        bulge = float2(q.x, up);
        out_ = length(bulge) - .66 - (lumps - .35) * 1.3;
        if (kind == fruit)
            out_ = min(out_, max(abs(q.x) - .06, q.y - .35));
        c = mix(float3(.022, .044, .010), float3(.052, .078, .017), fract(seed * 5.)) * (.35 + .8 * lumps) *
            (.35 + 1.5 * brokenNoise(q * float2(9., 11.) + seed * 37.));
    }
    if (out_ > 0.)
        discard_fragment();
    float3 n =
        in.right * bulge.x + float3(0., bulge.y * .8 + .25, 0.) + toEye * sqrt(max(.1, 1. - dot(bulge, bulge)));
    Surface s = plain(c, normalize(n));
    s.open = mix(.45, 1., smoothstep(0., .6, q.y));
    return finish(s, in.offset, in.clip, in.before, f, sh, sky, air, ridges, shadow);
}
