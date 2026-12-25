#include "Mountains.h"

kernel void bakeTransmittance(constant Frame &f [[buffer(0)]],
                              texture2d<float, access::write> out [[texture(0)]],
                              uint2 at [[thread_position_in_grid]]) {
    float2 uv = (float2(at) + .5) / float2(out.get_width(), out.get_height());
    float altitude = uv.y * uv.y * (airTop - earth), rise = uv.x * 2. - 1.;
    float3 p = float3(0., earth + altitude, 0.), d = float3(sqrt(1. - rise * rise), rise, 0.);
    float reach = sphere(p, d, airTop), step = reach / 40.;
    float3 depth = 0.;
    for (int i = 0; i < 40; ++i)
        depth += medium(length(p + d * (float(i) + .5) * step) - earth, f).loss * step;
    float ground = smoothstep(-.012, .002, rise + sqrt(max(0., 1. - pow(earth / length(p), 2.))));
    out.write(float4(exp(-depth) * ground, 1.), at);
}

struct Scatter {
    float3 light;
    float3 through;
};

// Under a closed sky the air is lit by the base of the cloud: with a seventh of the light, as the lake is.
inline float3 underCloud(float3 light, constant Frame &f) {
    return mix(light, luminance(light) * float3(.115, .155, .215), f.veil.z);
}

// `sunny` tells which share of the sun a place, in kilometres, receives past the mountains.
template <typename Sunny>
inline Scatter gather(float3 origin, float3 d, float reach, int steps, constant Frame &f,
                      texture2d<float> clear, texture2d<float> many, Sunny sunny) {
    Scatter s = {0., 1.};
    float c = dot(d, f.sun.xyz), done = 0.;
    for (int i = 0; i < steps; ++i) {
        float t = float(i + 1) / float(steps);
        float next = reach * t * t, step = next - done;
        float3 p = origin + d * (done + step * .5);
        done = next;
        float height = length(p), altitude = max(0., height - earth);
        Medium m = medium(altitude, f);
        float2 spot = transmittanceSpot(altitude, dot(p / height, f.sun.xyz));
        float3 direct = clear.sample(smooth_, spot).rgb * sunny(float3(p.x, altitude - lakeHeight, p.z));
        float3 wide = many.sample(smooth_, spot).rgb;
        float3 source =
            direct * (m.rayleigh * phaseRayleigh(c) + m.mie * phaseMie(c)) + wide * (m.rayleigh + m.mie);
        float3 pass = exp(-m.loss * step);
        s.light += s.through * (source - source * pass) / max(m.loss, 1e-7);
        s.through *= pass;
    }
    s.light *= f.sunlight.w;
    // The upper air glows by itself, so no night is black.
    s.light += float3(.42, .60, 1.) * .0007 * f.night.x * (1. - s.through.b);
    return s;
}

// Light scattered more than once, taken as even in every direction (Hillaire 2020).
kernel void bakeManyScatter(constant Frame &f [[buffer(0)]], texture2d<float> clear [[texture(0)]],
                            texture2d<float, access::write> out [[texture(1)]],
                            uint2 at [[thread_position_in_grid]]) {
    float2 uv = (float2(at) + .5) / float2(out.get_width(), out.get_height());
    float altitude = uv.y * uv.y * (airTop - earth), rise = uv.x * 2. - 1.;
    float3 sun = float3(sqrt(1. - rise * rise), rise, 0.), p = float3(0., earth + altitude + .001, 0.);
    float3 second = 0., kept = 0.;
    for (int i = 0; i < 64; ++i) {
        float y = 1. - 2. * (float(i) + .5) / 64., a = float(i) * 2.39996;
        float3 d = float3(cos(a) * sqrt(1. - y * y), y, sin(a) * sqrt(1. - y * y));
        float ground = sphere(p, d, earth);
        bool hits = d.y < 0. && ground > 0.;
        float reach = hits ? ground : sphere(p, d, airTop), step = reach / 20.;
        float3 through = 1.;
        for (int k = 0; k < 20; ++k) {
            float3 q = p + d * (float(k) + .5) * step;
            float h = length(q);
            Medium m = medium(max(0., h - earth), f);
            float3 lit = clear.sample(smooth_, transmittanceSpot(h - earth, dot(q / h, sun))).rgb;
            float3 pass = exp(-m.loss * step), all = m.rayleigh + m.mie;
            float3 weight = through * (1. - pass) / max(m.loss, 1e-7);
            second += weight * all * lit / (4. * pi) / 64.;
            kept += weight * all / 64.;
            through *= pass;
        }
        if (hits) {
            float3 n = normalize(p + d * reach);
            second += through * clear.sample(smooth_, transmittanceSpot(0., dot(n, sun))).rgb *
                      saturate(dot(n, sun)) * .25 / pi / 64.;
        }
    }
    out.write(float4(second / (1. - kept), 1.), at);
}

kernel void bakeSky(constant Frame &f [[buffer(0)]], device const float4 *sh [[buffer(1)]],
                    texture2d<float> clear [[texture(0)]], texture2d<float> many [[texture(1)]],
                    texture2d<float> older [[texture(2)]], texture2d<float> newer [[texture(3)]],
                    texture2d<float, access::write> out [[texture(4)]],
                    texture2d<float, access::write> blue [[texture(5)]], constant uint &row [[buffer(2)]],
                    uint2 at [[thread_position_in_grid]]) {
    at.y += row;
    float2 uv = (float2(at) + .5) / float2(out.get_width(), out.get_height());
    float3 d = skyDirection(uv), p = float3(0., earth + lakeHeight + .002, 0.);
    float ground = sphere(p, d, earth + lakeHeight - .01);
    bool hits = d.y < 0. && ground > 0.;
    Scatter s =
        gather(p, d, hits ? ground : sphere(p, d, airTop), 40, f, clear, many, [](float3) { return 1.; });
    float4 cloud = cloudAt(d, older, newer, f);
    s.light = underCloud(s.light, f);
    if (hits) {
        // Below the horizon lies the lake: its own colour, and the sky it mirrors between the wooded slopes.
        float3 up = float3(d.x, -d.y, d.z), day = f.sunlight.rgb * saturate(f.sun.y);
        day = day * mix(1., .12, smoothstep(.5, 1.1, f.air.y)) + skylight(float3(0., 1., 0.), sh);
        float3 lake = float3(.040, .100, .092) / pi * day;
        float share = (.02 + .98 * pow(1. - up.y, 5.)) * smoothstep(.10, .34, up.y);
        if (share > 0.) {
            Scatter high = gather(p, up, sphere(p, up, airTop), 5, f, clear, many, [](float3) { return 1.; });
            float4 veil = cloudAt(up, older, newer, f);
            lake = mix(lake, high.light * veil.a + veil.rgb, share);
        }
        s.light += s.through * lake;
    }
    blue.write(float4(s.light, 1.), at);
    out.write(float4(s.light * cloud.a + cloud.rgb, luminance(s.through)), at);
}

kernel void bakeAir(constant Frame &f [[buffer(0)]], texture2d<float> clear [[texture(0)]],
                    texture2d<float> many [[texture(1)]], texture3d<float, access::write> out [[texture(2)]],
                    texture2d<float> ridges [[texture(3)]], texture2d<float> wideShade [[texture(4)]],
                    uint3 at [[thread_position_in_grid]]) {
    float3 uv = (float3(at) + .5) / float3(out.get_width(), out.get_height(), out.get_depth());
    float w = float(at.z) / float(out.get_depth() - 1);
    float3 p = float3(0., earth + lakeHeight + .002, 0.);
    // Air in the shade of a mountain is lit by the sky alone, so valleys lie blue under bright summits.
    auto sunny = [&](float3 km) {
        float3 world = km * 1000. + float3(f.eye.x, 0., f.eye.z);
        auto shadeAt = [&](float2 xz) {
            return mix(ridges.sample(smooth_, xz / farSpan + .5, level(0)),
                       wideShade.sample(smooth_, xz / mountainSpan + .5, level(0)), outsideBasin(xz));
        };
        float4 shade = shadeAt(world.xz);
        float edge = max(shade.a, 150.);
        // The shade of a cloud is known on the ground, so follow the beam down to it.
        float2 landing = world.xz - f.sun.xz / max(f.sun.y, .12) * max(0., world.y);
        return smoothstep(-edge, edge, world.y - shade.r) * shadeAt(landing).b;
    };
    Scatter s = gather(p, skyDirection(uv.xy), w * w * airReach, 6 + int(at.z) / 2, f, clear, many, sunny);
    s.light = underCloud(s.light, f);
    out.write(float4(s.light, luminance(s.through)), at);
}

// Second order harmonics of all that stands round the lake, for soft light from every side.
kernel void gatherSkylight(constant Frame &f [[buffer(0)]], device float4 *sh [[buffer(1)]],
                           texture2d<float> sky [[texture(0)]], uint at [[thread_position_in_grid]]) {
    float3 sum[9] = {};
    const int count = 1024;
    float3 high = sky.sample(around, skySpot(float3(0., 1., 0.)), level(5)).rgb;
    // Woods, meadows and bare rock together.
    float3 slopes =
        float3(.092, .098, .062) * (f.sunlight.rgb / pi * (.15 + .45 * saturate(f.sun.y)) + high * .6);
    for (int i = 0; i < count; ++i) {
        float y = 1. - 2. * (float(i) + .5) / float(count), a = float(i) * 2.39996, r = sqrt(1. - y * y);
        float3 d = float3(cos(a) * r, y, sin(a) * r);
        float3 c = sky.sample(around, skySpot(d), level(2)).rgb;
        // Wooded slopes shut off the lowest sky and send back a greener, warmer light.
        c = mix(c, slopes, smoothstep(.40, .14, d.y) * smoothstep(-.06, .02, d.y) * .8);
        // Where things stand, half of what lies below them is bank and not lake.
        c = mix(c, slopes, smoothstep(-.02, -.10, d.y) * .5);
        float basis[9] = {.282095,
                          .488603 * d.y,
                          .488603 * d.z,
                          .488603 * d.x,
                          1.092548 * d.x * d.y,
                          1.092548 * d.y * d.z,
                          .315392 * (3. * d.z * d.z - 1.),
                          1.092548 * d.x * d.z,
                          .546274 * (d.x * d.x - d.y * d.y)};
        for (int k = 0; k < 9; ++k)
            sum[k] += c * basis[k];
    }
    const float spread[9] = {pi, 2.0944, 2.0944, 2.0944, .7854, .7854, .7854, .7854, .7854};
    for (int k = 0; k < 9; ++k)
        sh[k] = float4(sum[k] * 4. * pi / float(count) * spread[k], 0.);
}

struct Backdrop {
    float4 color [[color(0)]];
    float2 motion [[color(1)]];
};

vertex Screen fullscreen(uint id [[vertex_id]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    return {float4(p * 2. - 1., 0., 1.), float2(p.x, 1. - p.y)};
}

// Stars on a grid over the faces of a cube, turning about the pole.
inline float3 starlight(float3 d, constant Frame &f) {
    float3 pole = float3(0., .7280, -.6856);
    float s = sin(-f.night.y), c = cos(f.night.y);
    float3 q = d * c + cross(pole, d) * s + pole * dot(pole, d) * (1. - c);
    float3 a = abs(q);
    int face = a.x > a.y && a.x > a.z ? 0 : a.y > a.z ? 1 : 2;
    float3 r = face == 0 ? q.yzx : face == 1 ? q.zxy : q;
    float2 p = r.xy / abs(r.z);
    float side = float(face * 2) + step(0., r.z);
    float3 sum = 0.;
    for (int k = 0; k < 3; ++k) {
        float grid = k == 0 ? 14. : k == 1 ? 42. : 110.;
        float2 g = p * grid, id = floor(g);
        float2 spot = hash2(id + side * 31. + float(k) * 57.) * .7 + .15;
        float bright = hash(id * 1.3 + side * 11. + float(k) * 5.);
        float away = length(g - id - spot) / grid, size = f.up.w * 1.1;
        float power = (k == 0 ? 2.4 : k == 1 ? .7 : .2) * pow(bright, k == 0 ? 9. : 16.);
        float warmth = hash(id + 71.);
        sum += power * exp(-away * away / (size * size)) *
               mix(float3(.75, .86, 1.2), float3(1.2, .95, .7), warmth);
    }
    // The Milky Way, with its dust.
    float3 axis = normalize(float3(-.48, .46, .75));
    float band = dot(q, axis), along = atan2(q.x, q.y);
    float dust = brokenNoise(float2(along * 5., band * 13.) + 4.);
    float glow = exp(-band * band * 28.) * (.35 + .65 * smoothstep(-1., 1., cos(along - 1.2)));
    sum += float3(.80, .86, 1.) * .020 * glow * smoothstep(.12, .75, dust) *
           (.7 + .6 * brokenNoise(float2(along, band) * 34.));
    return sum;
}

inline float3 moonFace(float3 d, constant Frame &f) {
    float3 m = f.sun.xyz, x = normalize(cross(float3(0., 1., 0.), m)), y = cross(m, x);
    float2 p = float2(dot(d, x), dot(d, y)) / .00455;
    float r2 = dot(p, p), edge = f.up.w / .00455;
    if (r2 > 1.3)
        return 0.;
    float3 n = x * p.x + y * p.y - m * sqrt(max(0., 1. - r2));
    float lit = smoothstep(-.03, .25, dot(n, f.day.xyz));
    float seas = smoothstep(.42, .62, brokenNoise(p * 1.3 + 2.4)) * .45;
    float pits = brokenNoise(p * 7.) * .3;
    return float3(1., .96, .88) * lit * (1.05 - seas - pits) * smoothstep(1. + edge, 1. - edge, sqrt(r2));
}

fragment Backdrop drawSky(Screen in [[stage_in]], constant Frame &f [[buffer(0)]],
                          texture2d<float> blue [[texture(0)]], texture2d<float> older [[texture(1)]],
                          texture2d<float> newer [[texture(2)]]) {
    bool mirrored = f.air.z > 0.;
    float2 uv = in.uv;
    if (mirrored)
        uv.y = .5 - .5 * (1. - 2. * uv.y - f.wash.w) / f.wash.z;
    float3 ray = cameraRay(uv, f), d = normalize(ray);
    if (mirrored)
        d.y = -d.y;
    float4 cloud = cloudAt(d, older, newer, f);
    float3 c = blue.sample(around, skySpot(d), level(0)).rgb * cloud.a + cloud.rgb;
    float away = length(d - f.sun.xyz), radius = .00465;
    float disk = smoothstep(radius + f.up.w, radius - f.up.w, away);
    float limb = sqrt(saturate(1. - away * away / (radius * radius))) * .6 + .4;
    // The disk keeps the sun's true size, so its radiance is its illuminance over its solid angle.
    float solid = pi * radius * radius;
    if (f.night.x > 0.) {
        float high = saturate(d.y * 4.) * cloud.a * cloud.a * f.night.x;
        c += starlight(d, f) * high * f.night.x * .013;
        c += moonFace(d, f) * cloud.a * f.night.x * .22;
        disk = 0.;
    }
    // The lake has its own image of the sun, the glitter. This one would shine through mountains in blurred
    // copies.
    if (mirrored)
        disk = 0.;
    c += disk * limb * cloud.a * cloud.a * min(f.sunlight.rgb / solid, 60000.);
    Backdrop out;
    out.color = float4(c, 1.);
    float4 now = f.clip * float4(ray, 0.), before = f.previous * float4(ray, 0.);
    out.motion = screenMotion(now, before, f);
    return out;
}
