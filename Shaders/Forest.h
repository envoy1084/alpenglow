#pragma once
#include "Light.h"
#include "Normals.h"
#include "Near.h"

// Mirrors `RECORD` in Art/Forest/plant.py.
struct Plant {
    packed_float3 place;
    float height;
    uchar kind, heading, hue, light;
    uchar closed, wide;
    uchar bank, spare; // 1 on distant infill, 2 on its close replacement
};

struct TreeVertex {
    packed_float3 place;
    packed_short2 normal;
    half2 uv;
    uchar4 tag;  // openness, layer, sway, hue
    uchar4 view; // how the way out of the crown changes with direction, and its mean
};

// One plant to draw. `share` is the part of its pixels it owns while two levels swap:
// pixels below it when positive, pixels above it when negative.
struct Seen {
    uint plant;
    float share;
};

inline bool notMine(float share, float noise) {
    return share >= 0. ? noise >= share : noise < -share;
}

// Use a second, perpendicular interleaved gradient for coverage. Taking multiples of
// the level fade's gradient makes a visible comb along partly covered edges.
inline float leafNoise(float2 pixel, float frame) {
    return dither(float2(pixel.y, -pixel.x), frame + 17.);
}

// Two sets of twigs follow the sprays, then nine bark scans and the bank blades.
constant uint firstTwig = 12;
constant uint firstBark = 3 * firstTwig;
constant uint bladeLayer = firstBark + 9;

inline bool isLeaf(uint layer) {
    return layer < firstBark || layer == bladeLayer;
}

// Cut-out that keeps the same share of a spray at every size: one row of `cover` per layer, one value per mip
// level.
inline float wholeLeaf(float alpha, float lod, uint layer, constant float *cover) {
    // Bark has no coverage rows. The individual blades follow the twig entries.
    layer = min(layer, firstBark);
    float at = clamp(lod, 0., 11.);
    int low = int(at);
    return alpha * mix(cover[layer * 12 + low], cover[layer * 12 + min(low + 1, 11)], at - float(low));
}

struct Kind {
    float height, radius;
    float conifer;
    uint start, count;
    float bottom;      // lowest tip in the picture, relative to the trunk foot
    float low, spread; // lowest and widest tips across all levels
};

// The picture is rebuilt at twice the size it is drawn, so maps are read one level finer than the pixels ask.
constant float finer = -1.;

// Views of each kind around and above, side by side in one map.
constant int turns = 16, tilts = 4;
constant float tiltAngle[tilts] = {-.44, .0, .44, 1.05};

struct Stance {
    float s, c;            // heading
    float2 scale;          // width, height
    float3 offset;         // foot, from the eye
    float3 out(float3 p) { // tree axes to the world
        return float3(c * p.x + s * p.z, p.y, -s * p.x + c * p.z);
    }
    float3 in(float3 p) { return float3(c * p.x - s * p.z, p.y, s * p.x + c * p.z); }
};

inline Stance stand(Plant p, Kind k, constant Frame &f) {
    Stance t;
    float a = float(p.heading) / 255. * 2. * pi;
    t.s = sin(a);
    t.c = cos(a);
    float tall = p.height / k.height;
    // Broad crowns take what room they find. Spruces keep nearer to their shape.
    float wide = float(p.wide) / 255.;
    t.scale = float2(tall * mix(mix(.80, 1.26, wide), mix(.86, 1.26, wide), k.conifer), tall);
    t.offset = float3(p.place) - f.eye.xyz;
    // The Earth curves away.
    t.offset.y -= dot(t.offset.xz, t.offset.xz) / 1.272e7;
    return t;
}

// Trunks lean with the gusts, limbs swing and leaves flutter. `limb` is how freely a point moves.
// `past` receives the same a frame ago.
inline float3 sway(float3 p, float limb, Plant plant, constant Frame &f, thread float3 &past) {
    float time = f.eye.w, dt = f.wake.w;
    float wind = min(f.wind.z, 14.), phase = float(plant.hue) * .11 + dot(plant.place.xz, float2(.031, .027));
    float share = saturate(p.y / plant.height);
    // Between two frames each wave moves on by a small step, so its slope gives where it was.
    float3 turn = float3(time * 1.31 + phase * 2.7, time * 1.9 + phase * 3. + dot(p, float3(.9, .5, .7)),
                         time * 6.3 + dot(p, float3(7.1, 5.3, 6.7)));
    float3 slope, wave = sincos(turn, slope), old = wave - slope * float3(1.31, 1.9, 6.3) * dt;
    // The patch of wind over a tree hardly moves within a frame.
    float patch = .2 + .85 * gustOver(plant.place.xz, time, f);
    float gust = patch + .22 * wave.x, oldGust = patch + .22 * old.x;
    float3 along = float3(f.wind.x, 0., f.wind.y);
    float3 lean = along * (.00075 * wind * plant.height * share * share);
    float3 swing = (along * .5 + float3(.3, .7, -.2)) * (.0045 * wind * limb);
    float3 flutter = float3(.4, .8, .5) * (.0016 * wind * limb);
    past = lean * oldGust + swing * old.y * oldGust + flutter * old.z;
    return lean * gust + swing * wave.y * gust + flutter * wave.z;
}

// No two trees are the same green, nor two limbs of one tree. Ash and young beech stand out light and yellow
// among darker crowns, and spruce is nearly black beside them.
inline float3 leafTint(Plant p, Kind k, float limb) {
    float own = (float(p.hue) / 255. - .5) * 1.5 + .5, l = float(p.light) / 255.;
    float h = saturate(own + (limb - .5) * .30), fresh = hash(float2(p.heading, p.hue) + p.kind * 17.);
    float3 broad = mix(float3(.48, .60, .85), float3(.93, .84, .69), h) * mix(.62, 1.10, fresh);
    float3 dark = mix(float3(.52, .54, .68), float3(.93, .73, .57), h);
    return mix(broad, dark, k.conifer) * mix(.46, 1.04, l);
}

// Twigs are clothed in shade and needles. Only stout wood shows its bark's own colour.
// A conifer's trunk stands in the dark of its own crown, grey with lichen and fallen needles.
inline float3 barkTint(float limb, float conifer, float rise) {
    return mix(float3(1.), float3(.26, .30, .30), saturate(limb * 2.)) *
           mix(float3(1.), float3(.40, .44, .46), conifer * smoothstep(.04, .22, rise));
}

struct Foliage {
    float3 albedo;
    float3 normal;
    float open;  // to the sky
    float sunny; // share of the sun its own crown lets by
    float leafy; // 0 on bark
    float rough;
    float coherence; // length of the mean unit normal
};

// How freely a leaf sees out of its own crown along `way`, in tree axes.
inline float seeOut(float4 view, float3 way) {
    return saturate(view.w + dot(view.xyz * 2. - 1., way) * 2.);
}

// Sky reaches an interior leaf through its own spray as well as through gaps
// in the crown. The two tend to open together at the edge of a bough.
inline float skyGap(float open) {
    return .05 + .95 * open * (.46 + .54 * open);
}

// A texel of the distant shadow maps already spans a spray. One bilinear comparison
// keeps those dark pockets between branches. Near meshes still use the wider filter.
inline float spraySun(float3 offset, float3 n, constant Frame &f, depth2d_array<float> map) {
    constexpr sampler compare(filter::linear, compare_func::greater_equal, address::clamp_to_edge);
    for (int i = 1; i < 4; ++i) {
        float width = f.cascade[i].w;
        float3 q = (offset - f.cascade[i].xyz) / width + n * ((i == 3 ? 1. : 3.2) / map.get_width());
        float2 p = float2(dot(q, f.squareRight[i].xyz), dot(q, f.squareUp[i].xyz));
        if (max(abs(p.x), abs(p.y)) <= .97)
            return map.sample_compare(compare, p * float2(.5, -.5) + .5, uint(i),
                                      max(0., dot(q, f.squareSun[i].xyz) * f.sunRight.w + .5));
    }
    return 1.;
}

// Light on a crown. `rise` is height over the height of the whole tree.
// How far neighbours close in this height of a crown.
inline float shutIn(Plant p, float rise) {
    return float(p.closed) / 255. * (1. - smoothstep(.35, 1., rise));
}

inline float3 lightFoliage(Foliage a, float shut, bool shore, Near nigh, float3 offset, float2 pixel,
                           constant Frame &f, device const float4 *sh, texture3d<float> air,
                           texture2d<float> ridges, depth2d_array<float> shadow, bool card = false) {
    float3 n = a.normal, l = f.sun.xyz, toEye = normalize(-offset);
    // The low open edge receives sky from across the lake, even under a closed crown.
    float bank =
        card ? 0.
             : (1. - smoothstep(38., 60., length(offset))) * (1. - smoothstep(6., 19., offset.y + f.eye.y));
    if (!card) {
        float grey = luminance(a.albedo);
        a.albedo = mix(a.albedo, grey * float3(1.10, .96, 1.12), bank * .06);
        if (shore && a.leafy > 0. && dot(n, toEye) < 0.) {
            n = -n;
            a.albedo *= float3(1.05, 1.03, 1.20);
        }
    }
    // Light that comes through is yellower: leaves hold back blue and red.
    float3 through = a.albedo * float3(.85, .90, .47) * a.leafy;
    float3 world = offset + f.eye.xyz;
    float2 far = farShadow(world, ridges);
    float open = skyGap(a.open) * (1. - .70 * shut) * far.y * nigh.open;
    // The overhead cover map misses the open half of the horizon at the water's edge.
    // Retain the occlusion of the shoot itself and of the objects immediately around it.
    float horizon = bank * (.18 + .82 * a.open) * (.36 + .64 * nigh.open) * (1. - .6 * shut);
    open += .63 * horizon * (1. - open);
    // Offset two-sided blades towards the sun whichever side faces the eye.
    float3 facing = a.leafy > 0. && dot(n, l) < 0. ? n * (1. - 2. * bank) : n;
    float lit = card ? spraySun(offset, n, f, shadow) : nearShadow(offset, facing, pixel, f, shadow);
    float3 sun = far.x * nigh.sun * lit * heightLight(world.y, f) * f.sunlight.rgb;
    // Close by the shadow maps draw each leaf's shadow. Farther off a texel holds whole clumps, so what the
    // tree knows of itself takes over.
    sun *= mix(1., smoothstep(.10, .62, a.sunny), smoothstep(15., 90., length(offset)) * .85 + .15);
    float nl = dot(n, l), nv = max(.05, dot(n, toEye));
    float3 h = normalize(l + toEye);
    // E[max(0,n.l)] = (E[n.l] + E[abs(n.l)]) / 2. Approximate the absolute moment
    // with a smooth fit between aligned leaves and a uniform sphere (mean absolute cosine .5).
    float m = nl * a.coherence;
    float absolute = sqrt(m * m + .25 * (1. - a.coherence * a.coherence));
    float3 c =
        .5 * (absolute + m) * a.albedo + ((absolute - m) * .225 + .12 * saturate(dot(-toEye, l))) * through;
    // Low sun passing through a backlit blade is strongest towards the light.
    c += bank * through * saturate(-nl) * (.30 + .52 * saturate(dot(-toEye, l)));
    // The wax on a leaf throws back the sun.
    c += saturate(nl) * a.leafy * a.coherence * (.011 + bank * .019) * pi *
         min(glint(a.rough, saturate(nl), nv, saturate(dot(n, h))), 5.);
    // Deep in the crown the light has met other leaves on its way and comes in green.
    float3 average = sh[0].rgb * .282095;
    float3 sky = card ? max(average + .488603 * (sh[1].rgb * n.y + sh[2].rgb * n.z + sh[3].rgb * n.x), 0.)
                      : skylight(n, sh);
    float3 fill = mix(luminance(sky) * float3(.94, 1.04, .94), sky, saturate(open * 1.9));
    // A thin leaf also passes on what falls on its other side.
    c = c * sun + open * (fill * a.albedo * 1.15 +
                          luminance(card ? max(2. * average - sky, 0.) : skylight(-n, sh)) * through * .7);
    // The lowest leaves see the reflection of the sky beneath them.
    float3 lake = a.leafy > 0. ? float3(.42, .66, .72) : float3(.52, .62, .66);
    c += average * lake * horizon * (.36 - .26 * n.y) * (a.albedo + .55 * through);
    // The same wax gives shaded leaves the colour of the sky where they can see it.
    c += (card ? average : skylight(reflect(-toEye, n), sh)) * a.leafy * open *
         (.020 + (.05 + bank * .02) * pow(1. - nv, 4.));
    // Sunlit leaves all around throw some of their light into the shade.
    // A trunk gets as much from the brown floor.
    float3 around =
        a.leafy > 0. ? mix(float3(.064, .091, .055), float3(.080, .112, .050), bank) : float3(.078, .080, .058);
    c += a.albedo * around * f.sunlight.rgb * saturate(f.sun.y) * far.x * (.05 + .95 * a.open);
    return throughAir(c / pi + (a.albedo + through * .5) * nigh.bounce, offset, air);
}
