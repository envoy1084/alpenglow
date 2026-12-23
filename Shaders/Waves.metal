#include "Frame.h"

// A 2D transform done as one row pass and one column pass, each inside threadgroup memory.
// Two complex signals travel together, one in xy and one in zw.
constant int points [[function_constant(0)]];
constant bool columns [[function_constant(1)]];
constant bool inverse_ [[function_constant(2)]];

inline float4 twist(float4 v, float a) {
    float c = cos(a), s = sin(a);
    return float4(v.x * c - v.y * s, v.x * s + v.y * c, v.z * c - v.w * s, v.z * s + v.w * c);
}

kernel void transformWaves(texture2d<float, access::read_write> grid [[texture(0)]],
                           threadgroup float4 *a [[threadgroup(0)]], threadgroup float4 *b [[threadgroup(1)]],
                           uint line [[threadgroup_position_in_grid]], uint i [[thread_index_in_threadgroup]]) {
    // Each thread owns two points and one butterfly per stage.
    uint n = uint(points), half_ = n / 2;
    for (uint k = i; k < n; k += half_)
        a[k] = grid.read(columns ? uint2(line, k) : uint2(k, line));
    threadgroup_barrier(mem_flags::mem_threadgroup);
    float sign_ = inverse_ ? 1. : -1.;
    bool flip = false;
    for (uint span = 1; span < n; span *= 2, flip = !flip) {
        threadgroup float4 *from = flip ? b : a, *to = flip ? a : b;
        uint k = i & (span - 1), j = ((i - k) << 1) + k;
        float4 u = from[i], v = twist(from[i + half_], sign_ * pi * float(k) / float(span));
        to[j] = u + v;
        to[j + span] = u - v;
        threadgroup_barrier(mem_flags::mem_threadgroup);
    }
    threadgroup float4 *done = flip ? b : a;
    float scale = inverse_ ? 1. : 1. / float(n);
    for (uint k = i; k < n; k += half_)
        grid.write(done[k] * scale, columns ? uint2(line, k) : uint2(k, line));
}

constant float gravity = 9.81, tension = 7.4e-5;
constant float2 rippleWidth = float2(13.1, 2.9);

inline float2 waveNumber(uint2 at, uint n, float width) {
    int2 k = int2(at);
    k -= int2(n) * int2(k >= int2(n / 2));
    return float2(k) * 2. * pi / width;
}

inline float2 gauss(float2 seed) {
    float2 u = max(hash2(seed), 1e-6);
    return sqrt(-2. * log(u.x)) * float2(cos(2. * pi * u.y), sin(2. * pi * u.y));
}

// Wind ripples. Their total slope follows Cox and Munk's sun glitter survey: 0.00512 U. On a lake
// they need about 2 m/s to start, so a lighter air leaves glass.
inline float2 rippleSeed(uint2 at, uint n, float width, float low, float high, float2 wind, float speed) {
    float2 k = waveNumber(at, n, width);
    float m = length(k);
    if (m < low || m >= high)
        return 0.;
    float level_ = (.0001 + .00512 * speed * smoothstep(.2, 2.6, speed)) / 3.4;
    float c = dot(k / m, wind);
    // Longer ripples run with the wind, short ones every way.
    float fan = smoothstep(2., 5.5, log(m)), ahead = saturate(c * .5 + .5);
    float spread = mix(pow(ahead, 7.) / 1.32, (.25 + ahead * ahead) / 3.93, fan);
    // Capillary waves die out below a few millimetres.
    float energy = level_ * spread / (m * m * m * m) * exp(-pow(m / 520., 2.));
    float cell = 2. * pi / width;
    return gauss(float2(at) + width) * sqrt(max(0., energy) * .5) * cell;
}

inline float2 evolve(uint2 at, uint n, float width, float low, float high, constant Frame &f) {
    uint2 other = (n - at) % n;
    float2 k = waveNumber(at, n, width);
    float m = length(k), w = sqrt(gravity * m + tension * m * m * m) * f.eye.w;
    float2 a = rippleSeed(at, n, width, low, high, f.wind.xy, f.wind.z);
    float2 b = rippleSeed(other, n, width, low, high, f.wind.xy, f.wind.z);
    float c = cos(w), s = -sin(w);
    float2 h = float2(a.x * c - a.y * s, a.x * s + a.y * c) + float2(b.x * c - b.y * s, -(b.x * s + b.y * c));
    // Slope X in the real part and slope Z in the imaginary part: i k h, then i times that.
    float2 x = float2(-h.y, h.x) * k.x, z = float2(-h.y, h.x) * k.y;
    return float2(x.x - z.y, x.y + z.x);
}

kernel void seedRipples(constant Frame &f [[buffer(0)]], texture2d<float, access::write> grid [[texture(0)]],
                        uint2 at [[thread_position_in_grid]]) {
    uint n = grid.get_width();
    grid.write(float4(evolve(at, n, rippleWidth.x, 6.3, 48., f), evolve(at, n, rippleWidth.y, 48., 900., f)),
               at);
}

kernel void storeRipples(texture2d<float> grid [[texture(0)]],
                         texture2d<float, access::write> slope [[texture(1)]],
                         texture2d<float, access::write> square [[texture(2)]],
                         uint2 at [[thread_position_in_grid]]) {
    float4 s = grid.read(at);
    slope.write(s, at);
    square.write(s * s, at);
}

struct Swell {
    float4 wave; // whole turns across the tile in X and Z, amplitude, phase now
};

constant float swellWidth = 64.;

// The same sum the kayak floats on, drawn into a tile.
// Where crests crowd together until they fold, they break. The last channel keeps that foam.
kernel void raiseSwell(constant Swell *waves [[buffer(0)]], constant int &count [[buffer(1)]],
                       constant float &seconds [[buffer(2)]],
                       texture2d<float, access::read_write> shape [[texture(0)]],
                       texture2d<float, access::write> slope [[texture(1)]],
                       uint2 at [[thread_position_in_grid]]) {
    float2 p = float2(at) / float(shape.get_width());
    float3 move = 0.;
    float2 lean = 0.;
    float3 squeeze = 0.;
    for (int i = 0; i < count; ++i) {
        float4 w = waves[i].wave;
        float2 k = w.xy * 2. * pi / swellWidth;
        float a = 2. * pi * dot(w.xy, p) - w.w, s = sin(a), c = cos(a);
        move += w.z * float3(-k.x / length(k) * s, c, -k.y / length(k) * s);
        lean -= w.z * k * s;
        squeeze -= w.z * c / length(k) * float3(k.x * k.x, k.y * k.y, k.x * k.y);
    }
    float crowd = (1. + squeeze.x) * (1. + squeeze.y) - squeeze.z * squeeze.z;
    float foam = max(shape.read(at).w * exp(-seconds * .9), smoothstep(.75, .6, crowd));
    shape.write(float4(move, isfinite(foam) ? foam : 0.), at);
    slope.write(float4(lean, lean * lean), at);
}
