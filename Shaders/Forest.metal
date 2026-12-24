#include "Near.h"
#include "Forest.h"

// Mirrors `ForestRenderer.Sight`.
struct Sight {
    float4 planes[4]; // facing in, from the eye
    float4 near;      // distances at which levels 1, 2, 3 and the picture take over
    float4 far;       // least size over distance, first level, last level, share of a band spent fading
    float4 depth;     // towards the sun
    float2 span;      // metres along it between which plants count
    float lens;       // how much larger this view shows things than the one the distances are for
    float share;      // of the plants that stand
};

// Only what stands above the lake is mirrored.
constant bool mirrored [[function_constant(0)]];

constant int meshLevels = 4;
// The finest levels are drawn part by part, less those out of view.
constant int kindCount = 16, partLevels = 2, partCount = 25;
// How many plants of a kind a list of parts has room for. Few stand that near.
constant uint partRoom = 1024;

// A part of a tree, in tree axes: middle and reach.
struct TreePart {
    float4 bounds;
};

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
                       device FlatArguments &pictures [[buffer(5)]], device Seen *seen [[buffer(6)]],
                       constant TreePart *parts [[buffer(7)]]) {
    if (sight.share < 1. && hash(float2(id % 4099, id / 4099)) >= sight.share)
        return;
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
        } else if (l < partLevels) {
            float2 toEye = -normalize(t.offset.xz + 1e-3);
            for (int i = 0; i < partCount; ++i) {
                int base = p.kind * partLevels * partCount + i;
                float4 b = parts[base + l * partCount].bounds;
                if (b.w <= 0.)
                    continue;
                float3 spot = t.offset + t.out(b.xyz * t.scale.xyx);
                float wide = b.w * max(t.scale.x, t.scale.y) + .3;
                bool out = false;
                for (int side = 0; side < 4; ++side)
                    out |= dot(sight.planes[side].xyz, spot) + sight.planes[side].w < -wide;
                if (out)
                    continue;
                // What grows on the far side shows only through gaps.
                float2 from = spot.xz - t.offset.xz;
                int fit = l == 0 && i > 0 && dot(from, toEye) < -.3 * k.radius * t.scale.x &&
                                  parts[base + partCount].bounds.w > 0.
                              ? 1
                              : l;
                device DrawArguments &d = draws[base + fit * partCount];
                if (atomic_load_explicit(&d.instances, memory_order_relaxed) >= partRoom - 64)
                    continue;
                uint at = atomic_fetch_add_explicit(&d.instances, 1, memory_order_relaxed);
                seen[d.offset + at] = {id, share};
            }
        } else {
            device DrawArguments &d =
                draws[kindCount * partLevels * partCount + p.kind * (meshLevels - partLevels) + l - partLevels];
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

// Millions of these are made each frame, so they are kept small.
struct LeafPoint {
    float4 clip [[position]];
    float3 before; // x, y and w of the place on the last screen
    float3 offset;
    half3 normal;
    half3 tint;
    float2 uv;
    half3 light; // openness, sun, height in the tree
    float share [[flat]];
    ushort layer [[flat]];
    uint plant [[flat]];
    float above [[clip_distance, function_constant(mirrored)]][1];
};

struct LeafIn {
    float4 clip [[position]];
    float3 before;
    float3 offset;
    half3 normal;
    half3 tint;
    float2 uv;
    half3 light;
    float share [[flat]];
    ushort layer [[flat]];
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
    float3 past, moved = sway(local, limb, p, t, f, past);
    out.offset = spot + moved;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = (f.previous * float4(spot + past, 1.)).xyw;
    out.normal = half3(t.out(unfold(short2(v.normal))));
    out.uv = float2(v.uv);
    out.layer = v.tag.y;
    out.light = half3(float(v.tag.x) / 255., seeOut(float4(v.view) / 255., t.in(f.sun.xyz)),
                      float(v.place.y) / k.height);
    out.tint = half3(v.tag.y < firstBark ? leafTint(p, k, float(v.tag.w) / 255.) : barkTint(limb));
    out.share = one.share;
    out.plant = one.plant;
    if (mirrored)
        out.above[0] = out.offset.y + f.eye.y + .01;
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
                          texture2d<float> ridges [[texture(3)]], depth2d_array<float> shadow [[texture(4)]],
                          texture2d<float> nearLight [[texture(21)]],
                          texture2d<float> nearPlace [[texture(22)]]) {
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
    float4 relief = reliefs.sample(tiled, in.uv, in.layer, bias(finer));
    float3 normal = mapNormal(normalize(float3(in.normal)), in.offset, in.uv, (relief.xy * 2. - 1.) * 1.15);
    // Most of a spray is empty. Leaving here spares those pixels all that follows.
    if (notMine(in.share, noise) || (leaf && cut) || fract(noise * 3.37 + .5) >= shown) {
        discard_fragment();
        return {};
    }
    Foliage a;
    a.albedo = color.rgb * float3(in.tint);
    a.normal = normal;
    a.open = in.light.x;
    a.sunny = in.light.y;
    a.leafy = leaf ? relief.b : 0.;
    a.rough = relief.a;
    if (!leaf) {
        // Moss climbs the shaded, damp side of the trunk.
        float moss =
            saturate(brokenNoise(in.uv * float2(3., 5.)) * 1.7 - .45 - in.light.z * 1.6 - a.normal.z * .25);
        a.albedo = mix(a.albedo, float3(.030, .048, .012), moss * .8);
    }
    Shaded out;
    out.color = float4(lightFoliage(a, plants[in.plant],
                                    nearTo(float4(in.before.xy, 0., in.before.z), f, nearLight, nearPlace),
                                    in.light.z, in.offset, in.clip.xy, f, sh, air, ridges, shadow),
                       1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), float4(in.before.xy, 0., in.before.z), f);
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
    float3 past, moved = sway(local, float(v.tag.z) / 255., p, t, f, past);
    float3 q = t.offset + t.out(local) + moved - view.centre.xyz;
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
        if (wholeLeaf(alpha, colors.calculate_unclamped_lod(tiled, in.uv), in.layer, cover) < .5)
            discard_fragment();
    }
}
