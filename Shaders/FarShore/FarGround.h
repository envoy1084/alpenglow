#pragma once
#include "DistantWoods.h"

// Ground too far for real trees and stones, where the photograph alone would blur.

// `seen` is the photograph, `trees` how much of the ground is under crowns and `firs` how
// many of those have needles, `footprint` metres in a pixel.
inline void detailFarGround(thread Surface &s, float3 world, float3 seen, float trees, float firs, float range,
                            float footprint, constant Frame &f) {
    float far = smoothstep(1000., 1600., range);
    if (far <= 0. || world.y < .5 || f.air.z > 0.)
        return;
    float2 at = world.xz;
    float3 n = s.normal;
    // The photograph and the coarse far ground disagree about the waterline by metres.
    float lake = smoothstep(1.15, 1.45, min(seen.g, seen.b) / max(seen.r, .01)) * smoothstep(14., 6., world.y);
    s.albedo =
        mix(s.albedo, mix(float3(.045, .07, .028), float3(.16, .155, .14), brokenNoise(at / 9.)), lake * far);
    float most = max3(seen.r, seen.g, seen.b), least = min3(seen.r, seen.g, seen.b);
    float grey = smoothstep(.42, .20, (most - least) / max(most, .01)) * (1. - trees);
    float steep = 1. - n.y;

    if (trees > 0.) {
        Canopy c = canopyAt(world, n, firs, footprint, f);
        s.normal = normalize(n + c.lean * far * trees);
        s.open *= mix(1., c.open, far * trees);
        s.albedo = mix(s.albedo, c.leaf, far * trees);
    }

    float crag = far * grey * smoothstep(.16, .34, steep);
    if (crag > 0.) {
        // Limestone lies in beds that dip gently, cut by gullies that run straight down.
        float along = dot(at, normalize(float2(-n.z, n.x) + 1e-4));
        float bed = world.y + along * .13 + 22. * valueNoise(at / 130.);
        float layers = valueNoise(float2(bed / 9., along / 210.)) * .6 +
                       valueNoise(float2(bed / 3.6, along / 90.)) * .4 * smoothstep(4., 1.5, footprint);
        float cracks = brokenNoise(float2(along / 13., world.y / 95.));
        s.albedo *= mix(1., mix(.58, 1.35, layers) * mix(.70, 1.2, cracks), crag);
        s.normal = normalize(s.normal + float3(0., (layers - .5) * .9, 0.) * crag);
        s.open *= mix(1., mix(.55, 1.1, cracks), crag);
    }

    float grass = far * (1. - trees) * (1. - grey);
    if (grass > 0.) {
        // Tufts, hollows and the paths that cattle tread along the slope.
        float tuft = brokenNoise(at / 17.), path = valueNoise(float2(world.y / 3.2, dot(at, float2(.02, .02))));
        s.albedo *= mix(1., (.72 + .56 * tuft) * mix(1., .86 + .28 * path, steep), grass);
    }

    // What the winter left in hollows that the sun hardly reaches.
    float high = smoothstep(1500., 2150., world.y);
    if (high > 0.) {
        float lie = brokenNoise(at / 115. + 9.) * .75 + valueNoise(at / 23.) * .15;
        float cold = high * .24 + max(0., -n.z) * .16 - smoothstep(.35, .6, steep) * .25;
        float snow = smoothstep(.66, .70, lie + cold) * far;
        s.albedo = mix(s.albedo, float3(.74, .77, .80), snow);
        s.normal = normalize(mix(s.normal, n, snow));
        s.open = mix(s.open, 1., snow);
    }
}
