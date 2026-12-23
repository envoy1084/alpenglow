#include "Caustics.h"
#include "Water.h"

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
                               texture2d<float> basin [[texture(0)]], texture2d<float> shore [[texture(1)]]) {
    float4 g = grid[id];
    float step = g.z, half_ = g.w;
    float2 centre = floor(f.eye.xz / (2. * step)) * 2. * step;
    float2 at = centre + g.xy;
    // Fold the rim of each ring onto the coarser ring outside it.
    float2 away = abs(g.xy);
    float fold = smoothstep(.72 * half_, .94 * half_, max(away.x, away.y));
    float2 coarse = (floor(at / (2. * step) + .5)) * 2. * step;
    at = mix(at, coarse, fold);
    float h = groundHeight(at, step * (1. + fold), survey, basin, shore);
    float range = distance(at, f.eye.xz);
    GroundPoint out;
    out.offset = float3(at.x, h - range * range / 1.272e7, at.y) - f.eye.xyz;
    out.lift = h;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(out.offset, 1.);
    out.above[0] = f.air.z > 0. ? h + .02 : 1.;
    return out;
}

inline float3 groundNormal(float2 at, float spacing, constant Survey &s, texture2d<float> basin,
                           texture2d<float> shore) {
    float e = max(spacing, max(abs(at.x), abs(at.y)) < s.shore.z * .47 ? s.shore.w : s.basin.w);
    float dx = groundHeight(at + float2(e, 0.), e, s, basin, shore) -
               groundHeight(at - float2(e, 0.), e, s, basin, shore);
    float dz = groundHeight(at + float2(0., e), e, s, basin, shore) -
               groundHeight(at - float2(0., e), e, s, basin, shore);
    return normalize(float3(-dx, 2. * e, -dz));
}

// Layers of the material arrays, in the order Game/Rendering/TerrainRenderer.swift loads them.
enum Matter { litter = 0, grass = 1, shingle = 2, rock = 3 };

struct Sample {
    float3 color;
    float3 relief; // slope XY and height
    float roughness;
};

// Two offset, rotated reads blended by noise hide the repeat.
inline Sample matter(int layer, float2 p, float2 seed, texture2d_array<float> colors,
                     texture2d_array<float> reliefs) {
    float pick = smoothstep(.35, .65, brokenNoise(seed * .13));
    float2 q = float2x2(.8, .6, -.6, .8) * p * .87 + 3.7;
    float4 a = colors.sample(tiled, p, layer), b = colors.sample(tiled, q, layer);
    float4 ra = reliefs.sample(tiled, p, layer), rb = reliefs.sample(tiled, q, layer);
    float w = saturate(pick + (rb.b - ra.b) * .8 * (1. - abs(pick * 2. - 1.)));
    Sample s;
    s.color = mix(a.rgb, b.rgb, w);
    float2 sa = ra.rg * 2. - 1., sb = float2x2(.8, -.6, .6, .8) * (rb.rg * 2. - 1.);
    s.relief = float3(mix(sa, sb, w), mix(ra.b, rb.b, w));
    s.roughness = mix(ra.a, rb.a, w);
    return s;
}

fragment Shaded paintGround(GroundIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                            constant Survey &survey [[buffer(2)]], device const float4 *sh [[buffer(3)]],
                            texture2d<float> basin [[texture(0)]], texture2d<float> shore [[texture(1)]],
                            texture2d<float> photo [[texture(2)]], texture2d<float> cover [[texture(3)]],
                            texture2d_array<float> colors [[texture(4)]],
                            texture2d_array<float> reliefs [[texture(5)]], texture2d<float> sky [[texture(6)]],
                            texture3d<float> air [[texture(7)]], texture2d<float> ridges [[texture(8)]],
                            depth2d_array<float> shadow [[texture(9)]], texture2d<float> canopy [[texture(10)]],
                            texture2d<float> caustics [[texture(20)]]) {
    float3 world = in.offset + f.eye.xyz;
    world.y = in.lift;
    float2 at = world.xz;
    float range = length(in.offset);
    float footprint = range * f.up.w;
    float3 n = groundNormal(at, footprint, survey, basin, shore);
    float3 seen = photo.sample(tiled, at / (3. * 8192.) + .5).rgb;
    float trees = cover.sample(smooth_, at / 4096. + .5).r;
    if (max(abs(at.x), abs(at.y)) > 2040.)
        trees = 0.;
    // Woods too far for single trees: the lidar's canopy, dark where the photograph shows conifers.
    trees = max(trees, smoothstep(3., 9., 40. * canopy.sample(smooth_, at / farSpan + .5).r));
    Surface s;
    float3 leaves =
        mix(float3(.012, .026, .009), float3(.034, .060, .012), smoothstep(.03, .13, luminance(seen)));
    s.albedo = mix(seen * .9, leaves, trees);
    s.normal = n;
    s.roughness = .92;
    s.metal = 0.;
    s.leaf = 0.;
    s.coat = 0.;
    s.open = 1.;
    float near = smoothstep(1500., 500., range);
    if (near > 0.) {
        float steep = 1. - n.y;
        float grain = brokenNoise(at * .31);
        float beach = smoothstep(1.1, .25, world.y + (grain - .5) * .8) * smoothstep(.55, .3, steep);
        float cliff = smoothstep(.28, .42, steep + (grain - .5) * .16);
        float wood = saturate(trees * 1.6 - .15);
        float2 side = abs(n.x) > abs(n.z) ? world.zy : world.xy;
        Sample ground = matter(wood > .5 ? litter : grass, at / 2.1, at, colors, reliefs);
        float3 tangent = float3(1., 0., 0.);
        // The photograph sets the broad colour of open ground and the material its grain.
        float3 mean = colors.sample(tiled, at, int(grass), level(12)).rgb;
        if (wood <= .5)
            ground.color *= mix(float3(1.), clamp(seen / max(mean, .02), .35, 2.4), .75);
        else
            ground.color = mix(ground.color * float3(.42, .46, .5), float3(.020, .032, .009),
                               smoothstep(.35, .65, brokenNoise(at * .21 + 5.)) * .8);
        Sample stones = matter(shingle, at / 1.3, at, colors, reliefs);
        Sample crag = matter(rock, side / 5.5, side, colors, reliefs);
        float3 moss = float3(.035, .055, .014);
        crag.color = mix(float3(luminance(crag.color)), crag.color, .35) * float3(.29, .30, .305);
        // Water has drawn dark streaks down the walls.
        crag.color *= mix(.55, 1.1, smoothstep(.3, .6, brokenNoise(side * float2(.35, .035) + 3.)));
        crag.color = mix(crag.color, moss, saturate(n.y * 1.5 - .55 + (grain - .5)) * .7);
        // Where the wood comes down to the lake, the stones are dark with moss and fallen leaves.
        // Leaves hang over the stones there, whatever the lidar says of the ground beside them.
        float shaded = smoothstep(1., 5., 40. * canopy.sample(smooth_, at / farSpan + .5, level(1.5)).r);
        stones.color = mix(stones.color, luminance(stones.color) * float3(.26, .27, .19), max(shaded, wood));
        beach = saturate(beach * 1.6 + (stones.relief.z - ground.relief.z) * beach * (1. - beach) * 3.);
        ground.color = mix(ground.color, stones.color, beach);
        ground.relief = mix(ground.relief, stones.relief, beach);
        ground.roughness = mix(ground.roughness, stones.roughness, beach);
        ground.color = mix(ground.color, crag.color, cliff);
        ground.relief = mix(ground.relief, crag.relief, cliff);
        ground.roughness = mix(ground.roughness, crag.roughness, cliff);
        // Stones darken and shine where the lake keeps them wet. Algae green the bed below.
        // The wash climbs with the wind. Above its reach the stones dry in a ragged line.
        float reach = .03 + .045 * f.wind.z * .55 + f.air.w * 3.;
        float wet = smoothstep(reach + .05, reach - .02, world.y + (stones.relief.z - .5) * .05 - grain * .04);
        ground.color *= mix(1., .48, wet);
        ground.color = mix(ground.color, float3(.10, .10, .045), smoothstep(-.1, -1.2, world.y) * .5);
        ground.roughness = mix(ground.roughness, mix(.28, .75, shaded), wet * step(0., world.y));
        s.albedo = mix(s.albedo, ground.color, near);
        s.roughness = mix(s.roughness, ground.roughness, near);
        float3 fine = bend(n, tangent, ground.relief.xy * float2(1., -1.) * .8, 1.);
        s.normal = normalize(mix(n, fine, near * saturate(1.2 - footprint * 4.)));
        s.open = mix(1.,
                     (.55 + .45 * ground.relief.z) * mix(1., .30, wood * smoothstep(.2, 2., world.y)) *
                         mix(1., .22, shaded * beach),
                     near);
    }
    // Gaps between crowns and gullies in rock see less of the sky than what stands above them.
    float hollow = groundHeight(at, max(footprint, 5.), survey, basin, shore) -
                   groundHeight(at, max(footprint * 4., 28.), survey, basin, shore);
    s.open *= mix(1., clamp(.72 + hollow * .055, .22, 1.), smoothstep(300., 1200., range));
    float2 far = farShadow(world, ridges);
    float lit = far.x * nearShadow(in.offset, n, in.clip.xy, f, shadow);
    s.open *= far.y;
    Shaded out;
    float3 c = shade(s, normalize(-in.offset),
                     lit * heightLight(world.y, f) * causticSun(world, range, f, caustics), f, sh, sky);
    c += s.albedo * lit * rippleLight(world, s.normal, range, f, caustics);
    // Light reaching the bed has crossed the water above it. Water.metal takes off the way back.
    if (world.y < 0.)
        c *= exp(float3(.30, .115, .105) * world.y);
    out.color = float4(world.y < 0. ? c : throughAir(c, in.offset, air), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}

// Trace every place towards the sun and around the horizon, over the whole basin.
kernel void castRidges(constant Frame &f [[buffer(0)]], constant Survey &survey [[buffer(1)]],
                       texture2d<float> basin [[texture(0)]],
                       texture2d<float, access::write> out [[texture(1)]],
                       uint2 at [[thread_position_in_grid]]) {
    float2 uv = (float2(at) + .5) / float2(out.get_width(), out.get_height());
    auto height = [&](float2 p, float lod) {
        return basin.sample(smooth_, p, level(lod)).r * survey.basin.y + survey.basin.x;
    };
    float here = height(uv, 2.);
    float2 way = f.sun.xz / max(.001, length(f.sun.xz)) / farSpan;
    float climb = f.sun.y / max(.001, length(f.sun.xz)), ceiling = -1000., t = 40.;
    for (int i = 0; i < 160 && t < 14000.; ++i) {
        float2 p = uv + way * t;
        if (any(p < 0.) || any(p > 1.))
            break;
        ceiling = max(ceiling, height(p, clamp(log2(t / 400.), 1., 4.)) - climb * t);
        t *= 1.036;
    }
    // Once the sun is below the horizon, the Earth's own shadow climbs the slopes.
    float dip = min(0., f.sun.y + .004);
    ceiling = max(ceiling, dip * dip * .5 * 6.36e6 - (dip < 0. ? 0. : 1000.));
    float open = 0.;
    for (int k = 0; k < 12; ++k) {
        float a = (float(k) + .5) * pi / 6., most = 0., r = 40.;
        float2 step = float2(cos(a), sin(a)) / farSpan;
        for (int i = 0; i < 18; ++i, r *= 1.35)
            most = max(most, (height(uv + step * r, clamp(log2(r / 200.), 1., 5.)) - here) / r);
        open += 1. / (1. + most * most);
    }
    out.write(float4(ceiling, open / 12., 1., 1.), at);
}
