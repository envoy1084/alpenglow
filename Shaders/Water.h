#pragma once
#include "Ground.h"
#include "Lane.h"

constant float swellSpan = 64.;
constant float2 rippleSpan = float2(13.1, 2.9);
// What the lake does to light. Glacier flour scatters blue-green and swallows red. The canton's white disc, let
// down into the lake every month since 1993, goes out of sight at 1 to 3 m in summer and at 6 to 10 m in
// winter. One colour serves every sky: under cloud the mirrored sky is about half of what one sees from a deck
// and pales it, in sun far less.
constant float3 waterLoss = float3(.86, .47, .46);
constant float3 waterGlow = float3(.024, .084, .078);

// Wind follows the valley, so streaks on the lake keep its axis while the wind veers.
inline float2 alongValley(float2 p) {
    const float2 valley = float2(.848, -.530);
    return float2(dot(p, valley), dot(p, float2(-valley.y, valley.x)));
}

// How milky the lake is at a place, against its mean on a summer day. The Lütschine and the Aare bring the
// flour in, so clouds of it hang off their mouths and drift down the lake in long banks.
inline float flour(float2 at, constant Frame &f) {
    const float2 luetschine = float2(-5726., 2825.), aare = float2(5544., -2902.);
    float2 bank = alongValley(at) / float2(800., 330.);
    float milk = .75 + .5 * (.7 * valueNoise(bank + 3.) + .3 * valueNoise(bank * 2.3 + 17.));
    float2 west = alongValley(at - luetschine) / float2(1400., 550.),
           east = alongValley(at - aare) / float2(1400., 550.);
    float mouths = exp(-dot(west, west)) + exp(-dot(east, east));
    milk += .4 * mouths;
    // Glaciers melt in high summer. Rain brings the streams up, and their mouths stay cloudy after it.
    return milk * mix(.62, 1., f.year.z) * (1. + f.year.w * (.22 + .9 * mouths));
}

// Strength of the wind's ripples by their length: half a metre in x, a hand in y, a finger in z.
// Gusts drift down the lake as darker patches with glassy lanes between them. Behind a gust the short ripples
// die first and the long ones run on.
inline float3 gustiness(float2 p, constant Frame &f) {
    const float2 broad = float2(.0042, .011), fine = float2(.031, .071);
    float speed = f.wind.z;
    float2 along = alongValley(p - f.night.zw), drift = alongValley(f.wind.xy) * speed * .6;
    float2 a = along * broad + 11., b = along * fine;
    const float2x2 next = float2x2(1.6, 1.2, -1.2, 1.6);
    float now = .34 * valueNoise(a) + .17 * valueNoise(next * a + 7.3) + .18 * valueNoise(b) +
                .09 * valueNoise(next * b + 7.3) + .16 * brokenNoise(along * float2(.17, .31) + 5.);
    // A gust that went over some seconds ago stands that far down the wind by now.
    const float2 ago = float2(6., 20.);
    float2 past;
    for (int i = 0; i < 2; ++i) {
        float2 then = along + drift * ago[i];
        past[i] = .51 * valueNoise(then * broad + 11.) + .27 * valueNoise(then * fine) + .075;
    }
    // Light air breaks the glass in fewer places.
    float2 edge = mix(float2(.40, .74), float2(.24, .66), smoothstep(2., 5., speed));
    float fresh = smoothstep(edge.x, edge.y, now);
    float2 old = smoothstep(edge.x, edge.y, past);
    float3 g = float3(max3(fresh, old.x * .74, old.y * .37), max(fresh, old.x * .42), fresh);
    // Below about 2 m/s most of the lake is glass to the short ripples. A strong wind leaves no glass at all.
    return mix(mix(float3(.25, .12, .16), float3(.75), smoothstep(1.5, 9., speed)), 1.3, g);
}

// How far a fresh wind that crosses the lake has reached here. It darkens the water before the boat feels it,
// with a torn edge.
inline float squallOver(float2 p, constant Frame &f) {
    if (f.squall.y <= 0.)
        return 0.;
    float2 along = float2(dot(p, f.wind.xy), dot(p, float2(-f.wind.y, f.wind.x)));
    float edge = f.squall.x + (brokenNoise(along * float2(.03, .07)) - .5) * 26. +
                 (brokenNoise(along * float2(.35, .6)) - .5) * 5.;
    return f.squall.y * smoothstep(0., 9., edge - along.x);
}

inline float insideWake(float2 p, constant Frame &f) {
    float2 rim = abs(p - f.wake.xy) / (f.wake.z * .5);
    return 1. - smoothstep(.86, .97, max(rim.x, rim.y));
}

// Height and slope of the boat's waves, or foam, calm and flow from the trail map.
inline float4 wakeAt(float2 p, constant Frame &f, texture2d<float> wake) {
    constexpr sampler wrap(filter::linear, address::repeat);
    float inside = insideWake(p, f);
    return inside > 0. ? wake.sample(wrap, p / f.wake.z, level(0)) * inside : 0.;
}

struct Facets {
    float2 slope;  // what can be seen
    float2 spread; // variance of what is too small to see
};

inline void addRipples(thread Facets &s, texture2d<float> waves, float2 at, float2 dx, float2 dy, float2 turn,
                       float span, float weight) {
    float2x2 r = float2x2(turn.x, turn.y, -turn.y, turn.x) * (1. / span);
    // The slope in xy and its square in zw.
    float4 mean = waves.sample(tiled, r * at, gradient2d(r * dx, r * dy));
    s.slope += weight * span * (mean.xy * r);
    s.spread += weight * weight * max(0., mean.zw - mean.xy * mean.xy);
}

// Rings where raindrops land: each cell of a grid holds one drop with its own beat.
inline float2 rainRings(float2 at, float time, float rain) {
    float2 slope = 0.;
    for (int layer = 0; layer < 3; ++layer) {
        float2 p = at * (6.5 + float(layer) * 3.1) + float(layer) * 17.3, cell = floor(p);
        float beat = time * 1.6 + hash(cell + 3.1), age = fract(beat);
        float2 seed = hash2(cell + floor(beat) * 7.7);
        if (seed.x > rain)
            continue;
        float2 d = p - cell - (.3 + .4 * hash2(cell + floor(beat) * 3.3));
        float r = length(d), front = age * .42;
        float ring = sin((r - front) * 48.) * exp(-pow((r - front) * 11., 2.)) * (1. - age) * (1. - age);
        slope += d / max(r, .01) * ring * 1.5;
    }
    return slope;
}

// Slope of the lake at a place, and how much of it hides inside the footprint `dx`, `dy`.
inline Facets waterFacets(float2 at, float2 dx, float2 dy, float range, float calm, float quiet,
                          constant Frame &f, texture2d<float> swell, texture2d<float> chop,
                          texture2d<float> ripple) {
    Facets s;
    gradient2d footprint = gradient2d(dx / swellSpan, dy / swellSpan);
    float4 near = swell.sample(tiled, at / swellSpan, footprint);
    // Far off, a second turned copy hides the 64 m repeat. Near the boat the physics needs the first alone.
    float far = smoothstep(50., 170., range) * .5;
    const float2x2 turn = float2x2(.866, .5, -.5, .866) * (.83 / swellSpan);
    float4 other =
        far > 0. ? swell.sample(tiled, turn * at + .37, gradient2d(turn * dx, turn * dy)) : float4(0.);
    float2 lean = other.xy * turn * (swellSpan / .83);
    s.slope = near.xy * sqrt(1. - far) + lean * sqrt(far);
    s.spread =
        max(0., near.zw - near.xy * near.xy) * (1. - far) + max(0., other.zw - other.xy * other.xy) * far;
    // A light air raises few of the short ripples. What is left bends the mirror into long joined pieces.
    float squall = squallOver(at, f), brisk = max(squall, smoothstep(2.5, 5., f.wind.z));
    float3 gust = max(gustiness(at, f), 1.15 * squall) * (1. - .4 * saturate(calm)) * (1. - quiet) *
                  mix(float3(1., .62, .6), float3(1.), brisk);
    // Two copies of each tile, traded by noise, never line up twice.
    float pick = smoothstep(.40, .54, brokenNoise(at * .11 + 31.));
    float2 a = sqrt(pick) * gust.xy, b = sqrt(1. - pick) * gust.xy;
    if (pick > 0.) {
        addRipples(s, chop, at, dx, dy, float2(.985, .174), rippleSpan.x, a.x);
        addRipples(s, ripple, at, dx, dy, float2(.951, -.309), rippleSpan.y * 1.27, a.y);
    }
    if (pick < 1.) {
        addRipples(s, chop, at, dx, dy, float2(.94, -.342), rippleSpan.x * 1.31, b.x);
        addRipples(s, ripple, at, dx, dy, float2(.966, .259), rippleSpan.y, b.y);
    }
    // Capillary ripples a finger long ride on the rest. They break the sun's image into sparks close by.
    float fur = smoothstep(16., 5., range) * gust.z;
    if (fur > .01)
        addRipples(s, ripple, at + f.wind.xy * f.eye.w * .11, dx, dy, float2(.82, .572), .83, .55 * fur);
    // The boat leaves short, crossed ripples behind where it smoothed the wind's.
    if (calm > .02)
        addRipples(s, ripple, at, dx, dy, float2(-.31, .951), rippleSpan.y * 1.6,
                   .045 * saturate(calm) / sqrt(.012 * max(f.wind.z, .8)));
    if (f.air.w > 0.) {
        float seen = saturate(1.4 - (length(dx) + length(dy)) * 40.);
        if (seen > 0.)
            s.slope += rainRings(at, f.eye.w, f.air.w) * seen;
        s.spread += f.air.w * mix(.012, .003, seen);
    }
    return s;
}

// How waves change where the bed comes up: they flatten, then run up the stones and drain back.
struct Shoal {
    float gain;   // share of the swell left
    float runUp;  // metres
    float front;  // 1 at the leading edge of the wash
    float height; // waves offshore, crest to trough
};

// Where one breaking wave after the other stands in its run up the bank and back. Each has its own size.
inline float swashBeat(float2 at, float ground, constant Frame &f) {
    return f.eye.w * .42 + brokenNoise(at * .16) * 3. + min(ground, .4) * -1.1;
}
inline float swashSize(float beat) {
    return .5 + .5 * hash(float2(floor(beat), 3.));
}

inline float waveHeight(constant Frame &f) {
    // Fetch law for 5 km of open water. A light air raises little of it, as in `Swell.grown`.
    return (.037 * f.wind.z + .012) * mix(.2, 1., smoothstep(1.2, 2.6, f.wind.z));
}

// Water the last few waves left on a stone at height `line`. It drains and dries.
inline float swashFilm(float2 at, float line, constant Frame &f) {
    float beat = swashBeat(at, line, f), film = 0.;
    for (int i = 0; i < 4; ++i) {
        float reach = waveHeight(f) * .8 * swashSize(beat - float(i));
        film = max(film, smoothstep(reach + .015, reach - .015, line) * exp(-(fract(beat) + float(i)) * .55));
    }
    return film;
}

inline Shoal shoaling(float2 at, float ground, constant Frame &f) {
    Shoal s;
    s.height = waveHeight(f);
    float near = smoothstep(.55, .02, -ground) * smoothstep(1., .4, ground);
    float turn = swashBeat(at, ground, f);
    float t = fract(turn), up = t < .3 ? smoothstep(0., .3, t) : 1. - smoothstep(.3, 1., t);
    float size = swashSize(turn);
    s.gain = mix(.25, 1., smoothstep(.03, .3, -ground));
    s.runUp = near * s.height * .8 * (up * size - .25);
    s.front = near * smoothstep(0., .12, t) * smoothstep(.75, .25, t) * size;
    return s;
}

// The still surface under a moving one, for places given in fixed world metres.
inline float waterHeight(float2 at, constant Frame &f, texture2d<float> shape, texture2d<float> wake) {
    float2 from = at - shape.sample(tiled, at / swellSpan, level(0)).xz;
    return shape.sample(tiled, from / swellSpan, level(0)).y + wakeAt(at, f, wake).x;
}

// Metres of water over the front glass of the lens at this pixel. Negative when it is dry.
constant float lensReach = .11;
inline float lensDepth(float2 uv, constant Frame &f, texture2d<float> shape, texture2d<float> wake) {
    if (f.eye.y > 1.6)
        return -1.;
    float3 p = f.eye.xyz + normalize(cameraRay(uv, f)) * lensReach;
    return waterHeight(p.xz, f, shape, wake) - p.y;
}
