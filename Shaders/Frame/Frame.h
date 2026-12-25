#pragma once
#include <metal_stdlib>
using namespace metal;

// World axes: X east, Y up, Z south, metres. Y = 0 is the lake at rest.
// Mirrors Game/Rendering/Frame/Frame.swift field for field.
struct Frame {
    float4x4 clip;     // from metres relative to the eye, with jitter
    float4x4 previous; // last frame's, from metres relative to this frame's eye
    float4 eye;        // position, seconds
    float4 right;      // scaled to the half width of the view at one metre; w: exposure compensation
    float4 up;         // the same for height; w: radians per pixel
    float4 forward;    // w: 1 once there is a previous frame
    float4 size;       // pixels, then their inverse
    float4 jitter;     // clip offset, share of the interval the shutter is open, frame number
    float4 sun;        // direction towards the sun, or the moon at night, w: water on the lens
    float4 sunlight;   // illuminance at the lake
    float4 wind;       // direction towards which it blows on XZ, speed, seconds of cloud drift
    float4 air;        // haze, cloud cover, mirror pass, rain
    float4 cascade[4]; // centre relative to the eye, half width
    float4 sunRight;   // axes of the sharpest square of shadow
    float4 sunUp;      // w: mist on the lake
    float4 wake;       // centre XZ, width, seconds in this step
    float4 cloud;      // seconds since each cloud painting, blend from older to newer, cirrus
    float4 high;       // sunlight three kilometres up over that at the lake, w: share outside the boathouse
    float4 night;      // share of night, turn of the stars, path of the wind over the lake on XZ
    float4 day;        // direction of the real sun, which lights the moon, seconds since the last frame
    float4x4 boat;     // metres relative to the eye to kayak axes
    float4 steamer;    // stem XZ, way ahead XZ
    float4 wash;       // her speed, radians turned per metre, height and shift of the mirror's picture
    float4 veil;       // haze lying in the valley, second glow, share of a closed sky, base of the clouds in km
    float4x4 mirror;   // from metres relative to the eye, below the lake, to the mirror's last picture
    float4 squall;     // how far down the wind the edge of a fresh wind has come, how strong it shows,
                       // how wet rain has made the boat, how much the paddle has dripped on its deck
    float4 lens;       // near lens share, last frame's width and height, 1 in the seat
    float4 year; // how far autumn is, how fresh the leaves of spring, melt of the glaciers, flour of past rain
    float4 squareRight[4]; // axes of each square of shadow, from when it was drawn
    float4 squareUp[4];
    float4 squareSun[4];
};

struct Screen {
    float4 clip [[position]];
    float2 uv;
};

constant float pi = 3.14159265;
// Whether this copy of a shader may leave out pixels. One that may not lets the GPU skip whatever is hidden
// before it is shaded. See `MTLLibrary.painted` in Swift.
constant bool cuts [[function_constant(8)]];

constexpr sampler smooth_(filter::linear, mip_filter::linear, address::clamp_to_edge);
// The temporal rebuild makes half as many pixels again out of what is drawn, each way. Colours and reliefs are
// read that much finer than the drawn pixels ask, or the rebuilt picture stays soft.
constant float rebuilt = -.7;
constexpr sampler tiled(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));
constexpr sampler around(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge);

inline float3 cameraRay(float2 uv, constant Frame &f) {
    float2 ndc = (uv * 2. - 1.) * float2(1., -1.) - f.jitter.xy;
    return f.forward.xyz + f.right.xyz * ndc.x + f.up.xyz * ndc.y;
}

inline float2 screenMotion(float4 now, float4 before, constant Frame &f) {
    if (f.forward.w == 0.)
        return 0.;
    float2 a = now.xy / now.w - f.jitter.xy, b = before.xy / before.w;
    return (b - a) * float2(.5, -.5);
}

inline float hash(float2 p) {
    float3 q = fract(float3(p.xyx) * .1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

inline float2 hash2(float2 p) {
    float3 q = fract(float3(p.xyx) * float3(.1031, .1030, .0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.xx + q.yz) * q.zy);
}

inline float valueNoise(float2 p) {
    float2 i = floor(p), t = fract(p);
    t = t * t * (3. - 2. * t);
    return mix(mix(hash(i), hash(i + float2(1, 0)), t.x), mix(hash(i + float2(0, 1)), hash(i + 1.), t.x), t.y);
}

// Strength of the gust over a place, 0 to 1: the broad patches that darken the lake, drifting with the wind.
// Game/World/Weather/Gusts.swift gives the same number to the sound.
inline float gustOver(float2 p, float time, constant Frame &f) {
    const float2 valley = float2(.848, -.530);
    float2 q = p - f.night.zw + f.wind.xy * f.wind.z * .6 * (f.eye.w - time);
    float2 along = float2(dot(q, valley), dot(q, float2(-valley.y, valley.x)));
    return smoothstep(.22, .74,
                      valueNoise(along * float2(.0042, .011) + 11.) * .62 +
                          valueNoise(along * float2(.031, .071)) * .38);
}

inline float brokenNoise(float2 p) {
    float sum = 0., weight = .5;
    for (int i = 0; i < 4; ++i, weight *= .5) {
        sum += weight * valueNoise(p);
        p = float2x2(1.6, 1.2, -1.2, 1.6) * p + 7.3;
    }
    return sum;
}

// The same without the parts finer than `width`, the size of a pixel on `p`: those only show as their mean.
inline float brokenNoise(float2 p, float width) {
    float sum = 0., weight = .5;
    for (int i = 0; i < 4; ++i, weight *= .5, width *= 2.) {
        if (width > 1.)
            return sum + weight * (1. - exp2(float(i) - 4.));
        sum += weight * valueNoise(p);
        p = float2x2(1.6, 1.2, -1.2, 1.6) * p + 7.3;
    }
    return sum;
}

// A fresh, well spread number for each pixel and frame. The temporal upscaler averages it away.
inline float dither(float2 pixel, float frame) {
    return fract(52.9829189 * fract(dot(pixel + 5.588238 * fmod(frame, 64.), float2(.06711056, .00583715))));
}

// The same for looks along a ray through air or water, where `dither` would weave a cloth. Each frame takes the
// place in the interval that the last ones left out.
inline float stagger(float2 pixel, float frame) {
    return fract(hash(pixel) + fmod(frame, 64.) * .61803399);
}

inline float luminance(float3 c) {
    return dot(c, float3(.2126, .7152, .0722));
}
