#include "Sky.h"

kernel void bakeTransmittance(constant Frame &f [[buffer(0)]],
                              texture2d<float, access::write> out [[texture(0)]],
                              uint2 at [[thread_position_in_grid]]) {
    float2 uv = (float2(at) + .5) / float2(out.get_width(), out.get_height());
    float altitude = uv.y * uv.y * (airTop - earth), rise = uv.x * 2. - 1.;
    float3 p = float3(0., earth + altitude, 0.), d = float3(sqrt(1. - rise * rise), rise, 0.);
    float reach = sphere(p, d, airTop), step = reach / 40.;
    float3 depth = 0.;
    for (int i = 0; i < 40; ++i)
        depth += medium(length(p + d * (float(i) + .5) * step) - earth, f.air.x).loss * step;
    float ground = smoothstep(-.012, .002, rise + sqrt(max(0., 1. - pow(earth / length(p), 2.))));
    out.write(float4(exp(-depth) * ground, 1.), at);
}

struct Scatter {
    float3 light;
    float3 through;
};

inline Scatter gather(float3 origin, float3 d, float reach, int steps, constant Frame &f,
                      texture2d<float> clear, texture2d<float> many) {
    Scatter s = {0., 1.};
    float c = dot(d, f.sun.xyz), done = 0.;
    for (int i = 0; i < steps; ++i) {
        float t = float(i + 1) / float(steps);
        float next = reach * t * t, step = next - done;
        float3 p = origin + d * (done + step * .5);
        done = next;
        float height = length(p), altitude = max(0., height - earth);
        Medium m = medium(altitude, f.air.x);
        float2 spot = transmittanceSpot(altitude, dot(p / height, f.sun.xyz));
        float3 direct = clear.sample(smooth_, spot).rgb;
        float3 wide = many.sample(smooth_, spot).rgb;
        float3 source =
            direct * (m.rayleigh * phaseRayleigh(c) + m.mie * phaseMie(c)) + wide * (m.rayleigh + m.mie);
        float3 pass = exp(-m.loss * step);
        s.light += s.through * (source - source * pass) / max(m.loss, 1e-7);
        s.through *= pass;
    }
    s.light *= f.sunlight.w;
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
            Medium m = medium(max(0., h - earth), f.air.x);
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

kernel void bakeSky(constant Frame &f [[buffer(0)]], texture2d<float> clear [[texture(0)]],
                    texture2d<float> many [[texture(1)]], texture2d<float> older [[texture(2)]],
                    texture2d<float> newer [[texture(3)]], texture2d<float, access::write> out [[texture(4)]],
                    texture2d<float, access::write> blue [[texture(5)]], uint2 at [[thread_position_in_grid]]) {
    float2 uv = (float2(at) + .5) / float2(out.get_width(), out.get_height());
    float3 d = skyDirection(uv), p = float3(0., earth + lakeHeight + .002, 0.);
    float ground = sphere(p, d, earth + lakeHeight - .01);
    bool hits = d.y < 0. && ground > 0.;
    Scatter s = gather(p, d, hits ? ground : sphere(p, d, airTop), 40, f, clear, many);
    float4 cloud = cloudAt(d, older, newer, f);
    if (hits)
        s.light += s.through * float3(.05, .09, .06) / pi * f.sunlight.rgb * saturate(f.sun.y);
    blue.write(float4(s.light, 1.), at);
    out.write(float4(s.light * cloud.a + cloud.rgb, luminance(s.through)), at);
}

kernel void bakeAir(constant Frame &f [[buffer(0)]], texture2d<float> clear [[texture(0)]],
                    texture2d<float> many [[texture(1)]], texture3d<float, access::write> out [[texture(2)]],
                    uint3 at [[thread_position_in_grid]]) {
    float3 uv = (float3(at) + .5) / float3(out.get_width(), out.get_height(), out.get_depth());
    float w = float(at.z) / float(out.get_depth() - 1);
    float3 p = float3(0., earth + lakeHeight + .002, 0.);
    Scatter s = gather(p, skyDirection(uv.xy), w * w * airReach, 4 + int(at.z) / 2, f, clear, many);
    // Under a closed sky the air between here and there is lit by cloud, not by the sun.
    float closed = smoothstep(.62, .98, f.air.y);
    s.light = mix(s.light, float3(luminance(s.light)) * float3(.40, .43, .47), closed);
    out.write(float4(s.light, luminance(s.through)), at);
}

// Second order harmonics of the whole sky, for soft light from every side.
kernel void gatherSkylight(constant Frame &f [[buffer(0)]], device float4 *sh [[buffer(1)]],
                           texture2d<float> sky [[texture(0)]], uint at [[thread_position_in_grid]]) {
    float3 sum[9] = {};
    const int count = 1024;
    for (int i = 0; i < count; ++i) {
        float y = 1. - 2. * (float(i) + .5) / float(count), a = float(i) * 2.39996, r = sqrt(1. - y * y);
        float3 d = float3(cos(a) * r, y, sin(a) * r);
        float3 c = sky.sample(around, skySpot(d), level(2)).rgb;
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

fragment Backdrop drawSky(Screen in [[stage_in]], constant Frame &f [[buffer(0)]],
                          texture2d<float> blue [[texture(0)]], texture2d<float> older [[texture(1)]],
                          texture2d<float> newer [[texture(2)]]) {
    float3 ray = cameraRay(in.uv, f), d = normalize(ray);
    if (f.air.z > 0.)
        d.y = -d.y;
    float4 cloud = cloudAt(d, older, newer, f);
    float3 c = blue.sample(around, skySpot(d), level(0)).rgb * cloud.a + cloud.rgb;
    float away = length(d - f.sun.xyz), radius = .00465;
    float disk = smoothstep(radius + f.up.w, radius - f.up.w, away);
    float limb = sqrt(saturate(1. - away * away / (radius * radius))) * .6 + .4;
    // The disk keeps the sun's true size, so its radiance is its illuminance over its solid angle.
    float solid = pi * radius * radius;
    c += disk * limb * cloud.a * cloud.a * min(f.sunlight.rgb / solid, 60000.);
    Backdrop out;
    out.color = float4(c, 1.);
    float4 now = f.clip * float4(ray, 0.), before = f.previous * float4(ray, 0.);
    out.motion = screenMotion(now, before, f);
    return out;
}
