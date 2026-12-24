#include "Light.h"

constexpr sampler wrap(filter::linear, address::repeat);

// Mist lying on the lake: thick at the water, torn at the top, drifting slower than the wind.
inline float mistAt(float3 p, constant Frame &f, texture3d<float> noise) {
    float2 drift = f.wind.xy * f.eye.w * max(.25, f.wind.z * .35);
    float2 q = p.xz - drift;
    float bank = noise.sample(wrap, float3(q / 1400., .4), level(0)).r;
    float roll = noise.sample(wrap, float3(q / 190., p.y / 120. + f.eye.w * .004), level(0)).r;
    float wisp = noise.sample(wrap, float3(q / 46., p.y / 30. + f.eye.w * .012), level(0)).b;
    float top = mix(1.5, 26., saturate(bank * 1.5 - .2)) * (.35 + 1.1 * roll);
    float body = exp(-max(0., p.y) / max(top * .42, .4));
    return body * saturate((bank * 1.4 + roll * .7 - .55) * 1.6) * mix(.55, 1.25, wisp);
}

// Light added in rgb, share of the picture that gets through in alpha.
fragment float4 layMist(Screen in [[stage_in]], constant Frame &f [[buffer(0)]],
                        constant float2 &mist [[buffer(1)]], device const float4 *sh [[buffer(3)]],
                        depth2d<float> depth [[texture(0)]], texture3d<float> noise [[texture(1)]],
                        texture2d<float> ridges [[texture(2)]]) {
    float3 ray = cameraRay(in.uv, f);
    float stretch = length(ray), reach = .05 / max(depth.sample(smooth_, in.uv), 1e-6) * stretch;
    float3 d = ray / stretch;
    float2 span = float2(0., min(reach, 5000.));
    const float roof = 60.;
    if (d.y > 0.)
        span.y = min(span.y, max(0., roof - f.eye.y) / max(d.y, 1e-4));
    else if (f.eye.y > roof)
        span.x = (roof - f.eye.y) / min(d.y, -1e-4);
    float light = 0., pass = 1., sunny = 0.;
    float c = dot(d, f.sun.xyz), start = dither(in.clip.xy, f.jitter.w);
    const int steps = 18;
    float before = span.x;
    for (int i = 0; i < steps && span.y > span.x; ++i) {
        float t = (float(i) + 1.) / float(steps);
        float next = span.x + (span.y - span.x) * t * t * t, step = next - before;
        float3 p = f.eye.xyz + d * (before + step * start);
        before = next;
        float amount = mistAt(p, f, noise) * mist.x * .022;
        float share = pass * (1. - exp(-amount * step));
        light += share;
        sunny += share * farShadow(p, ridges).x;
        pass *= exp(-amount * step);
    }
    const float g = .72, g2 = g * g;
    float phase = .7 * (1. - g2) / (4. * pi * powr(1. + g2 - 2. * g * c, 1.5)) + .3 / (4. * pi);
    float3 color = f.sunlight.rgb * sunny * phase * 1.5 + skylight(float3(0., 1., 0.), sh) / pi * light * .8;
    return float4(color, pass);
}

// Falling drops, drawn as the streaks a 1/120 s shutter leaves, on shells around the eye.
fragment float4 drawRain(Screen in [[stage_in]], constant Frame &f [[buffer(0)]],
                         device const float4 *sh [[buffer(3)]], depth2d<float> depth [[texture(0)]]) {
    float3 ray = cameraRay(in.uv, f), d = normalize(ray);
    float reach = .05 / max(depth.sample(smooth_, in.uv), 1e-6) * length(ray);
    float flat = max(length(d.xz), .12), turn = atan2(d.x, -d.z);
    float seen = 0.;
    for (int k = 0; k < 9; ++k) {
        float r = 1.3 * pow(1.48, float(k)), far = r / flat;
        if (far > reach)
            break;
        // Wind leans the streaks one way across the view.
        float across = dot(f.wind.xy, float2(cos(turn), sin(turn))) * f.wind.z / 7.;
        float high = d.y / flat * r + f.eye.y, wide = turn * r - across * high;
        float speed = 6.4 + float(k % 3) * .5;
        float2 cell = float2(.022 + .010 * float(k), .55);
        float2 q = float2(wide, high + speed * f.eye.w) / cell;
        float column = floor(q.x);
        q.y += hash(float2(column, float(k) * 17.)) * 31.;
        float2 id = float2(column, floor(q.y)), t = fract(q);
        float pick = hash(id + float(k) * 7.3);
        if (pick > .25 + .6 * f.air.w)
            continue;
        float place = .15 + .7 * hash(id * 1.7 + 3.1), width = .00045 + .0005 * hash(id + 9.);
        float pixel = far * f.up.w;
        float off = abs(t.x - place) * cell.x;
        float streak = smoothstep(width + pixel, max(0., width - pixel), off) * min(1., width / pixel);
        float tail = smoothstep(.0, .012, t.y - .3) * smoothstep(.12, .04, t.y - .3);
        // A drop covers each point of its streak for a small part of the exposure. Few are large enough to
        // show.
        float large = hash(id * 2.3 + 5.7);
        seen += streak * tail * (.06 + .24 * large * large * large);
    }
    seen = saturate(seen * smoothstep(0., .25, f.air.w));
    // Drops too far to tell apart hang like a veil.
    float veil = 1. - exp(-min(reach, 6000.) * f.air.w * .00042);
    float3 c = skylight(float3(0., .6, 0.) - d * .5, sh) / pi * 1.25;
    return float4(c * (seen + veil * .82 * (1. - seen)), (1. - seen) * (1. - veil));
}
