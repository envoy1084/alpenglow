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
        float around = abs(turning) / (2. * pi * core), deep = min(.07, around * around / 9.81 * 2.),
              width = core * core * 2.2;
        slope += 2. * deep * exp(-d * d / width) / width * r;
        float arms = sin(3. * atan2(r.y, r.x) + sign(turning) * log(max(d / core, .1)) * 4. -
                         time * turning / (core * core) * .1);
        slope += r / max(d, .01) * arms * deep / core * .4 * smoothstep(8., 2., d / core) *
                 smoothstep(.4, 1.3, d / core);
        froth += saturate(around * 1.4) * smoothstep(.1, .9, arms) * smoothstep(5., 1.2, d / core) * .6;
    }
    return float3(slope, froth);
}
