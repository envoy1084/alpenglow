#include "Light.h"

struct Shade {
    float depth [[depth(any)]];
};

// The shadows of what stands far up the sun's rays, read from the next wider map. The sun is half a degree
// wide, so by now they have soft edges. A share of the texels stands for how much of the sun is hidden.
fragment Shade castDistant(float4 pixel [[position]], constant Frame &f [[buffer(0)]],
                           constant ShadowView &view [[buffer(4)]], constant ShadowView &wide [[buffer(5)]],
                           constant float &near [[buffer(6)]], depth2d<float> map [[texture(0)]]) {
    constexpr sampler nearest(filter::nearest, address::clamp_to_edge);
    float size = float(map.get_width()), ratio = view.centre.w / wide.centre.w;
    float3 apart = view.centre.xyz - wide.centre.xyz;
    float2 spot = (pixel.xy / size * 2. - 1.) * float2(1., -1.) * ratio +
                  float2(dot(apart, view.right.xyz), dot(apart, view.up.xyz)) / wide.centre.w;
    float2 uv = spot * float2(.5, -.5) + .5;
    float along = dot(apart, view.sun.xyz), reach = wide.centre.w / view.right.w;
    // Metres of the hidden sun's breadth per metre of height.
    float breadth = .0047 * near / (2. * wide.centre.w);
    bool sharpest = view.centre.w < 10.;
    float hidden = 0., highest = 0.;
    for (int i = 0; i < 8; ++i) {
        float height = (map.sample(nearest, uv + disc[i] * breadth) - .5) * reach - along;
        float shade = step(near, height);
        hidden += shade;
        highest = max(highest, height * shade);
    }
    // Only the sharpest square is drawn every frame, so only there do changing dots blend into a soft edge.
    float need = sharpest ? dither(pixel.xy, f.jitter.w) : .5;
    if (hidden <= need * 8.)
        discard_fragment();
    return {saturate(highest / view.centre.w * view.right.w + .5)};
}
