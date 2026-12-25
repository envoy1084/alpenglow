#include "Cliff.h"
#include "Light.h"

struct CliffView {
    float4 planes[4];
    float4 origin; // local origin relative to eye, fraction of the last step to the next level
    float4 turn;   // the way along the wall
    float4 eye;
    uint4 grid; // columns, rows, step, tiles
    ShadowView shadow;
};

// From the axes of the wall to the world's.
inline float3 turned(float3 p, float4 turn) {
    float2 q = outOfWall(p.xz, turn.xy);
    return float3(q.x, p.y, q.y);
}

struct CliffTile {
    float4 sphere, cone;
};

struct VisibleCliff {
    uint tiles[32];
};

[[object, max_total_threads_per_threadgroup(32), max_total_threadgroups_per_mesh_grid(32)]]
void chooseCliff(object_data VisibleCliff &out [[payload]], mesh_grid_properties grid,
                 uint lane [[thread_index_in_threadgroup]], uint group [[threadgroup_position_in_grid]],
                 constant CliffView &view [[buffer(0)]], device const CliffTile *tiles [[buffer(1)]]) {
    uint index = 32 * group + lane;
    CliffTile tile = tiles[min(index, view.grid.w - 1)];
    float3 centre = view.origin.xyz + turned(tile.sphere.xyz, view.turn),
           facing = turned(tile.cone.xyz, view.turn);
    float radius = tile.sphere.w;
    bool show = index < view.grid.w;
    if (view.shadow.centre.w > 0.) {
        float3 q = centre - view.shadow.centre.xyz;
        float reach = view.shadow.centre.w + radius;
        show &= abs(dot(view.shadow.right.xyz, q)) <= reach && abs(dot(view.shadow.up.xyz, q)) <= reach;
        show &= dot(view.shadow.sun.xyz, facing) >= -tile.cone.w;
    } else {
        for (int i = 0; i < 4; ++i)
            show &= dot(view.planes[i], float4(centre, 1.)) >= -radius;
        if (view.eye.w > 0.)
            centre.y += 2. * view.eye.y;
        // The radius covers parallax across the tile. During a swap the normals can leave either cone.
        if (view.origin.w == 0.)
            show &= dot(centre, facing) <= radius + tile.cone.w * length(centre);
    }
    uint offset = simd_prefix_exclusive_sum(uint(show)), count = simd_sum(uint(show));
    if (show)
        out.tiles[offset] = index;
    if (lane == 0)
        grid.set_threadgroups_per_grid(uint3(count, 1, 1));
}

struct CliffOut {
    float4 clip [[position]];
    float3 offset;
    float3 normal;
    float4 marks;
    float above [[clip_distance]][1];
};

using CliffMesh = metal::mesh<CliffOut, void, 81, 128, topology::triangle>;

[[mesh, max_total_threads_per_threadgroup(96)]]
void raiseCliff(CliffMesh mesh, const object_data VisibleCliff &set [[payload]],
                uint lane [[thread_index_in_threadgroup]], uint group [[threadgroup_position_in_grid]],
                constant CliffView &view [[buffer(0)]], device const CliffPoint *points [[buffer(1)]],
                constant float4x4 &clip [[buffer(2)]]) {
    uint columns = view.grid.x, stride = view.grid.z, side = view.grid.w / 2;
    uint tile = set.tiles[group];
    bool back = tile >= side;
    uint wide = (columns - 1) / (stride * 8);
    uint2 base = uint2(tile % wide, (tile % side) / wide) * 8;
    // The diagonal points from each corner towards the interior at all four levels.
    bool same = (base.x * stride < columns / 2) == (base.y * stride < view.grid.y / 2);
    if (lane == 0)
        mesh.set_primitive_count(128);
    if (lane < 81) {
        uint2 ij = base + uint2(lane % 9, lane / 9);
        uint index = (ij.x + ij.y * columns) * stride;
        CliffPoint point = points[index];
        float4 p = float4(point.place);
        float3 normal = float3(point.normal.xyz);
        float4 marks = float4(point.marks);
        uint2 odd = ij & 1;
        if (view.origin.w > 0. && any(odd != 0)) {
            // Every discarded sample is the midpoint of exactly one surviving edge.
            uint step = (odd.y * columns + odd.x) * stride;
            if (!same && all(odd != 0))
                step = (columns - 1) * stride;
            CliffPoint a = points[index - step], b = points[index + step];
            p = mix(p, (float4(a.place) + float4(b.place)) * .5, view.origin.w);
            normal = mix(normal, (float3(a.normal.xyz) + float3(b.normal.xyz)) * .5, view.origin.w);
            marks = mix(marks, (float4(a.marks) + float4(b.marks)) * .5, view.origin.w);
        }
        CliffOut out;
        out.offset = view.origin.xyz + turned((back ? p.xyw : p.xyz) / 512., view.turn);
        out.normal = turned(normal, view.turn) * (back ? -1. : 1.);
        out.marks = marks / 255.;
        out.clip = view.shadow.centre.w > 0. ? onShadow(out.offset - view.shadow.centre.xyz, view.shadow)
                                             : clip * float4(out.offset, 1.);
        out.above[0] = view.eye.w > 0. ? out.offset.y + view.eye.y + .02 : 1.;
        mesh.set_vertex(lane, out);
    }
    if (lane < 64) {
        uint a = lane + lane / 8, b = a + 1, c = a + 9, d = a + 10;
        uint3 first = uint3(a, c, same ? d : b), second = uint3(same ? a : c, d, b);
        for (uint j = 0; j < 3; ++j) {
            mesh.set_index(lane * 6 + j, first[back ? 2 - j : j]);
            mesh.set_index(lane * 6 + j + 3, second[back ? 2 - j : j]);
        }
    }
}

struct CliffIn {
    float4 clip [[position]];
    float3 offset;
    float3 normal;
    float4 marks;
};

fragment GroundPlace placeCliff(CliffIn in [[stage_in]]) {
    float3 plane = normalize(cross(dfdx(in.offset), dfdy(in.offset)));
    float3 n = normalize(in.normal);
    if (dot(plane, n) < 0.)
        plane = -plane;
    // The scan value stays below 255, leaving room for the tag in the 24-bit mantissa.
    float4 marks = round(in.marks * float4(127., 31., 255., 15.));
    float packed = cliffTag + dot(marks, float4(1., 128., 65536., 4096.));
    return {float4(packed, folded(n), 1. / in.clip.w), folded(plane)};
}
