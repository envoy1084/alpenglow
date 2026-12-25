#include "Caustics.h"
#include "Near.h"
#include "Normals.h"
#include "Fronds.h"
#include "Waterline.h"

// Mirrors `ModelVertex` in Models.metal: the baked model format.
struct ScanVertex {
    packed_float3 place;
    packed_short2 normal;
    packed_float2 uv;
};

struct PlantPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
    float up; // height in the model, metres
    float seed [[flat]];
    float above [[clip_distance]][1];
};

struct PlantIn {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
    float up;
    float seed [[flat]];
};

vertex PlantPoint placeScatter(uint id [[vertex_id]], uint one [[instance_id]], constant Frame &f [[buffer(0)]],
                               const device ScanVertex *points [[buffer(1)]],
                               const device Planted *seen [[buffer(2)]], constant Kind &kind [[buffer(4)]],
                               constant Brush &brush [[buffer(6)]]) {
    ScanVertex v = points[id];
    Planted p = seen[one];
    float4 q = turnOf(p);
    float3 local = spin(q, float3(v.place)) * p.size, root = float3(p.place);
    float seed = float(p.seed) / 65535.;
    PlantPoint out;
    float3 now = root - f.eye.xyz + local;
    out.offset = now + swayed(root, local.y, seed, kind, f.eye.w, f);
    float3 before = now + swayed(root, local.y, seed, kind, f.eye.w - f.wake.w, f);
    if (p.brushed > 0.) {
        out.offset += partStems(out.offset, local.y, f.boat, brush.paddle);
        before += partStems(before, local.y, brush.lastHull, brush.lastPaddle);
    }
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(before, 1.);
    out.normal = spin(q, unfold(short2(v.normal)));
    out.uv = v.uv;
    out.up = local.y;
    out.seed = seed;
    out.above[0] = f.air.z > 0. ? out.offset.y + f.eye.y + .01 : 1.;
    return out;
}

// Light on its way down through the lake, and the air between the eye and what stands above it.
inline float4 delivered(float3 c, float3 world, float3 offset, texture3d<float> air) {
    if (world.y < 0.)
        return float4(c * exp(float3(.30, .115, .105) * world.y), 1.);
    return float4(throughAir(c, offset, air), 1.);
}

// A place seen along each axis, how much each view counts, and which sees it best.
struct Facing {
    float2 sides[3];
    float3 along[3], up[3];
    float share[3];
    int best;
};

inline Facing facingOf(float3 world, float3 n) {
    float3 w = pow(abs(n), 5.);
    w = saturate(w / (w.x + w.y + w.z) - .08);
    w /= w.x + w.y + w.z;
    float3 x = float3(1., 0., 0.), y = float3(0., 1., 0.), z = float3(0., 0., 1.);
    Facing f = {{world.xz, world.zy, world.xy}, {x, z, x}, {z, y, y}, {w.y, w.x, w.z}, 0};
    f.best = w.y >= max(w.x, w.z) ? 0 : w.x >= w.z ? 1 : 2;
    return f;
}

// Fine stone at two sizes: how much brighter than its mean, how open, and how far the normal leans.
struct Chipped {
    float crisp, open;
    float3 lean;
};

inline Chipped chipped(Facing f, texture2d_array<float> colors, texture2d_array<float> reliefs) {
    Chipped c = {0., 0., 0.};
    for (int k = 0; k < 3; ++k) {
        if (f.share[k] <= 0.)
            continue;
        float2 p = f.sides[k] / .83, q = float2x2(.8, .6, -.6, .8) * f.sides[k] / .17;
        float mean = luminance(colors.sample(tiled, p, rock, level(5.5)).rgb);
        float seen = luminance(colors.sample(tiled, p, rock).rgb) * .5 +
                     luminance(colors.sample(tiled, q, rock).rgb) * .5;
        float4 dent = reliefs.sample(tiled, p, rock), pit = reliefs.sample(tiled, q, rock);
        float2 slope = (dent.xy * 2. - 1.) * float2(.8, -.8) +
                       ((pit.xy * 2. - 1.) * float2(.9, -.9)) * float2x2(.8, .6, -.6, .8);
        c.crisp += f.share[k] * clamp(pow(seen / max(mean, .02), 1.5), .4, 1.9);
        c.open += f.share[k] * saturate(.55 + dent.b * .6);
        c.lean += f.share[k] * (f.along[k] * slope.x + f.up[k] * slope.y);
    }
    return c;
}

fragment Shaded paintStone(PlantIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                           constant Survey &survey [[buffer(2)]], device const float4 *sh [[buffer(3)]],
                           constant Kind &kind [[buffer(4)]], texture2d<float> basin [[texture(0)]],
                           texture2d<float> shore [[texture(1)]], texture2d<float> falls [[texture(2)]],
                           texture2d<float> cover [[texture(3)]], texture2d<float> fallsCover [[texture(4)]],
                           texture2d_array<float> colors [[texture(5)]],
                           texture2d_array<float> reliefs [[texture(6)]], texture2d<float> sky [[texture(7)]],
                           texture3d<float> air [[texture(8)]], texture2d<float> ridges [[texture(9)]],
                           depth2d_array<float> shadow [[texture(10)]], texture2d<float> color [[texture(11)]],
                           texture2d<float> surface [[texture(12)]], texture2d<float> caustics [[texture(20)]],
                           texture2d<float> nearLight [[texture(21)]],
                           texture2d<float> nearPlace [[texture(22)]],
                           texture2d<ushort> woodTiles [[texture(24)]],
                           texture2d<float> woodFloor [[texture(25)]],
                           texture3d<float> woodSky [[texture(26)]]) {
    Land land{basin, shore, falls};
    float3 world = in.offset + f.eye.xyz, n = normalize(in.normal), broad = n;
    float range = length(in.offset);
    Facing facing = facingOf(world, broad);
    float2 side = facing.sides[facing.best];
    bool isStone = kind.use.x == stone;
    float3 tone = isStone ? mix(float3(.82, .85, .88), float3(1.04, 1.02, .97), fract(in.seed * 7.)) : 1.;
    Surface s;
    float4 map;
    if (kind.use.z != 0) {
        // Bedding travels with the fallen block. The 1.39 m scan keeps the same scale on each face.
        float3 lean = 0.;
        map = 0.;
        s.albedo = 0.;
        for (int i = 0; i < 3; ++i) {
            float weight = facing.share[i];
            if (weight <= 0.)
                continue;
            float2 uv = facing.sides[i] / 1.39 + in.seed;
            float4 sample_ = surface.sample(tiled, uv, bias(rebuilt));
            float2 slope = (sample_.xy * 2. - 1.) * float2(.76, -.76);
            lean += (facing.along[i] * slope.x + facing.up[i] * slope.y) * weight;
            s.albedo += color.sample(tiled, uv, bias(rebuilt)).rgb * weight;
            map += sample_ * weight;
        }
        n = normalize(n + lean - dot(lean, n) * n);
        float bed = in.uv.x * (5. + 6. * in.seed) + .48 * (map.w - 1.) + in.seed * 12.;
        float layer = valueNoise(float2(bed * 3., in.seed * 23.));
        float seam = smoothstep(.02, .12, abs(fract(bed) - .5));
        float edge = in.uv.y;
        float wear = mix(1., .68 + layer * .46 + .23 * edge - .33 * (1. - seam), smoothstep(26., 6., range));
        s.albedo *= tone * (.71 + .48 * in.seed) * wear;
        map.w *= saturate(1. + .48 * edge);
    } else {
        // Where one pixel is finer than the scan, let the fine stone below stand in for it.
        float2 texels = float2(color.get_width(), color.get_height());
        float grown = max(length(dfdx(in.uv) * texels), length(dfdy(in.uv) * texels));
        float short_ = smoothstep(1.1, .25, grown);
        map = surface.sample(tiled, in.uv, bias(short_ * 4. + rebuilt));
        n = mapNormal(n, in.offset, in.uv, (map.xy * 2. - 1.) * (1. - short_ * .5));
        s.albedo = color.sample(tiled, in.uv, bias(short_ * 4. + rebuilt)).rgb * tone *
                   (isStone ? .56 + .30 * in.seed : .82 + .36 * in.seed);
    }
    s.roughness = map.z;
    s.open = map.w;
    s.metal = 0.;
    s.leaf = 0.;
    s.coat = 0.;
    float grain = 0.;
    for (int k = 0; k < 3; ++k)
        if (facing.share[k] > 0.)
            grain += facing.share[k] * brokenNoise(facing.sides[k] * 2.3 + in.seed * 50.);
    float3 here = standing(world.xz, survey, cover, fallsCover);
    // Up close the scan runs out of detail, so a finer one takes over.
    float close = smoothstep(14., 4., range) * (kind.use.z != 0 ? .38 : isStone ? 1. : .4);
    if (close > 0.) {
        Chipped chips = chipped(facing, colors, reliefs);
        // Only its grain counts: what is broader than a hand is already in the scan.
        s.albedo *= mix(1., chips.crisp, close);
        s.open *= mix(1., chips.open, close);
        n = normalize(n + chips.lean * close);
    }
    float ground = groundHeight(world.xz, .5, survey, land), lift = world.y - ground;
    // Moss and lichen hold on where waves do not reach.
    float line = world.y + (grain - .5) * .16;
    float dryish = smoothstep(.24, .81, line);
    float mist = misted(world.xz, survey, fallsCover);
    float moss = smoothstep(.56, .81, broad.y * .40 + grain * .64 + here.x * .17 + mist * .16 - .11) * dryish *
                 (isStone ? .85 : .6);
    float patch = brokenNoise(side * 12. + 7.) + .45 * (map.w - .86);
    moss *= smoothstep(.22, .53, patch);
    s.albedo = mix(s.albedo, float3(.045, .066, .014) * (.46 + patch * .81), moss);
    // Stones in the spray never dry out.
    s.albedo *= mix(1., .5, mist * float(isStone));
    float spots = smoothstep(.71, .76, patch) * dryish * (1. - moss) * float(isStone);
    s.albedo = mix(s.albedo, float3(.30, .30, .22), spots * .4);
    Foot foot = waterline(world.xz, world.y, grain, map.w - .35, f);
    foot.wet = max(foot.wet, max(here.y, f.air.w * mix(1., .5, here.x)) * .95);
    s.albedo = stained(s.albedo, foot, isStone ? .6 : .5, world.y);
    float wet = foot.wet;
    s.roughness = mix(s.roughness, .32, wet * .73);
    s.coat = wet * smoothstep(-.01, .02, world.y) * saturate(.32 + n.y * .3);
    s.roughness = mix(s.roughness, .95, moss);
    // Soil, leaves and gravel gather against the foot of everything that lies on the bank.
    float buried =
        smoothstep(.05, .0, lift - (brokenNoise(side * 7.) - .42) * .22) * smoothstep(2.5, .6, abs(lift) * 20.);
    int layer = world.y < .9 ? int(shingle) : here.x > .2 ? int(litter) : int(soil);
    float3 dirt = colors.sample(tiled, side / (layer == shingle ? .9 : 1.9), layer).rgb * mix(1., .5, wet);
    if (range < 60.)
        s.albedo = mix(s.albedo, dirt, buried * .42);
    s.normal = n;
    Shelter shelter = shelterAt(world + broad * .4, Woodlight{woodTiles, woodFloor, woodSky});
    float roof = shelter.known ? shelter.roof() : overhung(world.xz, survey, cover, fallsCover);
    // Light under leaves has lost its blue.
    if (!isStone)
        s.albedo *= mix(float3(1.), float3(1.10, 1.08, .78), roof * (1. - .6 * lakeside(world.y)));
    float corner = mix(.39, 1., smoothstep(-.03, .22, lift));
    s.open *= corner * (shelter.known ? shelter.open(n) : mix(1., mix(.25, .62, lakeside(world.y)), roof));
    float2 far = farShadow(world, ridges);
    s.open *= far.y;
    float lit = far.x * nearShadow(in.offset, broad, in.clip.xy, f, shadow);
    float3 toEye = normalize(-in.offset);
    Near nigh = nearTo(in.before, f, nearLight, nearPlace);
    s.open *= nigh.open;
    lit *= nigh.sun;
    float3 c =
        shade(s, toEye, lit * heightLight(world.y, f) * causticSun(world, range, f, caustics), f, sh, sky);
    c += s.albedo * (nigh.bounce + lit * rippleLight(world, s.normal, range, f, caustics));
    c += s.albedo * leafLight(roof, world.y, f, sh) * corner * map.w * far.x * nigh.open;
    // The lake throws light back up at what hangs over it.
    float3 bounce = float3(.012, .036, .038) / pi *
                    (f.sunlight.rgb * saturate(f.sun.y) * .9 * far.x + skylight(float3(0., 1., 0.), sh));
    c += s.albedo * bounce * saturate(.5 - .5 * n.y) * smoothstep(5., .5, world.y) * step(0., world.y);
    Shaded out;
    out.color = delivered(c, world, in.offset, air);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}

// Small gaps close in distant levels of the map, so keep the share of leaf that the finest one has.
inline float leafShare(float alpha, float2 uv, float2 texels) {
    float2 a = dfdx(uv) * texels, b = dfdy(uv) * texels;
    float level_ = max(0., .5 * log2(max(dot(a, a), dot(b, b))));
    return alpha * (1. + min(level_, 2.) * .22);
}

fragment Shaded paintHerb(PlantIn in [[stage_in]], bool front [[front_facing]], constant Frame &f [[buffer(0)]],
                          constant Survey &survey [[buffer(2)]], device const float4 *sh [[buffer(3)]],
                          constant Kind &kind [[buffer(4)]], texture2d<float> cover [[texture(3)]],
                          texture2d<float> fallsCover [[texture(4)]], texture2d<float> sky [[texture(7)]],
                          texture3d<float> air [[texture(8)]], texture2d<float> ridges [[texture(9)]],
                          depth2d_array<float> shadow [[texture(10)]], texture2d<float> color [[texture(11)]],
                          texture2d<float> surface [[texture(12)]], texture2d<float> caustics [[texture(20)]],
                          texture2d<float> nearLight [[texture(21)]],
                          texture2d<float> nearPlace [[texture(22)]],
                          texture2d<ushort> woodTiles [[texture(24)]],
                          texture2d<float> woodFloor [[texture(25)]],
                          texture3d<float> woodSky [[texture(26)]]) {
    float4 paint = color.sample(tiled, in.uv);
    if (leafShare(paint.a, in.uv, float2(color.get_width(), color.get_height())) < .5)
        discard_fragment();
    float4 map = surface.sample(tiled, in.uv);
    float3 world = in.offset + f.eye.xyz, n = normalize(in.normal), toEye = normalize(-in.offset);
    if (dot(n, toEye) < 0.)
        n = -n;
    n = mapNormal(n, in.offset, in.uv, (map.xy * 2. - 1.) * .8);
    // Thin blades scatter light among themselves, so a clump shades more like the ground it stands on.
    n = normalize(n + float3(0., .9, 0.));
    Surface s;
    s.albedo = paint.rgb * mix(float3(.80, .86, .8), float3(1.16, 1.06, .9), in.seed);
    s.normal = n;
    s.roughness = mix(max(map.z, .7), .32, f.air.w);
    s.metal = 0.;
    s.coat = 0.;
    // Deep in a clump little sky is left.
    float depth = saturate(in.up / max(.12, kind.shape.y * .7));
    Shelter shelter = shelterAt(world, Woodlight{woodTiles, woodFloor, woodSky});
    float roof = shelter.known ? shelter.roof() : overhung(world.xz, survey, cover, fallsCover),
          clear = map.w * mix(.35, 1., depth);
    // What light reaches a plant beside others in the shade has come off the green around it, not from the sky.
    roof = max(roof, .8 * misted(world.xz, survey, fallsCover));
    s.albedo *= mix(float3(1.), float3(1.15, 1.05, .55), roof);
    // At the bank a gap to the water admits light under the roof. Fallen leaves have no sway.
    float bank = (1. - smoothstep(3., 6., world.y)) * smoothstep(0., .4, world.y) *
                 (1. - smoothstep(32., 55., length(in.offset)));
    if (kind.shape.w == 0.) {
        float dry = fract(in.seed * 17.);
        float3 litter = mix(float3(.52, .46, .40), float3(1.45, .98, .79), dry);
        s.albedo *= mix(float3(1.), litter, bank);
    }
    s.open = shelter.known ? clear * shelter.open(n)
                           : mix(clear * mix(1., .3, roof), map.w * mix(.54, .86, depth), .62 * bank * roof);
    s.leaf = s.albedo * float3(.75, .85, .4);
    float under = smoothstep(0., -.3, world.y);
    s.albedo = mix(s.albedo, s.albedo * float3(.7, .75, .6), under) * mix(1., .75, f.air.w);
    float2 far = farShadow(world, ridges);
    s.open *= far.y;
    float lit = far.x * nearShadow(in.offset, float3(0., 1., 0.), in.clip.xy, f, shadow) * mix(.45, 1., depth);
    Near nigh = nearTo(in.before, f, nearLight, nearPlace);
    s.open *= nigh.open;
    lit *= nigh.sun;
    float3 c =
        shade(s, toEye, lit * heightLight(world.y, f) * causticSun(world, length(in.offset), f, caustics), f,
              sh, sky);
    c += s.albedo * (nigh.bounce + leafLight(roof, world.y, f, sh) * clear * far.x * nigh.open);
    Shaded out;
    out.color = delivered(c, world, in.offset, air);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}

struct Cast {
    float4 clip [[position]];
    float2 uv;
};

vertex Cast castScatter(uint id [[vertex_id]], uint one [[instance_id]], constant Frame &f [[buffer(0)]],
                        const device ScanVertex *points [[buffer(1)]], const device Planted *seen [[buffer(2)]],
                        constant ShadowView &view [[buffer(4)]], constant Kind &kind [[buffer(5)]],
                        constant Brush &brush [[buffer(6)]]) {
    Planted p = seen[one];
    float3 local = spin(turnOf(p), float3(points[id].place)) * p.size, root = float3(p.place);
    float3 at = root - f.eye.xyz + local + swayed(root, local.y, float(p.seed) / 65535., kind, f.eye.w, f);
    if (p.brushed > 0.)
        at += partStems(at, local.y, f.boat, brush.paddle);
    return {onShadow(at - view.centre.xyz, view), points[id].uv};
}

fragment void cutShade(Cast in [[stage_in]], texture2d<float> color [[texture(11)]]) {
    if (color.sample(tiled, in.uv).a < .4)
        discard_fragment();
}
