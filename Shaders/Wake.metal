#include "Frame.h"

// Waves made by the boat and the blades, on a 25.6 m square that follows them. Height and velocity
// potential share one complex number, so one transform moves both by the exact deep water law.
struct Push {
    float4 place; // XZ, radius, spare
    float4 force; // rate of rise in m/s, dipole along XZ, foam
};

inline float2 cellPlace(uint2 at, float n, constant Frame &f) {
    float cell = f.wake.z / n;
    float2 p = (float2(at) + .5) * cell;
    return p + round((f.wake.xy - p) / f.wake.z) * f.wake.z;
}

kernel void disturbWater(constant Frame &f [[buffer(0)]], constant float4 *hull [[buffer(1)]],
                         constant Push *pushes [[buffer(2)]], constant int &count [[buffer(3)]],
                         texture2d<float, access::read_write> grid [[texture(0)]],
                         uint2 at [[thread_position_in_grid]]) {
    float n = float(grid.get_width());
    float2 p = cellPlace(at, n, f);
    float4 v = grid.read(at);
    float dt = f.wake.w;
    // hull[0]: centre and heading, hull[1]: half length, half beam, draft, weight on the water (0 to 1).
    float2 d = p - hull[0].xy, axis = hull[0].zw;
    float along = dot(d, axis) / hull[1].x, across = dot(d, float2(-axis.y, axis.x));
    float beam = hull[1].y * powr(saturate(1. - along * along), .62);
    if (beam > 0.) {
        float side = abs(across) / max(beam, .02);
        float depth = hull[1].z * powr(saturate(1. - along * along), .35) * saturate((1.15 - side) * 3.);
        v.y -= 9.81 * depth * hull[1].w * dt;
    }
    for (int i = 0; i < count; ++i) {
        float2 r = p - pushes[i].place.xy;
        float size = pushes[i].place.z, bell = exp(-dot(r, r) / (size * size));
        v.x += bell * (pushes[i].force.x + dot(pushes[i].force.yz, r) / size) * dt;
        v.z = saturate(v.z + bell * pushes[i].force.w * dt);
    }
    // Waves leave through a soft border instead of coming back from the far side.
    float2 rim = abs(p - f.wake.xy) / (f.wake.z * .5);
    float keep = 1. - smoothstep(.78, 1., max(rim.x, rim.y)) * min(1., dt * 9.);
    v.xy *= keep;
    v.z *= keep * exp(-dt * .9);
    grid.write(v, at);
}

kernel void moveWake(constant Frame &f [[buffer(0)]], texture2d<float, access::read> from [[texture(0)]],
                     texture2d<float, access::write> to [[texture(1)]], uint2 at [[thread_position_in_grid]]) {
    uint n = from.get_width();
    float2 z = from.read(at).xy, o = from.read((n - at) % n).xy;
    float2 h = float2(z.x + o.x, z.y - o.y) * .5;
    float2 q = float2(z.y + o.y, o.x - z.x) * .5;
    int2 i = int2(at);
    i -= int2(n) * int2(i >= int2(n / 2));
    float k = length(float2(i)) * 2. * pi / f.wake.z;
    if (k > 0.) {
        float w = sqrt(9.81 * k + 7.4e-5 * k * k * k), t = w * f.wake.w, c = cos(t), s = sin(t);
        // Short waves lose energy to viscosity and to breakup faster than long ones.
        float fade = exp(-(.012 + .00035 * k * k) * f.wake.w);
        float2 a = (h * c + q * (k / w) * s) * fade;
        q = (q * c - h * (w / k) * s) * fade;
        h = a;
    }
    to.write(float4(h.x - q.y, h.y + q.x, 0., 0.), at);
}

kernel void storeWake(constant Frame &f [[buffer(0)]], texture2d<float, access::read_write> grid [[texture(0)]],
                      texture2d<float, access::read> moved [[texture(1)]],
                      texture2d<float, access::write> shape [[texture(2)]],
                      uint2 at [[thread_position_in_grid]]) {
    uint n = grid.get_width();
    float cell = f.wake.z / float(n);
    auto h = [&](int2 o) { return moved.read(uint2(int2(at + n) + o) % n).x; };
    float4 keep = grid.read(at);
    float2 slope = float2(h(int2(1, 0)) - h(int2(-1, 0)), h(int2(0, 1)) - h(int2(0, -1))) / (2. * cell);
    grid.write(float4(moved.read(at).xy, keep.zw), at);
    shape.write(float4(h(0), slope, keep.z), at);
}
