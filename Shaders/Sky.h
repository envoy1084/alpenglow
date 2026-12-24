#pragma once
#include "Frame.h"

// Distances in this file are kilometres. The lake lies 0.564 km above the sea.
constant float earth = 6360., airTop = 6440., lakeHeight = .564;
constant float3 rayleigh = float3(.005802, .013558, .0331);
// Ozone swallows most at 600 nm, which keeps twilight blue. The solar spectra of NASA TM-82021 through the eyes
// of a screen give these three numbers.
constant float3 ozone = float3(.0028, .0019, .00002);
// Fine dust and droplets at a haze of 1, for an optical depth of .06 straight up. They scatter as the
// wavelength to the power of -1.3 (NASA TM-82021, table 4), so they veil blue more than red.
constant float3 aerosolLoss = .050 * float3(.816, 1.012, 1.326);
constant float aerosolKept = .92;
// Haze that a warm day lifts out of the valley. It ends at a height where the air no longer mixes, in
// kilometres.
constant float valleyRoof = .80;

struct Medium {
    float3 rayleigh;
    float3 mie;
    float3 loss;
};

inline Medium medium(float altitude, constant Frame &f) {
    Medium m;
    m.rayleigh = rayleigh * exp(-altitude / 8.);
    float height = max(0., altitude - lakeHeight);
    float3 dust = aerosolLoss * (f.air.x * exp(-height / 1.2) +
                                 f.veil.x * smoothstep(valleyRoof * 1.3, valleyRoof * .5, height));
    m.mie = dust * aerosolKept;
    m.loss = m.rayleigh + dust + ozone * max(0., 1. - abs(altitude - 25.) / 15.);
    return m;
}

inline float sphere(float3 p, float3 d, float radius) {
    float b = dot(p, d), c = dot(p, p) - radius * radius, q = b * b - c;
    if (q < 0.)
        return -1.;
    q = sqrt(q);
    return -b - q > 0. ? -b - q : -b + q;
}

inline float2 transmittanceSpot(float altitude, float rise) {
    return float2(saturate(rise * .5 + .5), sqrt(saturate(altitude / (airTop - earth))));
}

inline float phaseRayleigh(float c) {
    return 3. / (16. * pi) * (1. + c * c);
}

// Dust throws most light on ahead. A sixth goes to all sides, which is what makes haze shine away from the sun.
inline float phaseMie(float c) {
    const float g = .72, g2 = g * g;
    return .84 * 3. / (8. * pi) * (1. - g2) * (1. + c * c) / ((2. + g2) * powr(1. + g2 - 2. * g * c, 1.5)) +
           .16 / (4. * pi);
}

// Panorama of the sky. Rows crowd towards the horizon, where the colour changes fastest.
inline float2 skySpot(float3 d) {
    float rise = asin(clamp(d.y, -1., 1.)) / (pi * .5);
    return float2(atan2(d.x, -d.z) / (2. * pi) + .5, .5 - .5 * sign(rise) * sqrt(abs(rise)));
}

inline float3 skyDirection(float2 uv) {
    float a = (uv.x - .5) * 2. * pi, r = (.5 - uv.y) * 2.;
    float e = sign(r) * r * r * pi * .5;
    return float3(sin(a) * cos(e), sin(e), -cos(a) * cos(e));
}

// Clouds only need the upper half of that panorama. Two finished paintings follow the wind while a third is
// made.
inline float4 cloudAt(float3 d, texture2d<float> older, texture2d<float> newer, constant Frame &f) {
    if (d.y < .002)
        return float4(0., 0., 0., 1.);
    float reach = 2.3 / max(d.y, .02);
    float4 seen[2];
    for (int i = 0; i < 2; ++i) {
        float3 p = d * reach;
        p.xz -= f.wind.xy * f.cloud[i] * .001;
        float2 uv = skySpot(normalize(p));
        uv.y *= 2.;
        seen[i] = i == 0 ? older.sample(around, uv, level(0)) : newer.sample(around, uv, level(0));
    }
    return mix(seen[0], seen[1], f.cloud.z);
}

// Air between the eye and a point: light scattered in, and the share that gets through.
constant float airReach = 40.;
inline float3 airSpot(float3 d, float km) {
    float rise = asin(clamp(d.y, -1., 1.)) / (pi * .5);
    return float3(atan2(d.x, -d.z) / (2. * pi) + .5, .5 - .5 * sign(rise) * sqrt(abs(rise)),
                  sqrt(saturate(km / airReach)));
}

inline float3 throughAir(float3 color, float3 offset, texture3d<float> air) {
    float range = length(offset);
    float4 a = air.sample(around, airSpot(offset / max(range, .001), range * .001), level(0));
    // The walls of the basin keep half the sky from the air low over the lake, which the bake does not know.
    return color * a.a + a.rgb * mix(.45, 1., smoothstep(150., 2500., range));
}
