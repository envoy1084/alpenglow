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

// A riveted hull of 1914. The plates have sunk a little between the frames, so what they mirror wavers. Rain
// has drawn streaks down from the deck edge, and the lake has left its line. `uv` is metres along and up.
inline void plated(float2 uv, float height, float3 offset, float pixel, thread Surface &s) {
    float2 cell = uv / float2(.55, .72);
    // Each strake begins its plates half a frame farther on.
    cell.x += .5 * fmod(abs(floor(cell.y)), 2.);
    float2 at = floor(cell), p = 2. * (cell - at) - 1., rest = 1. - p * p;
    float deep = .0012 + .0046 * hash(at + 5.7);
    float near = smoothstep(.12, .03, pixel);
    float2 lean = 4. * deep * float2(p.x * rest.y / .55, p.y * rest.x / .72);
    // The whole side is no truer than its builders' eyes.
    lean.x += .012 * (valueNoise(uv * float2(.42, .3)) - .5);
    s.normal = mapNormal(s.normal, offset, uv, lean * near);
    float lap = exp2(-pow((1. - abs(p.y)) * .36 / max(.006, pixel), 2.)) * min(1., .010 / max(.006, pixel));
    s.albedo *= 1. - .34 * lap;
    float run = brokenNoise(float2(uv.x * 5.1, uv.y * .23)) * brokenNoise(float2(uv.x * 23., uv.y * .4 + 7.));
    float streak = smoothstep(.27, .46, run) * smoothstep(.1, 1.3, height);
    s.albedo *= mix(float3(1.), float3(.80, .74, .64), streak * .55);
    float rust =
        smoothstep(.42, .54, run) * smoothstep(.56, .70, valueNoise(float2(uv.x * 1.7, floor(cell.y))));
    s.albedo = mix(s.albedo, s.albedo * float3(.62, .36, .19), rust * .5);
    // Chalk and weed at the water, thinning upward in tongues.
    float foul = smoothstep(.34, .02, height - .22 * brokenNoise(float2(uv.x * 2.6, 3.))) * step(0., height);
    s.albedo = mix(s.albedo, float3(.21, .215, .13), foul * .52);
    s.roughness = min(1., s.roughness + .20 * streak + .34 * foul);
    s.coat *= 1. - .6 * foul;
}
