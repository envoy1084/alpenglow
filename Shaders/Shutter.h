#pragma once
#include "Frame.h"

// Half the path travelled while the shutter is open, in drawn pixels. A tile reaches its eight neighbours.
// A turn moves the whole view together. Let the eyes follow half of it when sitting in the boat.
inline float2 shutterTravel(float2 velocity, float2 uv, constant Frame &f) {
    if (f.lens.w > 0.) {
        float4 last = f.previous * float4(cameraRay(uv, f), 0.);
        float2 turn = last.xy / max(.01, last.w) * float2(.5, -.5) + .5 - uv + f.jitter.xy * float2(.5, -.5);
        velocity -= .5 * turn;
    }
    return velocity * f.size.xy * (.5 * f.jitter.z);
}

inline float2 limitedTravel(float2 travel) {
    return travel * min(1., 16. / max(length(travel), .001));
}

// A fast hand can cover a stationary pixel, but only for the part of the exposure in which it reaches it.
// Farther samples contribute only while the centre itself moves. This keeps still water behind the hand sharp.
inline half3 streak(half3 centre, float2 uv, float2 pixel, constant Frame &f, int samples,
                    texture2d<half> scene, texture2d<half> motion, depth2d<float> depth,
                    texture2d<half, access::read> nearby) {
    constexpr sampler point(filter::nearest, address::clamp_to_edge);
    float2 drawn = uv + f.jitter.xy * float2(.5, -.5);
    uint2 tile = uint2(clamp(drawn * f.size.xy, 0., f.size.xy - 1.)) / 16;
    float2 longest = float2(nearby.read(tile).xy);
    if (dot(longest, longest) < .49)
        return centre;
    float2 turn = shutterTravel(0., drawn, f), scale = f.size.xy * (.5 * f.jitter.z);
    float2 own = limitedTravel(float2(motion.sample(point, drawn, level(0)).xy) * scale + turn);
    float speed = length(own);
    // A second moving object can cross this tile at a different angle.
    float2 path = speed > length(longest) * .5 ? own : longest;
    float extent = length(path);
    float2 direction = path / extent;
    float z = depth.sample(point, drawn);
    float shift = .2 + .6 * dither(pixel, f.jitter.w);
    half3 sum = 0.h;
    for (int i = 0; i < samples; ++i) {
        float t = (float(i) + shift) * (2. / float(samples)) - 1.;
        float2 offset = path * t * f.size.zw;
        float there = depth.sample(point, drawn + offset);
        float2 other = float2(motion.sample(point, drawn + offset, level(0)).xy) * scale + turn;
        float reach = abs(dot(other, direction));
        float nearer = smoothstep(.01, .08, (there - z) / max(there, 1e-6));
        float distance = max(.5, abs(t) * extent);
        float share = saturate(mix(speed, reach, nearer) - distance);
        sum += mix(centre, scene.sample(smooth_, uv + offset, level(0)).rgb, half(share)) / half(samples);
    }
    return sum;
}
