#include "FarShore.h"

enum Kind { plaster = 0, chalet = 1, barn = 2, hall = 3, tower = 4, nave = 5 };
enum Part { side = 0, gable = 1, tiles = 2, soffit = 3, chimney = 4, hipEnd = 5 };

struct HouseLook {
    int kind;
    float hip, seed;
};

inline HouseLook lookOf(float packed) {
    int v = int(packed);
    return {v & 7, float((v >> 3) & 15) / 15., float(v >> 7) / 1024.};
}

struct HousePoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 spot; // across, up, along
    float part [[flat]];
    uint id [[flat]];
};

vertex HousePoint raiseHouse(uint v [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                             constant float4 *shape [[buffer(1)]], constant Survey &survey [[buffer(2)]],
                             device const House *houses [[buffer(5)]], texture2d<float> basin [[texture(0)]],
                             texture2d<float> shore [[texture(1)]], texture2d<float> falls [[texture(4)]]) {
    float4 code = shape[v];
    House h = houses[id];
    HouseLook look = lookOf(h.roof.w);
    int part = int(code.w);
    float w = h.size.x * .5, l = h.size.y * .5, eaves = h.size.z, ridge = h.size.w;
    float over = look.kind == hall ? .1 : look.kind == tower ? .2 : min(.95, w * .2);
    float slope = (ridge - eaves) / w;
    // A roof with a small hip is a gable.
    float pull = look.hip > .2 ? look.hip * min(w, l) : 0.;
    float3 p;
    if (part <= gable) {
        p = float3(code.x * (w - over), code.y < .5 ? -5. : eaves + over * slope - .1, code.z * (l - over));
        if (code.y > 1.5)
            p = float3(0., (pull > 0. ? eaves : ridge) - .1, p.z);
    } else if (part == chimney) {
        bool has = look.kind <= chalet && look.seed < .85;
        float2 at = float2(w * .34, l * .3) + code.xz * (has ? .38 : 0.);
        p = float3(at.x, code.y < .5 ? ridge - .34 * w * slope - .8 : ridge + .7, at.y);
        if (!has)
            p = float3(0., eaves, 0.);
    } else {
        p = float3(code.x * w, code.y > 1.5 ? ridge : eaves, code.z * (l - (code.y > 1.5 ? pull : 0.)));
        if (part == soffit && fract(code.w) > .4)
            p.y -= .32;
        if (part == hipEnd && pull <= 0.)
            p = float3(0., eaves, 0.);
    }
    float2 along = float2(cos(h.foot.w), sin(h.foot.w)), across = float2(-along.y, along.x);
    float3 world =
        float3(h.foot.x, h.foot.y + settle(h.foot.xz, f, survey, Land{basin, shore, falls}) + p.y, h.foot.z);
    world.xz += across * p.x + along * p.z;
    HousePoint out;
    out.offset = world - f.eye.xyz;
    out.offset.y -= sunk(length(out.offset.xz));
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(out.offset, 1.);
    out.spot = p;
    out.part = float(part);
    out.id = id;
    return out;
}

// Windows smaller than a pixel would sparkle. From there on one steady light stands for the house.
inline float asPoint(float metresInPixel) {
    return smoothstep(.6, 1.4, metresInPixel);
}

struct Pane {
    float glass, lit, shutter;
    float3 light;
};

// Rows of windows, averaged over the pixel so that they neither crawl nor flicker.
inline Pane panes(float u, float v, float width, float top, House h, HouseLook look, float share, bool end) {
    const float2 cell = float2(2.5, 2.75), hole = float2(.55, .66);
    float2 q = float2(u / cell.x, (v - 1.75) / cell.y), id = round(q), o = (q - id) * cell;
    float2 wide = max(fwidth(float2(u, v)), .02);
    float2 middle = id * cell + float2(0., 1.75), reach = abs(float2(middle.x, 0.)) + float2(.95, 0.);
    float roof = end ? h.size.z + (h.size.w - h.size.z) * (1. - reach.x / (h.size.x * .5)) : top;
    float fits = step(reach.x, width) * step(middle.y + .9, roof) * step(0., id.y);
    // Some openings are walls, doors or balconies.
    float own = hash(id * 3.7 + look.seed * 517.);
    fits *= step(own, .84);
    float2 whole = 2. * hole / cell;
    float2 cover = float2(covers(o.x, hole.x, wide.x), covers(o.y, hole.y, wide.y));
    cover = mix(cover, whole, smoothstep(.6, 1.2, wide / cell));
    Pane p;
    p.glass = cover.x * cover.y * fits;
    p.shutter = saturate(covers(abs(o.x) - hole.x - .26, .24, wide.x)) * cover.y * fits;
    float roll = hash(id * 1.9 + look.seed * 891. + (end ? 7. : 0.));
    float home = look.seed < .72 ? share * 1.3 : share * .15;
    p.lit = step(roll, home) * p.glass;
    p.light = roll > home * .93
                  ? float3(.55, .72, 1.) * .5
                  : lampWarm * mix(float3(1., .8, .6), float3(1., 1.15, 1.5), own) * (.4 + 1.1 * own);
    return p;
}

fragment Shaded paintHouse(HousePoint in [[stage_in]], constant Frame &f [[buffer(0)]],
                           device const float4 *sh [[buffer(3)]], constant Life &life [[buffer(4)]],
                           device const House *houses [[buffer(5)]], texture2d<float> sky [[texture(0)]],
                           texture3d<float> air [[texture(1)]], texture2d<float> ridges [[texture(2)]],
                           depth2d_array<float> shadow [[texture(7)]]) {
    House h = houses[in.id];
    HouseLook look = lookOf(h.roof.w);
    int part = int(in.part + .1);
    float3 p = in.spot, world = in.offset + f.eye.xyz, glow = 0.;
    float seen = length(in.offset) * f.up.w, tone = fract(look.seed * 37.);
    Surface s;
    s.normal = facet(in.offset);
    s.roughness = .85;
    s.metal = 0.;
    s.leaf = 0.;
    s.coat = 0.;
    s.open = 1.;
    if (part == tiles || part == hipEnd) {
        // The aerial photograph gives each roof its own colour, and age its streaks.
        float level = luminance(h.roof.rgb);
        s.albedo = mix(float3(level), h.roof.rgb, 1.25) * .95;
        float3 clay = mix(float3(.155, .062, .036), float3(.10, .066, .05), fract(look.seed * 91.));
        s.albedo = mix(max(s.albedo, .015), clay, look.kind == barn || look.kind <= chalet ? .45 : .1) * 1.25;
        if (look.kind >= tower)
            s.albedo = float3(.055, .057, .06);
        float rows = sin(p.y * 24.) * saturate(1. - seen * 9.);
        s.albedo *= (.85 + .3 * valueNoise(p.xz * 1.3 + look.seed * 99.)) * (1. + .15 * rows);
        s.roughness = look.kind == hall ? .5 : .75;
    } else if (part == soffit) {
        s.albedo = look.kind == chalet || look.kind == barn ? float3(.07, .042, .026) : float3(.16, .12, .09);
        s.open = .45;
    } else if (part == chimney) {
        s.albedo = float3(.36, .33, .30) * (.6 + .6 * tone);
    } else {
        bool end = part == gable;
        float u = end ? p.x : p.z, width = (end ? h.size.x : h.size.y) * .5 - .6;
        float3 lime = mix(float3(.60, .585, .54), float3(.58, .47, .32), step(.72, tone)) *
                      (.82 + .25 * fract(tone * 7.));
        float3 timber = mix(float3(.085, .040, .020), float3(.17, .10, .056), tone);
        float base = look.seed < .5 ? 3.1 : 1.;
        float boards = .82 + .3 * valueNoise(float2(u * 5., p.y * .3) + look.seed * 50.);
        switch (look.kind) {
        case chalet:
            s.albedo = mix(lime, timber * boards, smoothstep(-.1, .1, p.y - base));
            break;
        case barn:
            s.albedo = mix(float3(.13, .10, .078), float3(.075, .05, .034), tone) * boards;
            break;
        case hall:
            s.albedo = mix(float3(.42, .42, .40), float3(.30, .24, .18), step(.6, tone));
            break;
        case tower:
        case nave:
            s.albedo = float3(.56, .54, .49);
            break;
        default:
            s.albedo = lime;
        }
        if (look.kind <= hall && look.kind != barn) {
            Pane w = panes(u, p.y, width, h.size.z, h, look, life.lights.y, end);
            if (look.kind != hall) {
                float3 paint = tone < .4 ? float3(.035, .10, .05) : tone < .65 ? float3(.19, .03, .02) : timber;
                s.albedo = mix(s.albedo, paint, w.shutter * .9);
            }
            s.albedo = mix(s.albedo, float3(.035, .04, .045), w.glass);
            s.roughness = mix(s.roughness, .25, w.glass);
            if (f.air.z == 0.)
                glow = w.light * w.lit * windowGlow * (1. - asPoint(seen));
            // A balcony shades the wall of the gable under it.
            float rail = covers(p.y - 3.35, .5, max(fwidth(p.y), .02));
            if (look.kind == chalet && end)
                s.albedo = mix(s.albedo, timber * .8, rail * .85);
        } else if (look.kind == tower) {
            float bell = covers(p.x, .8, .5) * covers(p.y - h.size.z + 2.6, 1.3, .5) +
                         covers(p.z, .8, .5) * covers(p.y - h.size.z + 2.6, 1.3, .5);
            s.albedo *= 1. - .8 * saturate(bell);
            // The tower is lit from below in the evening.
            glow = life.lights.x * s.albedo * lampWarm * .045 * exp(-p.y / 22.) * step(.05, life.lights.y);
        }
        // Under the eaves and at the foot the wall sees less sky.
        s.open = mix(.55, 1., smoothstep(0., 3., p.y)) * mix(.5, 1., smoothstep(0., 2.2, h.size.w - p.y));
        glow += s.albedo * lampWarm * life.lights.x * .012 * exp(-max(p.y, 0.) / 3.5) * fract(look.seed * 13.);
    }
    float2 far = farShadow(world, ridges);
    s.open *= far.y;
    float lit = far.x * nearShadow(in.offset, s.normal, in.clip.xy, f, shadow);
    float3 c = shade(s, normalize(-in.offset), lit * heightLight(world.y, f), f, sh, sky) + glow;
    Shaded out;
    out.color = float4(throughAir(c, in.offset, air), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}

struct Spark {
    float4 clip [[position]];
    float2 q;             // in standard deviations
    float3 glow [[flat]]; // radiance in the middle
};

// A point of light keeps its energy however small it gets: the spot never shrinks below a pixel.
// Ripples draw its image out. The mirror pass starts that, and the lake breaks it up.
inline Spark spark(uint v, float3 offset, float3 glow, constant Frame &f, texture3d<float> air) {
    float2 q = (float2(v & 1, v >> 1) * 2. - 1.) * 3.4;
    bool mirror = f.air.z > 0.;
    float range = max(length(offset), 1.);
    float2 spread = mirror ? float2(1.15, max(2., .022 / f.up.w)) : float2(.75);
    Spark out;
    out.q = q;
    float pixel = range * f.up.w;
    float3 a = air.sample(around, airSpot(offset / range, range * .001), level(0)).aaa;
    // The lake spreads the image again, over more of its surface than the picture can hold.
    out.glow = glow * a * (mirror ? 5.5 : 1.) / (pixel * pixel * 2. * pi * spread.x * spread.y);
    // To the eye a far lamp is a coloured point, never a white disk. Its image on the water keeps all its
    // light.
    if (!mirror)
        out.glow /= 1. + max3(out.glow.r, out.glow.g, out.glow.b) / .0025;
    // Walls and crowns right beside a lamp must not swallow it.
    out.clip = f.clip * float4(offset * (1. - min(.4, 9. / range)), 1.);
    out.clip.xy += q * spread * f.size.zw * 2. * out.clip.w;
    if (max3(glow.r, glow.g, glow.b) <= 0. || out.clip.w <= 0.)
        out.clip = float4(0., 0., -1., 1.);
    return out;
}

vertex Spark placeLamp(uint v [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                       device const Lamp *lamps [[buffer(1)]], constant Survey &survey [[buffer(2)]],
                       constant Life &life [[buffer(4)]], texture2d<float> basin [[texture(0)]],
                       texture2d<float> shore [[texture(1)]], texture2d<float> falls [[texture(4)]],
                       texture3d<float> air [[texture(2)]]) {
    Lamp lamp = lamps[id];
    float3 world = lamp.place.xyz;
    if (lamp.glow.w >= 0.)
        world.y += settle(world.xz, f, survey, Land{basin, shore, falls});
    float3 offset = world - f.eye.xyz;
    offset.y -= sunk(length(offset.xz));
    // Lamps come on one after another.
    float own = hash(world.xz), on = smoothstep(own * .7, own * .7 + .3, life.lights.x);
    return spark(v, offset, lamp.glow.rgb * (lamp.glow.w > 0. ? on : 1.), f, air);
}

// The lit windows of one house together, for its image on the water and for far houses.
vertex Spark placeHomeLight(uint v [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                            constant Survey &survey [[buffer(2)]], constant Life &life [[buffer(4)]],
                            device const House *houses [[buffer(5)]], texture2d<float> basin [[texture(0)]],
                            texture2d<float> shore [[texture(1)]], texture2d<float> falls [[texture(4)]],
                            texture3d<float> air [[texture(2)]]) {
    House h = houses[id];
    HouseLook look = lookOf(h.roof.w);
    float share = life.lights.y * (look.seed < .72 ? 1.3 : .15);
    float lit = look.kind <= chalet && hash(float2(look.seed * 777., 3.)) < share * 1.6 ? 1. : 0.;
    float3 offset =
        h.foot.xyz + float3(0., 3.5 + settle(h.foot.xz, f, survey, Land{basin, shore, falls}), 0.) - f.eye.xyz;
    if (f.air.z == 0.)
        lit *= asPoint(length(offset) * f.up.w);
    return spark(v, offset, lampWarm * windowGlow * lit * 5., f, air);
}

fragment float4 paintSpark(Spark in [[stage_in]]) {
    return float4(in.glow * exp(-.5 * dot(in.q, in.q)), 0.);
}
