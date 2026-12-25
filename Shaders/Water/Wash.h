#pragma once
#include "Frame.h"

struct Wash {
    float height;
    float2 slope;
    float foam;
};

// Waves and white water behind the steamer. The waves mirror Game/World/Lake/Wash.swift, which rocks the boats.
inline Wash washAt(float2 p, constant Frame &f) {
    Wash w = {0., 0., 0.};
    float speed = f.wash.x;
    float2 ahead = f.steamer.zw, right = float2(-ahead.y, ahead.x), away = p - f.steamer.xy;
    float astern = -dot(away, ahead);
    if (speed < .3 || astern < 0. || astern > 700.)
        return w;
    float side = dot(away, right) - f.wash.y * astern * astern * .5, out = abs(side);
    if (out > astern * .6 + 14.)
        return w;
    float strength = speed * speed / 31.4 * (1. - astern / 700.);
    // Water piles up white along her cheeks.
    if (astern < 30.)
        w.foam = strength * saturate(1.3 - (out - 3.6 * sqrt(astern / 26.)) / 1.1) * (1. - astern / 30.);
    if (speed > 1.5) {
        float k = 9.81 / (speed * speed), gap = (out - .3536 * astern - 2.) / (3. + .05 * astern);
        float edge =
            .17 * strength * exp(-gap * gap) * min(1., astern / 12.) * pow(1. + astern / 25., -1. / 3.);
        float2 way = ahead * .8165 + right * (side < 0. ? -.5774 : .5774);
        float a = 1.5 * k * (.5774 * out - .8165 * astern);
        float inside = saturate((.3536 * astern + 4. - out) / 8.);
        float flat = .05 * strength * inside * rsqrt(1. + astern / 30.);
        w.height = edge * cos(a) + flat * cos(k * astern);
        w.slope = -way * 1.5 * k * edge * sin(a) + ahead * k * flat * sin(k * astern);
        // The steepest crests break near her bow.
        w.foam += .7 * strength * exp(-gap * gap * 3.) * exp(-astern / 14.) * saturate(cos(a) + .3);
    }
    // Each wheel throws a lane of white water that heaves, widens, thins and dies.
    float churned = astern - 27.;
    if (churned > 0.) {
        float lane = (out - 5. - .015 * churned) / (1.9 + .04 * churned);
        float middle = astern > 54. ? exp(-out * out / (9. + .25 * churned)) * .5 : 0.;
        float white = (exp(-lane * lane) + middle) * min(1., speed / 3.);
        if (white > .01) {
            // The froth stays where the wheels left it while she sails on.
            const float e = .12;
            float2 q = p * .75 + f.eye.w * .12;
            float torn = brokenNoise(q), boil = .5 * white * exp(-churned / 22.) * smoothstep(0., 4., churned);
            w.height += boil * (torn - .4);
            w.slope += boil * (float2(brokenNoise(q + float2(e, 0.)), brokenNoise(q + float2(0., e))) - torn) *
                       (.75 / e);
            // A hard cut at the axle draws a straight line across the wheel wash.
            float birth = smoothstep(0., 2.6, churned * (.65 + torn));
            w.foam += birth * white * exp(-churned / 70.) * saturate(torn * 2.2 - .35) * 1.1;
        }
    }
    return w;
}
