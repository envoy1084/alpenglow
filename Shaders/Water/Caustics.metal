#include "Caustics.h"
#include "Water.h"

// Each cell of the surface sends its share of sunlight down along the ray its slope bends.
// Where rays cross, light piles up.
kernel void bendSunlight(constant Frame &f [[buffer(0)]], device atomic_uint *light [[buffer(1)]],
                         texture2d<float> swell [[texture(0)]], texture2d<float> chop [[texture(1)]],
                         texture2d<float> ripple [[texture(2)]], texture2d<float> wake [[texture(3)]],
                         texture2d<float> trail [[texture(4)]], uint2 at [[thread_position_in_grid]],
                         uint2 size [[threads_per_grid]]) {
    int n = int(size.x);
    float cell = causticSpan / float(n);
    float2 p = causticCentre(f, size.x) + (float2(at) + .5 - float(n / 2)) * cell;
    float2 slope = waterFacets(p, float2(cell, 0.), float2(0., cell), 0., wakeAt(p, f, trail).y, 0., f, swell,
                               chop, ripple)
                       .slope +
                   wakeAt(p, f, wake).yz;
    for (int k = 0; k < 3; ++k) {
        float2 land = float2(at) + slope * .25 * causticDepth[k] / cell, corner = floor(land),
               t = land - corner;
        for (int i = 0; i < 4; ++i) {
            int2 o = int2(i & 1, i >> 1), q = int2(corner) + o;
            if (any(q < 0) || any(q >= n))
                continue;
            float share = (o.x ? t.x : 1. - t.x) * (o.y ? t.y : 1. - t.y);
            atomic_fetch_add_explicit(&light[(q.y * n + q.x) * 3 + k], uint(share * 512. + .5),
                                      memory_order_relaxed);
        }
    }
}

kernel void storeCaustics(device uint *light [[buffer(1)]], texture2d<float, access::write> out [[texture(0)]],
                          uint2 at [[thread_position_in_grid]]) {
    uint i = (at.y * out.get_width() + at.x) * 3;
    out.write(float4(float3(light[i], light[i + 1], light[i + 2]) / 512., 1.), at);
    light[i] = light[i + 1] = light[i + 2] = 0;
}
