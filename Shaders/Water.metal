#include "Wash.h"
#include "Water.h"

struct WaterPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float2 rest; // where this water sits when the lake is flat
};

vertex WaterPoint raiseWater(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                             constant float4 *grid [[buffer(1)]], texture2d<float> swell [[texture(0)]],
                             texture2d<float> wake [[texture(1)]]) {
    float4 g = grid[id];
    float step = g.z;
    float2 at = floor(f.eye.xz / (2. * step)) * 2. * step + g.xy;
    float2 away = abs(g.xy);
    float fold = smoothstep(.72 * g.w, .94 * g.w, max(away.x, away.y));
    at = mix(at, floor(at / (2. * step) + .5) * 2. * step, fold);
    float range = distance(at, f.eye.xz);
    float detail = saturate(1.4 - step / 1.2);
    float3 move = swell.sample(tiled, at / swellSpan, level(max(0., log2(step / .25)))).xyz * detail;
    if (f.air.z > 0.)
        move = 0.;
    move.y += wakeAt(at, f, wake).x * saturate(1.5 - step * 2.);
    move.y += washAt(at, f).height * (1. - smoothstep(200., 420., range));
    WaterPoint out;
    out.rest = at;
    out.offset = float3(at.x, -range * range / 1.272e7, at.y) + move - f.eye.xyz;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(out.offset, 1.);
    return out;
}

inline float3 mirrored(float3 offset, float3 ray, float reach, constant Frame &f, texture2d<float> mirror,
                       texture2d<float> sky) {
    // Follow the reflected ray to about where it lands, then look that point up in the mirrored picture.
    float3 hit = offset + ray * reach;
    hit.y = -(hit.y + f.eye.y) - f.eye.y;
    float4 p = f.clip * float4(hit, 1.);
    float2 uv = (p.xy / max(p.w, .001) - f.jitter.xy) * float2(.5, -.5) + .5;
    uv.y = clamp(uv.y, .002, .998);
    uv.x = uv.x < 0. ? -uv.x : uv.x > 1. ? 2. - uv.x : uv.x;
    return mirror.sample(smooth_, uv, level(0)).rgb;
}

fragment Shaded paintWater(WaterPoint in [[stage_in]], constant Frame &f [[buffer(0)]],
                           device const float4 *sh [[buffer(3)]], texture2d<float> swell [[texture(0)]],
                           texture2d<float> wake [[texture(1)]], texture2d<float> ripple [[texture(2)]],
                           texture2d<float> square [[texture(3)]], texture2d<float> mirror [[texture(4)]],
                           texture2d<float> behind [[texture(5)]], depth2d<float> bed [[texture(6)]],
                           texture2d<float> sky [[texture(7)]], texture3d<float> air [[texture(8)]],
                           texture2d<float> ridges [[texture(9)]],
                           depth2d_array<float> shadow [[texture(10)]]) {
    // The lake stays out of the cockpit.
    float3 aboard = (f.boat * float4(in.offset, 1.)).xyz;
    if (abs(aboard.y) < .4 && length(float2(aboard.x / .235, (aboard.z + .06) / .98)) < 1.)
        discard_fragment();
    float2 at = in.rest;
    float range = length(in.offset);
    float3 toEye = -in.offset / range;
    float3 world = in.offset + f.eye.xyz;
    float gust = mix(.12, 1.25, gustiness(at, f));

    // Slopes of the swell, the ripples and the wake. What is too small to see becomes roughness.
    float4 s0 = swell.sample(tiled, at / swellSpan);
    float2 slope = s0.xy;
    float2 spread = max(0., s0.zw - s0.xy * s0.xy);
    float2 turned = float2x2(.8, .6, -.6, .8) * at;
    float4 r0 = ripple.sample(tiled, turned / rippleSpan.x), r1 = ripple.sample(tiled, turned / rippleSpan.y);
    float4 q0 = square.sample(tiled, turned / rippleSpan.x), q1 = square.sample(tiled, turned / rippleSpan.y);
    float2 fine = r0.xy + r1.zw, extra = max(0., q0.xy - r0.xy * r0.xy) + max(0., q1.zw - r1.zw * r1.zw);
    slope += float2x2(.8, -.6, .6, .8) * fine * gust;
    spread += extra * gust * gust;
    float4 w = wakeAt(at, f, wake);
    Wash wash = washAt(at, f);
    slope += w.yz + wash.slope;
    float variance = clamp(spread.x + spread.y, 2e-5, .25);
    float3 n = normalize(float3(-slope.x, 1., -slope.y));
    // A wave facing away from the eye cannot be seen, so tilt it back to edge on.
    float facing = dot(n, toEye);
    if (facing < .02)
        n = normalize(n + toEye * (.02 - facing));
    float nv = max(.02, dot(n, toEye));

    float rough = sqrt(variance);
    float fresnel = .02 + .98 * pow(1. - nv, 5. * exp(-2.69 * rough)) / (1. + 22.7 * pow(rough, 1.5));

    // Reflections, spread over the waves that are too small to draw.
    float turn = dither(in.clip.xy, f.jitter.w);
    float reach = clamp(range * 1.2, 6., 900.);
    float3 image = 0.;
    const int taps = 4;
    for (int i = 0; i < taps; ++i) {
        float u = fract(turn + float(i) * .618034), a = 2. * pi * fract(turn * 7.13 + float(i) * .7548777);
        float2 lean = sqrt(-log(max(1e-3, 1. - u * .97))) * rough * float2(cos(a), sin(a));
        float3 m = normalize(n + float3(-lean.x, 0., -lean.y));
        float3 ray = reflect(-toEye, m);
        ray.y = abs(ray.y) + .003;
        ray = normalize(ray);
        image += mirrored(in.offset, ray, reach, f, mirror, sky);
    }
    image /= float(taps);

    // Sun glitter from the slopes inside this pixel.
    float2 far = farShadow(world, ridges);
    float lit = far.x * nearShadow(in.offset, float3(0., 1., 0.), in.clip.xy, f, shadow);
    float3 h = normalize(f.sun.xyz + toEye);
    float2 want = -h.xz / max(h.y, .05) - slope;
    float2 var = max(spread, float2(1.2e-4)) + 2.2e-5;
    float chance = exp(-.5 * dot(want * want, 1. / var)) / (2. * pi * sqrt(var.x * var.y));
    float vh = saturate(dot(toEye, h));
    float3 glitter =
        f.sunlight.rgb * lit * chance * (.02 + .98 * pow(1. - vh, 5.)) / (4. * nv * pow(max(h.y, .05), 4.));

    // Down into the lake.
    float2 uv = in.clip.xy * f.size.zw;
    float3 forward = normalize(f.forward.xyz);
    float surfaceDepth = dot(in.offset, forward);
    float straight = .05 / max(bed.sample(smooth_, uv), 1e-7) - surfaceDepth;
    float2 shift = slope * float2(1., .5) * saturate(straight * .35) * .11 / (1. + range * .06);
    float2 bent = clamp(uv + shift, .001, .999);
    float path = .05 / max(bed.sample(smooth_, bent), 1e-7) - surfaceDepth;
    if (path < 0.) {
        bent = uv;
        path = max(0., straight);
    }
    path *= range / max(.01, surfaceDepth);
    float down = sqrt(1. - (1. - nv * nv) / 1.777);
    float depth = path * abs(toEye.y);
    float under = depth / max(down, .5);
    float3 pass = exp(-waterLoss * min(under, 60.));
    float3 day = f.sunlight.rgb * saturate(f.sun.y) * (.35 + .65 * lit) * far.x +
                 skylight(float3(0., 1., 0.), sh) * far.y;
    // Crests glow a little where light crosses them.
    float crest = saturate(.5 + world.y * 3.);
    float3 body = waterGlow / pi * day * (1. - pass * exp(-waterLoss * depth * .8)) * (.9 + .25 * crest);
    float3 floor_ = behind.sample(smooth_, bent, level(0)).rgb * pass;
    float3 below = body + floor_;

    float3 c = mix(below, image, fresnel) + min(glitter, 4000.);
    float foam = saturate(w.w + wash.foam);
    if (foam > .01) {
        float bubbles =
            smoothstep(1. - foam, 1.25 - foam * .6, brokenNoise(at * 26.) * .6 + valueNoise(at * 90.) * .4);
        c = mix(c, day * .75 / pi, bubbles * .85);
    }
    // The film of water thins to nothing where it meets stones and the hull.
    float edge = saturate(path * 14.);
    c = mix(behind.sample(smooth_, uv, level(0)).rgb, c, edge);
    Shaded out;
    out.color = float4(throughAir(c, in.offset, air), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}
