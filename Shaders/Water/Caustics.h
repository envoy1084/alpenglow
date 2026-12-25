#pragma once
#include "Light.h"

// Sunlight gathered by the ripples, on a square of lake around the eye. Red, green and blue hold
// the light at three depths under it. See Caustics.metal.
constant float causticSpan = 14.;
constant float3 causticDepth = float3(.35, 1.2, 4.);

inline float2 causticCentre(constant Frame &f, uint cells) {
    float cell = causticSpan / float(cells);
    return floor(f.eye.xz / cell) * cell;
}

inline float gathered(float2 surface, float depth, float range, constant Frame &f, texture2d<float> light) {
    uint cells = light.get_width();
    float2 q = (surface - causticCentre(f, cells)) / causticSpan;
    float inside = 1. - smoothstep(.40, .49, max(abs(q.x), abs(q.y)));
    if (inside <= 0.)
        return 1.;
    float blur = log2(max(1., range * f.up.w * float(cells) / causticSpan));
    float3 c = light.sample(smooth_, q + .5, level(blur)).rgb;
    float v = depth < causticDepth.x   ? mix(1., c.x, depth / causticDepth.x)
              : depth < causticDepth.y ? mix(c.x, c.y, log(depth / .35) / 1.232)
                                       : mix(c.y, c.z, saturate(log(depth / 1.2) / 1.204));
    // Flour in the water blurs the pattern with depth.
    return mix(1., v, inside * exp(-.16 * depth));
}

// Sun that reaches a point under water, relative to a flat lake.
inline float causticSun(float3 world, float range, constant Frame &f, texture2d<float> light) {
    float depth = -world.y;
    if (depth <= 0. || f.sun.y <= 0.)
        return 1.;
    float3 down = refract(-f.sun.xyz, float3(0., 1., 0.), 1. / 1.333);
    return gathered(world.xz + down.xz / down.y * depth, depth, range, f, light);
}

// Sun thrown up by the ripples onto hulls, rocks and the undersides of leaves and jetties.
// A mirror turns light eight times as far as the refracted ray, so a low point reads a deep layer.
inline float3 rippleLight(float3 world, float3 n, float range, constant Frame &f, texture2d<float> light) {
    if (world.y <= 0. || world.y > 6. || f.sun.y <= .02)
        return 0.;
    float3 from = normalize(float3(f.sun.x, -f.sun.y, f.sun.z));
    float facing = saturate(dot(n, from));
    if (facing <= 0.)
        return 0.;
    float2 surface = world.xz + f.sun.xz / f.sun.y * world.y;
    float share = .02 + .98 * pow(1. - f.sun.y, 5.);
    float v = gathered(surface, clamp(world.y * 8., .3, 6.), range, f, light);
    return f.sunlight.rgb * share * facing * v * smoothstep(6., 1., world.y) / pi;
}
