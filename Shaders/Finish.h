#pragma once
#include "Frame.h"

// Mirrors `Finish` in Game/Session/Picture.swift.
struct Finish {
    float brightness, contrast, saturation, sharpening, glare, vignette, grain, blur, drops, filter, strength,
        peak, warmth;
    int blurSamples;
};

inline float3 toLinear(float3 c) {
    return select(powr((c + .055) / 1.055, 2.4), c / 12.92, c <= .04045);
}

inline float3 toCoded(float3 c) {
    return select(1.055 * powr(max(c, 1e-6), 1. / 2.4) - .055, c * 12.92, c <= .0031308);
}

// What an eye with one weak kind of cone sees (Vienot, Brettel and Mollon 1999), in linear light.
inline float3 seenBy(float3 c, int kind) {
    const float3x3 toCones = float3x3(float3(17.8824, 3.45565, .0299566), float3(43.5161, 27.1554, .184309),
                                      float3(4.11935, 3.86714, 1.46709));
    const float3x3 toLight =
        float3x3(float3(.0809444479, -.0102485335, -.000365296938),
                 float3(-.130504409, .0540193266, -.00412161469), float3(.116721066, -.113614708, .693511405));
    float3 l = toCones * c;
    if (kind == 1)
        l.x = 2.02344 * l.y - 2.52581 * l.z;
    else if (kind == 2)
        l.y = .494207 * l.x + 1.24827 * l.z;
    else
        l.z = -.395913 * l.x + .801109 * l.y;
    return toLight * l;
}

// Moves the difference such an eye misses into colours it tells apart.
inline float3 helped(float3 c, float filter, float strength) {
    int kind = int(filter + .5);
    if (kind == 0)
        return c;
    if (kind == 4)
        return mix(c, luminance(c), strength);
    float3 light = toLinear(saturate(c)), lost = light - seenBy(light, kind);
    float3 moved = kind == 3 ? float3(lost.r + .7 * lost.b, lost.g + .7 * lost.b, 0.)
                             : float3(0., lost.g + .7 * lost.r, lost.b + .7 * lost.r);
    return toCoded(saturate(light + moved * strength));
}

inline float3 finished(half3 c, constant Finish &p) {
    c *= 1.h + half(p.warmth) * half3(.09h, .01h, -.12h);
    half l = luminance(c);
    c = max(l + (c - l) * half(p.saturation), 0.h);
    c = saturate((c - .42h) * half(p.contrast) + .42h);
    // Black and white stay where they are. What lies between moves.
    float3 adjusted = float3(c);
    if (p.brightness != 0.)
        adjusted = powr(max(adjusted, 1e-5), float3(exp2(-p.brightness * .8)));
    return helped(adjusted, p.filter, p.strength);
}
