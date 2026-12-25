#pragma once
#include "Caustics.h"
#include "Water.h"

// The kayak's shell as metres to its nearest point, so water knows where it meets the boat without looking for
// it in a picture. Baked by Art/Models/hull_field.py for the right half. Mirrors `HullField` in
// Game/Rendering/Water/HullField.swift.
struct HullField {
    float4 low, span;   // the corner of the grid and its size, in the boat's axes
    float4 paint, ends; // below the seam, and at the tips where ends.w is 1
};

inline float hullDistance(float3 at, constant HullField &hull, texture3d<float> field) {
    float3 q = (float3(abs(at.x), at.yz) - hull.low.xyz) / hull.span.xyz, held = saturate(q);
    float3 count = float3(field.get_width(), field.get_height(), field.get_depth());
    return field.sample(smooth_, (held * (count - 1.) + .5) / count, level(0)).r +
           length((q - held) * hull.span.xyz);
}

inline float3 hullNormal(float3 at, constant HullField &hull, texture3d<float> field) {
    const float2 e = float2(.012, 0.);
    return normalize(float3(hullDistance(at + e.xyy, hull, field) - hullDistance(at - e.xyy, hull, field),
                            hullDistance(at + e.yxy, hull, field) - hullDistance(at - e.yxy, hull, field),
                            hullDistance(at + e.yyx, hull, field) - hullDistance(at - e.yyx, hull, field)) +
                     1e-6);
}

// Metres along a ray to the shell, or -1. Both are in the boat's axes.
inline float meetHull(float3 from, float3 way, float reach, constant HullField &hull, texture3d<float> field) {
    float t = 0., d = 1.;
    for (int i = 0; i < 18 && t < reach; ++i) {
        d = hullDistance(from + way * t, hull, field);
        if (d < .0015)
            return max(t, 1e-3);
        t += max(d * .95, .002);
    }
    return d < .006 ? t : -1.;
}

// The shell under water, before the water between it and the eye takes its share.
inline float3 sunkenHull(float3 at, float depth, float lit, float3 overcast, float3 day, float range,
                         constant HullField &hull, constant Frame &f, texture3d<float> field,
                         texture2d<float> caustics) {
    float3 n = (float4(hullNormal(at, hull, field), 0.) * f.boat).xyz;
    float3 down = refract(-f.sun.xyz, float3(0., 1., 0.), 1. / 1.333);
    float3 world = (float4(at - (f.boat * float4(0., 0., 0., 1.)).xyz, 0.) * f.boat).xyz + f.eye.xyz;
    float sun = lit * saturate(dot(n, -down)) *
                gathered(world.xz + down.xz / down.y * depth, max(depth, .02), range, f, caustics);
    float3 light = f.sunlight.rgb * saturate(f.sun.y) * sun * exp(-waterLoss * depth / -down.y) +
                   overcast * (.5 + .5 * n.y) * exp(-waterLoss * depth * 1.2) + waterGlow * day * 2.5;
    float3 paint = mix(hull.paint.rgb, hull.ends.rgb, hull.ends.w * step(1.48, abs(at.z)));
    return paint / pi * light;
}
