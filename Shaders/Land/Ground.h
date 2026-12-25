#pragma once
#include "Woodlight.h"

struct Survey {
    float4 basin; // lowest height, range, width, texel
    float4 shore;
    float4 falls; // centre XZ, width, texel
};

// The three height maps: the whole basin, and two squares at half a metre.
struct Land {
    texture2d<float> basin;
    texture2d<float> shore;
    texture2d<float> falls;
};

// Ground height in metres above the lake. `spacing` is how far apart the samples lie.
inline float groundHeight(float2 at, float spacing, constant Survey &s, Land land) {
    float edge = max(abs(at.x), abs(at.y)) / (s.shore.z * .5), h = 0.;
    // Inside the finer squares nothing comes of the wide one.
    if (edge > .9)
        h = land.basin.sample(smooth_, at / s.basin.z + .5, level(log2(max(1., spacing / s.basin.w)))).r *
                s.basin.y +
            s.basin.x;
    if (edge < 1.) {
        float fine =
            land.shore.sample(smooth_, at / s.shore.z + .5, level(log2(max(1., spacing / s.shore.w)))).r;
        h = mix(h, fine, smoothstep(1., .9, edge));
    }
    float2 there = at - s.falls.xy;
    edge = max(abs(there.x), abs(there.y)) / (s.falls.z * .5);
    if (edge < 1.) {
        float fine =
            land.falls.sample(smooth_, there / s.falls.z + .5, level(log2(max(1., spacing / s.falls.w)))).r;
        h = mix(h, fine, smoothstep(1., .94, edge));
    }
    return h;
}

inline float3 groundNormal(float2 at, float spacing, constant Survey &s, Land land) {
    float2 there = abs(at - s.falls.xy);
    bool fine = max(abs(at.x), abs(at.y)) < s.shore.z * .47 || max(there.x, there.y) < s.falls.z * .48;
    float e = max(spacing, fine ? s.shore.w : s.basin.w);
    float dx = groundHeight(at + float2(e, 0.), e, s, land) - groundHeight(at - float2(e, 0.), e, s, land);
    float dz = groundHeight(at + float2(0., e), e, s, land) - groundHeight(at - float2(0., e), e, s, land);
    return normalize(float3(-dx, 2. * e, -dz));
}

// A place on a flat picture, and how far it moves from one pixel to the next.
struct Spot {
    float2 at, across, down;
};

// How thickly trees stand here, how wet the streams keep the ground, and how much of it is forest floor.
inline float3 standing(Spot spot, constant Survey &s, texture2d<float> cover, texture2d<float> fallsCover) {
    float2 at = spot.at, there = at - s.falls.xy;
    if (max(abs(there.x), abs(there.y)) < s.falls.z * .47)
        return fallsCover
            .sample(smooth_, there / s.falls.z + .5, gradient2d(spot.across / s.falls.z, spot.down / s.falls.z))
            .rgb;
    return max(abs(at.x), abs(at.y)) < 2040.
               ? cover.sample(smooth_, at / 4096. + .5, gradient2d(spot.across / 4096., spot.down / 4096.)).rgb
               : 0.;
}

// Close enough for the finest level.
inline float3 standing(float2 at, constant Survey &s, texture2d<float> cover, texture2d<float> fallsCover) {
    return standing(Spot{at, 0., 0.}, s, cover, fallsCover);
}

// How far crowns close the sky over a place, their edges included. Boughs reach out over the water.
inline float overhung(float2 at, constant Survey &s, texture2d<float> cover, texture2d<float> fallsCover) {
    float2 there = at - s.falls.xy;
    if (max(abs(there.x), abs(there.y)) < s.falls.z * .47)
        return saturate(fallsCover.sample(smooth_, there / s.falls.z + .5, level(2.3)).r * 1.4);
    return max(abs(at.x), abs(at.y)) < 2040.
               ? saturate(cover.sample(smooth_, at / 4096. + .5, level(2.3)).r * 1.4)
               : 0.;
}

// How much spray drifts over a place from the falls nearby.
inline float misted(float2 at, constant Survey &s, texture2d<float> fallsCover) {
    float2 there = at - s.falls.xy;
    return max(abs(there.x), abs(there.y)) < s.falls.z * .47
               ? smoothstep(.02, .16, fallsCover.sample(smooth_, there / s.falls.z + .5, level(4.5)).g)
               : 0.;
}

// Layers of the ground arrays, in the order of Art/Materials/ground.py.
enum Matter {
    litter = 0,
    grass = 1,
    shingle = 2,
    rock = 3,
    scree = 4,
    soil = 5,
    path = 6,
    face = 7,
    lichen = 8,
    mould = 9,
    mineral = 10 // relief only
};

struct Sample {
    float3 color;
    float3 relief; // how far the normal leans along U and V, and height
    float roughness;
};

// A material whose picture is `size` metres wide. Two offset, rotated reads blended by noise hide the repeat.
inline Sample matter(int layer, Spot spot, float size, float2 seed, texture2d_array<float> colors,
                     texture2d_array<float> reliefs) {
    const float2x2 turn = float2x2(.8, .6, -.6, .8) * .87;
    float2 p = spot.at / size, across = spot.across * exp2(rebuilt) / size,
           down = spot.down * exp2(rebuilt) / size;
    gradient2d step(across, down), turned(turn * across, turn * down);
    float pick = smoothstep(.46, .54, brokenNoise(seed * .13 + float(layer) * 5.1));
    float2 q = turn * p + 3.7;
    // Most ground shows only one of the two looks, and four samples of the scans are what it costs.
    float4 a = 0., b = 0., ra = 0., rb = 0.;
    if (pick < 1.) {
        a = colors.sample(tiled, p, layer, step);
        ra = reliefs.sample(tiled, p, layer, step);
    }
    if (pick > 0.) {
        b = colors.sample(tiled, q, layer, turned);
        rb = reliefs.sample(tiled, q, layer, turned);
    }
    float w = saturate(pick + (rb.b - ra.b) * .8 * (1. - abs(pick * 2. - 1.)));
    Sample s;
    s.color = mix(a.rgb, b.rgb, w);
    // The maps' Y points up the picture, V runs down it.
    float2 sa = (ra.rg * 2. - 1.) * float2(1., -1.);
    float2 sb = float2x2(.8, -.6, .6, .8) * ((rb.rg * 2. - 1.) * float2(1., -1.));
    s.relief = float3(mix(sa, sb, w), mix(ra.b, rb.b, w));
    s.roughness = mix(ra.a, rb.a, w);
    return s;
}

// One pass after mixing, so all the ground has the same fine grain at a joint.
// Use the drawn footprint, without the sharpening bias, to keep the pits still in motion.
inline void fineGround(thread Sample &ground, Spot spot, float range, texture2d_array<float> reliefs) {
    float strength = smoothstep(6., 2., range);
    if (strength <= 0.)
        return;
    float3 grain =
        reliefs.sample(tiled, spot.at / .4, mineral, gradient2d(spot.across / .4, spot.down / .4)).rgb - .5;
    ground.relief.xy += grain.xy * float2(1., -1.) * strength;
    ground.color *= 1. + grain.z * .65 * strength;
}

// The higher of two materials shows first where they meet.
inline float meet(float share, float over, float under) {
    return saturate(share + (over - under) * 4. * share * (1. - share));
}

inline Sample blend(Sample a, Sample b, float share) {
    float w = meet(share, b.relief.z, a.relief.z);
    a.color = mix(a.color, b.color, w);
    a.relief = mix(a.relief, b.relief, w);
    a.roughness = mix(a.roughness, b.roughness, w);
    return a;
}

// Steep only over a few metres: a bank of soil, not a cliff.
inline float lowBank(float2 at, constant Survey &s, Land land) {
    return smoothstep(.17, .10, 1. - groundNormal(at, 7., s, land).y);
}

inline float cliffShare(float up, float grain) {
    return smoothstep(.26, .44, 1. - up + (grain - .5) * .16);
}

// Scanned rock at three sizes, seen from one side: how far the normal leans along U and V, and height in
// metres.
inline float3 scanned(float2 side, float detail, texture2d_array<float> reliefs) {
    float2x2 turn = float2x2(.8, .6, -.6, .8);
    // The largest lies along the beds. A face shows many of its tiles at once, so its place wanders with a slow
    // noise and no pattern forms (after Inigo Quilez, "Texture repetition").
    float2x2 dip = float2x2(.976, .217, -.217, .976);
    float2 bed = dip * side / float2(33., 15.);
    float turnOf = valueNoise(side / 23.) * 9., first = floor(turnOf);
    float2 here = sin(float2(3., 7.) * first), next = sin(float2(3., 7.) * (first + 1.));
    float over = smoothstep(.35, .65, turnOf - first);
    float3 large =
        over < 1. ? reliefs.sample(tiled, bed + here, uint(face), level(detail - 4.2)).rgb : float3(0.);
    if (over > 0.)
        large = mix(large, reliefs.sample(tiled, bed + next, uint(face), level(detail - 4.2)).rgb, over);
    float3 medium = reliefs.sample(tiled, turn * side / 6.1, uint(rock), level(detail - 2.6)).rgb;
    float3 small = reliefs.sample(tiled, side / 1.9 + .17, uint(scree), level(detail - .9)).rgb;
    float2 lean = ((large.rg * 2. - 1.) * float2(1., -1.)) * dip * 1.1 +
                  ((medium.rg * 2. - 1.) * float2(1., -1.)) * turn * .9 +
                  (small.rg * 2. - 1.) * float2(1., -1.) * .5;
    return float3(lean, (large.b - .5) * 1.7 + (medium.b - .5) * .8 + (small.b - .5) * .16);
}

// Scanned rock on a wall that faces any way: a lean in world space, and height. Walls that face between two
// axes take from both, so no seam runs down them.
inline float4 scannedWall(float3 p, float2 plan, float detail, texture2d_array<float> reliefs) {
    float across = smoothstep(.3, .7, plan.x * plan.x / max(dot(plan, plan), 1e-5));
    float4 wall = 0.;
    if (across < 1.) {
        float3 seen = scanned(p.xy, detail, reliefs);
        wall += float4(seen.x, seen.y, 0., seen.z) * (1. - across);
    }
    if (across > 0.) {
        float3 seen = scanned(p.zy, detail, reliefs);
        wall += float4(0., seen.y, seen.x, seen.z) * across;
    }
    return wall;
}

// Worn beds of limestone that come and go along the wall, and gullies where water works on the joints, in
// metres.
inline float beds(float3 p) {
    float along = dot(p.xz, float2(.83, -.56));
    float bend = (brokenNoise(p.xz * .021) - .5) * 9. + (valueNoise(float2(along * .16, p.y * .22)) - .5) * 1.6;
    float bed = (p.y + dot(p.xz, float2(.13, .09)) + bend) / 1.55;
    float layer = floor(bed), t = fract(bed);
    float step_ = mix(hash(float2(layer, 3.7)), hash(float2(layer + 1., 3.7)), smoothstep(.72, .97, t));
    float kept = smoothstep(.35, .7, brokenNoise(float2(along * .06, p.y * .11) + 5.));
    // Joints stand nearly upright. Each ends at a bed, and the next one starts a little to the side. The level
    // line of a noise would close into loops.
    float storey = floor(p.y / 4.3 + 2. * valueNoise(p.xz * .03)), line = along * .13 + .012 * p.y,
          crack = floor(line);
    float where = .5 + .62 * (hash(float2(crack, storey)) - .5) + .05 * (valueNoise(p.xy * 1.1) - .5);
    float joint = smoothstep(.030, .0, abs(fract(line) - where)) * step(.62, hash(float2(storey, crack + 9.7)));
    return (step_ - .5) * .75 * kept - .55 * joint;
}

// The survey smooths the ground over half a metre. Near the eye, rock stands out from it and soil lies in
// humps.
inline float3 raised(float2 at, float spacing, float range, float h, float wet, constant Survey &s, Land land,
                     texture2d_array<float> reliefs) {
    float shown = smoothstep(130., 80., range);
    if (shown <= 0. || h < -6.)
        return float3(at.x, h, at.y);
    float3 n = groundNormal(at, spacing, s, land);
    float cliff = cliffShare(n.y, .5), stands = 0.;
    if (cliff > 0.) {
        // Low banks of soil and the walls that hold them stay near the survey.
        float firm = 1. - .72 * lowBank(at, s, land);
        float3 p = float3(at.x, h, at.y);
        stands = cliff * firm * (scannedWall(p, n.xz, log2(spacing / .002), reliefs).w + beds(p));
    }
    stands += (1. - cliff) * smoothstep(.03, .2, 1. - n.y) * smoothstep(.1, .6, h) *
              (brokenNoise(at * .8) - .45) * .6;
    // On the lowest ledges, an offset greater than the grid step folds triangles
    // back through the wall and can leave a loose stone clear of its support.
    stands *= mix(.24, 1., smoothstep(2., 10., h));
    // Streams have worn their beds smooth.
    stands *= shown * (1. - smoothstep(.45, .8, wet));
    return float3(at.x + n.x * stands, h + n.y * stands * .6, at.y + n.z * stands);
}
