#include "Caustics.h"
#include "Water.h"

// Everything seen through water when the lens is in it: loss, scattered light, shafts and the waterline.
fragment float4 drown(Screen in [[stage_in]], float4 scene [[color(0)]], constant Frame &f [[buffer(0)]],
                      device const float4 *sh [[buffer(3)]], depth2d<float> depth [[texture(0)]],
                      texture2d<float> shape [[texture(1)]], texture2d<float> wake [[texture(2)]],
                      texture2d<float> caustics [[texture(3)]], depth2d_array<float> shadow [[texture(4)]],
                      texture2d<float> ridges [[texture(5)]]) {
    float cover = lensDepth(in.uv, f, shape, wake);
    // Water climbs the glass a little and stands there as a dark, bright-edged line.
    const float lip = .0016;
    if (cover < -lip)
        return scene;
    float3 ray = cameraRay(in.uv, f);
    float stretch = length(ray);
    ray /= stretch;
    float range = min(60., .05 / max(depth.sample(smooth_, in.uv), 1e-6) * stretch);
    float far = farShadow(f.eye.xyz, ridges).x;
    float3 sun = f.sunlight.rgb * saturate(f.sun.y) * far, open = skylight(float3(0., 1., 0.), sh);
    const float3 loss = waterLoss * .8 + .03, fall = float3(.30, .115, .105);
    float c = dot(ray, f.sun.xyz);
    // Flour throws most light forward, so the water glows around the sun.
    float forward = (.5 + 1.3 * pow(saturate(c * .5 + .5), 6.)) * mix(.5, 1.25, smoothstep(-.8, .5, ray.y));
    float turn = dither(in.clip.xy, f.jitter.w);
    float3 glow = 0.;
    const int steps = 24;
    for (int i = 0; i < steps; ++i) {
        float s = (float(i) + turn) / float(steps), t = range * s * s, dt = range * (2. * s) / float(steps);
        float3 p = f.eye.xyz + ray * t;
        float down = max(0., -p.y);
        float shaft = pow(causticSun(p, t, f, caustics), 1.6);
        if (t < 9.)
            shaft *= nearShadow(ray * t, float3(0.), in.clip.xy, f, shadow);
        float3 light = sun * mix(1., shaft, .8) * forward + open * mix(.4, 1., smoothstep(-.8, .5, ray.y));
        glow += light * exp(-fall * down - loss * t) * dt;
    }
    // Light has crossed water on its way to a thing as well as on its way back, and flour scatters some aside.
    float sunk = max(0., -(f.eye.y + ray.y * range));
    float3 left = exp(-fall * 2. * sunk - (loss * 1.7 + .15) * range);
    float3 color = scene.rgb * left + glow * waterGlow * 1.7 / pi * loss.g * 1.6;
    if (abs(cover) < lip) {
        float across = cover / lip;
        float3 edge = mix(color * .45, scene.rgb * .8 + open * .05, smoothstep(.2, -.9, across));
        color = mix(color, edge, 1. - smoothstep(.75, 1., abs(across)));
    }
    return float4(color, 1.);
}

struct MotePoint {
    float4 clip [[position]];
    float2 corner;
    float3 light;
};

// Specks hanging in the water. They fill a box that wraps around the eye.
vertex MotePoint driftMotes(uint corner [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                            device const float4 *sh [[buffer(3)]], texture2d<float> shape [[texture(0)]],
                            texture2d<float> wake [[texture(1)]], texture2d<float> caustics [[texture(2)]]) {
    const float box = 5.;
    float i = float(id);
    float3 seed = float3(hash2(float2(i, 1.7)), hash(float2(i, 9.1)));
    float3 sway = float3(sin(f.eye.w * .3 + seed.x * 40.), sin(f.eye.w * .23 + seed.y * 40.),
                         cos(f.eye.w * .27 + seed.z * 40.)) *
                  .04;
    float3 p = seed * box + sway + float3(.012, -.003, -.008) * f.eye.w;
    float3 q = (fract((p - f.eye.xyz) / box) - .5) * box;
    float3 world = q + f.eye.xyz;
    MotePoint out;
    out.corner = float2(corner & 1, corner >> 1) * 2. - 1.;
    float range = length(q), size = mix(.0004, .0014, pow(hash(float2(i, 4.4)), 3.));
    float drawn = max(size, range * f.up.w * .8);
    float3 side = normalize(f.right.xyz), up = normalize(f.up.xyz);
    bool dry = f.eye.y > 1.6 || world.y > waterHeight(world.xz, f, shape, wake) - .01 || range < .12;
    out.clip = dry ? float4(0., 0., -1., 1.)
                   : f.clip * float4(q + (side * out.corner.x + up * out.corner.y) * drawn, 1.);
    float3 sun = f.sunlight.rgb * saturate(f.sun.y) * causticSun(world, range, f, caustics);
    out.light = (sun + skylight(float3(0., 1., 0.), sh)) * .16 *
                exp(-(waterLoss * .8 + .03) * range + .105 * world.y) * pow(size / drawn, 2.) *
                smoothstep(box * .5, box * .3, range);
    return out;
}

fragment float4 paintMote(MotePoint in [[stage_in]]) {
    return float4(in.light * smoothstep(1., .2, length(in.corner)), 0.);
}
