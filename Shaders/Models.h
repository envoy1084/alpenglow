#pragma once
#include "Light.h"
#include "Normals.h"

struct ModelVertex {
    packed_float3 place;
    packed_short2 normal;
    packed_float2 uv;
};

// Mirrors `ModelRenderer.Item` in Swift.
struct Item {
    float4x4 now;    // to metres relative to the eye
    float4x4 before; // last frame, relative to this frame's eye
    float4 tint;     // w: metal
    float4 finish;   // coat, wet line height, roughness scale, normal strength
    float4 glow;     // rgb: emitted light, w: signed coverage
    float2x4 film;   // metres of water on the kayak's fore deck, bow first
    float2x4 damp;   // how wet the deck there still is
    float4 paint;    // w: what makes the skin's brightest channel 1, 0 without paint
    float4 accent; // w: pattern, as in Outfit.Pattern. For the deck lines, how the slack one hangs, see `slack`
};

struct ModelPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
    float above [[clip_distance]][1];
};

struct ModelIn {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
};

// Both meshes must use the same sample. The reflection has only the distant shell.
inline void modelCoverage(float share, float2 pixel, constant Frame &f) {
    if (cuts && share < 1. && f.air.z <= 0.) {
        float sample = dither(pixel, f.jitter.w);
        if (share < 0. ? sample < -share : sample >= share)
            discard_fragment();
    }
}

// The land and lake that a window or a gutter mirrors. The sky map holds neither.
inline float3 mirroredView(float3 r, constant Frame &f, device const float4 *sh, texture2d<float> sky) {
    float3 above = sky.sample(around, skySpot(float3(r.x, max(r.y, .02), r.z)), level(1.)).rgb;
    float ridge = .20 + .07 * sin(atan2(r.x, r.z) * 5.) + .03 * sin(atan2(r.x, r.z) * 17.);
    float3 light = skylight(float3(0., 1., 0.), sh) / pi + f.sunlight.rgb * saturate(f.sun.y) * .12;
    float3 wooded = mix(float3(.035, .055, .028) * light, above, .16);
    float3 lake = mix(float3(.020, .092, .100) * light, above, .35);
    float3 land = mix(wooded, lake, smoothstep(.01, -.02, r.y));
    return mix(land, above, smoothstep(ridge - .015, ridge + .015, r.y));
}

// Intersect the sight line with a room measured in window widths. The curtain hangs
// behind the inner sash and moves across the room as the viewer passes.
inline float3 roomBehind(float2 pane, float3 ray, float3 n, float seed, float3 light, float lamp) {
    float3 across = normalize(cross(float3(0., 1., 0.), n));
    float2 slope = float2(dot(ray, across), ray.y) / max(.08, -dot(ray, n));
    float2 origin = pane - .5;
    float2 wall = float2(1.42, 1.1) - sign(slope) * origin;
    float2 hit = wall / max(.0001, abs(slope));
    float depth = min(2.5, min(hit.x, hit.y));
    float2 point = origin + slope * depth;
    float2 face = float2(hit.x < depth + .001 ? depth - 1.25 : point.x, point.y);
    float ceiling = smoothstep(1.07, 1.1, point.y);
    float timber = smoothstep(.016, .029, abs(fract(face.x * 1.8 + seed) - .5));
    float cabinet = step(face.y, -.17) * smoothstep(.89, .85, abs(face.x + seed - .5));
    float3 wallColour = mix(float3(.24, .17, .12), float3(.54, .44, .32), seed);
    wallColour = mix(wallColour, float3(.18, .074, .032) * (.4 + .6 * timber), cabinet);
    wallColour = mix(wallColour, float3(.64, .59, .48), ceiling);
    float3 warm = float3(1., .49, .19) * lamp;
    float3 room = wallColour * (light * (.044 - .012 * depth) + warm * (1.4 + .6 * ceiling));
    float2 cloth = origin + slope * .095;
    float openness = fract(seed * 7.13);
    float edge = .065 + .38 * openness + .055 * cos(cloth.y * 5. + .7) + .04 * (seed - .5) * sign(cloth.x);
    float fold = sin(cloth.x * 93. + 1.7 * sin(cloth.x * 28. + seed) + .36 * cloth.y);
    float curtain = smoothstep(edge - .012, edge + .012, abs(cloth.x)) * step(.15, fract(seed * 13.7));
    float3 linen = mix(float3(.67, .57, .44), float3(.86, .83, .77), fract(seed * 4.1));
    linen *= (.74 + .24 * fold) * mix(.68, 1., smoothstep(.02, .047, abs(cloth.y + .42)));
    return mix(room, linen * (light * .22 + warm * .86), curtain * .91);
}
