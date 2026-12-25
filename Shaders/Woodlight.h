#pragma once
#include "Light.h"

// Baked by Art/Light/woodlight.py: how much of the sky and the lake a place in the woods by the shore sees, by
// direction. Squares of points two metres apart lie side by side in `sky`, one over the other at five heights
// above the ground, and `tiles` tells which square is whose. `floor` holds the ground's height and the share of
// the lake seen from below.
struct Woodlight {
    texture2d<ushort> tiles;
    texture2d<float> floor;
    texture3d<float> sky;
};

struct Shelter {
    float4 shape = float4(1., 0., 0., 0.); // openness on average, and how it grows along each axis
    float lake = 1.;
    bool known = false;

    // Share of its light that a surface facing `n` still gets. Below the horizon that comes off the lake.
    float open(float3 n) const {
        float sky = saturate(shape.x + dot(shape.yzw, n));
        // What the crowns take from the sky they hand on from leaf to leaf, and a little of it arrives.
        return mix(.10, 1., mix(lake, sky, smoothstep(-.8, -.1, n.y)));
    }
    // How far leaves close the sky overhead.
    float roof() const { return 1. - saturate(shape.x + shape.z); }
};

inline Shelter shelterAt(float3 world, Woodlight w) {
    constexpr sampler points(filter::linear, address::clamp_to_edge);
    Shelter s;
    float2 at = (world.xz / farSpan + .5) * float(w.tiles.get_width());
    if (any(at < 0.) || any(at >= float(w.tiles.get_width())))
        return s;
    uint number = w.tiles.read(uint2(at)).r;
    if (number == 0)
        return s;
    number -= 1;
    const float side = 65.;
    float2 size = float2(w.floor.get_width(), w.floor.get_height());
    uint columns = uint(size.x / side);
    float2 uv = (float2(number % columns, number / columns) * side + .5 + fract(at) * (side - 1.)) / size;
    float2 ground = w.floor.sample(points, uv).rg;
    // The layers stand at .5, 2, 5, 11 and 23 metres: one each time the height, and one more, has doubled.
    float layer = log2(max(world.y - ground.x, .5) + 1.) - .585;
    s.shape = w.sky.sample(points, float3(uv, (layer + .5) / float(w.sky.get_depth()))) * 2. - 1.;
    s.lake = ground.y;
    s.known = true;
    return s;
}

// The same as the byte that Plant.closed gives where no light was baked, see `lightFoliage`.
inline float shutBy(Shelter s, float3 n) {
    return min(1.2, (1. - s.open(n)) / .70);
}
