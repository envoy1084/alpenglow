#include "Caustics.h"
#include "FarGround.h"
#include "Mountains.h"
#include "Slopes.h"
#include "Water.h"

inline float cliffShare(float up, float grain) {
    return smoothstep(.26, .44, 1. - up + (grain - .5) * .16);
}

struct GroundPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset; // from the eye
    float lift;    // height above the lake
    float above [[clip_distance]][1];
};

struct GroundIn {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float lift;
};

vertex GroundPoint raiseGround(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                               constant float4 *grid [[buffer(1)]], constant Survey &survey [[buffer(2)]],
                               texture2d<float> basin [[texture(0)]], texture2d<float> shore [[texture(1)]],
                               texture2d<float> falls [[texture(2)]],
                               texture2d_array<float> reliefs [[texture(3)]],
                               texture2d<float> cover [[texture(4)]],
                               texture2d<float> fallsCover [[texture(5)]],
                               texture2d<float> woods [[texture(6)]]) {
    Land land{basin, shore, falls};
    float4 g = grid[id];
    float step = g.z, half_ = g.w;
    float2 centre = floor(f.eye.xz / (2. * step)) * 2. * step;
    float2 at = centre + g.xy;
    // Fold the rim of each ring onto the coarser ring outside it.
    float2 away = abs(g.xy);
    float fold = smoothstep(.72 * half_, .94 * half_, max(away.x, away.y));
    float2 coarse = (floor(at / (2. * step) + .5)) * 2. * step;
    at = mix(at, coarse, fold);
    float h = groundHeight(at, step * (1. + fold), survey, land);
    float range = distance(at, f.eye.xz);
    GroundPoint out;
    float shown = smoothstep(130., 80., range);
    if (shown > 0. && h > -6.) {
        float3 n = groundNormal(at, step, survey, land);
        float stands =
            shown * cliffShare(n.y, .5) * ledges(float3(at.x, h, at.y), n.xz, log2(step / .002), reliefs);
        // Streams have worn their beds smooth.
        stands *= 1. - saturate(smoothstep(.35, .7, standing(at, survey, cover, fallsCover).y));
        at += n.xz * stands;
        h += n.y * stands * .4;
    }
    h += woodsLift(at, step, range, woods);
    out.offset = float3(at.x, h - range * range / 1.272e7, at.y) - f.eye.xyz;
    out.lift = h;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(out.offset, 1.);
    out.above[0] = f.air.z > 0. ? h + .02 : 1.;
    return out;
}

// Mountains past the rings of ground. A triangle that reaches in under the rings is cut off there.
vertex GroundPoint raiseMountains(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                                  constant packed_float3 *points [[buffer(1)]],
                                  texture2d<float> woods [[texture(6)]]) {
    float3 p = points[id];
    float2 away = abs(p.xz - f.eye.xz);
    float range = length(away);
    GroundPoint out;
    out.lift = p.y + woodsLift(p.xz, 50., range, woods);
    out.offset = float3(p.x, out.lift - range * range / 1.272e7, p.z) - f.eye.xyz;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(out.offset, 1.);
    out.above[0] = max(away.x, away.y) - ringReach;
    return out;
}

// Bedding and joints as the light sees them, at any distance.
inline float3 cliffNormal(float3 world, float3 n, float footprint, texture2d_array<float> reliefs) {
    float e = max(.07, footprint * 1.2);
    float3 side = normalize(float3(n.z, 0., -n.x) + float3(1e-4, 0., 0.)), up = cross(n, side);
    float detail = log2(e / .0015);
    float here = ledges(world, n.xz, detail, reliefs);
    float2 slope = float2(ledges(world + side * e, n.xz, detail, reliefs) - here,
                          ledges(world + up * e, n.xz, detail, reliefs) - here) /
                   e;
    slope = clamp(slope, -1.6, 1.6) * .75 / (1. + footprint * 1.5);
    return normalize(n - side * slope.x - up * slope.y);
}

// Crowns of the far forest, which the photograph shows flat: how high each stands and which way its side faces.
inline float3 crowns(float2 at) {
    float2 cell = floor(at / 7.5), t = at / 7.5 - cell;
    float best = 9.;
    float2 way = 0.;
    for (int j = -1; j <= 1; ++j)
        for (int i = -1; i <= 1; ++i) {
            float2 o = float2(i, j), d = o + hash2(cell + o) - t;
            float r = dot(d, d) * (.7 + .6 * hash(cell + o + 7.));
            if (r < best) {
                best = r;
                way = -d;
            }
        }
    return float3(way, saturate(1. - best));
}

struct Covering {
    float wood, wet, cliff, beach;
};

// What the bank is made of within a few hundred metres of the eye.
inline Sample bank(float3 world, float3 n, float pick, float3 seen, thread Covering &on,
                   texture2d_array<float> colors, texture2d_array<float> reliefs) {
    // Each block of four pixels takes one of the three faces a slope could be painted from. The upscaler blends
    // them.
    float3 share = n * n * n * n;
    share /= share.x + share.y + share.z;
    float2 at = pick < share.y ? world.xz : pick < share.y + share.x ? world.zy : world.xy;
    float grain = brokenNoise(world.xz * .31), broad = brokenNoise(world.xz * .047 + 9.);
    float steep = 1. - n.y;
    Sample ground;
    if (on.wood > .02) {
        ground = matter(litter, at / 1.9, at, colors, reliefs);
        ground = blend(ground, matter(mould, at / 1.5, at, colors, reliefs), smoothstep(.42, .58, broad));
        ground = blend(ground, matter(soil, at / 2.3, at, colors, reliefs),
                       smoothstep(.16, .30, steep + (grain - .5) * .3) * .7);
        // Moss runs over the shaded floor in cushions.
        float cushion = smoothstep(.40, .58, brokenNoise(world.xz * .53 + 31.) * .7 + ground.relief.z * .3);
        ground.color = mix(ground.color * .7, float3(.022, .034, .009) * (.5 + ground.relief.z), cushion * .85);
    }
    if (on.wood < .98) {
        Sample open = matter(grass, at / 2.1, at, colors, reliefs);
        // The photograph sets the broad colour of open ground and the scan its grain.
        float3 mean = colors.sample(tiled, at, int(grass), level(12)).rgb;
        float bare = smoothstep(.08, -.15, 1. - max(seen.r, seen.b * 1.08) / max(seen.g, .01));
        open.color *= mix(float3(1.), clamp(seen / max(mean, .02), .35, 2.4), .8);
        open = blend(open, matter(path, at / 1.7, at, colors, reliefs), bare);
        ground = on.wood > .02 ? blend(open, ground, on.wood) : open;
    }
    ground = blend(ground, matter(scree, at / 2.6, at, colors, reliefs),
                   smoothstep(.17, .3, steep + (grain - .5) * .22) * mix(.75, .22, on.wood));
    Sample stones = matter(shingle, at / .9, at, colors, reliefs);
    Sample coarse = matter(scree, at / 1.7, at, colors, reliefs);
    stones = blend(stones, coarse, smoothstep(.4, .6, broad));
    // Where the wood comes down to the lake, moss and fallen leaves darken the stones.
    stones.color *= mix(1., .55, on.wood);
    ground = blend(ground, stones, max(on.beach, smoothstep(.4, .8, on.wet) * .8));
    if (on.cliff > 0.) {
        float2 side = at;
        Sample crag = matter(rock, side / 3.7, side, colors, reliefs);
        Sample split = matter(face, side / 5.1, side * 1.7, colors, reliefs);
        crag = blend(crag, split, smoothstep(.4, .6, brokenNoise(side * .21)));
        crag.color *= float3(.66, .68, .70);
        // Water runs down in dark and chalky streaks. Moss sits on every ledge that holds soil.
        float along = dot(world.xz, float2(.83, -.56));
        float dark = smoothstep(.50, .72, brokenNoise(float2(along * .55, world.y * .035)));
        float chalk = smoothstep(.58, .78, brokenNoise(float2(along * .8 + 40., world.y * .05)));
        crag.color *= mix(1., .36, dark * .85);
        crag.color = mix(crag.color, float3(.42, .40, .35), chalk * .35);
        crag.color *= mix(float3(1.), float3(1.02, .97, .86), brokenNoise(side * .09 + 3.));
        Sample growth = matter(lichen, side / 1.6, side, colors, reliefs);
        crag = blend(crag, growth, smoothstep(.52, .75, brokenNoise(side * .4 + 17.)) * .55);
        float ledge = saturate(n.y * 1.7 - .62 + (grain - .5));
        crag.color = mix(crag.color, float3(.040, .060, .015) * (.5 + crag.relief.z), ledge * .85);
        ground = blend(ground, crag, on.cliff);
    }
    // Moss covers whatever the spray of a fall keeps damp and its water does not scour.
    float damp = smoothstep(.03, .26, on.wet + (grain - .5) * .12) * smoothstep(.75, .5, on.wet);
    float mossy = damp * smoothstep(.30, .55, brokenNoise(at * .7 + 51.) + ground.relief.z * .25 + n.y * .12);
    ground.color = mix(ground.color, float3(.034, .056, .012) * (.45 + ground.relief.z), mossy * .9);
    return ground;
}

fragment Shaded paintGround(GroundIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                            constant Survey &survey [[buffer(2)]], device const float4 *sh [[buffer(3)]],
                            texture2d<float> basin [[texture(0)]], texture2d<float> shore [[texture(1)]],
                            texture2d<float> photo [[texture(2)]], texture2d<float> cover [[texture(3)]],
                            texture2d_array<float> colors [[texture(4)]],
                            texture2d_array<float> reliefs [[texture(5)]], texture2d<float> sky [[texture(6)]],
                            texture3d<float> air [[texture(7)]], texture2d<float> ridges [[texture(8)]],
                            depth2d_array<float> shadow [[texture(9)]], texture2d<float> falls [[texture(10)]],
                            texture2d<float> fallsCover [[texture(11)]], texture2d<float> woods [[texture(12)]],
                            texture2d<float> widePhoto [[texture(13)]],
                            texture2d<float> wideNormals [[texture(14)]],
                            texture2d<float> wideShade [[texture(15)]], texture2d<float> older [[texture(16)]],
                            texture2d<float> newer [[texture(17)]], texture2d<float> caustics [[texture(20)]]) {
    Land land{basin, shore, falls};
    float3 world = in.offset + f.eye.xyz;
    world.y = in.lift;
    float2 at = world.xz;
    float range = length(in.offset);
    float footprint = range * f.up.w;
    float3 n = groundNormal(at, footprint, survey, land), broad = n;
    float3 seen = photo.sample(smooth_, at / farSpan + .5).rgb;
    float2 across = dfdx(at) / mountainSpan, down = dfdy(at) / mountainSpan;
    float beyond = outsideBasin(at);
    n = woodsNormal(n, at, footprint, range, woods);
    if (beyond > 0.) {
        seen =
            mix(seen, widePhoto.sample(smooth_, at / mountainSpan + .5, gradient2d(across, down)).rgb, beyond);
        n = normalize(mix(n, mountainNormal(at, footprint, wideNormals), beyond));
    }
    seen = fields(seen, world, broad, range, footprint);
    float2 here = standing(at, survey, cover, fallsCover);
    // Woods too far for single trees: the lidar's canopy, dark where the photograph shows conifers.
    here.x = max(here.x, smoothstep(3., 9., 40. * woods.sample(smooth_, at / farSpan + .5).r) * (1. - beyond));
    float3 leaves =
        mix(float3(.012, .026, .009), float3(.034, .060, .012), smoothstep(.03, .13, luminance(seen)));
    float grain = brokenNoise(at * .31);
    Covering on;
    on.cliff = cliffShare(n.y, grain);
    on.wood = saturate(here.x * 1.6 - .15);
    on.wet = here.y;
    on.beach =
        saturate(smoothstep(.95, .2, world.y + (grain - .5) * 1.1) * smoothstep(.55, .3, 1. - n.y) * 1.6);
    Surface s;
    s.albedo = mix(seen * .9, leaves, saturate(here.x));
    float bare = max(on.cliff, stony(seen, broad)) * (1. - saturate(here.x));
    if (bare > 0.)
        s.albedo = mix(s.albedo, limestone(seen, world, broad, footprint, colors), bare);
    s.roughness = .92;
    s.metal = 0.;
    s.leaf = 0.;
    s.coat = 0.;
    s.open = 1.;
    if (bare > 0. && range < 6000.)
        n = normalize(mix(n, cliffNormal(world, n, footprint, reliefs), bare));
    float far_ = smoothstep(500., 1400., range);
    if (far_ > 0. && footprint < 6.) {
        float leafy = smoothstep(.13, .07, luminance(seen)) * smoothstep(.0, .012, seen.g - seen.r) * far_;
        float3 crown = crowns(at);
        n = normalize(n + float3(crown.x, 0., crown.y) * leafy * 1.1 * smoothstep(6., 2., footprint));
        s.open *= mix(1., .45 + .75 * crown.z, leafy * smoothstep(6., 2., footprint));
    }
    s.normal = n;
    float near = smoothstep(1500., 500., range) * (1. - bare * smoothstep(150., 450., range)),
          roof = overhung(at, survey, cover, fallsCover);
    if (near > 0.) {
        Sample ground =
            bank(world, broad, dither(floor(in.clip.xy * .5), f.jitter.w), seen, on, colors, reliefs);
        // Stones darken and shine where the lake or a stream keeps them wet. Algae cover the bed below.
        float line = world.y + (grain - .5) * .12;
        // The wash climbs with the wind.
        float reach = .10 + .025 * f.wind.z;
        float wet =
            max(smoothstep(reach + .06, reach - .03, line), max(on.wet, f.air.w * mix(1., .6, on.wood)) * .9);
        ground.color *= mix(1., .45, wet);
        float slime = smoothstep(.02, -.5, line) * (.45 + .4 * brokenNoise(at * 1.7));
        ground.color = mix(ground.color, float3(.060, .064, .022) * (.6 + ground.relief.z), slime);
        // Deeper down, fine lake chalk settles between the stones.
        float silt = smoothstep(-1.5, -6., world.y + (grain - .5) * 3.) * (1. - on.cliff);
        ground.color = mix(ground.color, float3(.17, .165, .125), silt * .75);
        ground.relief.xy *= 1. - silt * .7;
        ground.roughness = mix(ground.roughness, mix(.25, .5, on.wood), wet * step(0., world.y));
        // Light under leaves has lost its blue.
        ground.color *= mix(float3(1.), float3(1.12, 1.08, .70), on.wood);
        s.albedo = mix(s.albedo, ground.color, near);
        s.roughness = mix(s.roughness, ground.roughness, near);
        float3 fine = bend(n, float3(1., 0., 0.), ground.relief.xy * float2(1., -1.) * .9, 1.);
        s.normal = normalize(mix(n, fine, near * saturate(1.2 - footprint * 4.)));
        s.open *= mix(1., (.5 + .5 * ground.relief.z) * mix(1., .25, roof), near);
    }
    // Gaps between crowns and gullies in rock see less of the sky than what stands above them.
    float hollow = groundHeight(at, max(footprint, 5.), survey, land) -
                   groundHeight(at, max(footprint * 4., 28.), survey, land) +
                   woodsLift(at, max(footprint, 5.), range, woods) -
                   woodsLift(at, max(footprint * 4., 28.), range, woods);
    s.open *= mix(1., clamp(.72 + hollow * .055, .22, 1.), smoothstep(300., 1200., range));
    detailFarGround(s, world, seen, saturate(here.x), range, footprint, f);
    float2 far = mix(farShadow(world, ridges), farShadow(world, wideShade, mountainSpan), beyond);
    float lit = far.x * nearShadow(in.offset, broad, in.clip.xy, f, shadow);
    s.open *= far.y;
    Shaded out;
    float3 c = shade(s, normalize(-in.offset),
                     lit * heightLight(world.y, f) * causticSun(world, range, f, caustics), f, sh, sky);
    c += s.albedo * lit * rippleLight(world, s.normal, range, f, caustics);
    c += s.albedo * leafLight(roof, f, sh) * far.x;
    // Light reaching the bed has crossed the water above it. Water.metal takes off the way back.
    if (world.y < 0.)
        c *= exp(float3(.30, .115, .105) * world.y);
    c = world.y < 0. ? c : behindClouds(throughAir(c, in.offset, air), in.offset, older, newer, f);
    out.color = float4(c, 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}

// Trace every place of a square survey towards the sun and around the horizon. `wide` takes over at its edge.
// Extents are lowest height, range, width and texel.
kernel void castRidges(constant Frame &f [[buffer(0)]], constant float4 &extent [[buffer(1)]],
                       constant float4 &wideExtent [[buffer(2)]], texture2d<float> survey [[texture(0)]],
                       texture2d<float> wide [[texture(1)]], texture2d<float, access::write> out [[texture(2)]],
                       uint2 at [[thread_position_in_grid]]) {
    float2 uv = (float2(at) + .5) / float2(out.get_width(), out.get_height());
    // `blur` is the width of a sample in metres.
    auto height = [&](float2 p, float blur) {
        return survey.sample(smooth_, p, level(log2(max(1., blur / extent.w)))).r * extent.y + extent.x;
    };
    float first = extent.z / 600.;
    float here = height(uv, 24.);
    float2 way = f.sun.xz / max(.001, length(f.sun.xz)) / extent.z;
    float climb = f.sun.y / max(.001, length(f.sun.xz)), ceiling = -1000., t = first;
    for (int i = 0; i < 170 && t < 36000.; ++i) {
        float2 p = uv + way * t;
        float blur = clamp(t / 66., 12., 96.);
        if (any(p < 0.) || any(p > 1.)) {
            p = (p - .5) * extent.z / wideExtent.z + .5;
            float h = wide.sample(smooth_, p, level(1.)).r * wideExtent.y + wideExtent.x;
            ceiling = max(ceiling, h - climb * t);
        } else
            ceiling = max(ceiling, height(p, blur) - climb * t);
        t *= 1.041;
    }
    // Once the sun is below the horizon, the Earth's own shadow climbs the slopes.
    float dip = min(0., f.sun.y + .004);
    ceiling = max(ceiling, dip * dip * .5 * 6.36e6 - (dip < 0. ? 0. : 1000.));
    float open = 0.;
    for (int k = 0; k < 12; ++k) {
        float a = (float(k) + .5) * pi / 6., most = 0., r = first;
        float2 step = float2(cos(a), sin(a)) / extent.z;
        for (int i = 0; i < 18; ++i, r *= 1.35)
            most = max(most, (height(uv + step * r, clamp(r / 33., 12., 192.)) - here) / r);
        open += 1. / (1. + most * most);
    }
    out.write(float4(ceiling, open / 12., 1., 1.), at);
}
