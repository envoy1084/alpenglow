#include "Shutter.h"

// Each SIMD group owns one tile. Equal speeds must choose the same lane for both components of a vector.
kernel void tileTravel(constant Frame &f [[buffer(0)]], texture2d<half, access::read> motion [[texture(0)]],
                       texture2d<half, access::write> tiles [[texture(1)]],
                       uint2 tile [[threadgroup_position_in_grid]], uint lane [[thread_index_in_simdgroup]],
                       uint width [[threads_per_simdgroup]]) {
    float2 best = 0.;
    for (uint i = lane; i < 256; i += width) {
        uint2 at = tile * 16 + uint2(i % 16, i / 16);
        if (any(at >= uint2(f.size.xy)))
            continue;
        float2 v = shutterTravel(float2(motion.read(at).xy), (float2(at) + .5) * f.size.zw, f);
        if (dot(v, v) > dot(best, best))
            best = v;
    }
    float speed = dot(best, best), top = simd_max(speed);
    uint first = simd_min(speed == top ? lane : width);
    best = simd_broadcast(best, first);
    if (lane == 0)
        tiles.write(half4(half2(limitedTravel(best)), 0.h, 0.h), tile);
}

kernel void nearbyTravel(texture2d<half, access::read> tiles [[texture(0)]],
                         texture2d<half, access::write> nearby [[texture(1)]],
                         uint2 at [[thread_position_in_grid]]) {
    half2 best = tiles.read(at).xy;
    int2 last = int2(tiles.get_width(), tiles.get_height()) - 1;
    for (int y = -1; y <= 1; ++y)
        for (int x = -1; x <= 1; ++x) {
            int2 delta = int2(x, y);
            half2 v = tiles.read(uint2(clamp(int2(at) + delta, int2(0), last))).xy;
            if (dot(v, v) > dot(best, best))
                best = v;
        }
    nearby.write(half4(best, 0.h, 0.h), at);
}
