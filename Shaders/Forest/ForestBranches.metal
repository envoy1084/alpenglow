#include "ForestLeaf.h"

constant uint silverFir = 7;
// Layers from here on hold four pictures each.
constant uint firstPictured = gardenLayer + 5;

struct Branch {
    float4 bounds;
    uint4 first, count;
};

struct Sprays {
    uint first;
    ushort count;
    half share;
};

struct Boughs {
    uint plant;
    Sprays runs[1024];
};

[[object, max_total_threads_per_threadgroup(32), max_total_threadgroups_per_mesh_grid(1024)]]
void chooseBoughs(object_data Boughs &out [[payload]], mesh_grid_properties grid,
                  uint lane [[thread_index_in_threadgroup]], uint2 group [[threadgroup_position_in_grid]],
                  constant Frame &f [[buffer(0)]], device const Branch *branches [[buffer(1)]],
                  device const Plant *plants [[buffer(2)]], constant Kind *kinds [[buffer(3)]],
                  device const Seen *visible [[buffer(4)]], constant Sight &sight [[buffer(5)]],
                  texture2d<float> pyramid [[texture(0)]]) {
    Seen one = visible[group.x];
    Plant p = plants[one.plant];
    Kind k = kinds[p.kind];
    if (group.y * 32 >= k.count) {
        if (lane == 0)
            grid.set_threadgroups_per_grid(uint3(0, 1, 1));
        return;
    }
    uint i = group.y * 32 + lane;
    Stance t = stand(p, k, f);
    Branch b = branches[k.start + min(i, k.count - 1)];
    float3 centre = t.at(b.bounds.xyz * t.scale.xyx);
    float radius = b.bounds.w * max(t.scale.x, t.scale.y) + .12 + p.height * .016;
    if (p.spare && p.bank != 3)
        radius += 1.32;
    bool show = i < k.count;
    for (int j = 0; j < 4; ++j)
        show &= dot(sight.planes[j], float4(centre, 1.)) >= -radius;
    if (show && hidden(centre, radius, f, pyramid))
        show = false;

    // A small tree seen through a telephoto lens still needs its near twigs. A branch on the far
    // side can already use whole sprays. Stagger the fades so the crown never changes all at once.
    float away = max(.01, length(centre) - radius * .45) * f.up.w * 1103. / clamp(t.scale.y, .45, 1.45);
    away *= .89 + .22 * hash(float2(i, p.heading));
    uint level = uint(away > sight.near.x) + uint(away > sight.near.y) + uint(away > sight.near.z);
    float fade = level < 3 && one.share == 1. ? smoothstep(.87, 1., away / sight.near[level]) : 0.;
    // A twig can occupy half the picture under the bank. Bend and cup it there.
    // Once the bow is smaller than a pixel the two original wings suffice.
    bool curved = level == 0 && length(centre) - radius < 4.5;
    uint batch = curved ? 30 : 96;
    uint first = show ? (b.count[level] + batch - 1) / batch : 0;
    uint next = show && fade > 0. ? (b.count[min(level + 1, 3u)] + 95) / 96 : 0;
    uint start = simd_prefix_exclusive_sum(first + next);
    uint total = simd_sum(first + next);
    if (lane == 0) {
        out.plant = one.plant;
        grid.set_threadgroups_per_grid(uint3(total, 1, 1));
    }
    for (uint j = 0; j < first + next; ++j) {
        uint l = level + uint(j >= first);
        uint step = j < first ? batch : 96;
        uint skip = (j < first ? j : j - first) * step;
        half share = half(fade > 0. ? (j < first ? -fade : fade) : one.share);
        ushort count = ushort(min(step, b.count[l] - skip));
        out.runs[start + j] = {b.first[l] + skip, ushort(count | (step == 30 ? 0x8000 : 0)), share};
    }
}

// A folded twig has two wings sharing a stem. A spray, or a twig from a few steps away, has one quad. Both fit
// evenly into 96 lanes.
using LeafMesh = metal::mesh<LeafIn, void, 150, 200, topology::triangle>;

// Two wings share the stem. Five rows of cells let the tip droop and each blade turn
// away from the midrib. The bend decays continuously before the mesh switches back.
inline TreeVertex blade(device const TreeVertex *twig, uint at, float curl) {
    uint row = at / 5, column = at % 5, wing = min(column / 2, 1u);
    float u = float(column - 2 * wing) * .5, v = float(row) * .2;
    TreeVertex a = twig[wing * 2], b = twig[wing * 2 + 1], c = twig[wing * 2 + 2], d = twig[wing * 2 + 3];
    float3 root = mix(float3(a.place), float3(c.place), u);
    float3 tip = mix(float3(b.place), float3(d.place), u);
    float3 n = normalize(mix(mix(unfold(short2(a.normal)), unfold(short2(c.normal)), u),
                             mix(unfold(short2(b.normal)), unfold(short2(d.normal)), u), v));
    float3 along = tip - root, across = normalize(float3(c.place) - float3(a.place));
    float bow = v * (1. - v), cup = u * (1. - u);
    float twist = (float(a.tag.w) / 255. - .5) * (float(column) - 2.);
    bool fir = a.tag.y % firstTwig == silverFir;
    float bend = (fir ? .29 : .135) + .18 * twist;
    a.place = packed_float3(mix(root, tip, v) + n * (curl * length(along) * (bow * bend - cup * .07)));
    n = normalize(n - curl * (normalize(along) * ((1. - 2. * v) * bend) - across * (.11 * (1. - 2. * u))));
    a.normal = packed_short2(short2(fold(n) * 32767.));
    a.uv = half2(mix(float(a.uv.x), float(c.uv.x), u), mix(float(a.uv.y), float(b.uv.y), v));
    a.tag.x = uchar(mix(mix(float(a.tag.x), float(c.tag.x), u), mix(float(b.tag.x), float(d.tag.x), u), v));
    a.view = uchar4(mix(mix(float4(a.view), float4(c.view), u), mix(float4(b.view), float4(d.view), u), v));
    return a;
}

inline void bendTwig(LeafMesh mesh, uint lane, Sprays run, uint index, Plant p, Kind k,
                     device const TreeVertex *points, constant Frame &f) {
    uint twigs = uint(run.count & 0x7fff) / 6;
    if (lane == 0)
        mesh.set_primitive_count(twigs * 40);
    Stance t = stand(p, k, f);
    for (uint i = lane; i < twigs * 30; i += 96) {
        device const TreeVertex *twig = points + run.first + (i / 30) * 6;
        float3 root = t.at(float3(twig[2].place) * t.scale.xyx);
        float curl = 1. - smoothstep(1.8, 4.5, length(root));
        mesh.set_vertex(i, leafVertex(blade(twig, i % 30, curl), Seen{index, float(run.share)}, p, k, f));
    }
    for (uint i = lane; i < twigs * 20; i += 96) {
        uint base = i / 20 * 30 + i % 20 / 4 * 5 + i % 4;
        mesh.set_index(6 * i, base);
        mesh.set_index(6 * i + 1, base + 1);
        mesh.set_index(6 * i + 2, base + 5);
        mesh.set_index(6 * i + 3, base + 1);
        mesh.set_index(6 * i + 4, base + 6);
        mesh.set_index(6 * i + 5, base + 5);
    }
}

[[mesh, max_total_threads_per_threadgroup(96)]]
void spreadLeaves(LeafMesh mesh, const object_data Boughs &boughs [[payload]],
                  uint lane [[thread_index_in_threadgroup]], uint group [[threadgroup_position_in_grid]],
                  constant Frame &f [[buffer(0)]], device const TreeVertex *points [[buffer(1)]],
                  device const Plant *plants [[buffer(2)]], constant Kind *kinds [[buffer(3)]]) {
    Sprays run = boughs.runs[group];
    if (run.count & 0x8000) {
        Plant p = plants[boughs.plant];
        bendTwig(mesh, lane, run, boughs.plant, p, kinds[p.kind], points, f);
        return;
    }
    // A blade has the same fold as a twig, but its stem sits in one of four atlas columns. So do flowers and
    // vegetables.
    uint layer = points[run.first].tag.y;
    bool folded = layer == bladeLayer || layer >= firstPictured ||
                  (layer >= firstTwig && points[run.first + 2].uv.x == .5h);
    uint count = uint(run.count);
    uint quads = folded ? count / 3 : count / 4;
    if (lane == 0)
        mesh.set_primitive_count(quads * 2);
    if (lane < count) {
        Plant p = plants[boughs.plant];
        Seen one = {boughs.plant, float(run.share)};
        TreeVertex v = points[run.first + lane];
        if (v.tag.y == silverFir) {
            // The tips of alternate silver fir fans roll down or up across the stem.
            float twist = (float(v.tag.w) / 255. - .5) * (float(v.uv.x) - .5) * (1. - float(v.uv.y));
            float range = distance(float3(p.place), f.eye.xyz);
            v.place.y += .36 * twist * (1. - smoothstep(26., 52., range));
        }
        mesh.set_vertex(lane, leafVertex(v, one, p, kinds[p.kind], f));
    }
    if (lane < quads) {
        uint q = folded ? lane / 2 * 6 + lane % 2 * 2 : lane * 4;
        mesh.set_index(lane * 6, q);
        mesh.set_index(lane * 6 + 1, q + 1);
        mesh.set_index(lane * 6 + 2, q + 2);
        mesh.set_index(lane * 6 + 3, q + 1);
        mesh.set_index(lane * 6 + 4, q + 3);
        mesh.set_index(lane * 6 + 5, q + 2);
    }
}
