#pragma once
#include "Frame.h"

// Drops that stand on cloth, neoprene and wet skin.

struct Beads {
    float cover;
    float2 slope;
};

// One bead in each cell of a grid `size` metres wide, if its luck is under `share`.
inline Beads beadLayer(float2 at, float size, float share, float pixel) {
    float2 cell = floor(at / size), luck = hash2(cell), q = fract(at / size) - .5 - (luck - .5) * .5;
    float r = mix(.14, .34, luck.y), d = length(q) / r;
    float here = step(fract(luck.x * 7.13), share) * saturate(1.6 - pixel / (size * .25));
    float cover = smoothstep(1., .82, d) * here;
    return {cover, q / r * smoothstep(1.05, .7, d) * here * 1.1};
}

inline Beads waterBeads(float2 uv, float time, float amount, float pixel) {
    Beads a = beadLayer(uv, .0075, .5 * amount, pixel), b = beadLayer(uv + 3.7, .0032, .55 * amount, pixel);
    // Runs: narrow lanes that a bead slides down, leaving the lane wet behind it.
    float lane = floor(atan2(uv.x, -uv.y - .02) * 22.), away = length(uv + float2(0., .02));
    float2 luck = hash2(float2(lane, 5.));
    float across =
        (fract(atan2(uv.x, -uv.y - .02) * 22.) - .5 + .25 * sin(away * 60. + luck.x * 6.)) * away / 22.;
    float head = fract(time * (.10 + .12 * luck.x) + luck.y) * .9;
    float behind = head - away, wide = .0016 + .0012 * luck.y;
    float run = smoothstep(wide, wide * .6, abs(across)) * smoothstep(-.002, .002, behind) *
                exp(-max(0., behind) * 9.) * step(luck.y, amount * .7);
    Beads out = a.cover > b.cover ? a : b;
    if (run > out.cover)
        out = {run, float2(across / wide, 0.) * run * .5};
    return out;
}

inline Beads faceDrops(float2 uv, float time, float amount, float pixel) {
    // The atlas shows half a head over half its width: about 0.55 m.
    float2 at = uv * .55;
    Beads a = beadLayer(at, .0060, .30 * amount, pixel), b = beadLayer(at + 1.3, .0028, .45 * amount, pixel);
    float lane = floor(at.x / .009);
    float2 luck = hash2(float2(lane, 9.));
    Beads c =
        beadLayer(float2(at.x, at.y * .45 - time * .012 * (.3 + luck.x) + luck.y), .009, .10 * amount, pixel);
    Beads out = a.cover > b.cover ? a : b;
    return c.cover > out.cover ? c : out;
}
