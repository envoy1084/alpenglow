#include "Vapour.h"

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

struct Cirrus {
    float3 light;
    float through;
};

// Combed ice, drawn out along the wind aloft.
inline Cirrus cirrus(float3 p, float3 d, constant Frame &f, texture3d<float> noise, texture2d<float> clear) {
    constexpr sampler wrap(filter::linear, address::repeat);
    float reach = sphere(p, d, earth + cirrusHeight);
    float2 q = (p + d * reach).xz - float2(.9, -.44) * f.wind.w * .0022;
    q = float2(q.x * .9 - q.y * .44, q.x * .44 + q.y * .9);
    // Fallstreaks bend slowly, never curl.
    q += float2(3.1 * sin(q.y * .11 + 1.) + 1.2 * sin(q.x * .23 + q.y * .09),
                2.2 * sin(q.x * .13 + 2.) + .7 * sin(q.x * .41));
    float sheet = noise.sample(wrap, float3(q.x / 150., q.y / 90., .31), level(0)).r;
    float tuft = noise.sample(wrap, float3(q.x / 70., q.y / 40., .58), level(0)).r;
    float comb = noise.sample(wrap, float3(q.x / 95., q.y / 11., .77), level(0)).r * .5 +
                 noise.sample(wrap, float3(q.x / 38., q.y / 4.2, .21), level(0)).r * .3 +
                 noise.sample(wrap, float3(q.x / 13., q.y / 1.7, .47), level(0)).r * .2;
    float place = smoothstep(.75 - f.cloud.w * .5, 1.1 - f.cloud.w * .35, sheet * .6 + tuft * .5);
    float amount = place * smoothstep(.22, .85, comb) * f.cloud.w;
    float depth = amount * .42 / max(.3, d.y);
    float c = dot(d, f.sun.xyz), g = .7;
    float phase = .55 * (1. - g * g) / (4. * pi * powr(1. + g * g - 2. * g * c, 1.5)) + .45 / (4. * pi);
    float3 sun = clear.sample(smooth_, transmittanceSpot(cirrusHeight, f.sun.y)).rgb * f.sunlight.w;
    float haze = exp(-reach * .008 * (1. + f.air.x));
    float share = (1. - exp(-depth)) * haze;
    return {sun * phase * 2.4 * share, 1. - share};
}

inline float distantHaze(float km, constant Frame &f) {
    return exp(-km * .014 * (.6 + f.air.x));
}

// One narrow slice of the panorama each frame.
kernel void bakeClouds(constant Frame &f [[buffer(0)]], constant uint2 &slice [[buffer(1)]],
                       device const float4 *sh [[buffer(2)]], texture3d<float> noise [[texture(0)]],
                       texture2d<float> clear [[texture(1)]],
                       texture2d<float, access::write> out [[texture(2)]],
                       uint2 at [[thread_position_in_grid]]) {
    at.x += slice.x;
    float2 uv = (float2(at) + .5) / float2(out.get_width(), out.get_height());
    float3 d = skyDirection(uv * float2(1., .5)), p = float3(0., earth + lakeHeight, 0.);
    float near = sphere(p, d, earth + f.veil.w), far = min(sphere(p, d, earth + f.veil.w + cloudDepth), 60.);
    float c = dot(d, f.sun.xyz);
    float3 light = 0.;
    float through = 1., weight = 0., depth = 0.;
    float3 sun = clear.sample(smooth_, transmittanceSpot(f.veil.w + .8, f.sun.y)).rgb * f.sunlight.w;
    // A roof from ridge to ridge lets no red dawn through: white light from the whole sky lies on top of it.
    sun = mix(sun, float3(luminance(sun)), f.veil.z);
    float3 above = sh[0].rgb * .282095 / pi, below = above * float3(.30, .36, .34);
    float t = near + hash(float2(at) + .37) * .06;
    bool inside = false;
    int clear_ = 0;
    for (int i = 0; i < 260 && t < far && through > .008; ++i) {
        float fine = max(.022, t * .0028), wide = fine * 5.;
        float3 q = p + d * t;
        float altitude = length(q) - earth;
        q.y -= earth;
        if (!inside) {
            if (vapour(q, altitude, false, f, noise) <= 0.) {
                t += wide;
                continue;
            }
            inside = true;
            clear_ = 0;
            t = max(near, t - wide);
            continue;
        }
        float amount = vapour(q, altitude, true, f, noise);
        if (amount <= 0.) {
            inside = ++clear_ < 8;
            t += fine;
            continue;
        }
        clear_ = 0;
        float shade = 0., reach = .028, gone = 0.;
        for (int k = 0; k < 7; ++k, reach *= 1.75) {
            float3 s = q + f.sun.xyz * (gone + reach * .5);
            gone += reach;
            shade += vapour(s, s.y, k < 3, f, noise) * reach;
        }
        shade *= cloudLoss;
        float rise = saturate((altitude - f.veil.w) / cloudDepth);
        // Octaves stand in for light that bounces many times inside the cloud.
        float glow = 0., a = 1., b = 1., e = 1.;
        for (int k = 0; k < 5; ++k, a *= .36, b *= .58, e *= .5) {
            float g = .8 * e, g2 = g * g;
            glow += b * exp(-shade * a) * (1. - g2) / (4. * pi * powr(1. + g2 - 2. * g * c, 1.5));
        }
        // The sky reaches in from above as far as the cloud overhead lets it, the lake lights the base.
        float roof = 0.;
        for (float up : {.06f, .19f, .46f})
            roof += vapour(q + float3(0., up, 0.), altitude + up, false, f, noise) * up;
        float sky = exp(-roof * cloudLoss * .11);
        float3 source = sun * glow * 2.6 + (above * mix(.24, .66, sky) + below * .34 * (1. - rise));
        float pass = exp(-amount * cloudLoss * fine);
        light += through * source * (1. - pass);
        depth += t * through * (1. - pass);
        weight += through * (1. - pass);
        through *= pass;
        t += fine;
    }
    if (weight > 0.) {
        // Air hides far clouds: what they lose, the clear sky behind them gives back.
        float keep = distantHaze(depth / weight, f);
        light *= keep;
        through = 1. - (1. - through) * keep;
    }
    Cirrus high = cirrus(p, d, f, noise, clear);
    light += high.light * through;
    through *= high.through;
    // What has crossed a closed roof is sun and blue sky together: a cool white.
    light *= mix(float3(1.), float3(.93, 1., 1.13), f.veil.z);
    float low = smoothstep(.0, .02, d.y);
    out.write(float4(light * low, mix(1., through, low)), at);
}

// Shade from the clouds over the whole basin. It takes its place beside the shade of the mountains at once, or
// `later`, see moveRidges.
kernel void castClouds(constant Frame &f [[buffer(0)]], constant uint2 &slice [[buffer(1)]],
                       constant float4 &basin [[buffer(2)]], constant bool &later [[buffer(3)]],
                       texture3d<float> noise [[texture(0)]], texture2d<float> heights [[texture(1)]],
                       texture2d<float, access::read_write> ridges [[texture(2)]],
                       texture2d<float, access::write> clouds [[texture(3)]],
                       uint2 at [[thread_position_in_grid]]) {
    at.y += slice.y;
    float2 uv = (float2(at) + .5) / float2(ridges.get_width(), ridges.get_height());
    float height = max(0., heights.sample(smooth_, uv, level(2)).r * basin.y + basin.x);
    float shade = cloudShade((uv - .5) * basin.z, height, f, noise);
    clouds.write(shade, at);
    if (later)
        return;
    float4 r = ridges.read(at);
    r.b = shade;
    ridges.write(r, at);
}
