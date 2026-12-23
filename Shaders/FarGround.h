#pragma once
#include "Light.h"

// Ground too far for real trees and stones, where the photograph alone would blur.

struct Crown {
    float2 lean; // from the middle of the tree, in crown widths
    float seed;
};

// The nearest of the trees that fill a jittered grid.
inline Crown crownAt(float2 at, float size) {
    float2 p = at / size + (brokenNoise(at / 3.) - .45) * .5, corner = floor(p - .5);
    Crown best = {0., 0.};
    float least = 9.;
    for (int k = 0; k < 4; ++k) {
        float2 cell = corner + float2(k & 1, k >> 1), o = p - cell - .5 - (hash2(cell) - .5) * .92;
        float d = dot(o, o);
        if (d < least) {
            least = d;
            best = {o, hash(cell + 31.7)};
        }
    }
    return best;
}

// `seen` is the photograph, `trees` how much of the ground is under crowns, `footprint` metres in a pixel.
inline void detailFarGround(thread Surface &s, float3 world, float3 seen, float trees, float range,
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

    float fine = far * trees * smoothstep(5., 1.6, footprint);
    if (fine > 0.) {
        Crown c = crownAt(at, 7.5);
        float d = saturate(length(c.lean) * mix(1.7, 1.25, c.seed)), dome = 1. - d * d;
        s.normal = normalize(n + float3(c.lean.x, 0., c.lean.y) * 1.1 * fine);
        s.open *= mix(1., .32 + .95 * dome, fine);
        float3 tint = mix(float3(.80, .92, .82), float3(1.32, 1.16, .92), c.seed) * mix(.5, 1.22, dome) *
                      (.78 + .44 * valueNoise(at / 1.1));
        s.albedo *= mix(float3(1.), tint, fine);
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
