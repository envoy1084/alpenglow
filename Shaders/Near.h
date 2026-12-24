#pragma once
#include "Frame.h"

// What the things close to a place do to its light: gathered from the last picture by Near.metal.
struct Near {
    float3 bounce; // light they throw on it, over pi
    float open;    // share of the sky they leave free
    float sun;     // share of the sun, from shadows too small for the shadow maps
};

// `before` is the place on the last screen. What was hidden or outside then counts as standing free.
inline Near nearTo(float4 before, constant Frame &f, texture2d<float> light, texture2d<float> place) {
    Near k = {float3(0.), 1., 1.};
    float2 uv = before.xy / max(before.w, .001) * float2(.5, -.5) + .5;
    if (f.forward.w == 0. || before.w < .05 || any(uv < 0.) || any(uv > 1.))
        return k;
    float2 size = float2(place.get_width(), place.get_height()), p = uv * size - .5, i = floor(p), t = p - i;
    float4 apart = abs(place.gather(smooth_, (i + 1.) / size, int2(0), component::y) - before.w);
    float4 w = float4((1. - t.x) * t.y, t.x * t.y, t.x * (1. - t.y), (1. - t.x) * (1. - t.y)) *
               saturate(1.5 - apart / (.02 + .02 * before.w));
    float total = dot(w, 1.);
    if (total < .01)
        return k;
    const float2 corner[4] = {{0., 1.}, {1., 1.}, {1., 0.}, {0., 0.}};
    float4 sum = 0.;
    float sun = 0.;
    for (int n = 0; n < 4; ++n) {
        uint2 at = uint2(clamp(i + corner[n], 0., size - 1.));
        sum += w[n] * light.read(at);
        sun += w[n] * place.read(at).x;
    }
    float sure = smoothstep(.01, .25, total);
    k.bounce = sum.rgb / total * sure;
    k.open = mix(1., sum.a / total, sure);
    k.sun = mix(1., sun / total, sure);
    return k;
}
