#include "Forest.h"

// Mirrors `ForestRenderer.Sight`.
struct Sight {
    float4 planes[4]; // facing in, from the eye
    float4 near;      // distances at which levels 1, 2, 3 and the picture take over
    float4 far;       // least size over distance, first level, last level, share of a band spent fading
    float4 depth;     // towards the sun
    float2 span;      // metres along it between which plants count
    float lens;       // how much larger this view shows things than the one the distances are for
};

constant int meshLevels = 4;

struct DrawArguments {
    uint count;
    atomic_uint instances;
    uint first;
    uint base;
    uint offset;
};

struct FlatArguments {
    uint count;
    atomic_uint instances;
    uint first, offset;
};

// Every plant against one view: skip it, or list it at the level its size on screen asks for.
kernel void findPlants(uint id [[thread_position_in_grid]], constant Frame &f [[buffer(0)]],
                       const device Plant *plants [[buffer(1)]], constant Kind *kinds [[buffer(2)]],
                       constant Sight &sight [[buffer(3)]], device DrawArguments *draws [[buffer(4)]],
                       device FlatArguments &pictures [[buffer(5)]], device Seen *seen [[buffer(6)]]) {
    Plant p = plants[id];
    Kind k = kinds[p.kind];
    Stance t = stand(p, k, f);
    float reach = length(float2(k.radius * t.scale.x, p.height * .5)) + .3;
    float3 middle = t.offset + float3(0., p.height * .5, 0.);
    for (int i = 0; i < 4; ++i)
        if (dot(sight.planes[i].xyz, middle) + sight.planes[i].w < -reach)
            return;
    float along = dot(sight.depth.xyz, middle);
    if (along < sight.span.x - reach || along > sight.span.y + reach)
        return;
    float away = max(length(middle) - reach * .5, .1) * sight.lens;
    if (p.height / away < sight.far.x)
        return;
    // Leaves are the same size on every tree, so only the coarser levels go by how large the tree is.
    float4 near = sight.near * mix(1., clamp(p.height / 24., .75, 1.3), float4(0., .5, 1., 1.));
    int level = int(sight.far.y), last = int(sight.far.z);
    while (level < last && away > near[level])
        ++level;
    auto list = [&](int l, float share) {
        if (l == meshLevels) {
            uint at = atomic_fetch_add_explicit(&pictures.instances, 1, memory_order_relaxed);
            seen[pictures.offset + at] = {id, share};
        } else {
            device DrawArguments &d = draws[p.kind * meshLevels + l];
            uint at = atomic_fetch_add_explicit(&d.instances, 1, memory_order_relaxed);
            seen[d.offset + at] = {id, share};
        }
    };
    float edge = level < last ? near[level] : INFINITY;
    float into = saturate((away / edge - 1. + sight.far.w) / max(sight.far.w, 1e-4));
    if (sight.far.w == 0. || into <= 0.) {
        list(level, 1.);
        return;
    }
    list(level, -into);
    list(level + 1, into);
}

struct LeafPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float3 tint;
    float2 uv;
    float open, sunny, rise;
    float share [[flat]];
    uint layer [[flat]];
    uint plant [[flat]];
    float above [[clip_distance]][1];
};

struct LeafIn {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float3 tint;
    float2 uv;
    float open, sunny, rise;
    float share [[flat]];
    uint layer [[flat]];
    uint plant [[flat]];
};

vertex LeafPoint placeLeaf(uint id [[vertex_id]], uint instance [[instance_id]],
                           constant Frame &f [[buffer(0)]], const device TreeVertex *points [[buffer(1)]],
                           const device Plant *plants [[buffer(2)]], constant Kind *kinds [[buffer(3)]],
                           const device Seen *seen [[buffer(4)]]) {
    TreeVertex v = points[id];
    Seen one = seen[instance];
    Plant p = plants[one.plant];
    Kind k = kinds[p.kind];
    Stance t = stand(p, k, f);
    float3 local = float3(v.place) * t.scale.xyx, spot = t.offset + t.out(local);
    float limb = float(v.tag.z) / 255.;
    LeafPoint out;
    out.offset = spot + sway(local, limb, p, t, f.eye.w, f);
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(spot + sway(local, limb, p, t, f.eye.w - f.wake.w, f), 1.);
    out.normal = t.out(unfold(short2(v.normal)));
    out.uv = float2(v.uv);
    out.layer = v.tag.y;
    out.open = float(v.tag.x) / 255.;
    out.sunny = seeOut(float4(v.view) / 255., t.in(f.sun.xyz));
    out.tint = v.tag.y < firstBark ? leafTint(p, k, float(v.tag.w) / 255.) : barkTint(limb);
    out.rise = float(v.place.y) / k.height;
    out.share = one.share;
    out.plant = one.plant;
    out.above[0] = f.air.z > 0. ? out.offset.y + f.eye.y + .01 : 1.;
    return out;
}

// Whether a pixel falls outside the leaves, with their edges spread over jittered frames.
inline bool cutLeaf(float alpha, float lod, uint layer, float noise, constant float *cover) {
    float a = wholeLeaf(alpha, lod, layer, cover);
    return (a - .5) / max(fwidth(a), .02) + .5 < noise;
}

fragment Shaded paintLeaf(LeafIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                          constant float *cover [[buffer(1)]], const device Plant *plants [[buffer(2)]],
                          device const float4 *sh [[buffer(3)]], texture2d_array<float> colors [[texture(0)]],
                          texture2d_array<float> reliefs [[texture(1)]], texture3d<float> air [[texture(2)]],
                          texture2d<float> ridges [[texture(3)]], depth2d_array<float> shadow [[texture(4)]]) {
    float noise = dither(in.clip.xy, f.jitter.w);
    bool leaf = in.layer < firstBark;
    float4 color = colors.sample(tiled, in.uv, in.layer, bias(finer));
    float lod = colors.calculate_unclamped_lod(tiled, in.uv) + finer;
    // Asked of every pixel: the cut compares neighbours, and they must all have an answer.
    bool cut = cutLeaf(color.a, lod, in.layer, fract(noise * 7.13), cover);
    // A flat spray seen along its edge would show as a bright streak.
    float3 plane = normalize(cross(dfdx(in.offset), dfdy(in.offset)));
    float away = length(in.offset), across = abs(dot(plane, in.offset)) / away;
    float shown = leaf ? smoothstep(.03, .24, across) : 1.;
    // What touches the lens would fill the picture.
    shown *= smoothstep(.45, .85, away);
    if (notMine(in.share, noise) || (leaf && cut) || fract(noise * 3.37 + .5) >= shown)
        discard_fragment();
    float4 relief = reliefs.sample(tiled, in.uv, in.layer, bias(finer));
    Foliage a;
    a.albedo = color.rgb * in.tint;
    a.normal = mapNormal(normalize(in.normal), in.offset, in.uv, (relief.xy * 2. - 1.) * 1.15);
    a.open = in.open;
    a.sunny = in.sunny;
    a.leafy = leaf ? relief.b : 0.;
    a.rough = relief.a;
    if (!leaf) {
        // Moss climbs the shaded, damp side of the trunk.
        float moss =
            saturate(brokenNoise(in.uv * float2(3., 5.)) * 1.7 - .45 - in.rise * 1.6 - a.normal.z * .25);
        a.albedo = mix(a.albedo, float3(.030, .048, .012), moss * .8);
    }
    Shaded out;
    out.color = float4(
        lightFoliage(a, plants[in.plant], in.rise, in.offset, in.clip.xy, f, sh, air, ridges, shadow), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}

struct CastPoint {
    float4 clip [[position]];
    float2 uv;
    uint layer [[flat]];
};

vertex CastPoint castLeaf(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &f [[buffer(0)]],
                          const device TreeVertex *points [[buffer(1)]],
                          const device Plant *plants [[buffer(2)]], constant Kind *kinds [[buffer(3)]],
                          constant ShadowView &view [[buffer(4)]], const device Seen *seen [[buffer(5)]]) {
    TreeVertex v = points[id];
    Plant p = plants[seen[instance].plant];
    Stance t = stand(p, kinds[p.kind], f);
    float3 local = float3(v.place) * t.scale.xyx;
    float3 q = t.offset + t.out(local) + sway(local, float(v.tag.z) / 255., p, t, f.eye.w, f) - view.centre.xyz;
    CastPoint out;
    out.clip = onShadow(q, view);
    out.uv = float2(v.uv);
    out.layer = v.tag.y;
    return out;
}

fragment void cutCast(CastPoint in [[stage_in]], constant float *cover [[buffer(1)]],
                      texture2d_array<float> colors [[texture(0)]]) {
    if (in.layer < firstBark) {
        float alpha = colors.sample(tiled, in.uv, in.layer).a;
        if (cutLeaf(alpha, colors.calculate_unclamped_lod(tiled, in.uv), in.layer, .5, cover))
            discard_fragment();
    }
}
