#include "ForestLeaf.h"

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
    Sprays runs[512];
};

[[object, max_total_threads_per_threadgroup(32), max_total_threadgroups_per_mesh_grid(512)]]
void chooseBoughs(object_data Boughs &out [[payload]], mesh_grid_properties grid,
                  uint lane [[thread_index_in_threadgroup]], uint2 group [[threadgroup_position_in_grid]],
                  constant Frame &f [[buffer(0)]], device const Branch *branches [[buffer(1)]],
                  device const Plant *plants [[buffer(2)]], constant Kind *kinds [[buffer(3)]],
                  device const Seen *visible [[buffer(4)]], constant Sight &sight [[buffer(5)]],
                  texture2d<float> pyramid [[texture(0)]]) {
    Seen one = visible[group.x];
    Plant p = plants[one.plant];
    Kind k = kinds[p.kind];
    uint i = group.y * 32 + lane;
    Stance t = stand(p, k, f);
    Branch b = branches[k.start + min(i, k.count - 1)];
    float3 centre = t.offset + t.out(b.bounds.xyz * t.scale.xyx);
    float radius = b.bounds.w * max(t.scale.x, t.scale.y) + .12 + p.height * .016;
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
    uint first = show ? (b.count[level] + 95) / 96 : 0;
    uint next = show && fade > 0. ? (b.count[min(level + 1, 3u)] + 95) / 96 : 0;
    uint start = simd_prefix_exclusive_sum(first + next);
    uint total = simd_sum(first + next);
    if (lane == 0) {
        out.plant = one.plant;
        grid.set_threadgroups_per_grid(uint3(total, 1, 1));
    }
    for (uint j = 0; j < first + next; ++j) {
        uint l = level + uint(j >= first);
        uint skip = (j < first ? j : j - first) * 96;
        half share = half(fade > 0. ? (j < first ? -fade : fade) : one.share);
        out.runs[start + j] = {b.first[l] + skip, ushort(min(96u, b.count[l] - skip)), share};
    }
}

// A folded twig has two wings sharing a stem, a spray has one quad. Both fit evenly into 96 lanes.
using LeafMesh = metal::mesh<LeafIn, void, 96, 64, topology::triangle>;

[[mesh, max_total_threads_per_threadgroup(96)]]
void spreadLeaves(LeafMesh mesh, const object_data Boughs &boughs [[payload]],
                  uint lane [[thread_index_in_threadgroup]], uint group [[threadgroup_position_in_grid]],
                  constant Frame &f [[buffer(0)]], device const TreeVertex *points [[buffer(1)]],
                  device const Plant *plants [[buffer(2)]], constant Kind *kinds [[buffer(3)]]) {
    Sprays run = boughs.runs[group];
    bool folded = points[run.first].tag.y >= 9;
    uint count = uint(run.count);
    uint quads = folded ? count / 3 : count / 4;
    if (lane == 0)
        mesh.set_primitive_count(quads * 2);
    if (lane < count) {
        Plant p = plants[boughs.plant];
        Seen one = {boughs.plant, float(run.share)};
        mesh.set_vertex(lane, leafVertex(points[run.first + lane], one, p, kinds[p.kind], f));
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
