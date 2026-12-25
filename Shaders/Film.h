#pragma once
#include "Frame.h"

inline half luminance(half3 c) {
    return dot(c, half3(.2126h, .7152h, .0722h));
}

// AgX by Troy Sobotka, using Benjamin Wrensch's polynomial for the curve.
// Bright colours lose saturation the way film does.
inline float3 agxCurve(float3 x) {
    float3 x2 = x * x, x4 = x2 * x2;
    return 15.5 * x4 * x2 - 40.14 * x4 * x + 31.96 * x4 - 6.868 * x2 * x + .4298 * x2 + .1191 * x - .00232;
}

inline float3 filmColor(float3 light) {
    const float3x3 toLog = float3x3(float3(.842479062253094, .0423282422610123, .0423756549057051),
                                    float3(.0784335999999992, .878468636469772, .0784336),
                                    float3(.0792237451477643, .0791661274605434, .879142973793104));
    const float3x3 toDisplay = float3x3(float3(1.19687900512017, -.0528968517574562, -.0529716355144438),
                                        float3(-.0980208811401368, 1.15190312990417, -.0980434501171241),
                                        float3(-.0990297440797205, -.0989611768448433, 1.15107367264116));
    float3 c = log2(max(toLog * max(light, 0.), 1.e-6));
    c = agxCurve(saturate((c + 12.47393) / 16.5));
    c = powr(max(c * 1.09, 0.), float3(1.52));
    // Film holds less colour in its shadows.
    float l = luminance(c);
    float rich = mix(.92, 1.16, smoothstep(.02, .30, l));
    // The curve turns bright gelcoat to salmon. A pure dye keeps its colour longer than a pale one.
    // Red is the one that shows it, even where a white sky lies on the paint.
    float most = max(max3(light.r, light.g, light.b), 1e-5), least = min3(light.r, light.g, light.b);
    float pure = smoothstep(.72, .97, 1. - least / most),
          red = smoothstep(.46, .72, (light.r - max(light.g, light.b)) / most);
    rich += max(.40 * pure, .72 * red) * smoothstep(.22, .55, l);
    c = l + (c - l) * rich;
    return toDisplay * c;
}
