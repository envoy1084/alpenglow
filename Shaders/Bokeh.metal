#include "Frame.h"

// Depth of field by gathering. Each pixel looks around for neighbours whose blur reaches it.
// Runs at half size: anything it blurs has no finer detail left.
struct LensBlur {
    float focus;   // metres
    float blur;    // diameter of a point at infinity, share of the height
    float veil;    // blur of everything, share of the height
    float largest; // radius in half size pixels
};

// Radius in half size pixels. Negative in front of the plane in focus.
inline float circle(float depth, constant LensBlur &lens, float height) {
    float far = depth > 0. ? .05 / depth : 1e7;
    float r = .5 * height * lens.blur * (1. - lens.focus / max(far, .05));
    float veil = .5 * height * lens.veil;
    if (abs(r) < veil)
        r = veil;
    return clamp(r, -lens.largest, lens.largest);
}

kernel void gatherLight(texture2d<float> scene [[texture(0)]], depth2d<float> depth [[texture(1)]],
                        texture2d<float, access::write> to [[texture(2)]],
                        constant LensBlur &lens [[buffer(0)]], uint2 at [[thread_position_in_grid]]) {
    constexpr sampler nearest(filter::nearest, address::clamp_to_edge);
    float2 size = float2(to.get_width(), to.get_height()), uv = (float2(at) + .5) / size;
    // Prefer the nearest surface, so thin things in front keep their own blur.
    float d = max(depth.sample(nearest, uv), depth.sample(nearest, uv + .5 / size));
    to.write(float4(min(scene.sample(smooth_, uv, level(0)).rgb, 400.), circle(d, lens, size.y)), at);
}

// How far the foreground spreads over each block. A block is as wide as the largest blur.
kernel void spreadNear(texture2d<float> from [[texture(0)]], texture2d<float, access::write> to [[texture(1)]],
                       constant uint &block [[buffer(0)]], uint2 at [[thread_position_in_grid]]) {
    float most = 0.;
    uint2 last = uint2(from.get_width(), from.get_height()) - 1;
    for (uint y = 0; y < block; y += 2)
        for (uint x = 0; x < block; x += 2)
            most = max(most, -from.read(min(at * block + uint2(x, y), last)).a);
    to.write(float4(most), at);
}

kernel void blurLight(texture2d<float> from [[texture(0)]], texture2d<float> near [[texture(1)]],
                      texture2d<float, access::write> to [[texture(2)]], uint2 at [[thread_position_in_grid]]) {
    float2 size = float2(from.get_width(), from.get_height()), uv = (float2(at) + .5) / size;
    float4 own = from.read(at);
    float reach = 0.;
    float2 block = 1. / float2(near.get_width(), near.get_height());
    for (int y = -1; y < 2; ++y)
        for (int x = -1; x < 2; ++x)
            reach = max(reach, near.sample(smooth_, uv + float2(x, y) * block).r);
    float r = max(abs(own.a), reach);
    if (r < .5) {
        to.write(float4(own.rgb, 0.), at);
        return;
    }
    int count = clamp(int(r * r * 1.2), 20, 128);
    float start = hash(float2(at)) * 6.283;
    // What is in front of the focus is a layer of its own, thin at its edges on both sides, over what is behind
    // it.
    bool before = own.a < -.5;
    float3 back = before ? 0. : own.rgb, front = 0.;
    float backWeight = before ? 0. : 1., frontWeight = 0.;
    for (int i = 0; i < count; ++i) {
        float share = sqrt((float(i) + .5) / float(count)), angle = float(i) * 2.399963 + start;
        float2 o = float2(cos(angle), sin(angle)) * share * r;
        float4 s = from.sample(smooth_, uv + o / size, level(log2(max(1., r / 16.))));
        float distance = share * r;
        // Light from behind may not spill over something sharper in front of it.
        float spread = s.a > own.a ? min(abs(s.a), max(abs(own.a), .5)) : abs(s.a);
        if (s.a < -.5) {
            float w = saturate(abs(s.a) - distance + .5) / max(1., s.a * s.a);
            front += s.rgb * w;
            frontWeight += w;
        } else {
            float w = before ? 1. : saturate(spread - distance + .5);
            back += s.rgb * w;
            backWeight += w;
        }
    }
    back /= max(backWeight, 1.);
    float cover = backWeight > 0. ? saturate(frontWeight * r * r / float(count)) : 1.;
    float3 c = mix(back, front / max(frontWeight, 1e-5), cover);
    to.write(float4(c, max(saturate(abs(own.a) - .5), cover)), at);
}

kernel void focusLight(texture2d<float> scene [[texture(0)]], texture2d<float> blurred [[texture(1)]],
                       texture2d<float, access::write> to [[texture(2)]],
                       uint2 at [[thread_position_in_grid]]) {
    float2 uv = (float2(at) + .5) / float2(to.get_width(), to.get_height());
    // A small tent hides the grid of the half size picture.
    float2 e = .75 / float2(blurred.get_width(), blurred.get_height());
    float4 b = .25 * (blurred.sample(smooth_, uv + e) + blurred.sample(smooth_, uv - e) +
                      blurred.sample(smooth_, uv + float2(e.x, -e.y)) +
                      blurred.sample(smooth_, uv + float2(-e.x, e.y)));
    to.write(float4(mix(scene.read(at).rgb, b.rgb, smoothstep(0., 1., b.a)), 1.), at);
}
