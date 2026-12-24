#pragma once
#include "Frame.h"

// A whirl left by a blade. Mirrors `WakeField.Swirl`.
struct Swirl {
    float4 place; // XZ, core radius, circulation in m2/s
};

inline float2 swirlFlow(float2 r, float core, float circulation) {
    float d2 = max(dot(r, r), 1e-6);
    return float2(-r.y, r.x) * circulation / (2. * pi * d2) * (1. - exp(-d2 / (core * core)));
}

// Slope of the dimples: spinning water sinks in the middle, as deep as the speed around it could lift it, and
// winds the ripples and the bubbles around it into arms. The third part is foam.
inline float3 whirlShape(float2 p, constant Swirl *swirls, int count, float time) {
    float2 slope = 0.;
    float froth = 0.;
    for (int i = 0; i < count; ++i) {
        float2 r = p - swirls[i].place.xy;
        float core = swirls[i].place.z, turning = swirls[i].place.w, d = length(r);
        if (d > core * 8.)
            continue;
        float around = abs(turning) / (2. * pi * core), deep = min(.032, around * around / 9.81 * 1.4),
              width = core * core * 2.2;
        slope += 2. * deep * exp(-d * d / width) / width * r;
        float arms = sin(3. * atan2(r.y, r.x) + sign(turning) * log(max(d / core, .1)) * 4. -
                         time * turning / (core * core) * .1);
        slope += r / max(d, .01) * arms * deep / core * .17 * smoothstep(8., 2., d / core) *
                 smoothstep(.4, 1.3, d / core);
        // The trail map carries most of the foam round. What is drawn here is only the finest of it, in
        // tatters.
        float tatters = smoothstep(.42, .70, brokenNoise(p * 17. + float(i) * 5.));
        froth +=
            saturate(around * 1.4) * smoothstep(.2, 1., arms) * smoothstep(4., .8, d / core) * tatters * .3;
        // Shed eddies too small for the wave grid ruffle the water round the whirl.
        float2 q = p * 21. + float2(time * .7, -time * .5);
        float2 ruffle = float2(valueNoise(q), valueNoise(q + 41.)) +
                        float2(valueNoise(q * 2.3), valueNoise(q * 2.3 + 9.)) * .6 - .8;
        slope += ruffle * saturate(around) * .16 * smoothstep(7., 1.5, d / core);
        // Finer ones stand on the wall of the dimple. A smooth one would mirror a single patch of sky.
        q = p * 74. - float2(time * 1.9, time * 1.3);
        ruffle = float2(valueNoise(q), valueNoise(q + 23.)) +
                 float2(valueNoise(q * 2.1), valueNoise(q * 2.1 + 5.)) - 1.;
        slope += ruffle * saturate(around) * .42 * exp(-d * d / (width * 1.6));
    }
    return float3(slope, froth);
}
