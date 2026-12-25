#pragma once
#include "Frame.h"
#include "Light.h"

// Hairlines that a paddle, sand and a car roof leave in a shell: which way each leans, and how much of this
// place it takes.
inline float3 hairlines(float2 at, float amount, float pixel) {
    float3 all = 0.;
    for (int layer = 0; layer < 3; ++layer) {
        float size = layer == 0 ? .071 : layer == 1 ? .043 : .024;
        float2 p = at / size + float(layer) * 19.7, cell = floor(p), seed = hash2(cell + float(layer) * 7.);
        if (hash(cell + 3.3) > amount)
            continue;
        // Most run along the boat, as what rubs on it does.
        float angle = (hash(cell + 8.1) - .5) * (layer == 0 ? 1.1 : 2.4);
        float2 way = float2(sin(angle), cos(angle)), side = float2(way.y, -way.x);
        float2 d = (p - cell - .5 - (seed - .5) * .3) * size;
        float along = dot(d, way), bend = along * along * (seed.x - .5) * 9., off = dot(d, side) - bend;
        float half_ = .0002 + .0003 * seed.y, seen = max(half_, pixel * .6);
        float share = exp(-off * off / (seen * seen)) * smoothstep(size * .34, size * .22, abs(along)) *
                      (half_ / seen) * (.4 + .6 * valueNoise(float2(along * 900., seed.x * 50.)));
        if (share > all.z)
            all = float3(side * clamp(off / seen, -1., 1.), share);
    }
    return all;
}

// A season on the lake: scuffs where the paddle passes and hands take hold, chalk where drops dried, and dust
// that dulls the shine.
inline void season(float3 at, float3 n, float pixel, constant Frame &f, thread Surface &s) {
    float up = (f.boat * float4(n, 0.)).y, side = abs(at.x);
    float level = smoothstep(.1, .6, up);
    // The shaft crosses the deck just before the cockpit, and lies there at every rest.
    float rubbed = smoothstep(-1.5, -.6, at.z) * smoothstep(.9, .1, at.z) * smoothstep(.10, .24, side);
    float dust = .35 + .65 * brokenNoise(at.xz * float2(5., 2.3) + 1.7);
    s.roughness = max(s.roughness, .13 + .16 * dust * level + .12 * rubbed);
    s.coat *= 1. - .35 * dust * level - .15 * rubbed;
    if (pixel > .0024)
        return;
    float2 on = level > .01 ? at.xz : at.yz;
    float3 line = hairlines(on, .22 + .6 * rubbed, pixel);
    s.albedo = mix(s.albedo, s.albedo * .5 + .26, line.z * .75);
    s.normal = normalize(s.normal + (float4(line.x, 0., line.y, 0.) * f.boat).xyz * line.z * .5);
    s.roughness = mix(s.roughness, .5, line.z);
    s.coat *= 1. - .8 * line.z;
    // A drop that dries leaves its chalk at the rim.
    float2 p = at.xz / .023 + .35 * float2(valueNoise(at.xz * 160.), valueNoise(at.zx * 160. + 3.)),
           cell = floor(p), d = p - cell - .5 - (hash2(cell + 2.) - .5) * .4;
    float wide = .10 + .19 * hash(cell + 6.), edge = max(.035, pixel / .023),
          rim = exp(-pow((length(d) - wide) / edge, 2.)) + .3 * smoothstep(wide, wide * .6, length(d));
    float chalk = rim * level * smoothstep(.2, .6, valueNoise(at.xz * 90.)) *
                  step(hash(cell + 4.), .3 * smoothstep(.45, .7, brokenNoise(at.xz * 7. + 9.))) *
                  smoothstep(.0024, .0012, pixel) * .035 / edge;
    s.albedo = mix(s.albedo, float3(.62, .61, .57), chalk * .15);
    s.roughness = mix(s.roughness, .55, chalk * .6);
}
