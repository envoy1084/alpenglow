#include "Frame.h"

// Pictures of the air made with fewer pixels than the scene. See Game/Rendering/Sky/SmallAir.swift.

// Blends the looks of this frame into those of the last ones. `way` is how far off the air stands that a pixel
// mostly shows, and the share of the past that is kept.
kernel void settleAir(constant Frame &f [[buffer(0)]], constant float2 &way [[buffer(1)]],
                      texture2d<float> light [[texture(0)]], texture2d<float> away [[texture(1)]],
                      texture2d<float> oldLight [[texture(2)]], texture2d<float> oldAway [[texture(3)]],
                      texture2d<float, access::write> newLight [[texture(4)]],
                      texture2d<float, access::write> newAway [[texture(5)]],
                      uint2 at [[thread_position_in_grid]]) {
    float2 uv = (float2(at) + .5) / float2(light.get_width(), light.get_height());
    float metres = away.read(at).r;
    float4 now = light.read(at);
    if (f.forward.w > 0. && way.y > 0.) {
        float4 before = f.previous * float4(normalize(cameraRay(uv, f)) * min(metres, way.x), 1.);
        float2 was = before.xy / max(before.w, 1e-4) * float2(.5, -.5) + .5;
        if (before.w > 0. && all(was > 0.) && all(was < 1.)) {
            float apart = abs(log(max(oldAway.sample(smooth_, was).r, 1.) / max(metres, 1.)));
            // Behind an edge that moved lies air that was not seen before.
            now = mix(now, oldLight.sample(smooth_, was), way.y * smoothstep(1.2, .3, apart));
        }
    }
    newLight.write(all(isfinite(now)) ? now : float4(0., 0., 0., 1.), at);
    newAway.write(metres, at);
}

// Back to full size. Only neighbours about as far away as this pixel count, so nothing in front takes on the
// air behind it.
fragment float4 layAir(Screen in [[stage_in]], constant Frame &f [[buffer(0)]],
                       depth2d<float> depth [[texture(0)]], texture2d<float> light [[texture(1)]],
                       texture2d<float> away [[texture(2)]]) {
    float metres = .05 / max(depth.sample(smooth_, in.uv), 1e-6) * length(cameraRay(in.uv, f));
    float2 size = float2(light.get_width(), light.get_height());
    int2 middle = int2(in.uv * size);
    float4 sum = 0.;
    float total = 0., here = log(clamp(metres, 1., 60000.));
    for (int y = -1; y <= 1; ++y)
        for (int x = -1; x <= 1; ++x) {
            uint2 at = uint2(clamp(middle + int2(x, y), int2(0), int2(size) - 1));
            float2 apart = float2(at) + .5 - in.uv * size;
            float w =
                exp(-dot(apart, apart) * .8) * (exp(-abs(log(max(away.read(at).r, 1.)) - here) * 6.) + 1e-4);
            sum += light.read(at) * w;
            total += w;
        }
    return sum / total;
}
