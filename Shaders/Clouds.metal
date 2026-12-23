#include "Sky.h"

inline float3 hash3(float3 p, float period) {
    p = fmod(p + period, period);
    float3 q = fract(p * float3(.1031, .1030, .0973));
    q += dot(q, q.yxz + 33.33);
    return fract((q.xxy + q.yxx) * q.zyx);
}

inline float billow(float3 p, float period) {
    float3 cell = floor(p), t = p - cell;
    float near = 1.;
    for (int z = -1; z < 2; ++z)
        for (int y = -1; y < 2; ++y)
            for (int x = -1; x < 2; ++x) {
                float3 o = float3(x, y, z), d = o + hash3(cell + o, period) - t;
                near = min(near, dot(d, d));
            }
    return 1. - sqrt(near);
}

inline float gradientNoise(float3 p, float period) {
    float3 i = floor(p), t = p - i, w = t * t * t * (t * (t * 6. - 15.) + 10.);
    float v[8];
    for (int k = 0; k < 8; ++k) {
        float3 o = float3(k & 1, (k >> 1) & 1, k >> 2);
        v[k] = dot(hash3(i + o, period) * 2. - 1., t - o);
    }
    float4 x = mix(float4(v[0], v[2], v[4], v[6]), float4(v[1], v[3], v[5], v[7]), w.x);
    float2 y = mix(x.xz, x.yw, w.y);
    return mix(y.x, y.y, w.z) * .5 + .5;
}

kernel void bakeVapour(texture3d<float, access::write> out [[texture(0)]],
                       uint3 at [[thread_position_in_grid]]) {
    float3 p = (float3(at) + .5) / float(out.get_width());
    float mass = 0., weight = .5;
    for (int i = 0, n = 4; i < 4; ++i, n *= 2, weight *= .5)
        mass += weight * gradientNoise(p * float(n), float(n));
    float a = billow(p * 5., 5.), b = billow(p * 10., 10.), c = billow(p * 20., 20.), d = billow(p * 40., 40.);
    float puff = a * .6 + b * .28 + c * .12, fine = b * .5 + c * .32 + d * .18;
    out.write(float4(saturate((mass - .28) * 2.2), puff, fine, 1.), at);
}

constant float cloudBase = 2.35, cloudTop = 4.1;

inline float vapour(float3 p, float altitude, bool detail, constant Frame &f, texture3d<float> noise) {
    constexpr sampler wrap(filter::linear, address::repeat);
    float rise = (altitude - cloudBase) / (cloudTop - cloudBase);
    if (rise <= 0. || rise >= 1.)
        return 0.;
    p.xz -= f.wind.xy * f.wind.w * .001;
    float4 broad = noise.sample(wrap, float3(p.x, 2.3, p.z) / 26.);
    float4 n = noise.sample(wrap, p / 6.4);
    float cover = saturate((broad.r - (.86 - f.air.y)) * 2.6);
    // Fair weather cumulus: a flat base and a crown that narrows with height.
    float profile = smoothstep(0., .07, rise) * smoothstep(cover * .95 + .05, cover * .25, rise);
    float d = saturate((n.r * .45 + n.g * .75) * profile * (.35 + cover) - (.42 - .22 * cover));
    if (d <= 0. || !detail)
        return d;
    float fine = noise.sample(wrap, p / 1.15).b;
    return saturate(d - (1. - fine) * .2 * (1. - d)) * 1.6;
}

// One narrow slice of the panorama each frame.
kernel void bakeClouds(constant Frame &f [[buffer(0)]], constant uint2 &slice [[buffer(1)]],
                       device const float4 *sh [[buffer(2)]], texture3d<float> noise [[texture(0)]],
                       texture2d<float> clear [[texture(1)]], texture2d<float> many [[texture(2)]],
                       texture2d<float, access::write> out [[texture(3)]],
                       uint2 at [[thread_position_in_grid]]) {
    at.x += slice.x;
    float2 uv = (float2(at) + .5) / float2(out.get_width(), out.get_height());
    float3 d = skyDirection(uv * float2(1., .5)), p = float3(0., earth + lakeHeight, 0.);
    if (d.y < .012) {
        out.write(float4(0., 0., 0., 1.), at);
        return;
    }
    float near = sphere(p, d, earth + cloudBase), far = sphere(p, d, earth + cloudTop);
    float c = dot(d, f.sun.xyz);
    float3 light = 0.;
    float through = 1., weight = 0., depth = 0.;
    const int steps = 72;
    float step = min(far - near, 14.) / float(steps);
    float start = hash(float2(at) + .37);
    float3 sun = clear.sample(smooth_, transmittanceSpot(cloudBase + .6, f.sun.y)).rgb * f.sunlight.w;
    float3 above = sh[0].rgb * .282095 * 1.25;
    for (int i = 0; i < steps && through > .01; ++i) {
        float t = near + (float(i) + start) * step;
        float3 q = p + d * t;
        float altitude = length(q) - earth;
        float amount = vapour(q - float3(0., earth, 0.), altitude, true, f, noise);
        if (amount <= 0.)
            continue;
        float shade = 0., reach = .05;
        for (int k = 0; k < 6; ++k, reach *= 1.7) {
            float3 s = q + f.sun.xyz * reach;
            shade += vapour(s - float3(0., earth, 0.), length(s) - earth, k < 2, f, noise) * reach * .75;
        }
        const float loss = 26.;
        float rise = saturate((altitude - cloudBase) / (cloudTop - cloudBase));
        // Six octaves stand in for light that bounces many times inside the cloud.
        float glow = 0., a = 1., b = 1., e = 1.;
        for (int k = 0; k < 6; ++k, a *= .38, b *= .82, e *= .6) {
            float g = .72 * e, g2 = g * g;
            glow += b * exp(-shade * loss * a) * (1. - g2) / (4. * pi * powr(1. + g2 - 2. * g * c, 1.5));
        }
        float3 source = sun * glow * 1.1 + above / (4. * pi) * (.55 + .75 * rise) * 1.6;
        float pass = exp(-amount * loss * step);
        light += through * source * (1. - pass);
        depth += t * through * (1. - pass);
        weight += through * (1. - pass);
        through *= pass;
    }
    if (weight > 0.) {
        // Air between the lake and the cloud.
        float km = depth / weight, haze = 1. - exp(-km * .016 * (1. + f.air.x));
        float3 horizon = sh[0].rgb * .282095 / pi;
        light = light * (1. - haze) + horizon * weight * haze;
    }
    out.write(float4(light, through), at);
}
