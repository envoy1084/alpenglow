#pragma once
#include "ForestLeaf.h"
#include "Sight.h"

// The nearest leaf of a pixel, kept in tile memory until everything solid is drawn. Leaves lie in many layers
// and have holes, so the GPU cannot tell which of them stays in sight, and light on a leaf takes longer to work
// out than its shape. It uses the targets of `GroundPlace` in Terrain.metal.
struct LeafPlace {
    float4 coat [[color(0)]]; // the leaf's own colour and how rough it is
    float2 motion [[color(1)]];
    float4 mark [[color(2)]]; // z holds the shore and conifer flags. w is minus the metres ahead.
    float2 facing [[color(3)]];
};

// A float holds whole numbers up to 24 bits exactly: room for two shares.
inline float paired(float a, float b) {
    return rint(saturate(a) * 4095.) * 4096. + rint(saturate(b) * 4095.);
}

inline float2 parted(float pair) {
    float high = floor(pair / 4096.);
    return float2(high, pair - high * 4096.) / 4095.;
}

inline LeafPlace placed(Foliage a, float shut, bool shore, float2 motion, float ahead) {
    float flags = float(shore) + 2. * float(a.needles);
    return {float4(a.albedo, a.rough), motion,
            float4(paired(a.open, a.sunny), paired(a.leafy, shut), flags, -ahead), folded(a.normal)};
}

inline Foliage foliage(LeafPlace in, thread float &shut) {
    float2 light = parted(in.mark.x), body = parted(in.mark.y);
    shut = body.y;
    return {in.coat.rgb, unfolded(in.facing), light.x, light.y, body.x, in.coat.a, 1., in.mark.z >= 2.};
}
