#pragma once
#include "Frame.h"

// Water left on the front glass: beads that sit and a few that run. Returns how far each bends the picture.
// `wet` falls from 1 to 0 as the glass drains.
inline float2 lensDrops(float2 uv, float aspect, float time, float wet) {
    float2 p = float2(uv.x * aspect, uv.y), bend = 0.;
    for (int layer = 0; layer < 2; ++layer) {
        float grain = layer == 0 ? 9. : 21.;
        float2 cell = floor(p * grain), seed = hash2(cell + float(layer) * 41.);
        float2 d = fract(p * grain) - .5 - (seed - .5) * .5;
        float lasts = hash(cell + 7.7),
              size = (.10 + .20 * lasts) * smoothstep(lasts * .9, lasts * .9 + .25, wet);
        d.y *= .82;
        float r = length(d) / max(size, .001);
        if (size > .02 && r < 1. && hash(cell + 3.3) < .42)
            bend -= d / grain * 3.2 * smoothstep(1., .72, r) * (.4 + r);
    }
    float column = floor(p.x * 6.), lasts = hash(float2(column, 2.));
    if (lasts < .55 && wet > .12) {
        float pace = .16 + .22 * hash(float2(column, 5.)), head = fract(time * pace + lasts * 7.) * 1.5 - .2;
        float path = (column + .5 + .22 * sin(p.y * 9. + lasts * 40.) + .1 * sin(p.y * 23.)) / 6.;
        float2 d = float2(p.x - path, (p.y - head) * .7);
        float size = .013 * smoothstep(.1, .5, wet), r = length(d) / size;
        if (r < 1.)
            bend -= d * 2.6 * smoothstep(1., .7, r);
        // The track it leaves closes up behind it.
        float behind = head - p.y, track = size * .5 * exp(-behind * 5.);
        if (behind > 0. && abs(d.x) < track)
            bend.x -= d.x * 1.3;
    }
    return float2(bend.x / aspect, bend.y);
}
