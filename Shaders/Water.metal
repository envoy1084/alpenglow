#include "Water.h"

struct WaterPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float2 rest; // where this water sits when the lake is flat
};

vertex WaterPoint raiseWater(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                             constant float4 *grid [[buffer(1)]], constant Survey &survey [[buffer(2)]],
                             texture2d<float> swell [[texture(0)]], texture2d<float> wake [[texture(1)]],
                             texture2d<float> basin [[texture(2)]], texture2d<float> shore [[texture(3)]]) {
    float4 g = grid[id];
    float step = g.z;
    float2 at = floor(f.eye.xz / (2. * step)) * 2. * step + g.xy;
    float2 away = abs(g.xy);
    float fold = smoothstep(.72 * g.w, .94 * g.w, max(away.x, away.y));
    at = mix(at, floor(at / (2. * step) + .5) * 2. * step, fold);
    float range = distance(at, f.eye.xz);
    step *= 1. + fold;
    float detail = saturate(1.4 - step / 1.2);
    float3 move = swell.sample(tiled, at / swellSpan, level(max(0., log2(step / .25)))).xyz * detail;
    move.y += wakeAt(at, f, wake).x * saturate(1.5 - step * 2.);
    if (range < 160.) {
        Shoal s = shoaling(at, groundHeight(at, step, survey, basin, shore), f);
        move = move * s.gain + float3(0., s.runUp, 0.);
    }
    WaterPoint out;
    out.rest = at;
    out.offset = float3(at.x, -range * range / 1.272e7, at.y) + move - f.eye.xyz;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(out.offset, 1.);
    return out;
}

inline float2 screenPlace(float4 clip, constant Frame &f) {
    return (clip.xy / max(clip.w, .001) - f.jitter.xy) * float2(.5, -.5) + .5;
}

// Follow a reflected ray through the mirrored picture until it meets what is drawn there.
inline float mirrorReach(float3 offset, float3 ray, constant Frame &f, depth2d<float> depths) {
    float4 from = f.clip * float4(offset.x, -(offset.y + f.eye.y) - f.eye.y, offset.z, 1.),
           way = f.clip * float4(ray.x, -ray.y, ray.z, 0.);
    float last = 0., reach = .06;
    for (int i = 0; i < 16; ++i, last = reach, reach *= 1.75) {
        float4 p = from + way * reach;
        float2 uv = screenPlace(p, f);
        if (p.w < .05 || any(uv < 0.) || any(uv > 1.))
            break;
        float past = p.w - .05 / max(depths.sample(smooth_, uv), 1e-6);
        // Something thin, like a paddle, only counts while the ray is close behind it.
        if (past > 0. && past < (reach - last) * abs(way.w) + .4) {
            for (int k = 0; k < 4; ++k) {
                float half_ = .5 * (last + reach);
                float4 q = from + way * half_;
                bool behind = q.w * depths.sample(smooth_, screenPlace(q, f)) > .05;
                last = behind ? last : half_;
                reach = behind ? half_ : reach;
            }
            return reach;
        }
    }
    return max(reach, 400.);
}

inline float3 mirrored(float3 offset, float3 ray, float reach, constant Frame &f, texture2d<float> mirror,
                       texture2d<float> sky) {
    float3 hit = offset + ray * reach;
    hit.y = -(hit.y + f.eye.y) - f.eye.y;
    float2 uv = screenPlace(f.clip * float4(hit, 1.), f);
    // The picture ends at the edge of the screen. The sky goes on all round.
    float2 rim = max(-uv, uv - 1.);
    float3 c = mirror.sample(smooth_, clamp(uv, .001, .999), level(0)).rgb;
    float outside = smoothstep(0., .12, rim.y);
    return outside > 0. ? mix(c, sky.sample(around, skySpot(ray), level(1.)).rgb, outside) : c;
}

inline float2 roughenSlope(float2 pixel, float frame, int i, float rough) {
    float turn = dither(pixel, frame);
    float u = fract(turn + float(i) * .618034), a = 2. * pi * fract(turn * 7.13 + float(i) * .7548777);
    return sqrt(-log(max(1e-3, 1. - u * .96))) * rough * float2(cos(a), sin(a));
}

// Where the ray bent at the surface lands on what lies below, as a place on the screen and metres of water.
inline float3 refracted(float3 offset, float3 toEye, float3 n, float2 uv, constant Frame &f,
                        depth2d<float> bed) {
    float3 forward = normalize(f.forward.xyz);
    float near = dot(offset, forward), straight = .05 / max(bed.sample(smooth_, uv), 1e-6) - near;
    float3 ray = refract(-toEye, n, 1. / 1.333);
    float drop = max(0., straight) * toEye.y / max(dot(-toEye, forward), .05), path = drop / max(-ray.y, .3);
    float3 best = float3(uv, path);
    for (int i = 0; i < 2; ++i) {
        float3 p = offset + ray * min(path, 25.);
        float2 at = screenPlace(f.clip * float4(p, 1.), f);
        if (any(at < 0.) || any(at > 1.))
            break;
        float z = .05 / max(bed.sample(smooth_, at), 1e-6);
        float3 seen = cameraRay(at, f);
        float under = offset.y - seen.y * (z / dot(seen, forward));
        if (under < .0 || z < near)
            break;
        path = under / max(-ray.y, .3);
        best = float3(at, path);
    }
    return best;
}

inline float3 foamed(float3 c, float foam, float2 at, float seen, float3 day) {
    if (foam < .01)
        return c;
    // Bubbles too small to see leave their average.
    float cells = mix(.47, brokenNoise(at * 31.), smoothstep(.05, .012, seen)) * .55 +
                  mix(.5, valueNoise(at * 118.), smoothstep(.012, .003, seen)) * .45;
    float cover = smoothstep(1. - foam, 1.3 - foam * .55, cells + .12);
    // Thin foam is a film of bubbles you can look through. Thick foam is white.
    return mix(c, day * mix(.42, .8, foam) / pi, cover * mix(.55, .96, foam));
}

// The lake from below: the world above squeezed into Snell's window, and the deep mirrored around it.
inline float3 fromBelow(float3 offset, float3 toEye, float3 n, float3 day, constant Frame &f,
                        texture2d<float> behind, texture2d<float> sky) {
    float3 up = refract(-toEye, -n, 1.333);
    float3 deep = waterGlow / pi * day * 1.5;
    if (dot(up, up) < .5)
        return deep;
    float ci = saturate(dot(toEye, -n)), ct = saturate(dot(up, n));
    float rs = (1.333 * ci - ct) / (1.333 * ci + ct), rp = (1.333 * ct - ci) / (1.333 * ct + ci);
    float back = saturate(.5 * (rs * rs + rp * rp));
    float3 c = sky.sample(around, skySpot(up), level(.5)).rgb;
    float4 p = f.clip * float4(offset + up * 60., 1.);
    float2 uv = screenPlace(p, f);
    if (p.w > .1 && all(uv > .002) && all(uv < .998))
        c = behind.sample(smooth_, uv, level(0)).rgb;
    float h = saturate(dot(up, f.sun.xyz));
    c += f.sunlight.rgb * 60. * smoothstep(.9992, .99995, h);
    return mix(c, deep, back);
}

fragment Shaded paintWater(WaterPoint in [[stage_in]], bool under [[front_facing]],
                           constant Frame &f [[buffer(0)]], constant Survey &survey [[buffer(2)]],
                           device const float4 *sh [[buffer(3)]], texture2d<float> swell [[texture(0)]],
                           texture2d<float> wake [[texture(1)]], texture2d<float> ripple [[texture(2)]],
                           texture2d<float> square [[texture(3)]], texture2d<float> mirror [[texture(4)]],
                           texture2d<float> behind [[texture(5)]], depth2d<float> bed [[texture(6)]],
                           texture2d<float> sky [[texture(7)]], texture3d<float> air [[texture(8)]],
                           texture2d<float> ridges [[texture(9)]], depth2d_array<float> shadow [[texture(10)]],
                           texture2d<float> trail [[texture(11)]], texture2d<float> basin [[texture(12)]],
                           texture2d<float> shore [[texture(13)]], texture2d<float> shape [[texture(14)]],
                           depth2d<float> mirrorDepth [[texture(15)]]) {
    // The lake stays out of the hull.
    float3 aboard = (f.boat * float4(in.offset, 1.)).xyz;
    float end = aboard.z / 2.02;
    if (abs(aboard.y) < .4 && abs(aboard.x) < .27 * powr(saturate(1. - end * end), .62))
        discard_fragment();
    float2 uv = in.clip.xy * f.size.zw;
    // A lens half under water sees each side of the surface only from its own side.
    bool wet = lensDepth(uv, f, shape, wake) > 0.;
    if (wet != under && (f.eye.y < 1.6))
        discard_fragment();
    float2 at = in.rest;
    float range = length(in.offset);
    float3 toEye = -in.offset / range;
    float3 world = in.offset + f.eye.xyz;

    // Slopes of the swell, the ripples and the wake. What is too small to see becomes roughness.
    float4 w = wakeAt(at, f, wake), drift = wakeAt(at, f, trail);
    Facets s = waterFacets(at, dfdx(at), dfdy(at), range, drift.y, f, swell, ripple, square);
    float foam = saturate(drift.x);
    float2 slope = s.slope + w.yz;
    if (range < 160.) {
        float ground = groundHeight(at, range * f.up.w, survey, basin, shore);
        Shoal wash = shoaling(at, ground, f);
        float lip = smoothstep(.055, .0, abs(world.y - ground - .012));
        foam = saturate(foam + wash.front * lip * .75 * smoothstep(.02, .2, wash.height));
        slope *= mix(1., wash.gain, .7);
    }
    float4 shapeHere = shape.sample(tiled, at / swellSpan);
    float ragged = brokenNoise(at * 1.3 + 3.) * .6 + brokenNoise(at * float2(6., 5.)) * .4;
    foam = saturate(foam + shapeHere.w * smoothstep(.36, .62, ragged));
    float variance = clamp(s.spread.x + s.spread.y, 2e-5, .25);
    float3 n = normalize(float3(-slope.x, 1., -slope.y));

    float2 far = farShadow(world, ridges);
    float lit = far.x * nearShadow(in.offset, float3(0., 1., 0.), in.clip.xy, f, shadow);
    float3 overcast = skylight(float3(0., 1., 0.), sh) * far.y;
    float3 day = f.sunlight.rgb * saturate(f.sun.y) * (.35 + .65 * lit) * far.x + overcast;
    Shaded out;
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    if (under) {
        out.color = float4(
            foamed(fromBelow(in.offset, toEye, n, day, f, behind, sky), foam, at, range * f.up.w, day * .5),
            1.);
        return out;
    }

    // A wave facing away from the eye cannot be seen, so tilt it back to edge on.
    float facing = dot(n, toEye);
    if (facing < .02)
        n = normalize(n + toEye * (.02 - facing));
    float nv = max(.02, dot(n, toEye));
    float rough = sqrt(variance);
    float fresnel = .02 + .98 * pow(1. - nv, 5. * exp(-2.69 * rough)) / (1. + 22.7 * pow(rough, 1.5));

    // Reflections, spread over the waves that are too small to draw.
    float3 middle = reflect(-toEye, n);
    middle.y = abs(middle.y) + .003;
    float reach = mirrorReach(in.offset, normalize(middle), f, mirrorDepth);
    float3 image = 0.;
    const int taps = 4;
    for (int i = 0; i < taps; ++i) {
        float2 lean = roughenSlope(in.clip.xy, f.jitter.w, i, rough);
        float3 ray = reflect(-toEye, normalize(n + float3(-lean.x, 0., -lean.y)));
        ray.y = abs(ray.y) + .003;
        image += mirrored(in.offset, normalize(ray), reach, f, mirror, sky);
    }
    image /= float(taps);

    // Sun glitter from the slopes inside this pixel.
    float3 h = normalize(f.sun.xyz + toEye);
    float2 want = -h.xz / max(h.y, .05) - slope;
    float2 var = max(s.spread, float2(1.2e-4)) + 2.2e-5;
    float chance = exp(-.5 * dot(want * want, 1. / var)) / (2. * pi * sqrt(var.x * var.y));
    float vh = saturate(dot(toEye, h));
    float3 glitter =
        f.sunlight.rgb * lit * chance * (.02 + .98 * pow(1. - vh, 5.)) / (4. * nv * pow(max(h.y, .05), 4.));

    // Down into the lake.
    float3 land = refracted(in.offset, toEye, n, uv, f, bed);
    float path = land.z;
    float depth = path * max(.3, -refract(-toEye, n, 1. / 1.333).y);
    float3 pass = exp(-waterLoss * min(path, 60.));
    // Light enters the side of a wave that faces the sun and leaves from the side that faces the eye.
    float through = saturate(.5 + world.y * 2.5) * pow(saturate(dot(-toEye.xz, f.sun.xz) * .5 + .5), 2.);
    float sideways = saturate(dot(n.xz, toEye.xz) * 2.2 + .15);
    float3 body = waterGlow / pi * day * (1. - pass * exp(-waterLoss * depth * .8));
    body *= .86 + .3 * sideways + .55 * through * sideways;
    // Air the hull and the blades beat into the water makes it milky before it turns white.
    body += day / pi * float3(.05, .10, .10) * smoothstep(0., .5, drift.x) * .8;
    float3 below = body + behind.sample(smooth_, land.xy, level(0)).rgb * pass;

    float3 c = mix(below, image, fresnel) + min(glitter, 4000.);
    c = foamed(c, foam, at, range * f.up.w, day);
    // The film of water thins to nothing where it meets stones and the hull.
    float straight = .05 / max(bed.sample(smooth_, uv), 1e-7) - dot(in.offset, normalize(f.forward.xyz));
    c = mix(behind.sample(smooth_, uv, level(0)).rgb, c, saturate(straight * 40.));
    out.color = float4(throughAir(c, in.offset, air), 1.);
    return out;
}
