#pragma once
#include "Frame.h"

// Mirrors `Grade` in Game/Session/Picture.swift.
struct Grade {
    float exposure, contrast, saturation, warmth, split, grain, fade, light;
};

// Grain is coarser than a pixel and strongest in the middle tones.
inline half grainWeight(half l) {
    return .25h + saturate(4.h * l * (1.h - l));
}

// Works on the developed picture, 0 to 1, the way a print is toned.
inline half3 tone(half3 c, constant Grade &g, half grain) {
    c *= 1.h + half(g.warmth) * half3(.10h, .012h, -.13h);
    half l = luminance(c);
    c = max(l + (c - l) * half(g.saturation), 0.h);
    c = (c - .42h) * half(g.contrast) + .42h;
    half3 cool = half3(-.022h, -.004h, .040h), rose = half3(.050h, -.006h, .012h);
    c += half(g.split) * (cool * (1.h - smoothstep(0.h, .45h, l)) + rose * smoothstep(.35h, .85h, l));
    c = mix(c, half3(1.05h, .98h, .9h), half(g.fade));
    c += grain * half(g.grain) * grainWeight(l);
    return saturate(c) * half(g.light);
}
