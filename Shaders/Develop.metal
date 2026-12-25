#include "Film.h"
#include "Finish.h"
#include "Grade.h"
#include "LensDrops.h"
#include "Light.h"
#include "Shutter.h"

// What a camera's white balance does to each colour. Under cloud and in haze the light by day is blue, and a
// camera takes out most of that, or skin looks ill. The gold of evening and the blue after sunset stay.
inline float3 whiteBalance(float3 fallen, constant Frame &f) {
    float3 cast = fallen / max(luminance(fallen), 1e-6);
    float share = .30 * smoothstep(.0, .12, f.sun.y) * smoothstep(1., 1.12, cast.b / max(cast.r, 1e-3));
    float3 gain = pow(max(cast, .05), -share);
    return gain / max(luminance(gain * cast), 1e-3);
}

// Each group of 32 supplies one partial sum. Keep the final reduction and the slow exposure feedback in float.
inline float2 meterSum(half light, half weight, uint lane, uint group, threadgroup float2 *partial) {
    float2 pair = simd_sum(float2(light * weight, weight));
    if (lane == 0)
        partial[group] = pair;
    threadgroup_barrier(mem_flags::mem_threadgroup);
    return simd_sum(partial[lane]);
}

// The brightest and darkest parts of the picture carry less weight. The light that falls on the lake
// keeps the meter honest, so a dark wood does not bleach the water before it.
kernel void meterLight(constant Frame &f [[buffer(0)]], device float4 &reading [[buffer(1)]],
                       device const float4 *sh [[buffer(2)]], texture2d<half> scene [[texture(0)]],
                       texture2d<float> ridges [[texture(1)]], uint2 at [[thread_position_in_grid]],
                       uint lane [[thread_index_in_simdgroup]], uint group [[simdgroup_index_in_threadgroup]]) {
    threadgroup float2 partial[32];
    float2 uv = (float2(at) + .5) / 32.;
    half2 d = half2(uv) - half2(.5h, .55h);
    half l = log2(max(1e-4h, luminance(scene.sample(smooth_, uv, level(0)).rgb)));
    half weight = exp(-dot(d, d) * 3.h);
    float2 first = meterSum(l, weight, lane, group, partial);
    half away = (l - half(first.x / first.y)) / 2.2h;
    threadgroup_barrier(mem_flags::mem_threadgroup);
    float2 second = meterSum(l, weight * exp(-away * away), lane, group, partial);
    if (lane != 0 || group != 0)
        return;
    float3 fallen = f.sunlight.rgb * saturate(f.sun.y) + skylight(float3(0., 1., 0.), sh);
    float grey = log2(max(.18 / pi * luminance(fallen), 1e-6)), apart = second.x / max(second.y, 1e-3) - grey;
    apart = apart < 0. ? 3.6 * (exp(apart / 3.6) - 1.) : 1.2 * (1. - exp(-apart / 1.2));
    float target = log2(.19) - grey - apart + f.right.w;
    bool fresh = f.forward.w == 0. || !isfinite(reading.x);
    reading.x = fresh ? target : mix(reading.x, target, 1. - exp(-f.day.w * 1.6));
    // Behind a mountain, as under heavy cloud, nothing is left of the sun's own colour.
    float shaded = max(1. - farShadow(f.eye.xyz, ridges).x, smoothstep(.8, 1.2, f.air.y));
    float3 white = whiteBalance(fallen - f.sunlight.rgb * saturate(f.sun.y) * shaded, f);
    reading.yzw = fresh ? white : mix(reading.yzw, white, 1. - exp(-f.day.w * .5));
}

kernel void spreadGlow(texture2d<half> from [[texture(0)]], texture2d<half, access::write> to [[texture(1)]],
                       constant int &first [[buffer(0)]], device const float4 &reading [[buffer(1)]],
                       uint2 at [[thread_position_in_grid]]) {
    float2 texel = 1. / float2(to.get_width(), to.get_height()), uv = (float2(at) + .5) * texel;
    half3 sum = 0.;
    half total = 0.;
    for (int y = -1; y < 2; ++y)
        for (int x = -1; x < 2; ++x) {
            half3 c = from.sample(smooth_, uv + float2(x, y) * texel * .75, level(0)).rgb;
            half w = half((2 - abs(x)) * (2 - abs(y)));
            // Weigh down single hot pixels so that glitter does not flash.
            if (first) {
                c = min(c * half(exp2(reading.x)), 60.h);
                w /= 1.h + luminance(c) * .35h;
            }
            sum += c * w;
            total += w;
        }
    to.write(half4(sum / total, 1.), at);
}

// How bright it is around a point. What is several stops brighter lies past an edge and does not count, or
// trees beside a glittering lake would sink into a black halo.
inline float surroundings(float2 uv, float aspect, texture2d<float> close, texture2d<float> wide) {
    float own = log2(max(luminance(close.sample(smooth_, uv, level(0)).rgb), 1e-4));
    float2 total = float2(.001, 0.), sum = own * total;
    // Both averages use one spiral. More turns near the centre keep the edge-aware part local.
    for (int i = 0; i < 16; ++i) {
        float t = (float(i) + .5) / 16., radius = .40 * t * t;
        float2 o = float2(cos(float(i) * 2.4), sin(float(i) * 2.4)) * radius;
        float there =
            log2(max(luminance(wide.sample(smooth_, uv + o * float2(1. / aspect, 1.), level(0)).rgb), 1e-4));
        // A ring covers area proportional to radius times its width, here t cubed.
        float over = max(there - own - 1.2, 0.);
        float2 w = t * t * t * exp(-radius * radius * float2(220., 24.));
        w.x *= exp(-over * over * .7);
        // Even at this scale the open doorway should not set the exposure of the whole room.
        sum += float2(there, clamp(there, own - 3., own + 3.)) * w;
        total += w;
    }
    float2 stops = sum / total;
    return exp2(mix(stops.x, stops.y, .60));
}

// The glow over each place, and how bright it is around it. Both change slowly over the picture, so they are
// worked out on fewer points than the film has.
kernel void gatherGlow(array<texture2d<float>, 5> glow [[texture(0)]],
                       texture2d<float, access::write> out [[texture(5)]],
                       uint2 at [[thread_position_in_grid]]) {
    float2 size = float2(out.get_width(), out.get_height()), uv = (float2(at) + .5) / size;
    half3 haze = 0.h;
    const half weight[5] = {.30, .25, .2, .15, .10};
    for (int i = 0; i < 5; ++i)
        haze += half3(glow[i].sample(smooth_, uv, level(0)).rgb) * weight[i];
    out.write(float4(float3(haze), surroundings(uv, size.x / size.y, glow[0], glow[2])), at);
}

constant int blurSamples [[function_constant(0)]];
constant bool simpleFilm [[function_constant(1)]];
constant bool sharpen [[function_constant(2)]];
constant bool addGrain [[function_constant(3)]];
constant bool glare [[function_constant(4)]];
constant bool neutral [[function_constant(5)]];

// Keep pixel positions in float. A half cannot distinguish adjacent pixels on a large display.
inline half3 rebuiltColour(texture2d<half> t, float2 uv, thread half3 &mean) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 size = float2(t.get_width(), t.get_height());
    if (simpleFilm) {
        mean = 0.h;
        for (int i = 0; i < 4; ++i)
            mean += t.sample(s, uv + float2((i & 1) * 2 - 1, (i & 2) - 1) / size).rgb * .25h;
        return t.sample(s, uv).rgb;
    }
    float2 p = uv * size - .5, i = floor(p), x = p - i;
    float2 a = x * (-.5 + x * (1. - .5 * x)), c = x * (.5 + x * (2. - 1.5 * x)), d = x * x * (-.5 + .5 * x);
    float2 m = 1. - (a + d), q0 = (i - .5) / size, q1 = (i + .5 + c / m) / size, q2 = (i + 2.5) / size;
    half3 top = t.sample(s, float2(q1.x, q0.y)).rgb, left = t.sample(s, float2(q0.x, q1.y)).rgb,
          centre = t.sample(s, q1).rgb, right = t.sample(s, float2(q2.x, q1.y)).rgb,
          bottom = t.sample(s, float2(q1.x, q2.y)).rgb;
    // Reuse the outer bicubic taps. Weight their distances so a sloping surface keeps its brightness.
    half2 across = (half2(x) + 1.h) / 3.h;
    mean = .5h * mix(left, right, across.x) + .5h * mix(top, bottom, across.y);
    // Work in differences. The central coefficient alone can push the sun past the range of a half.
    half3 rim = (top - centre) * half(m.x * a.y) + (left - centre) * half(a.x * m.y) +
                (right - centre) * half(d.x * m.y) + (bottom - centre) * half(m.x * d.y);
    float w = 1. - (a.x + d.x) * (a.y + d.y);
    // Beside the glitter of the sun the curve would dip to black. It may go a little below what lies around, no
    // more.
    half3 least = min(min(min(top, bottom), min(left, right)), centre) * .7h;
    return clamp(centre + rim / half(w), least, 65504.h);
}

// An eye opens in a wide shade and closes a little in a wide glare. Stops of light to add, from the
// surroundings.
inline float localStops(float around, float own, float daylight) {
    float stops = log2(max(mix(around, own, .06), 1e-4) / .18);
    // Lamp and moonlight still need the wider adjustment to show the dark wood.
    float dim = .56 * clamp(-stops - 1.3, 0., 4.) - .33 * clamp(stops - 1.2, 0., 4.);
    float day = .22 * clamp(-stops - 1.6, 0., 3.) - .25 * clamp(stops - 1.2, 0., 4.);
    return mix(dim, day, daylight);
}

// How much of the open sun the picture shows, 0 to 1.
inline float sunShown(float gain, constant Frame &f, texture2d<float> scene) {
    float4 at = f.clip * float4(f.sun.xyz * 1000., 1.);
    float2 spot = at.xy / at.w * float2(.5, -.5) + .5;
    if (at.w <= 0. || f.sun.y < -.02 || any(abs(spot - .5) > .56))
        return 0.;
    float seen = 0.;
    const float across = .0032 / (f.up.w * f.size.y);
    for (int i = 0; i < 6; ++i) {
        float2 o = float2(cos(float(i) * 1.047), sin(float(i) * 1.047)) * across;
        float3 c = scene.sample(smooth_, spot + o * float2(f.size.y / f.size.x, 1.), level(0)).rgb;
        seen += smoothstep(40., 900., luminance(c) * gain) / 6.;
    }
    return seen;
}

// Its light that glass and eye scatter over the rest of the picture. It falls with the square of the angle,
// after the CIE glare equation (Vos, 2002). The pyramid above holds single hot pixels back and misses it.
inline float3 sunVeil(float2 uv, float gain, float seen, constant Frame &f) {
    if (seen <= 0.)
        return 0.;
    float apart = acos(min(1., dot(normalize(cameraRay(uv, f)), f.sun.xyz))) * 180. / pi;
    return f.sunlight.rgb * gain * seen * 1.1 / (apart * apart + .22);
}

struct Negative {
    float4 clip [[position]];
    float2 uv;
    float gain [[flat]];
    float3 white [[flat]]; // the camera's balance
    float sun [[flat]];    // share of it in the picture
};

vertex Negative expose(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                       device const float4 &reading [[buffer(1)]], constant Grade &grade [[buffer(2)]],
                       texture2d<float> scene [[texture(0)]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    float gain = exp2(reading.x + grade.exposure);
    return {float4(p * 2. - 1., 0., 1.), float2(p.x, 1. - p.y), gain, reading.yzw, sunShown(gain, f, scene)};
}

fragment float4 develop(Negative in [[stage_in]], constant Frame &f [[buffer(0)]],
                        constant Grade &grade [[buffer(2)]], constant Finish &finish [[buffer(3)]],
                        texture2d<half> scene [[texture(0)]], texture2d<half> motion [[texture(1)]],
                        texture2d<half> glow [[texture(2)]], depth2d<float> depth [[texture(3)]],
                        texture2d<half> restless [[texture(4)]],
                        texture2d<half, access::read> nearby [[texture(5)]]) {
    float wet = f.sun.w * finish.drops;
    float2 bend = wet > .01 ? lensDrops(in.uv, f.size.x / f.size.y, f.eye.w, wet) : 0.;
    in.uv += bend;
    half3 mean, colour = rebuiltColour(scene, in.uv, mean);
    // A newly exposed edge has no history on the far side. Give it coverage across one rebuilt pixel.
    float2 drawn = in.uv + f.jitter.xy * float2(.5, -.5);
    float2 reach = f.size.zw * .9;
    float4 z = float4(depth.sample(smooth_, drawn - reach), depth.sample(smooth_, drawn + reach),
                      depth.sample(smooth_, drawn + reach * float2(1., -1.)),
                      depth.sample(smooth_, drawn + reach * float2(-1., 1.)));
    float front = max(max(z.x, z.y), max(z.z, z.w)), back = min(min(z.x, z.y), min(z.z, z.w));
    float edge = smoothstep(.04, .20, (front - back) / max(front, 1e-6));
    if (sharpen) {
        half water = restless.sample(smooth_, drawn, level(0)).r;
        half strength = half(finish.sharpening * (1. - edge)) * saturate(1.h - water * 3.h);
        colour = min(colour + clamp((colour - mean) * strength, -.3h * colour, .45h * colour), 65504.h);
    }
    colour = mix(colour, mean, half(.65 * edge * smoothstep(.003, .012, front)));
    // Water on the glass is far out of focus.
    if (wet > .01)
        colour = mix(colour, glow.sample(smooth_, in.uv, level(0)).rgb / half(in.gain),
                     half(smoothstep(.0, .012, length(bend))));
    if (blurSamples > 0 && f.jitter.z > 0.)
        colour = streak(colour, in.uv, in.clip.xy, f, blurSamples, scene, motion, depth, nearby);
    float3 c = float3(colour) * in.gain;
    half4 around = glow.sample(smooth_, in.uv, level(0));
    if (glare)
        c = mix(c, float3(around.rgb), .045 * finish.glare) + sunVeil(in.uv, in.gain, in.sun, f) * finish.glare;
    c *= in.white;
    c *= exp2(localStops(around.a, luminance(c), f.high.w * (1. - f.night.x)) * (1. - .7 * f.night.x));
    float2 q = (in.uv - .5) * float2(f.size.x / f.size.y, 1.);
    c *= max(0., 1. - .16 * finish.vignette * dot(q, q));
    // Eyes lose colour by moonlight and lean towards blue. A lamp is bright enough to keep its own.
    c = mix(c, luminance(c) * float3(.66, .90, 1.42),
            f.night.x * .55 * (1. - smoothstep(.25, 1.2, luminance(c))));
    float bright = luminance(c);
    c = saturate(filmColor(c));
    if (neutral) {
        c *= grade.light;
    } else {
        half grain = 0.h;
        if (addGrain) {
            float2 g = in.clip.xy * .62 + fmod(f.jitter.w, 61.) * 17.3;
            grain = half((valueNoise(g) + valueNoise(g * 1.9) - 1.) * .11);
        }
        half3 print = tone(half3(c), grade, grain);
        print += grain * half(finish.grain) * grainWeight(luminance(print));
        c = finished(saturate(print), finish);
    }
    // Film presses all that is brighter than paper into white. A display that can go further gets it back.
    if (finish.peak > 1.)
        return float4(toLinear(c) * mix(1., finish.peak, smoothstep(1.2, 14., bright) * grade.light), 1.);
    c += (hash(in.clip.xy + fmod(f.jitter.w, 97.)) - .5) / 255.;
    return float4(c, 1.);
}

// Waves change faster than any motion vector can follow, so the rebuild should trust the new frame there.
kernel void markWater(depth2d<float> before [[texture(0)]], depth2d<float> after [[texture(1)]],
                      texture2d<float, access::write> mask [[texture(2)]],
                      uint2 at [[thread_position_in_grid]]) {
    float z = after.read(at);
    mask.write(before.read(at) == z ? 0. : mix(.08, .38, smoothstep(45., 6., .05 / z)), at);
}
