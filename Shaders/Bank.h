#pragma once
#include "Slopes.h"

struct Covering {
    float wood, wet, cliff, beach;
    float earth; // share of the steep ground that is a low bank of soil
    float mist;  // how much spray drifts over it
};

// Soil on a slope under trees: dark with leaf mould and damp, with fallen leaves caught wherever they can lie.
inline Sample woodedSoil(Spot spot, float footprint, float size, texture2d_array<float> colors,
                         texture2d_array<float> reliefs) {
    float2 at = spot.at;
    Sample earth = matter(soil, spot, size, at, colors, reliefs);
    earth.color *= float3(.46, .42, .38);
    Sample leaves = matter(litter, spot, 1.4, at + 13., colors, reliefs);
    leaves.color *= .7;
    return blend(earth, leaves, smoothstep(.36, .62, brokenNoise(at * 1.1 + 71., footprint * 1.1)) * .9);
}

// What the bank is made of within a few hundred metres of the eye.
inline Sample bank(float3 world, float footprint, float3 n, float3 fine, Spot spot, float3 seen,
                   thread Covering &on, texture2d_array<float> colors, texture2d_array<float> reliefs) {
    float2 at = spot.at;
    float grain = brokenNoise(at * .31, footprint * .31), broad = brokenNoise(at * .047 + 9., footprint * .047);
    float steep = 1. - n.y;
    float shady = max(on.mist, on.wood * .85);
    float stony = max(on.beach, smoothstep(.4, .8, on.wet) * .8);
    Sample ground = {};
    if (max(on.cliff, stony) < 1.) {
        if (on.wood > .02) {
            ground = matter(litter, spot, 1.9, at, colors, reliefs);
            float old = smoothstep(.42, .58, broad),
                  bare = smoothstep(.16, .30, steep + (grain - .5) * .3) * .7;
            if (old > 0.)
                ground = blend(ground, matter(mould, spot, 1.5, at, colors, reliefs), old);
            if (bare > 0.)
                ground = blend(ground, woodedSoil(spot, footprint, 2.3, colors, reliefs), bare);
            // Moss runs over the shaded floor in cushions.
            float cushion =
                smoothstep(.40 - on.mist * .1, .58 - on.mist * .1,
                           brokenNoise(at * .53 + 31., footprint * .53) * .7 + ground.relief.z * .3);
            ground.color =
                mix(ground.color * .85, float3(.022, .034, .009) * (.5 + ground.relief.z), cushion * .46);
        }
        if (on.wood < .98) {
            Sample open = matter(grass, spot, 2.1, at, colors, reliefs);
            // The photograph sets the broad colour of open ground and the scan its grain.
            float3 mean = colors.sample(tiled, at, int(grass), level(12)).rgb;
            // Turf runs down to the beach, whatever paths the photograph shows there.
            float bare = smoothstep(.08, -.15, 1. - max(seen.r, seen.b * 1.08) / max(seen.g, .01)) *
                         smoothstep(1.5, 5., world.y) * smoothstep(.22, .12, steep);
            float3 broadly =
                mix(float3(.075, .105, .030), seen, smoothstep(.0, .02, seen.g - max(seen.r, seen.b * 1.08)));
            broadly *= min(1., .085 / luminance(broadly));
            open.color *= mix(float3(1.), clamp(broadly / max(mean, .02), .35, 2.4), .8);
            // The scan was taken in a dry month. Between the blades of a wet summer lies more green than straw.
            open.color = mix(open.color, broadly * luminance(open.color) / luminance(broadly), .75);
            if (bare > 0.)
                open = blend(open, matter(path, spot, 1.7, at, colors, reliefs), bare);
            ground = on.wood > .02 ? blend(open, ground, on.wood) : open;
        }
        float loose = smoothstep(.17, .3, steep + (grain - .5) * .22) * mix(.75, .22, on.wood) *
                      mix(.12, 1., barren(seen));
        if (loose > 0. && on.cliff < 1.)
            ground = blend(ground, matter(scree, spot, 2.6, at, colors, reliefs), loose);
    }
    if (stony > 0. && on.cliff < 1.) {
        Sample stones = matter(shingle, spot, .9, at, colors, reliefs);
        stones = blend(stones, matter(scree, spot, 1.7, at, colors, reliefs), smoothstep(.4, .6, broad));
        // Where the wood comes down to the lake, moss and fallen leaves darken the stones.
        stones.color *= mix(1., .82, on.wood);
        ground = stony >= 1. ? stones : blend(ground, stones, stony);
    }
    if (on.cliff > 0.) {
        float2 side = at;
        // Walls under trees or beside a fall stay damp, dark and mossy.
        float broken = smoothstep(.4, .6, brokenNoise(side * .21, footprint * .21));
        Sample crag = broken < 1. ? matter(rock, spot, 3.7, side, colors, reliefs)
                                  : matter(face, spot, 5.1, side * 1.7, colors, reliefs);
        if (broken > 0. && broken < 1.)
            crag = blend(crag, matter(face, spot, 5.1, side * 1.7, colors, reliefs), broken);
        // A finer read of the same stone keeps it crisp when the eye is close.
        Sample chip = matter(rock, spot, .97, side * 3., colors, reliefs);
        crag.color *= clamp(luminance(chip.color) / .2, .45, 1.7);
        crag.relief.xy += chip.relief.xy * .7;
        crag.color *= float3(.97, .985, .965) * mix(1., .56, shady);
        // Water runs down in dark and chalky streaks. Moss sits on every ledge that holds soil.
        float along = side.x + grain * .6;
        float dark = smoothstep(.50, .72, brokenNoise(float2(along * .55, world.y * .14)));
        float chalk = smoothstep(.58, .78, brokenNoise(float2(along * .8 + 40., world.y * .21)));
        crag.color *= mix(1., .36, dark * .85);
        crag.color = mix(crag.color, float3(.42, .42, .395), chalk * .35);
        // Iron stains a few walls ochre, the rest lean to blue.
        crag.color *=
            mix(float3(.93, .99, 1.05), float3(1.05, 1., .90), brokenNoise(side * .09 + 3., footprint * .09));
        float grown = smoothstep(.52, .75, brokenNoise(side * .4 + 17., footprint * .4)) * .55;
        if (grown > 0.)
            crag = blend(crag, matter(lichen, spot, 1.6, side, colors, reliefs), grown);
        if (on.earth > 0.) {
            // A bank the waves have cut: dark soil with stones in it, damp towards the foot.
            Sample cut = matter(soil, spot, 1.3, side, colors, reliefs);
            if (on.wood > 0.)
                cut = blend(cut, woodedSoil(spot, footprint, 1.3, colors, reliefs), on.wood);
            cut.color *= mix(.55, 1., smoothstep(.2, 2.5, world.y));
            Sample rubble = matter(scree, spot, 1.1, side, colors, reliefs);
            cut = blend(cut, rubble, smoothstep(.5, .66, brokenNoise(side * .9 + 23., footprint * .9)));
            // Turf creeps down over it wherever the waves do not reach.
            float turf =
                smoothstep(.30, .46,
                           brokenNoise(world.xz * .7 + world.y * .5 + 61.) + .08 * (cut.relief.z - .5)) *
                smoothstep(.35, 1.3, world.y + grain - .5) * .92;
            if (turf > 0.) {
                Sample blades = matter(grass, spot, 1.3, side, colors, reliefs);
                blades.color = luminance(blades.color) * (.35 + .75 * grain) * float3(.52, .66, .24);
                // Under trees it is moss that creeps, not turf.
                if (on.wood > 0.) {
                    Sample cushions = matter(lichen, spot, .9, side, colors, reliefs);
                    cushions.color = float3(.030, .044, .010) * (.4 + cushions.relief.z);
                    blades = blend(blades, cushions, on.wood);
                }
                cut = blend(cut, blades, turf);
            }
            crag = blend(crag, cut, on.earth);
        }
        ground = on.cliff >= 1. ? crag : blend(ground, crag, on.cliff);
    }
    // Moss sits in cushions on every ledge that holds soil, and over all that spray keeps damp but does not
    // scour.
    float damp = max(shady, smoothstep(.03, .26, on.wet + (grain - .5) * .12)) * smoothstep(.8, .5, on.wet);
    float holds = saturate(fine.y * 1.6 - .35) * max(on.cliff * .55, damp);
    float cushion = brokenNoise(at * 1.9 + 51., footprint * 1.9);
    float mossy = smoothstep(.56, .75, holds * .45 + cushion * .61 + (.5 - ground.relief.z) * .34) *
                  smoothstep(.15, .6, world.y + .26 * (grain - .5)) * step(.01, holds);
    if (mossy > 0.) {
        Sample pile = matter(lichen, spot, .62, at * 2., colors, reliefs);
        // Tips of single shoots, as fine as the pixels can hold.
        float shoots = mix(valueNoise(at * 310.), .5, smoothstep(.0015, .005, footprint));
        float tuft = saturate(.18 + (pile.relief.z - .5) * .4 + brokenNoise(at * 23., footprint * 23.) * .28 +
                              brokenNoise(at * 97., footprint * 97.) * .22 + shoots * .3);
        // Cushions a hand or a pace wide, dark where they meet.
        float lumps = .45 + .75 * smoothstep(.3, .62, brokenNoise(at * 4.3 + 9., footprint * 4.3)) *
                                smoothstep(.2, .6, broad + .15);
        ground.color =
            mix(ground.color,
                mix(float3(.010, .018, .003), float3(.040, .058, .010), tuft * tuft * 1.7) * lumps, mossy);
        ground.relief.z = mix(ground.relief.z, .45 + tuft * .6, mossy);
        ground.relief.xy =
            mix(ground.relief.xy,
                pile.relief.xy * .5 + (float2(valueNoise(at * 140.), valueNoise(at * 140. + 70.)) - .5) * .7 *
                                          smoothstep(.010, .003, footprint),
                mossy);
        ground.roughness = mix(ground.roughness, .95, mossy);
    }
    return ground;
}
