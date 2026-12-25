#pragma once
#include "Light.h"
#include "Normals.h"
#include "Near.h"
#include "Woodlight.h"

// Mirrors `RECORD` in Art/Forest/plant.py.
struct Plant {
    packed_float3 place;
    float height;
    uchar kind, heading, hue, light;
    uchar closed, wide;
    // 1 on distant infill, 2 on its close replacement, 3 on garden plants that keep a mesh at every distance.
    // The last byte is how the ground climbs under those, and on the others whether a bough gives way to the
    // boat.
    uchar bank, spare;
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

// Two sets of twigs follow the sprays, then nine bark scans, the bank blades and what grows in gardens.
constant uint firstTwig = 12;
constant uint firstBark = 3 * firstTwig;
constant uint barks = 9;
constant uint bladeLayer = firstBark + barks;
constant uint gardenLayer = bladeLayer + 1;
// Mirrors the order of `Forest.kinds`. Everything planted in the gardens comes last, trees with pictures first.
constant uint firstBank = 51, firstGarden = 75;

inline bool isLeaf(uint layer) {
    return layer < firstBark || layer >= bladeLayer;
}

// Where the pictures of a kind lie. The bank trees have none.
inline uint pictureOf(uint kind) {
    return kind < firstBank ? kind : kind - (firstGarden - firstBank);
}

// Cut-out that keeps the same share of a spray at every size: one row of `cover` per layer, one value per mip
// level.
inline float wholeLeaf(float alpha, float lod, uint layer, constant float *cover) {
    // Bark has no coverage rows. The individual blades follow the twig entries, then the garden.
    layer = layer < firstBark ? layer : max(layer, bladeLayer) - barks;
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
    float climb;           // metres up for each metre along a hedge
    float3 out(float3 p) { // tree axes to the world
        return float3(c * p.x + s * p.z, p.y, -s * p.x + c * p.z);
    }
    float3 in(float3 p) { return float3(c * p.x - s * p.z, p.y, s * p.x + c * p.z); }
    // From the eye to a place on the tree.
    float3 at(float3 p) { return offset + out(p) + float3(0., p.x * climb, 0.); }
};

// 0 where one looks at trees, 1 where one looks at a wood.
inline float farWood(float range) {
    return smoothstep(170., 650., range);
}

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
    t.climb = p.bank == 3 ? (float(p.spare) - 128.) / 256. : 0.;
    // A hillside seen from the lake is a closed roof of round crowns. The trees of the survey leave gaps
    // between them that show from afar as bare trunks, so there each crown takes the room up to its neighbours.
    // Its crown reaches deep into that roof while its tip stays where it was measured.
    // What stands in a garden stands alone at any distance.
    float wood = p.kind < firstGarden ? farWood(length(t.offset.xz)) : 0.,
          deep = mix(.34, .08, k.conifer) * wood;
    t.scale *= 1. + float2(mix(.36, .10, k.conifer) * wood, deep);
    t.offset.y -= deep * p.height;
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

// In the order of the sprays and BLADE_ROWS in Art/Forest/foliage.py. The pictures bake this part
// once, so a beech keeps its yellow tips and an alder its duller green at every distance.
constant float3 sprayColors[firstTwig] = {
    {1.0, .70, .80}, {.88, .72, 1.02}, {.70, .64, .95}, {.68, .62, .92}, // spruce, beech, maple, hazel
    {.63, .62, .98}, {.67, .63, .84},  {.58, .49, .80}, {.98, .71, .62}, // ash, willow, alder, fir
    {.82, .68, .78}, {.86, .73, 1.10}, {.70, .63, .84}, {.86, .69, .78}  // larch, lime, whitebeam, yew
};
constant uint bladeSpecies[] = {6, 1, 3, 4};
// Two twigs of apple, cherry laurel, thuja, hydrangea and its flowers, vegetables, border.
constant float3 gardenColors[] = {{.86, .80, 1.05}, {.86, .80, 1.05}, {.92, .82, .90}, {.95, .86, .80},
                                  {.90, .80, .90},  {1., 1., 1.},     {.95, .86, .90}, {1., .95, .95}};

inline float3 sprayTint(TreeVertex v) {
    uint species = v.tag.y == bladeLayer ? bladeSpecies[uint(v.uv.y * 4)] : v.tag.y % firstTwig;
    float3 color = v.tag.y >= gardenLayer ? gardenColors[v.tag.y - gardenLayer] : sprayColors[species];
    return color * mix(float3(.86, .95, 1.10), float3(1.14, 1.05, .90), float(v.tag.w) / 255.);
}

// The same as `autumnOf` for the kinds of Art/Gardens/plants.py.
inline float4 gardenAutumn(uint kind) {
    if (kind < 4)
        return float4(2.7, 1.50, .70, .52); // apple, pear
    if (kind < 8)
        return float4(3.0, 1.60, .60, .34); // walnut
    if (kind < 10)
        return float4(4.0, 1.90, .60, .20); // maple
    if (kind < 12)
        return float4(1.9, 1.70, .70, .42); // copper beech
    if (kind < 16)
        return float4(3.1, 1.12, .75, .44); // beech hedge
    if (kind >= 28 && kind < 32)
        return float4(1.7, 1.10, .80, .50); // hydrangea
    return float4(1., 1., 1., 2.);
}

// What a kind of tree turns into: the colour it takes, against its summer green, and how late it does.
// Norway spruce, fir and yew keep their needles green. Alders drop their leaves nearly green.
inline float4 autumnOf(uint kind) {
    if (kind >= firstGarden)
        return gardenAutumn(kind - firstGarden);
    if (kind < 4 || (kind >= 16 && kind < 20))
        return float4(1., 1., 1., 2.);
    if (kind >= 20 && kind < 24)
        return float4(3.6, 1.75, .85, .62); // larch
    if ((kind >= 4 && kind < 8) || kind == 14)
        return float4(3.1, 1.12, .75, .38); // beech
    if (kind == 8 || kind == 9 || kind == 24 || kind == 25)
        return float4(4.3, 1.95, .60, .16); // maple
    if (kind >= 39 && kind < 43)
        return float4(3.9, 1.90, .65, .22); // lime
    if (kind == 10 || kind == 11 || kind == 26 || kind == 27 || (kind >= 29 && kind < 33))
        return float4(2.4, 1.45, .75, .46); // ash, willow
    if (kind >= 33 && kind < 37)
        return float4(1.5, 1.05, .8, .60); // alder
    if (kind < 47)
        return float4(3.3, 1.70, .65, .30); // hazel, whitebeam
    return float4(1., 1., 1., 2.);
}

// Neighbours of one kind turn weeks apart, so a wood in October is every colour from green to copper.
inline float3 seasonTint(Plant p, constant Frame &f) {
    float4 late = autumnOf(p.kind);
    if (late.w > 1.)
        return 1.;
    float own = fract(float(p.heading) * .381966 + float(p.hue) * .0137);
    float turned = smoothstep(0., .30, f.year.x - late.w - .45 * own);
    // Green leaves yellow first and go deep later.
    float3 deep = late.xyz * mix(float3(.80, 1.12, 1.2), float3(1.05, .80, .9), own);
    return mix(mix(float3(1.), float3(1.30, 1.20, .85), f.year.y), deep, turned);
}

inline float3 leafTint(Plant p, constant Frame &f) {
    float hue = mix(-.08, .08, float(p.hue) / 255.);
    float3 tint = float3(1. + hue, 1., 1. - hue);
    // The first four kinds are Norway spruce. The same three percent brown in the mirror and on the bank.
    if (p.kind < 4 && (17u * p.heading + p.hue) % 100u < 3)
        tint *= float3(2.1, .95, .70);
    // The two copper beeches.
    if (p.kind == firstGarden + 10 || p.kind == firstGarden + 11)
        tint *= float3(1.45, .44, 1.25);
    return tint * seasonTint(p, f) * mix(.75, 1.25, float(p.light) / 255.);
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
    bool needles;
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

constant float3 crownBounce = float3(.066, .091, .056);

inline float3 leafTransmission(float3 albedo, float leafy, bool needles) {
    return leafy * (needles ? albedo * float3(.85, .90, .47) : float3(.10, .17, .025));
}

// The forward lobe belongs to the rim. A leaf deep in a crown sees little of the solar disc.
inline float3 leafSun(float3 albedo, float3 through, float m, float absolute, float forward, float sunny) {
    return .5 * (absolute + m) * albedo +
           (.11 * (absolute - m) + .6 * pow(saturate(forward), 4.) * sunny) * through;
}

// Compare against sunlit turf in Terrain.metal under the same light, before the air and film.
inline float3 limitLeaf(float3 c, float3 sun, device const float4 *sh) {
    float3 sky = max(sh[0].rgb * .282095 + sh[1].rgb * .488603, 0.);
    float limit = 1.6 * luminance(float3(.060, .088, .024) * (sun + sky));
    return c * min(1., limit / max(luminance(c), 1e-6));
}

inline float3 lightFoliage(Foliage a, float shut, bool shore, Near nigh, float3 offset, float2 pixel,
                           constant Frame &f, device const float4 *sh, texture3d<float> air,
                           texture2d<float> ridges, depth2d_array<float> shadow, texture2d<float> panorama,
                           bool card = false) {
    float3 n = a.normal, l = f.sun.xyz, toEye = normalize(-offset);
    bool underside = a.leafy > 0. && dot(n, toEye) < 0.;
    if (underside)
        n = -n;
    float rough = (underside ? .70 : .45) + .25 * (a.rough - .5);
    // The low open edge receives sky from across the lake, even under a closed crown.
    float bank =
        card ? 0.
             : (1. - smoothstep(38., 60., length(offset))) * (1. - smoothstep(6., 19., offset.y + f.eye.y));
    if (!card) {
        float grey = luminance(a.albedo);
        a.albedo = mix(a.albedo, grey * float3(1.10, .96, 1.12), bank * .06);
        if (shore && underside)
            a.albedo *= float3(1.05, 1.03, 1.20);
    }
    float3 through = leafTransmission(a.albedo, a.leafy, a.needles);
    float3 world = offset + f.eye.xyz;
    float2 far = farShadow(world, ridges);
    float open = skyGap(a.open) * (1. - .70 * shut) * far.y * nigh.open;
    // The overhead cover map misses the open half of the horizon at the water's edge.
    // Retain the occlusion of the shoot itself and of the objects immediately around it.
    float horizon = bank * (.18 + .82 * a.open) * (.36 + .64 * nigh.open) * (1. - .6 * shut);
    open += .63 * horizon * (1. - open);
    // Offset two-sided blades towards the sun whichever side faces the eye.
    float3 facing = a.leafy > 0. && dot(n, l) < 0. ? -n : n;
    float lit = card ? spraySun(offset, facing, f, shadow) : nearShadow(offset, facing, pixel, f, shadow);
    float3 daylight = far.x * heightLight(world.y, f) * f.sunlight.rgb;
    float3 sun = daylight * nigh.sun * lit;
    // Close by the shadow maps draw each leaf's shadow. Farther off a texel holds whole clumps, so what the
    // tree knows of itself takes over.
    sun *= mix(1., smoothstep(.10, .62, a.sunny), smoothstep(15., 90., length(offset)) * .85 + .15);
    float nl = dot(n, l), nv = max(.05, dot(n, toEye));
    float3 h = normalize(l + toEye);
    // E[max(0,n.l)] = (E[n.l] + E[abs(n.l)]) / 2. Approximate the absolute moment
    // with a smooth fit between aligned leaves and a uniform sphere (mean absolute cosine .5).
    float m = nl * a.coherence;
    float absolute = sqrt(m * m + .25 * (1. - a.coherence * a.coherence));
    float3 c = leafSun(a.albedo, through, m, absolute, dot(-toEye, l), a.sunny);
    // The wax on a leaf throws back the sun.
    c += saturate(nl) * a.leafy * a.coherence * (.011 + bank * .019) * pi *
         min(glint(rough, saturate(nl), nv, saturate(dot(n, h))), 5.);
    // Deep in the crown the light has met other leaves on its way and loses the sky's blue.
    float3 average = sh[0].rgb * .282095;
    float3 sky = card ? max(average + .488603 * (sh[1].rgb * n.y + sh[2].rgb * n.z + sh[3].rgb * n.x), 0.)
                      : skylight(n, sh);
    float3 fill = mix(luminance(sky) * float3(.96, 1.03, .92), sky, saturate(open * 1.9));
    // A thin leaf also passes on what falls on its other side.
    float3 back = card ? max(2. * average - sky, 0.) : skylight(-n, sh);
    c = c * sun + open * (fill * a.albedo * 1.15 + back * through * .35);
    // The lowest leaves see the reflection of the sky beneath them.
    float3 lake = a.leafy > 0. ? float3(.42, .66, .72) : float3(.52, .62, .66);
    c += average * lake * horizon * (.36 - .26 * n.y) * (a.albedo + .55 * through);
    // The same wax gives shaded leaves the colour of the sky where they can see it.
    if (a.leafy > 0.) {
        float2 split = splitSum(rough, nv);
        float3 mirror = roughSky(panorama, reflect(-toEye, n), rough, rough * 6.);
        // What closes the leaf in stands in the mirror too, darker than the sky it hides.
        c += mix(average, mirror * pi, a.coherence) * a.leafy * open * a.open * (.04 * split.x + split.y);
    }
    // Sunlit leaves all around throw some of their light into the shade.
    // A trunk gets as much from the brown floor.
    float3 around = a.leafy > 0. ? mix(crownBounce, float3(.080, .110, .058), bank) : float3(.078, .080, .058);
    c += a.albedo * around * f.sunlight.rgb * saturate(f.sun.y) * far.x * (.05 + .95 * a.open);
    c += (a.albedo + through * .5) * nigh.bounce * pi;
    return throughAir((a.leafy > 0. ? limitLeaf(c, daylight, sh) : c) / pi, offset, air);
}
