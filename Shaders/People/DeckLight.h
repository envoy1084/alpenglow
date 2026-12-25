#pragma once
#include "Light.h"

// Light that the deck throws up at the paddler. It fills much of what a face over a kayak sees below it, and
// the near-field pass only finds what stands on the screen. Three patches before the seat and two behind it
// stand for the whole deck.
struct DeckLight {
    float3 glow;  // over pi
    float hidden; // share of the lake below that the boat stands in front of
};

inline DeckLight deckLight(float3 offset, float3 normal, float3 paint, float sunny, constant Frame &f,
                           device const float4 *sh) {
    float3 at = (f.boat * float4(offset, 1.)).xyz, n = (f.boat * float4(normal, 0.)).xyz;
    // Metres along the boat, height of the deck there, and square metres.
    const float3 patches[5] = {
        {-.58, .31, .22}, {-1.05, .29, .25}, {-1.75, .27, .22}, {.72, .24, .24}, {1.35, .22, .24}};
    float seen = 0.;
    for (int i = 0; i < 5; ++i) {
        float3 to = float3(0., patches[i].y, patches[i].x) - at;
        float far = dot(to, to), rise = max(0., -to.y);
        seen += saturate(dot(n, to) / sqrt(far)) * rise / sqrt(far) * patches[i].z / (pi * far + patches[i].z);
    }
    // Bags, the map and the paddler's own shadow lie on some of the deck, and hatches and lines are not
    // painted.
    paint = mix(paint, .12, .45);
    float3 day = f.sunlight.rgb * saturate(f.sun.y) * sunny * .5 + skylight(float3(0., 1., 0.), sh) * .55;
    return {paint * day * seen / pi, .5 * saturate(.5 - n.y) * smoothstep(1.1, .3, at.y)};
}
