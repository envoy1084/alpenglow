#pragma once
#include "Light.h"

// How light falls on skin, after "The Character Rendering Art of The Callisto Protocol" (Jimenez and
// others, 2023) for the diffuse edge and the two lobes, and Penner's pre-integrated scattering.
struct SkinLight {
    float3 toEye, smoothNormal;
    float cast;   // share of the sun that arrives
    float behind; // the same without the head's own shadow
    float wet;
    float transmission;
    float curvature;
};

// Rough skin is brighter where light grazes it and where it comes from behind the viewer.
inline float skinEdge(float lh, float nh) {
    float grazing = pow(1. - lh, 4.) * nh, back = pow(1. - nh, 3.) * lh * lh;
    return (1. + .55 * grazing) * (1. + .30 * back);
}

inline float3 skinShade(Surface s, SkinLight k, constant Frame &f, device const float4 *sh,
                        texture2d<float> sky, texture2d<float> diffusion) {
    float3 l = f.sun.xyz, h = normalize(l + k.toEye), sun = f.sunlight.rgb;
    float nv = max(.03, dot(s.normal, k.toEye)), nl = saturate(dot(s.normal, l));
    float nh = saturate(dot(s.normal, h)), lh = saturate(dot(l, h));

    // Red light travels farthest under the surface, so it sees the smoothest skin.
    float3 angle;
    for (int i = 0; i < 3; ++i) {
        float3 n = normalize(mix(s.normal, k.smoothNormal, float3(.80, .45, .20)[i]));
        angle[i] = diffusion.sample(smooth_, float2(dot(n, l) * .5 + .5, k.curvature), level(0))[i];
    }
    // It also creeps into the edge of a shadow, by millimetres. Most half shade is a leaf's or a wave's and
    // stays white.
    float3 reach = powr(float3(max(k.cast, 1e-4)), float3(.92, .985, 1.));
    float3 c = s.albedo / pi * sun * angle * reach * skinEdge(lh, nh);
    // Hollows are lit by the skin around them, which is why they are warm and never grey.
    float3 ambient = skylight(normalize(mix(s.normal, k.smoothNormal, .5)), sh);
    float3 hollow = s.open / (1. - s.albedo * .55 * (1. - s.open));
    c += s.albedo / pi * ambient * hollow;

    // Oil makes a tight lobe over the broad one of the skin itself.
    float f0 = mix(.028, .036, k.wet), broad = min(.9, s.roughness * 1.22), tight = s.roughness * .74;
    float fresnel = f0 + (1. - f0) * pow(1. - lh, 5.);
    float lobes = mix(glint(broad, nl, nv, nh), glint(tight, nl, nv, nh), .38);
    c += sun * k.cast * nl * fresnel * lobes;
    float3 r = reflect(-k.toEye, s.normal);
    float soft = mix(s.roughness, .20, k.wet);
    float2 split = splitSum(soft, nv);
    float3 around = mix(skylight(r, sh) / pi, roughSky(sky, r, soft, soft * 8.), mix(.35, .85, k.wet));
    // What a hollow cannot see it cannot mirror, least of all towards the horizon.
    float seen = saturate(powr(nv + s.open, exp2(-16. * soft - 1.)) - 1. + s.open);
    c += around * (f0 * split.x + split.y * .6) * seen;

    // Ears glow with the sun behind them.
    float through = saturate(dot(-k.smoothNormal, l) * .7 + .3) * saturate(dot(-k.toEye, l) * .6 + .4);
    c += sun * float3(.42, .10, .045) * k.transmission * through * k.behind * .17;
    c += skylight(-k.smoothNormal, sh) * float3(.05, .009, .004) * k.transmission;
    return c;
}
