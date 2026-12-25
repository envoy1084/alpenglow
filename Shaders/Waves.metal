#include "Transform.h"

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
inline float rippleEnergy(float2 k, float2 wind, float speed) {
    float m = length(k), c = dot(k / m, wind);
    float level_ = (.0001 + .00512 * speed * smoothstep(.2, 2.6, speed)) / 4.3;
    // Longer ripples run with the wind, short ones every way. A light air has no firm way of its own, and
    // crossed ripples keep the lake from falling into even rows.
    float fan = smoothstep(mix(1.2, 3., smoothstep(2., 5., speed)), 5.5, log(m)), ahead = saturate(c * .5 + .5);
    float spread = mix(pow(ahead, 7.) / 1.32, (.25 + ahead * ahead) / 3.93, fan);
    // A breeze stretches wavelets a hand long to the length of an arm. On calm mornings photos show soft
    // undulations of 30 to 90 cm instead and next to no short ripples between the cat's paws.
    // Capillary waves die out below a few millimetres.
    float light = smoothstep(2.6, 1.4, speed), peak = mix(mix(62., 24., smoothstep(2., 8., speed)), 16., light);
    float share = (mix(.22, .05, light) + 1.7 * exp(-pow(log(m / peak) / .72, 2.) * .5)) *
                  smoothstep(peak * .12, peak * .5, m);
    return level_ * share * spread / (m * m * m * m) * exp(-pow(m / 420., 2.));
}

// Points of the finest grid, and of the tiles the lake is drawn with. A coarser grid holds the longest of the
// same waves, and smooth curves between its points fill the tile.
constant int finest = 512;
// Slopes are kept this many times too large, so that none falls below what half precision can hold.
constant float lifted = 64.;

// Share of the power of a wave that is left between points `cell` apart when straight lines join them.
inline float joined(float2 k, float cell) {
    float2 left = (2. + cos(k * cell)) / 3.;
    return left.x * left.y;
}

// How steep the wave of a point is at the start.
inline float2 rippleSeed(uint2 at, uint n, float width, float low, float high, float2 wind, float speed) {
    float2 k = waveNumber(at, n, width);
    float m = length(k);
    if (m < low || m >= high)
        return 0.;
    float2 dice = float2(at) + float2(at >= n / 2) * float(finest - int(n)) + width;
    // The smooth curves flatten the waves by a known share, and the finest grid loses a little in its own way.
    float fit = int(n) < finest ? sqrt(joined(k, width / float(finest))) / joined(k, width / float(n)) : 1.;
    return gauss(dice) * sqrt(max(0., rippleEnergy(k, wind, speed)) * .5) * m * (2. * pi / width) * fit;
}

// Variance of the slope in X and Z of the ripples too short for a grid of `n` points.
inline float2 lostRipples(uint n, float width, float2 wind, float speed) {
    const int turns = 48, steps = 12;
    float2 sum = 0.;
    float whole = log(float(finest) / float(n));
    for (int i = 0; i < turns * steps; ++i) {
        float angle = 2. * pi * (float(i % turns) + .5) / float(turns);
        float2 way = float2(cos(angle), sin(angle));
        float edge = pi * float(n) / width / max(abs(way.x), abs(way.y));
        float m = edge * exp(whole * (float(i / turns) + .5) / float(steps));
        float2 k = way * m;
        sum += rippleEnergy(k, wind, speed) * joined(k, width / float(finest)) * k * k * m * m;
    }
    return 2. * sum * whole / float(steps) * 2. * pi / float(turns);
}

// The start of every ripple and of the one that runs against it. It holds until the wind changes.
kernel void seedRipples(constant float3 &wind [[buffer(0)]],
                        texture2d<float, access::write> chop [[texture(0)]],
                        texture2d<float, access::write> ripple [[texture(1)]],
                        uint2 at [[thread_position_in_grid]]) {
    uint n = chop.get_width();
    uint2 other = (n - at) % n;
    auto pair = [&](float width, float low, float high) {
        return float4(rippleSeed(at, n, width, low, high, wind.xy, wind.z),
                      rippleSeed(other, n, width, low, high, wind.xy, wind.z)) *
               lifted;
    };
    chop.write(pair(rippleWidth.x, 6.3, 48.), at);
    // No wave is as long as the first point asks for, so it carries what the grid has to leave out.
    ripple.write(all(at == 0) ? float4(lostRipples(n, rippleWidth.y, wind.xy, wind.z), 0., 0.)
                              : pair(rippleWidth.y, 48., 900.),
                 at);
}

// Slope X and Z now in xy, and in zw how far the water leans sideways.
inline float4 evolve(float4 seed, uint2 at, uint n, float width, float seconds) {
    float2 k = waveNumber(at, n, width);
    float m = length(k);
    if (m == 0.)
        return 0.;
    float w = sqrt(gravity * m + tension * m * m * m) * seconds;
    float c = cos(w), s = -sin(w);
    float2 a = seed.xy, b = seed.zw;
    float2 h = float2(a.x * c - a.y * s, a.x * s + a.y * c) + float2(b.x * c - b.y * s, -(b.x * s + b.y * c));
    // Slope X in the real part and slope Z in the imaginary part: i k h, then i times that.
    float2 slope = turned(float2(-h.y, h.x), k / m);
    return float4(slope, slope / m);
}

// A 2D transform is one pass along the rows and one along the columns. Four complex signals travel together:
// the slopes of both sizes of ripple, and how far each leans.
kernel void growRipples(constant float &seconds [[buffer(0)]],
                        texture2d<float, access::read> chop [[texture(0)]],
                        texture2d<float, access::read> ripple [[texture(1)]],
                        texture2d<float, access::write> grid [[texture(2)]],
                        texture2d<float, access::write> lean [[texture(3)]],
                        threadgroup float2x4 *a [[threadgroup(0)]], threadgroup float2x4 *b [[threadgroup(1)]],
                        uint line [[threadgroup_position_in_grid]], uint i [[thread_index_in_threadgroup]]) {
    uint n = uint(points);
    for (uint k = i; k < n; k += n / 4) {
        uint2 at = onLine(line, k);
        float4 p = evolve(chop.read(at), at, n, rippleWidth.x, seconds),
               q = evolve(ripple.read(at), at, n, rippleWidth.y, seconds);
        a[k] = float2x4(float4(p.xy, q.xy), float4(p.zw, q.zw));
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    threadgroup float2x4 *done = transformLine(a, b, i);
    for (uint k = i; k < n; k += n / 4) {
        grid.write(done[k][0], onLine(line, k));
        lean.write(done[k][1], onLine(line, k));
    }
}

kernel void finishRipples(texture2d<float, access::read_write> grid [[texture(0)]],
                          texture2d<float, access::read_write> lean [[texture(1)]],
                          threadgroup float2x4 *a [[threadgroup(0)]],
                          threadgroup float2x4 *b [[threadgroup(1)]],
                          uint line [[threadgroup_position_in_grid]], uint i [[thread_index_in_threadgroup]]) {
    uint n = uint(points);
    for (uint k = i; k < n; k += n / 4)
        a[k] = float2x4(grid.read(onLine(line, k)), lean.read(onLine(line, k)));
    threadgroup_barrier(mem_flags::mem_threadgroup);
    threadgroup float2x4 *done = transformLine(a, b, i);
    for (uint k = i; k < n; k += n / 4) {
        grid.write(done[k][0], onLine(line, k));
        lean.write(done[k][1], onLine(line, k));
    }
}

// Between the points of a grid along cubic splines. Straight lines would show the grid as a weave.
inline float4 smoothly(texture2d<float> grid, float2 uv) {
    float n = float(grid.get_width());
    float2 p = uv * n - .5, i = floor(p), t = p - i, u = 1. - t;
    float2 last = t * t * t / 6., first = u * u * u / 6., second = 2. / 3. - t * t * (1. - .5 * t),
           near = first + second, far = 1. - near;
    float2 a = (i - .5 + second / near) / n, b = (i + 1.5 + last / far) / n;
    return (grid.sample(tiled, a, level(0)) * near.x + grid.sample(tiled, float2(b.x, a.y), level(0)) * far.x) *
               near.y +
           (grid.sample(tiled, float2(a.x, b.y), level(0)) * near.x + grid.sample(tiled, b, level(0)) * far.x) *
               far.y;
}

kernel void storeRipples(texture2d<float> grid [[texture(0)]], texture2d<float> lean [[texture(1)]],
                         texture2d<float, access::write> chop [[texture(2)]],
                         texture2d<float, access::write> ripple [[texture(3)]],
                         texture2d<float, access::read> seed [[texture(4)]],
                         uint2 at [[thread_position_in_grid]]) {
    // Water crowds towards the crests. That makes them sharp and the troughs wide.
    const float crowding = 1.7;
    bool coarse = int(grid.get_width()) < finest;
    auto look = [&](texture2d<float> from, float2 uv) {
        return coarse ? smoothly(from, uv) : from.sample(tiled, uv, level(0));
    };
    float2 uv = float2(at) / float(chop.get_width()) + .5 / float(grid.get_width());
    float4 d = look(lean, uv) * crowding / lifted;
    float4 s =
        float4(look(grid, uv - d.xy / rippleWidth.x).xy, look(grid, uv - d.zw / rippleWidth.y).zw) / lifted;
    // A slope lies beside its square, so one look at the lake finds both the mean and the spread.
    chop.write(float4(s.xy, s.xy * s.xy), at);
    ripple.write(float4(s.zw, s.zw * s.zw + seed.read(uint2(0)).xy), at);
}

struct Swell {
    float4 wave; // whole turns across the tile in X and Z, amplitude, phase now
};

constant float swellWidth = 64.;

// Most waves that fit across the tile one way, and one more. Mirrors `SwellOrder`.
constant int swellTurns = 65;

// The same sum the kayak floats on, drawn into a tile. The waves stand in the order of their turns along X, so
// each row adds up those of one length and a transform along the row does the rest.
// Where crests crowd together until they fold, they break. The last channel keeps that foam.
kernel void raiseSwell(constant Swell *waves [[buffer(0)]], constant ushort *starts [[buffer(1)]],
                       constant float &seconds [[buffer(2)]],
                       texture2d<float, access::read_write> shape [[texture(0)]],
                       texture2d<float, access::write> slope [[texture(1)]],
                       threadgroup float2x4 *a [[threadgroup(0)]], threadgroup float2x4 *b [[threadgroup(1)]],
                       uint line [[threadgroup_position_in_grid]], uint i [[thread_index_in_threadgroup]]) {
    int n = points;
    for (int at = int(i); at < n; at += n / 4) {
        int turns = at < n / 2 ? at : at - n;
        float2x4 sum = float2x4(0.);
        // Every wave stands in the row twice, once turned about, as real numbers do.
        for (int way = 1; way >= -1 && abs(turns) < swellTurns; way -= 2) {
            if (turns * way < 0)
                continue;
            for (int j = starts[abs(turns)]; j < starts[abs(turns) + 1]; ++j) {
                float4 w = waves[j].wave;
                float2 k = float(way) * w.xy * 2. * pi / swellWidth;
                float m = length(k), angle = float(way) * (2. * pi * w.y * float(line) / float(n) - w.w);
                float2 half_ = .5 * w.z * float2(cos(angle), sin(angle));
                // Height and shift X, shift Z and lean X, then lean Z and the squeeze along X, Z and both.
                sum += float2x4(float4(half_ * (1. - k.x / m), turned(half_, float2(-k.x, k.y / m))),
                                float4(turned(half_, float2(0., k.y - k.x * k.x / m)),
                                       turned(half_, -k.y / m * float2(k.y, k.x))));
            }
        }
        a[at] = sum;
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    threadgroup float2x4 *done = transformLine(a, b, i);
    for (int k = int(i); k < n; k += n / 4) {
        uint2 at = onLine(line, uint(k));
        float4 move = done[k][0], more = done[k][1];
        float2 lean = float2(move.w, more.x);
        float crowd = (1. + more.y) * (1. + more.z) - more.w * more.w;
        float foam = max(shape.read(at).w * exp(-seconds * .38), smoothstep(.75, .6, crowd));
        shape.write(float4(move.y, move.x, move.z, isfinite(foam) ? foam : 0.), at);
        slope.write(float4(lean, lean * lean), at);
    }
}
