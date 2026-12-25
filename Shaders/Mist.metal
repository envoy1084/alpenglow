#include "Boathouse.h"
#include "Bow.h"
#include "Mist.h"

// Mist is soft, so half the pixels each way are enough to look for it. Light added in rgb, share of the picture
// that gets through in alpha.
kernel void castMist(constant Frame &f [[buffer(0)]], device const float4 *sh [[buffer(3)]],
                     depth2d<float> depth [[texture(0)]], texture3d<float> noise [[texture(1)]],
                     texture2d<float> ridges [[texture(2)]], depth2d_array<float> shadow [[texture(3)]],
                     texture2d<float, access::write> out [[texture(4)]],
                     texture2d<float, access::write> away [[texture(5)]],
                     uint2 at [[thread_position_in_grid]]) {
    float2 uv = (float2(at) + .5) / float2(out.get_width(), out.get_height());
    float3 ray = cameraRay(uv, f);
    float stretch = length(ray), reach = min(.05 / max(depth.read(at * 2), 1e-6) * stretch, 60000.);
    away.write(reach, at);
    float3 d = ray / stretch;
    float2 span = float2(0., min(reach, 5000.));
    const float roof = 60.;
    if (d.y > 0.)
        span.y = min(span.y, max(0., roof - f.eye.y) / max(d.y, 1e-4));
    else if (f.eye.y > roof)
        span.x = (roof - f.eye.y) / min(d.y, -1e-4);
    float light = 0., pass = 1., sunny = 0.;
    float start = stagger(float2(at), f.jitter.w);
    const int steps = 18;
    float before = span.x;
    for (int i = 0; i < steps && span.y > span.x; ++i) {
        float t = (float(i) + 1.) / float(steps);
        float next = span.x + (span.y - span.x) * t * t * t, step = next - before;
        float3 p = f.eye.xyz + d * (before + step * start);
        // How thick the mist is on the whole step, from the one place where it was looked at.
        float3 heights = max(f.eye.y + d.y * float3(before + step * start, before, before + step), 0.) / 9.;
        float climb = abs(heights.z - heights.y);
        float even = climb < .01 ? 1.
                                 : (exp(-min(heights.y, heights.z)) - exp(-max(heights.y, heights.z))) / climb *
                                       exp(heights.x);
        float amount = mistAt(p, f, noise, step) * min(even, 4.) * f.sunUp.w * .022;
        before = next;
        float share = pass * (1. - exp(-amount * step));
        light += share;
        // Trees at the bank stand their shadows in the mist, and between them the sun stands too.
        float near = before < 260. ? thinShadow(p - f.eye.xyz, f, shadow) : 1.;
        sunny += share * farShadow(p, ridges).x * near;
        pass *= exp(-amount * step);
    }
    out.write(float4(mistGlow(d, sunny, light, f, sh), pass), at);
}

// Falling drops, drawn as the streaks a 1/120 s shutter leaves, on shells around the eye.
fragment float4 drawRain(Screen in [[stage_in]], constant Room &room [[buffer(14)]],
                         constant Frame &f [[buffer(0)]], device const float4 *sh [[buffer(3)]],
                         depth2d<float> depth [[texture(0)]]) {
    float3 ray = cameraRay(in.uv, f), d = normalize(ray);
    float reach = .05 / max(depth.sample(smooth_, in.uv), 1e-6) * length(ray);
    float flat = max(length(d.xz), .12), turn = atan2(d.x, -d.z);
    float seen = 0.;
    for (int k = 0; k < 9; ++k) {
        float r = 1.3 * pow(1.48, float(k)), far = r / flat;
        if (far > reach)
            break;
        if (room.settings.z < 65.) {
            float3 p = roomPoint(d * far, room);
            if (abs(p.x) < 4.2 && abs(p.y + 3.16) < 5.35 && p.z < 5.04 - abs(p.x) * .51)
                continue;
        }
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
    // Rain that the sun still reaches carries a bow, whole where the curtain is thick and faint where it is
    // thin.
    float curtain = .35 + .9 * valueNoise(float2(turn * 2.6 + f.eye.w * .006, d.y * 1.7 + 5.));
    float3 bow =
        f.sunlight.rgb * rainbow(d, f) * (1. - exp(-min(reach, 3000.) * f.air.w * .0011)) * .036 * curtain;
    return float4(c * (seen + veil * .82 * (1. - seen)) + bow, (1. - seen) * (1. - veil));
}
