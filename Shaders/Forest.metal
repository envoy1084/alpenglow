#include "LeafPlace.h"
#include "Ground.h"

// Only what stands above the lake is mirrored.
constant bool mirrored [[function_constant(0)]];

constant int meshLevels = 4;
// Sprays fade as they turn edge on, well before they need the bark's grazing-angle filtering.
constexpr sampler spray(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(2));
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
                       device FlatArguments *pictures [[buffer(5)]], device Seen *seen [[buffer(6)]],
                       device atomic_uint &trees [[buffer(7)]], device const float4 *groups [[buffer(8)]],
                       texture2d<float> pyramid [[texture(0)]], texture2d<float> ridges [[texture(1)]]) {
    if (sight.share < 1. && hash(float2(id % 4099, id / 4099)) >= sight.share && plants[id].spare == 0)
        return;
    float4 patch = groups[id / 32];
    float3 where = patch.xyz - f.eye.xyz;
    where.y -= dot(where.xz, where.xz) / 1.272e7;
    for (int i = 0; i < 4; ++i)
        if (dot(sight.planes[i], float4(where, 1.)) < -patch.w)
            return;
    float depth = dot(sight.depth.xyz, where);
    if (depth < sight.span.x - patch.w || depth > sight.span.y + patch.w)
        return;
    Plant p = plants[id];
    // The two widest shadow cascades only draw pictures. The lower storey and the hedges have no atlas.
    bool shore = p.bank == 2, garden = p.bank == 3;
    float density = 1.;
    if (garden && sight.far.y == meshLevels)
        return;
    if (p.bank != 0 && !garden) {
        float blend = sight.far.y == meshLevels ? 1. : smoothstep(40., 60., distance(f.eye.xz, p.place.xz));
        density = shore ? 1. - blend : blend;
        if (density <= 0.)
            return;
    }
    Kind k = kinds[p.kind];
    Stance t = stand(p, k, f);
    // The lower boughs can hang below the foot on a steep slope. The large sprays
    // used at distance can also reach farther than the individual twigs.
    float floor = min(0., k.low * t.scale.y);
    float reach = length(float2(k.spread * t.scale.x, (p.height - floor) * .5)) + .2 + p.height * .016;
    float3 middle = t.offset + float3(0., (p.height + floor) * .5, 0.);
    for (int i = 0; i < 4; ++i)
        if (dot(sight.planes[i].xyz, middle) + sight.planes[i].w < -reach)
            return;
    float along = dot(sight.depth.xyz, middle);
    if (along < sight.span.x - reach || along > sight.span.y + reach)
        return;
    // What stands farther up the sun's rays comes from the next wider map.
    if (along > sight.depth.w)
        return;
    // Project the measured height. Changing detail must never move its own threshold.
    float size = length(float2(k.radius * t.scale.x, p.height * .5)) + .3;
    float away = max(length(t.offset + float3(0., p.height * .5, 0.)) - size * .5, .1) * sight.lens;
    if (p.height / away < sight.far.x)
        return;
    // A hedge fades into the lawn once it is three pixels high.
    if (garden) {
        density = smoothstep(.0024, .0036, p.height / away);
        if (density <= 0.)
            return;
    }
    bool scene = sight.far.y == 0.;
    if (scene && hidden(middle, reach, f, pyramid))
        return;
    // In the shade of a mountain nothing casts a shadow of its own.
    if (sight.near.x == 0. && farShadow(t.offset + f.eye.xyz + float3(0., p.height, 0.), ridges).x < .004)
        return;
    // Leaves are the same size on every tree, so only the coarser levels go by how large the tree is.
    float4 near = sight.near * mix(1., clamp(p.height / 24., garden ? .42 : .26, 1.35), float4(0., .5, 1., 1.));
    // Bank and garden plants have no picture. Keep the shadow cascade's own mesh level.
    int level = int(sight.far.y);
    int last = shore || garden ? min(int(sight.far.z), meshLevels - 1) : int(sight.far.z);
    while (level < last && away > near[level])
        ++level;
    auto picture = [&](uint row, float share) {
        device FlatArguments &d = pictures[row];
        uint at = atomic_fetch_add_explicit(&d.instances, 1, memory_order_relaxed);
        seen[d.offset + at] = {id, share};
    };
    auto list = [&](int l, float share) {
        if (l == meshLevels) {
            float limit = 305. * clamp(p.height / 24., .42, 1.35);
            if (scene && away > .88 * limit && away < limit) {
                float into = smoothstep(.88 * limit, limit, away);
                picture(0, into);
                picture(1, -into);
            } else {
                picture(uint(sight.far.x > 0. && away < limit), share);
            }
        } else {
            device DrawArguments &d = draws[p.kind * meshLevels + l];
            uint at = atomic_fetch_add_explicit(&d.instances, 1, memory_order_relaxed);
            seen[d.offset + at] = {id, share};
        }
    };
    float edge = level < last ? near[level] : INFINITY;
    float into = saturate((away / edge - 1. + sight.far.w) / max(sight.far.w, 1e-4));
    if (scene && level < meshLevels) {
        // An old crown can reach its picture during the change of planting.
        float share = level == meshLevels - 1 && into > 0. ? -(1. - density * (1. - into)) : density;
        uint at = atomic_fetch_add_explicit(&trees, 1, memory_order_relaxed);
        seen[at] = {id, share};
        // Opaque wood holds one level. The leaves on each bough fade separately.
        list(level, density);
        if (share < 0.)
            list(meshLevels, into * density);
        return;
    }
    if (sight.far.w == 0. || into <= 0.) {
        list(level, density);
        return;
    }
    list(level, -(1. - density * (1. - into)));
    list(level + 1, into * density);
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

vertex LeafPoint placeLeaf(uint id [[vertex_id]], uint instance [[instance_id]],
                           constant Frame &f [[buffer(0)]], const device TreeVertex *points [[buffer(1)]],
                           const device Plant *plants [[buffer(2)]], constant Kind *kinds [[buffer(3)]],
                           const device Seen *seen [[buffer(4)]], constant Survey &survey [[buffer(5)]],
                           texture2d<float> basin [[texture(0)]], texture2d<float> shore [[texture(1)]],
                           texture2d<float> falls [[texture(2)]]) {
    TreeVertex v = points[id];
    Seen one = seen[instance];
    Plant p = plants[one.plant];
    Kind k = kinds[p.kind];
    // Roots meet a different slope under every instance. The other end stays at its socket.
    bool bed = !isLeaf(v.tag.y) && v.tag.w > 127;
    float soil = 0.;
    if (bed || (!isLeaf(v.tag.y) && v.place.y < 2. && distance(p.place.xz, f.eye.xz) < 28.)) {
        Stance t = stand(p, k, f);
        if (bed)
            v.place.xz *= min(1., p.height * .5) / t.scale.x;
        float2 at = p.place.xz + t.out(float3(v.place) * t.scale.xyx).xz;
        float contact = 1. - smoothstep(19., 28., length(t.offset));
        soil = (groundHeight(at, .1, survey, Land{basin, shore, falls}) - p.place.y) * contact;
        if (bed) {
            float r = length(float2(v.uv));
            float height = .017 - .17 * smoothstep(.66, 1., r + .12 * (valueNoise(at * 5.) - .5));
            height -= .17 * smoothstep(11., 18., length(t.offset));
            v.place.y = (soil + height) / t.scale.y;
        } else if (v.tag.w > 0) {
            // On a steep bank a root goes into the ground on the upper side, and only so far down on the lower
            // one.
            float out = distance(at, p.place.xz);
            soil = clamp(soil, -1.1 * out, .45 * out);
            v.place.y += soil * (float(v.tag.w) / 125.) / t.scale.y;
        }
    }
    LeafIn a = leafVertex(v, one, p, k, f);
    if (bed)
        a.tint.x = -1.;
    else if (!isLeaf(v.tag.y))
        a.light.z -= half(soil / p.height);
    LeafPoint out;
    out.offset = a.offset;
    out.clip = a.clip;
    out.before = a.before;
    out.normal = a.normal;
    out.uv = a.uv;
    out.layer = a.layer;
    out.light = a.light;
    out.tint = a.tint;
    out.share = a.share;
    out.plant = a.plant;
    if (mirrored)
        out.above[0] = out.offset.y + f.eye.y + .01;
    return out;
}

// Whether a pixel falls outside the leaves, with their edges spread over jittered frames.
inline bool cutLeaf(float alpha, float lod, uint layer, float noise, constant float *cover) {
    float a = wholeLeaf(alpha, lod, layer, cover);
    float width = fwidth(a);
    // A bank cell contains one blade, so its edge still describes a single leaf.
    if (layer == bladeLayer)
        return (a - .5) / max(width * .70, .02) + .5 < noise;
    // Once a leaf is smaller than a pixel the map holds only how much of the pixel leaves fill. An edge
    // drawn round that would make one large leaf of the whole spray.
    float blur = smoothstep(2.5, 5., lod);
    // Few pixels of a nearly full or nearly empty one differ. Those would twinkle against a bright sky.
    return (a - .5) / mix(max(width, .02), .5, blur) + .5 < noise;
}

// What a leaf or a piece of bark is made of. False where the pixel falls beside it.
inline bool leafAt(LeafIn in, bool wood, constant Frame &f, constant float *cover, const device Plant *plants,
                   texture2d_array<float> colors, texture2d_array<float> reliefs, thread Foliage &a) {
    float noise = dither(in.clip.xy, f.jitter.w);
    bool leaf = isLeaf(in.layer);
    float4 color = colors.sample(spray, in.uv, in.layer, bias(finer));
    float lod = colors.calculate_unclamped_lod(spray, in.uv) + finer;
    // Asked of every pixel: the cut compares neighbours, and they must all have an answer.
    bool cut = cutLeaf(color.a, lod, in.layer, leafNoise(in.clip.xy, f.jitter.w), cover);
    // A flat spray seen along its edge would show as a bright streak. Close by, a card is one leaf, and a leaf
    // with holes would show the pattern they are drawn in.
    float3 plane = normalize(cross(dfdx(in.offset), dfdy(in.offset)));
    float away = length(in.offset), across = abs(dot(plane, in.offset)) / away;
    float afar = smoothstep(2., 7., away);
    float shown = leaf ? smoothstep(.03 * afar, mix(.02, .24, afar), across) : 1.;
    // Under an overhang the thin stems reach the lens with their leaves.
    bool fade = !wood || plants[in.plant].bank == 2;
    shown *= smoothstep(.28, .5, away);
    if (notMine(in.share, noise) || (!wood && leaf && cut) || (fade && fract(noise + .37) >= shown))
        return false;
    float4 relief = reliefs.sample(spray, in.uv, in.layer, bias(finer));
    if (wood) {
        float2 dx = dfdx(in.uv), dy = dfdy(in.uv);
        float3 n = normalize(float3(in.normal)), eye = normalize(-in.offset);
        float3 tangent = normalize(cross(dfdy(in.offset), n) * dx.x + cross(n, dfdx(in.offset)) * dy.x);
        float2 slide = float2(dot(eye, tangent), dot(eye, cross(n, tangent)));
        float2 at = in.uv + slide * ((relief.b - .5) * .009 / max(.35, dot(n, eye)));
        color = colors.sample(tiled, at, in.layer, gradient2d(dx, dy));
        relief = reliefs.sample(tiled, at, in.layer, gradient2d(dx, dy));
        // A scan is a metre or two high. A second look at it, turned over and shifted, takes turns with the
        // first so that no mark repeats up the trunk.
        float2 other = float2(-.77, .77) * at + float2(.37, .61) + fract(float(in.plant & 1023) * .618);
        float turn = smoothstep(.36, .60, brokenNoise(at * float2(1.7, .9) + float(in.plant & 63)));
        float4 again = reliefs.sample(tiled, other, in.layer, gradient2d(dx * .77, dy * .77));
        again.x = 1. - again.x;
        color = mix(color, colors.sample(tiled, other, in.layer, gradient2d(dx * .77, dy * .77)), turn);
        relief = mix(relief, again, turn);
        // Rain runs, dust and age leave some of a trunk paler than the rest.
        color.rgb *= mix(.70, 1.22, brokenNoise(at * float2(2.3, .45) + 11.));
    }
    float strength = leaf && plants[in.plant].bank == 2 ? .76 : 1.15;
    float3 normal = mapNormal(normalize(float3(in.normal)), in.offset, in.uv, (relief.xy * 2. - 1.) * strength);
    a.albedo = color.rgb * float3(in.tint);
    a.normal = normal;
    a.open = in.light.x;
    a.sunny = in.light.y;
    a.leafy = leaf ? relief.b : 0.;
    a.rough = relief.a;
    a.coherence = 1.;
    a.needles = false;
    if (!leaf) {
        // Weathered bark is greyer than the scans, which were taken of dry wood in full sun.
        a.albedo = mix(luminance(a.albedo) * float3(.98, 1., .95), a.albedo, .40) * .82;
        // Moss climbs the shaded, damp side of the trunk.
        float moss =
            saturate(brokenNoise(in.uv * float2(3., 5.)) * 1.7 - .45 - in.light.z * 1.6 - a.normal.z * .25);
        a.albedo = mix(a.albedo, float3(.033, .043, .014), moss * .8);
        float height = float(in.light.z) * plants[in.plant].height;
        float damp = 1. - smoothstep(.0, .25, height + .045 * moss);
        a.albedo = mix(a.albedo, a.albedo * float3(.34, .27, .19) + float3(.009, .006, .003), damp);
        a.rough = mix(a.rough, .89, damp);
    }
    return true;
}

fragment LeafPlace placeOnLeaf(LeafIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                               constant float *cover [[buffer(1)]], const device Plant *plants [[buffer(2)]],
                               constant Kind *kinds [[buffer(4)]], texture2d_array<float> colors [[texture(0)]],
                               texture2d_array<float> reliefs [[texture(1)]]) {
    Foliage a;
    if (!leafAt(in, false, f, cover, plants, colors, reliefs, a)) {
        discard_fragment();
        return {};
    }
    Plant p = plants[in.plant];
    a.needles = kinds[p.kind].conifer > 0.;
    return placed(a, shutIn(p, in.light.z), p.bank == 2,
                  screenMotion(f.clip * float4(in.offset, 1.), float4(in.before.xy, 0., in.before.z), f),
                  1. / in.clip.w);
}

// Light on the leaves that stay in sight, once for each pixel.
fragment Shaded paintLeaves(Screen screen [[stage_in]], LeafPlace in, constant Frame &f [[buffer(0)]],
                            device const float4 *sh [[buffer(3)]], texture3d<float> air [[texture(2)]],
                            texture2d<float> ridges [[texture(3)]], depth2d_array<float> shadow [[texture(4)]],
                            texture2d<float> sky [[texture(6)]], texture2d<float> nearLight [[texture(21)]],
                            texture2d<float> nearPlace [[texture(22)]],
                            texture2d<ushort> woodTiles [[texture(24)]],
                            texture2d<float> woodFloor [[texture(25)]],
                            texture3d<float> woodSky [[texture(26)]]) {
    if (in.mark.w >= 0.) {
        discard_fragment();
        return {};
    }
    LineOfSight eye = lineOfSight(screen.uv, float2(0.), f);
    float3 offset = eye.from - eye.way * in.mark.w;
    Near nigh = {float3(0.), 1., 1.};
    if (f.air.z <= 0.)
        nigh = nearTo(f.previous * float4(offset, 1.), f, nearLight, nearPlace);
    float shut;
    Foliage a = foliage(in, shut);
    Shelter shelter = shelterAt(offset + f.eye.xyz, Woodlight{woodTiles, woodFloor, woodSky});
    if (shelter.known)
        shut = shutBy(shelter, a.normal);
    bool shore = (uint(in.mark.z) & 1) != 0;
    float3 c = lightFoliage(a, shut, shore, nigh, offset, screen.clip.xy, f, sh, air, ridges, shadow, sky);
    return {float4(c, 1.), in.motion};
}

fragment Shaded paintWood(LeafIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                          constant float *cover [[buffer(1)]], const device Plant *plants [[buffer(2)]],
                          device const float4 *sh [[buffer(3)]], texture2d_array<float> colors [[texture(0)]],
                          texture2d_array<float> reliefs [[texture(1)]], texture3d<float> air [[texture(2)]],
                          texture2d<float> ridges [[texture(3)]], depth2d_array<float> shadow [[texture(4)]],
                          texture2d<float> sky [[texture(6)]], texture2d<float> nearLight [[texture(21)]],
                          texture2d<float> nearPlace [[texture(22)]],
                          texture2d_array<float> ground [[texture(7)]],
                          texture2d_array<float> earth [[texture(8)]],
                          texture2d<ushort> woodTiles [[texture(24)]],
                          texture2d<float> woodFloor [[texture(25)]],
                          texture3d<float> woodSky [[texture(26)]]) {
    Foliage a;
    if (!leafAt(in, true, f, cover, plants, colors, reliefs, a)) {
        discard_fragment();
        return {};
    }
    Plant p = plants[in.plant];
    if (in.tint.x < 0.) {
        float2 at = in.offset.xz + f.eye.xz;
        Spot patch = {at, dfdx(in.offset.xz), dfdy(in.offset.xz)};
        Sample leaves = matter(litter, patch, 1.8, at, ground, earth);
        float3 up = normalize(cross(dfdy(in.offset), dfdx(in.offset)));
        // Loose litter thins into the gravel. Stones and steep faces break the patch up.
        float edge = length(in.uv) + .56 * (brokenNoise(at * 6.) - .45) - .31 * (leaves.relief.z - .5);
        float kept = (1. - smoothstep(.04, .76, edge)) * smoothstep(.47, .9, abs(up.y));
        if (dither(in.clip.xy, f.jitter.w) > kept) {
            discard_fragment();
            return {};
        }
        a.normal = normalize(up * sign(up.y) + float3(leaves.relief.x, 0., leaves.relief.y) * .6);
        a.albedo = leaves.color * mix(.42, .77, smoothstep(.1, .85, length(in.uv)));
        a.rough = leaves.roughness;
    }
    float4 before = float4(in.before.xy, 0., in.before.z);
    Near nigh = nearTo(before, f, nearLight, nearPlace);
    Shelter shelter = shelterAt(in.offset + f.eye.xyz, Woodlight{woodTiles, woodFloor, woodSky});
    float shut = shelter.known ? shutBy(shelter, a.normal) : shutIn(p, in.light.z);
    float3 c = lightFoliage(a, shut, p.bank == 2, nigh, in.offset, in.clip.xy, f, sh, air, ridges, shadow, sky);
    return {float4(c, 1.), screenMotion(f.clip * float4(in.offset, 1.), before, f)};
}

struct CastPoint {
    float4 clip [[position]];
    float2 uv;
    uint layer [[flat]];
    float density [[flat]];
};

vertex CastPoint castLeaf(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &f [[buffer(0)]],
                          const device TreeVertex *points [[buffer(1)]],
                          const device Plant *plants [[buffer(2)]], constant Kind *kinds [[buffer(3)]],
                          constant ShadowView &view [[buffer(4)]], const device Seen *seen [[buffer(5)]]) {
    TreeVertex v = points[id];
    Plant p = plants[seen[instance].plant];
    Stance t = stand(p, kinds[p.kind], f);
    float3 local = float3(v.place) * t.scale.xyx;
    float3 past, moved = windOnTwig(v, local, t, p, f, past);
    float3 q = t.at(local) + moved - view.centre.xyz;
    CastPoint out;
    out.clip = onShadow(q, view);
    out.uv = float2(v.uv);
    out.layer = v.tag.y;
    out.density = seen[instance].share;
    return out;
}

fragment void cutCast(CastPoint in [[stage_in]], constant float *cover [[buffer(1)]],
                      texture2d_array<float> colors [[texture(0)]]) {
    if (in.density < 1. && dither(in.clip.xy, 0.) >= in.density)
        discard_fragment();
    if (isLeaf(in.layer)) {
        float alpha = colors.sample(spray, in.uv, in.layer).a;
        if (wholeLeaf(alpha, colors.calculate_unclamped_lod(spray, in.uv), in.layer, cover) < .5)
            discard_fragment();
    }
}
