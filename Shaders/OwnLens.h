#pragma once
#include "Frame.h"

// A flat picture stretches what stands at its edge: a hand there comes out half as large again and drawn
// sideways. What lies within arm's reach is laid out stereographically instead, which keeps every shape.
// Farther out this fades, so blades still meet the water where they do. `clip` is a place in clip space without
// jitter, `wide` the half width and height of the view at one metre.
inline float4 nearLens(float4 clip, float2 wide, float share) {
    float2 aside = clip.xy * wide;
    float ahead = clip.w, away = sqrt(dot(aside, aside) + ahead * ahead);
    // Well outside the picture nothing moves, or a triangle that reaches behind the eye would fold over.
    share *= smoothstep(1.15, .55, away) * smoothstep(.38, .58, ahead / max(away, 1e-4));
    if (share > 0.)
        clip.xy *= mix(1., 2. * ahead / (away + ahead), share);
    return clip;
}

inline float4 onPicture(float3 offset, constant Frame &f) {
    float4 clip = f.clip * float4(offset, 1.);
    if (f.lens.x == 0.)
        return clip;
    float4 shift = float4(f.jitter.xy * clip.w, 0., 0.);
    return nearLens(clip - shift, float2(length(f.right.xyz), length(f.up.xyz)), f.lens.x) + shift;
}

inline float4 onLastPicture(float3 offset, constant Frame &f) {
    float4 clip = f.previous * float4(offset, 1.);
    return f.lens.x == 0. ? clip : nearLens(clip, float2(length(f.right.xyz), length(f.up.xyz)), f.lens.x);
}

// The lens bends vertices, then the rasterizer draws straight lines between them. Projecting the interpolated
// position again would bend those lines a second time and give the silhouette the wrong motion.
inline float2 lensMotion(float2 pixel, float4 before, constant Frame &f) {
    if (f.forward.w == 0.)
        return 0.;
    float2 previous = before.xy / before.w * float2(.5, -.5) + .5;
    return previous - (pixel * f.size.zw - f.jitter.xy * float2(.5, -.5));
}
