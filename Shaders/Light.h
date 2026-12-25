#pragma once
#include "Sky.h"

// What the scene passes write.
struct Shaded {
    float4 color [[color(0)]];
    float2 motion [[color(1)]];
    float4 ground [[color(2)]] = 0.; // hides the ground behind it, see `GroundPlace` in Terrain.metal
};

struct Surface {
    float3 albedo;
    float3 normal;
    float roughness;
    float metal;
    float open;  // share of the sky it can see
    float3 leaf; // light let through from behind
    float coat;  // clear film on top, as on wet things and lacquer
};

constant float2 disc[12] = {{-.326, -.406}, {-.840, -.074}, {-.696, .457},  {-.203, .621},
                            {.962, -.195},  {.473, -.480},  {.519, .767},   {.185, -.893},
                            {.507, .064},   {.896, .412},   {-.322, -.933}, {-.792, -.598}};

struct ShadowView {
    float4 right, up, sun, centre;
};

// `q` is metres from the centre of the view.
inline float4 onShadow(float3 q, constant ShadowView &view) {
    float3 p = float3(dot(q, view.right.xyz), dot(q, view.up.xyz), dot(q, view.sun.xyz)) / view.centre.w;
    return float4(p.xy, p.z * view.right.w + .5, 1.);
}

// The sun seen past boats, people, trees and rocks. Offsets are metres from the eye.
inline float nearShadow(float3 offset, float3 normal, float2 pixel, constant Frame &f,
                        depth2d_array<float> map) {
    constexpr sampler compare(filter::linear, compare_func::greater_equal, address::clamp_to_edge);
    float turn = dither(pixel, f.jitter.w) * 2. * pi, s = sin(turn), c = cos(turn);
    for (int i = 0; i < 4; ++i) {
        float width = f.cascade[i].w, texel = 2. * width / float(map.get_width());
        // Across the slopes a texel is metres wide, and a whole one would step clear of the crown.
        float3 q = offset + normal * texel * (i == 3 ? .5 : 1.6) - f.cascade[i].xyz;
        float3 p =
            float3(dot(q, f.squareRight[i].xyz), dot(q, f.squareUp[i].xyz), dot(q, f.squareSun[i].xyz)) / width;
        if (max(abs(p.x), abs(p.y)) > .97)
            continue;
        float2 uv = p.xy * float2(.5, -.5) + .5;
        float z = max(0., p.z * f.sunRight.w + .5);
        // The sun is half a degree wide, so shadows soften with distance from what casts them. By the boat that
        // distance is looked up: a cord on the deck draws a line, a raised blade a soft patch.
        float texel_ = 1. / float(map.get_width()), spread = max(1.3 * texel_, .0009), lit = 0.;
        if (i == 0) {
            constexpr sampler look(filter::nearest, address::clamp_to_edge);
            float above = 0., found = 0.;
            for (int k = 0; k < 6; ++k) {
                float2 o = float2x2(c, s, -s, c) * disc[k * 2 + 1] * (k < 2 ? .0006 : .0022);
                float there = map.sample(look, uv + o, uint(i));
                above += there > z ? there - z : 0.;
                found += there > z ? 1. : 0.;
            }
            if (found == 0.)
                return 1.;
            float metres = above / found * width / f.sunRight.w;
            spread = clamp(metres * .0047 / (2. * width), .75 * texel_, .0022);
        }
        for (int k = 0; k < 6; ++k) {
            float2 o = float2x2(c, s, -s, c) * disc[k * 2] * spread;
            lit += map.sample_compare(compare, uv + o, uint(i), z);
        }
        return lit / 6.;
    }
    return 1.;
}

constant float farSpan = 24576.;

// Shade of mountains and clouds, and how open the sky is. The edge is as wide as the sun's disk makes it.
inline float2 farShadow(float3 world, texture2d<float> ridges, float span = farSpan) {
    float4 r = ridges.sample(smooth_, world.xz / span + .5, level(0));
    return float2(smoothstep(-r.a, r.a, world.y - r.r) * r.b, r.g);
}

// At dusk the summits stand in light the lake has already lost: their own, redder, sun.
inline float3 heightLight(float altitude, constant Frame &f) {
    return powr(max(f.high.rgb, 1e-6), saturate(altitude / 3000.));
}

inline float3 skylight(float3 n, device const float4 *sh) {
    float3 e = sh[0].rgb * .282095 + .488603 * (sh[1].rgb * n.y + sh[2].rgb * n.z + sh[3].rgb * n.x);
    e += 1.092548 * (sh[4].rgb * n.x * n.y + sh[5].rgb * n.y * n.z + sh[7].rgb * n.x * n.z) +
         sh[6].rgb * .315392 * (3. * n.z * n.z - 1.) + sh[8].rgb * .546274 * (n.x * n.x - n.y * n.y);
    return max(e, 0.);
}

// The second glow: dust and ozone high up in the west, still in the sun, light the summits rose once more. The
// valley lies too deep to see them.
inline float3 secondGlow(float3 n, float altitude, constant Frame &f, device const float4 *sh) {
    if (f.veil.y <= 0.)
        return 0.;
    float3 west = normalize(float3(f.sun.x, .3, f.sun.z));
    return float3(5.2, 1.15, 1.7) * luminance(skylight(float3(0., 1., 0.), sh)) * f.veil.y *
           saturate(dot(n, west)) * smoothstep(700., 1500., altitude);
}

inline float2 splitSum(float roughness, float view) {
    float4 r = roughness * float4(-1., -.0275, -.572, .022) + float4(1., .0425, 1.04, -.04);
    float a = min(r.x * r.x, exp2(-9.28 * view)) * r.x + r.y;
    return float2(-1.04, 1.04) * a + r.zw;
}

inline float glint(float roughness, float nl, float nv, float nh) {
    float a = max(roughness * roughness, .0016), a2 = a * a;
    float d = nh * nh * (a2 - 1.) + 1.;
    float v = .5 / max(1e-4, nl * sqrt(nv * nv * (1. - a2) + a2) + nv * sqrt(nl * nl * (1. - a2) + a2));
    return a2 / (pi * d * d) * v;
}

// The sky as a rough surface shows it. The panorama breaks at the horizon, so both sides of it run together.
inline float3 roughSky(texture2d<float> sky, float3 r, float roughness, float blur) {
    float3 c = sky.sample(around, skySpot(r), level(blur)).rgb;
    float apart = r.y / max(.02, roughness * .7), share = .5 * exp(-apart * apart);
    return share < .01 ? c
                       : mix(c, sky.sample(around, skySpot(float3(r.x, -r.y, r.z)), level(blur)).rgb, share);
}

inline float3 shade(Surface s, float3 toEye, float3 sunShare, constant Frame &f, device const float4 *sh,
                    texture2d<float> sky, float sheen = .04) {
    float3 n = s.normal, l = f.sun.xyz, h = normalize(l + toEye);
    float nl = saturate(dot(n, l)), nv = max(.02, dot(n, toEye)), nh = saturate(dot(n, h)),
          vh = saturate(dot(toEye, h));
    float3 f0 = mix(float3(sheen), s.albedo, s.metal), base = s.albedo * (1. - s.metal);
    // What traps the light it would mirror head on does so along its surface too.
    float fresnel = pow(1. - vh, 5.) * saturate(sheen * 25.);
    float3 sun = f.sunlight.rgb * sunShare;
    float3 c = sun * nl * (base / pi * (1. - f0) + (f0 + (1. - f0) * fresnel) * glint(s.roughness, nl, nv, nh));
    // Leaves glow when the sun is behind them.
    c += sun * s.leaf / pi * (saturate(dot(-n, l)) * .8 + .2 * saturate(dot(-toEye, l)));
    c += skylight(n, sh) * s.open * (base + s.leaf * .5) / pi;
    float3 r = reflect(-toEye, n);
    float2 split = splitSum(s.roughness, nv);
    // The panorama is stretched along the horizon, so even its small levels hold a narrow band of dusk. A matt
    // surface mirrors half the sky at once.
    float matt = smoothstep(.3, .6, s.roughness);
    float3 mirror = matt < 1. ? roughSky(sky, r, s.roughness, s.roughness * 6.) : float3(0.);
    if (matt > 0.)
        mirror = mix(mirror, skylight(r, sh) / pi, matt);
    float hidden = saturate(pow(nv + s.open, exp2(-16. * s.roughness - 1.)) - 1. + s.open);
    // Under a film of water the surface below hardly reflects: the film does it instead.
    c += mirror * (f0 * split.x + split.y * saturate(sheen * 25.)) * hidden *
         (1. - .85 * s.coat * (1. - s.metal));
    if (s.coat > 0.) {
        float edge = .04 + .96 * pow(1. - nv, 5.);
        float3 film = roughSky(sky, r, .15, .6) * edge * hidden + sun * nl * .04 * glint(.09, nl, nv, nh);
        c = mix(c, c * (1. - edge) + film, s.coat);
    }
    return c;
}

// Under the trees at the water's edge the open lake lets the sky in from the side.
inline float lakeside(float height) {
    return smoothstep(9., 1.5, height);
}

// Soft light that comes down through a roof of leaves, and off the leaves around.
inline float3 leafLight(float roof, float height, constant Frame &f, device const float4 *sh) {
    float side = lakeside(height);
    return roof / pi *
           (mix(float3(.030, .046, .010), float3(.036, .042, .024), side) * f.sunlight.rgb * saturate(f.sun.y) +
            mix(float3(.14, .19, .08), float3(.17, .19, .16), side) * skylight(float3(0., 1., 0.), sh));
}

inline float3 bend(float3 n, float3 tangent, float2 slope, float side) {
    float3 t = normalize(tangent - n * dot(n, tangent)), b = cross(n, t) * side;
    return normalize(n * sqrt(max(.05, 1. - dot(slope, slope))) + t * slope.x + b * slope.y);
}
