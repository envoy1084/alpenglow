#include "Transform.h"
#include "Water.h"
#include "Whirl.h"

// Waves made by the boat and the blades, on a square that follows them. Height and velocity
// potential share one complex number, so one transform moves both by the exact deep water law.

// The transform reads the lake from its buffer the first time, and from the last pass after that.
constant bool fresh [[function_constant(3)]];
constant bool passed = !fresh;

kernel void transformWake(device const float2 *lake [[buffer(0), function_constant(fresh)]],
                          texture2d<float, access::read> from [[texture(0), function_constant(passed)]],
                          texture2d<float, access::write> to [[texture(1)]],
                          threadgroup float2 *a [[threadgroup(0)]], threadgroup float2 *b [[threadgroup(1)]],
                          uint line [[threadgroup_position_in_grid]], uint i [[thread_index_in_threadgroup]]) {
    uint n = uint(points);
    for (uint k = i; k < n; k += n / 4) {
        uint2 at = onLine(line, k);
        a[k] = fresh ? lake[at.y * n + at.x] : from.read(at).xy;
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    threadgroup float2 *done = transformLine(a, b, i);
    float scale = inverse_ ? 1. : 1. / float(n);
    for (uint k = i; k < n; k += n / 4)
        to.write(float4(done[k] * scale, 0., 0.), onLine(line, k));
}

struct Push {
    float4 place; // XZ, radius, spare
    float4 force; // rate of rise in m/s, dipole along XZ, foam
};

struct Hull {
    float4 place;  // centre and heading
    float4 shape;  // half length, half beam, draft, weight on the water (0 to 1)
    float4 motion; // speed ahead
};

inline float swellHeight(float2 p, texture2d<float> swell) {
    return swell.sample(tiled, p / swellSpan, level(0)).y;
}

inline float2 cellPlace(uint2 at, float n, constant Frame &f) {
    float cell = f.wake.z / n;
    float2 p = (float2(at) + .5) * cell;
    return p + round((f.wake.xy - p) / f.wake.z) * f.wake.z;
}

// Position in the hull: along it from -1 at the stern to 1 at the bow, then sideways in half beams.
inline float2 hullPlace(float2 p, constant Hull &hull) {
    float2 d = p - hull.place.xy, axis = hull.place.zw;
    float along = dot(d, axis) / hull.shape.x;
    float beam = hull.shape.y * powr(saturate(1. - along * along), .9);
    return float2(along, dot(d, float2(-axis.y, axis.x)) / max(beam, .012));
}

// Metres of hull under the still lake here.
inline float hullDraft(float2 p, constant Hull &hull) {
    float2 h = hullPlace(p, hull);
    if (abs(h.x) >= 1. || abs(h.y) >= 1.)
        return 0.;
    return hull.shape.z * hull.shape.w * powr(1. - h.x * h.x, .6) * smoothstep(1., .5, abs(h.y));
}

// The same over a whole cell, looked at every two centimetres. The hull is only a few cells wide, so with one
// look at each the dent would jump about as it moves, and differently on every grid.
inline float cellDraft(float2 p, float cell, constant Hull &hull) {
    if (distance(p, hull.place.xy) > hull.shape.x + cell)
        return 0.;
    int looks = max(1, int(cell / .02 + .5));
    float sum = 0.;
    for (int i = 0; i < looks * looks; ++i)
        sum += hullDraft(p + ((float2(i % looks, i / looks) + .5) / float(looks) - .5) * cell, hull);
    return sum / float(looks * looks);
}

kernel void disturbWater(constant Frame &f [[buffer(0)]], constant Hull &hull [[buffer(1)]],
                         constant Push *pushes [[buffer(2)]], constant int &count [[buffer(3)]],
                         constant Survey &survey [[buffer(4)]], device int *splashes [[buffer(5)]],
                         device float2 *lake [[buffer(8)]], texture2d<float> basin [[texture(1)]],
                         texture2d<float> shore [[texture(2)]], texture2d<float> falls [[texture(3)]],
                         texture2d<float> swell [[texture(4)]], uint2 at [[thread_position_in_grid]],
                         uint2 size [[threads_per_grid]]) {
    uint n = size.x, cell = at.y * n + at.x;
    float2 p = cellPlace(at, float(n), f), v = lake[cell];
    float dt = f.wake.w, side = f.wake.z / float(n);
    v.y -= 9.81 * cellDraft(p, side, hull) * dt;
    for (int i = 0; i < count; ++i) {
        float2 r = p - pushes[i].place.xy;
        float size = pushes[i].place.z, reach = dot(r, r) / (size * size);
        if (reach > 9.)
            continue;
        v.x += exp(-reach) * (pushes[i].force.x + dot(pushes[i].force.yz, r) / size) * dt;
    }
    // Drops that landed since the last frame.
    // Each spread its dent over the same few cells, so on small cells it has to go deeper for the same water.
    v.x -= float(splashes[cell]) * 1e-6 * .0016 / (side * side);
    splashes[cell] = 0;
    // Water has no height over dry land. A steep bank sends waves back, a flat beach eats them.
    float ground = groundHeight(p, .5, survey, Land{basin, shore, falls});
    float dry = smoothstep(-.12, .05, ground) * min(1., dt * 40.);
    if (dry > 0.)
        v = mix(v, float2(-swellHeight(p, swell), 0.), dry);
    // Waves leave through a soft border instead of coming back from the far side.
    float2 rim = abs(p - f.wake.xy) / (f.wake.z * .5);
    v *= 1. - smoothstep(.8, 1., max(rim.x, rim.y)) * min(1., dt * 9.);
    lake[cell] = v;
}

// Something that stands or floats in the lake. Mirrors `WakeField.Solid`.
struct Solid {
    float4 place; // middle on XZ, half width, half length
    float4 turn;  // unit vector of its X side, first cell on X and Z
};

// Water cannot rise and fall inside a solid. Holding it still there throws the swell and the wake back.
kernel void holdStill(constant Frame &f [[buffer(0)]], constant Solid &solid [[buffer(1)]],
                      constant int &n [[buffer(2)]], device float2 *lake [[buffer(8)]],
                      texture2d<float> swell [[texture(4)]], uint2 id [[thread_position_in_grid]]) {
    float cell = f.wake.z / float(n);
    int2 at = int2(solid.turn.zw) + int2(id);
    float2 p = (float2(at) + .5) * cell, x = solid.turn.xy;
    // Share of the cell the solid takes. Its edge is as soft on every grid, or it would throw back more on a
    // coarse one.
    float inside = 0.;
    for (int i = 0; i < 4; ++i) {
        float2 d = p + (float2(i & 1, i >> 1) - .5) * cell * .5 - solid.place.xy;
        float2 q = abs(float2(dot(d, x), dot(d, float2(-x.y, x.x)))) - solid.place.zw;
        inside += .25 * smoothstep(.04, -.04, length(max(q, 0.)) + min(max(q.x, q.y), 0.));
    }
    inside *= insideWake(p, f);
    if (inside <= 0.)
        return;
    int2 slot = (at % n + n) % n;
    device float2 &v = lake[slot.y * n + slot.x];
    v = mix(v, float2(-swellHeight(p, swell), 0.), inside * min(1., f.wake.w * 40.));
}

// Heights along the hull, for the physics. Mirrors `Echo`.
kernel void hearWake(constant Frame &f [[buffer(0)]], constant Hull &hull [[buffer(1)]],
                     constant float2 &spacing [[buffer(2)]], device float *heights [[buffer(3)]],
                     texture2d<float> wake [[texture(0)]], uint2 at [[thread_position_in_grid]],
                     uint2 count [[threads_per_grid]]) {
    float2 q = (float2(at) - float2(count - 1) * .5) * spacing, axis = hull.place.zw;
    float2 p = hull.place.xy + axis * q.x + float2(-axis.y, axis.x) * q.y;
    // Waves shorter than the points are apart cannot lift the hull, so a round bell averages them out. A coarse
    // grid blurs a little by itself. Allowing for that lets the boat feel the same lake on every grid.
    float cell = f.wake.z / float(wake.get_width()), width = 2. * (.15 * .15 - cell * cell / 6.);
    float sum = 0., whole = 0.;
    for (int i = 0; i < 49; ++i) {
        float2 o = (float2(i % 7, i / 7) - 3.) * .11;
        float share = exp(-dot(o, o) / width);
        sum += wakeAt(p + o, f, wake).x * share;
        whole += share;
    }
    heights[at.y * count.x + at.x] = sum / whole;
}

// Carries one wave on. `z` is its place in the spectrum of height and potential, `o` that of the wave against
// it.
inline float2 movedOn(float2 z, float2 o, uint2 at, uint n, constant Frame &f) {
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
    return float2(h.x - q.y, h.y + q.x);
}

// The columns there and back in one pass. A wave needs the one against it, which stands in the mirrored column,
// so two columns travel together: this one in xy and its mirror in zw.
kernel void moveWake(constant Frame &f [[buffer(0)]], texture2d<float, access::read> from [[texture(0)]],
                     texture2d<float, access::write> to [[texture(1)]],
                     threadgroup float4 *a [[threadgroup(0)]], threadgroup float4 *b [[threadgroup(1)]],
                     uint line [[threadgroup_position_in_grid]], uint i [[thread_index_in_threadgroup]]) {
    uint n = uint(points), other = (n - line) % n;
    for (uint k = i; k < n; k += n / 4)
        a[k] = float4(from.read(uint2(line, k)).xy, from.read(uint2(other, k)).xy);
    threadgroup_barrier(mem_flags::mem_threadgroup);
    threadgroup float4 *done = transformLine(a, b, i, false), *next = done == a ? b : a;
    for (uint k = i; k < n; k += n / 4) {
        float4 z = done[k], o = done[(n - k) % n];
        next[k] =
            float4(movedOn(z.xy, o.zw, uint2(line, k), n, f), movedOn(z.zw, o.xy, uint2(other, k), n, f)) /
            float(n);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    done = transformLine(next, done, i, true);
    for (uint k = i; k < n; k += n / 4) {
        to.write(float4(done[k].xy, 0., 0.), uint2(line, k));
        if (other != line)
            to.write(float4(done[k].zw, 0., 0.), uint2(other, k));
    }
}

// Foam (x) and water smoothed by the boat (y), carried by the whirls, with that flow in zw.
kernel void carryFoam(constant Frame &f [[buffer(0)]], constant Hull &hull [[buffer(1)]],
                      constant Push *pushes [[buffer(2)]], constant int &count [[buffer(3)]],
                      constant Swirl *swirls [[buffer(6)]], constant int &whirls [[buffer(7)]],
                      texture2d<float> from [[texture(0)]], texture2d<float, access::write> to [[texture(1)]],
                      uint2 at [[thread_position_in_grid]]) {
    constexpr sampler wrap(filter::linear, address::repeat);
    float n = float(from.get_width()), dt = f.wake.w;
    float2 p = cellPlace(at, n, f), flow = 0.;
    for (int i = 0; i < whirls; ++i) {
        float2 r = p - swirls[i].place.xy;
        if (dot(r, r) < 1.44)
            flow += swirlFlow(r, swirls[i].place.z, swirls[i].place.w) * smoothstep(1.2, .5, length(r));
    }
    float2 v = from.sample(wrap, (p - flow * dt) / f.wake.z, level(0)).xy;
    v = select(float2(0.), v, isfinite(v));
    v *= float2(exp(-dt * mix(1.5, .42, saturate(v.x))), exp(-dt * .11));
    // Torn foam is slow to work out, and hardly any of the lake makes some now.
    float bubbles = 0.;
    if (distance_squared(p, hull.place.xy) < hull.shape.x * hull.shape.x + .001) {
        float2 h = hullPlace(p, hull);
        float speed = abs(hull.motion.x), side = abs(h.y);
        if (abs(h.x) < 1. && side < 1.6) {
            v.y = max(v.y, smoothstep(1.6, .7, side) * smoothstep(.3, 1.6, speed));
            // Air drawn down along the skin comes up as a line of bubbles at the edge and the stern.
            float edge = smoothstep(.75, 1., side) * smoothstep(1.35, 1.1, side);
            bubbles += edge * max(0., speed - .8) * (.7 + 2.6 * smoothstep(-.6, -1., h.x)) * dt;
        }
    }
    for (int i = 0; i < count; ++i) {
        float2 r = p - pushes[i].place.xy;
        float reach = dot(r, r) / (pushes[i].place.z * pushes[i].place.z);
        if (reach > 9.)
            continue;
        float bell = exp(-reach);
        bubbles += bell * pushes[i].force.w * dt;
        v.y = max(v.y, bell * min(1., pushes[i].force.w));
    }
    if (bubbles > 0.)
        v.x +=
            bubbles * smoothstep(.35, .75, valueNoise(p * 34. + f.eye.w * 9.) * .6 + valueNoise(p * 11.) * .4);
    v *= insideWake(p, f) > 0. ? 1. : 0.;
    to.write(float4(saturate(v), flow), at);
}

kernel void storeWake(constant Frame &f [[buffer(0)]], constant Hull &hull [[buffer(1)]],
                      device float2 *lake [[buffer(8)]], texture2d<float, access::read> moved [[texture(1)]],
                      texture2d<float, access::write> shape [[texture(2)]],
                      uint2 at [[thread_position_in_grid]]) {
    uint n = shape.get_width();
    float cell = f.wake.z / float(n);
    // The dent the hull fills is not lake you can see. Adding it back leaves the waves alone.
    auto h = [&](int2 o) {
        uint2 q = uint2(int2(at + n) + o) % n;
        return moved.read(q).x + cellDraft(cellPlace(q, float(n), f), cell, hull);
    };
    float2 slope = float2(h(int2(1, 0)) - h(int2(-1, 0)), h(int2(0, 1)) - h(int2(0, -1))) / (2. * cell);
    // Two steps flatten the short waves of a coarse grid. Two more bring most of their steepness back.
    if (n < 1024)
        slope = (4. * slope -
                 float2(h(int2(2, 0)) - h(int2(-2, 0)), h(int2(0, 2)) - h(int2(0, -2))) / (4. * cell)) /
                3.;
    float height = h(0);
    lake[at.y * n + at.x] = moved.read(at).xy;
    shape.write(float4(height, slope, 0.), at);
}
