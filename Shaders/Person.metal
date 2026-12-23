#include "Light.h"

struct PersonVertex {
    packed_float3 place;
    packed_short2 normal;
    packed_float2 uv;
    packed_uchar4 bones;
    packed_uchar4 weights;
    float seam;         // metres to the nearest sewn edge, negative on the other panel
    packed_uchar4 open; // sky seen, light let through
};

// Mirrors `PersonRenderer.Look` in Swift.
struct Look {
    float4 color;  // w: kind
    float4 trim;   // w: weave strength
    float4 finish; // roughness, weave repeats per metre, fuzz, wet line
};

enum Kind { skinKind, clothKind, hardKind, hairKind, eyeKind };

struct PersonPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
    float3 more; // seam, open, soft
    float above [[clip_distance]][1];
};

struct PersonIn {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
    float3 more;
};

struct ShadowView {
    float4 right, up, sun, centre;
};

inline float3 unfoldNormal(short2 packed) {
    float2 e = max(float2(packed) / 32767., -1.);
    float3 n = float3(e, 1. - abs(e.x) - abs(e.y));
    float t = max(-n.z, 0.);
    n.xy += select(float2(t), float2(-t), n.xy >= 0.);
    return normalize(n);
}

inline float4x4 skinned(const device PersonVertex &v, constant float4x4 *bones) {
    float4 w = float4(uchar4(v.weights)) / 255.;
    uchar4 b = v.bones;
    return bones[b.x] * w.x + bones[b.y] * w.y + bones[b.z] * w.z + bones[b.w] * w.w;
}

vertex PersonPoint placePerson(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                               const device PersonVertex *points [[buffer(1)]],
                               constant float4x4 *now [[buffer(5)]], constant float4x4 *before [[buffer(6)]]) {
    const device PersonVertex &v = points[id];
    float4 p = float4(float3(v.place), 1.);
    float4x4 m = skinned(v, now);
    PersonPoint out;
    out.offset = (m * p).xyz;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4((skinned(v, before) * p).xyz, 1.);
    out.normal = normalize((m * float4(unfoldNormal(short2(v.normal)), 0.)).xyz);
    out.uv = v.uv;
    out.more = float3(v.seam, float2(uchar4(v.open).xy) / 255.);
    out.above[0] = f.air.z > 0. ? out.offset.y + f.eye.y + .01 : 1.;
    return out;
}

vertex float4 castPerson(uint id [[vertex_id]], const device PersonVertex *points [[buffer(1)]],
                         constant ShadowView &view [[buffer(4)]], constant float4x4 *now [[buffer(5)]]) {
    float3 q = (skinned(points[id], now) * float4(float3(points[id].place), 1.)).xyz - view.centre.xyz;
    float3 p = float3(dot(q, view.right.xyz), dot(q, view.up.xyz), dot(q, view.sun.xyz)) / view.centre.w;
    return float4(p.xy, p.z * view.right.w + .5, 1.);
}

// Directions on the surface along which U and V grow.
struct Tangents {
    float3 u, v;
};

inline Tangents tangents(float3 n, float3 p, float2 uv) {
    float3 dx = dfdx(p), dy = dfdy(p), a = cross(dy, n), b = cross(n, dx);
    float2 ux = dfdx(uv), uy = dfdy(uv);
    float3 t = a * ux.x + b * uy.x, s = a * ux.y + b * uy.y;
    float side = sign(dot(cross(dx, dy), n));
    return {normalize(t * side + 1e-9), normalize(s * side + 1e-9)};
}

inline float3 relief(float3 n, Tangents t, float2 slope) {
    return normalize(t.u * slope.x + t.v * slope.y + n);
}

inline float weave3(float3 p) {
    return valueNoise(p.xy + p.z * 1.7) * .5 + valueNoise(p.yz * 1.3 + 9.) * .5;
}

// Iris, pupil and white of an eye. `spot` is the angle off the line of sight in radians.
inline float3 eyeColor(float2 spot, float2 slant, thread float &rough) {
    float r = length(spot);
    // The iris lies behind the cornea, so it slides against the view.
    float2 q = spot - slant * .13 * smoothstep(.50, .30, r);
    float d = length(q), turn = atan2(q.y, q.x);
    float fibre = brokenNoise(float2(turn * 9., d * 5.)) * .6 + valueNoise(float2(turn * 34., d * 9.)) * .4;
    float3 iris = mix(float3(.055, .085, .085), float3(.20, .25, .22), fibre);
    iris = mix(float3(.17, .10, .035), iris, smoothstep(.17, .30, d + fibre * .06));
    iris *= mix(1., .16, smoothstep(.38, .465, d));
    iris *= smoothstep(.155, .185, d);
    float veins = smoothstep(.62, .80, brokenNoise(spot * 9. + 3.)) * smoothstep(.6, 1.2, r);
    float3 white = mix(float3(.60, .545, .50), float3(.52, .27, .22),
                       saturate(veins * .6 + smoothstep(.75, 1.5, r) * .45));
    rough = .06;
    return mix(iris, white, smoothstep(.445, .50, r));
}

fragment Shaded paintPerson(PersonIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                            constant Look &look [[buffer(2)]], device const float4 *sh [[buffer(3)]],
                            texture2d<float> color [[texture(0)]], texture2d<float> map [[texture(1)]],
                            texture2d<float> sky [[texture(2)]], texture3d<float> air [[texture(3)]],
                            texture2d<float> ridges [[texture(4)]],
                            depth2d_array<float> shadow [[texture(5)]]) {
    int kind = int(look.color.w + .5);
    float3 toEye = normalize(-in.offset), smoothNormal = normalize(in.normal);
    if (dot(smoothNormal, toEye) < 0.)
        smoothNormal = normalize(smoothNormal - dot(smoothNormal, toEye) * 1.02 * toEye);
    float3 world = in.offset + f.eye.xyz;
    float seam = in.more.x, pixel = length(in.offset) * f.up.w;
    Tangents t = tangents(smoothNormal, in.offset, in.uv);
    Surface s;
    s.metal = 0.;
    s.coat = 0.;
    s.leaf = 0.;
    s.open = in.more.y;
    s.normal = smoothNormal;
    s.roughness = look.finish.x;
    float fuzz = look.finish.z, dark = .8;

    if (kind == skinKind) {
        float4 m = map.sample(smooth_, in.uv);
        s.albedo = color.sample(smooth_, in.uv).rgb;
        s.normal = relief(smoothNormal, t, (m.xy * 2. - 1.) * float2(1., -1.));
        s.roughness = m.z;
        s.open *= mix(.6, 1., m.w);
    } else if (kind == eyeKind) {
        float2 slant = float2(dot(toEye, t.u), dot(toEye, t.v));
        s.albedo = eyeColor(in.uv, slant, s.roughness);
        s.coat = 1.;
        s.open *= s.open;
    } else if (kind == hairKind) {
        float4 m = map.sample(smooth_, in.uv);
        if (m.w < dither(in.clip.xy, f.jitter.w) * .9 + .05)
            discard_fragment();
        s.albedo = look.color.rgb * mix(.55, 1.3, m.x) * mix(.8, 1.2, seam);
        s.open *= mix(.45, 1., in.uv.y);
    } else {
        float4 m = map.sample(tiled, in.uv * look.finish.y);
        float strength = look.trim.w;
        s.normal = relief(smoothNormal, t, (m.xy * 2. - 1.) * strength);
        // Past the seam lies the other panel.
        float side = smoothstep(-.0008 - pixel * .5, .0008 + pixel * .5, seam);
        s.albedo = mix(look.trim.rgb, look.color.rgb, side);
        s.roughness = clamp(s.roughness * mix(.85, 1.1, m.z), .05, 1.);
        if (kind == clothKind) {
            // A folded edge, a groove, and a row of stitches beside it.
            float away = abs(seam), near = saturate(1.5 - pixel / .0012);
            float groove = exp(-away * away / 6e-7);
            float row = exp(-pow((away - .0045) / .0006, 2.));
            float along = dot(in.uv, float2(1.)) * 330.;
            float stitch = row * smoothstep(.25, .45, abs(fract(along) - .5) * 2.);
            s.open *= 1. - .5 * groove * near;
            s.albedo *= 1. - .35 * groove * near;
            s.albedo = mix(s.albedo, s.albedo * 1.35 + .02, stitch * near * .6);
            // Sun, salt and handling leave cloth uneven.
            float worn = brokenNoise(in.uv * 7.);
            s.albedo *= mix(.88, 1.10, worn) * mix(.8, 1., m.w);
            s.open *= mix(.5, 1., m.w);
        } else {
            s.metal = look.color.r > .3 ? 1. : 0.;
        }
    }

    // Splashed up to a ragged line. Cloth soaks it up and darkens, skin only shines.
    float ragged = (brokenNoise(in.uv * (kind == skinKind ? 26. : 11.)) - .5) * .13;
    float wet = smoothstep(.03, -.03, world.y - look.finish.w - ragged);
    float drops = smoothstep(.70, .74, valueNoise(in.uv * (kind == skinKind ? 420. : 150.))) *
                  smoothstep(.55, .0, world.y - look.finish.w) * saturate(1.4 - pixel / .001);
    if (kind == clothKind)
        s.albedo *= mix(1., .52, wet);
    else if (kind == skinKind)
        dark = 1.;
    wet = max(wet * (kind == clothKind ? .28 : .5), kind == hairKind || kind == eyeKind ? 0. : drops * .5);
    s.coat = max(s.coat, wet);
    fuzz *= 1. - wet;

    // Light spreads under skin past the edge of its own shade, so that shade is looked up a little outside it.
    float3 outside =
        in.offset + (kind == skinKind ? smoothNormal * .004 + f.sun.xyz * .006 : smoothNormal * .0015);
    float cast = farShadow(world, ridges).x * nearShadow(outside, smoothNormal, in.clip.xy, f, shadow);
    float3 l = f.sun.xyz, h = normalize(l + toEye), sun = f.sunlight.rgb;
    float nl = saturate(dot(s.normal, l)), nv = max(.03, dot(s.normal, toEye));
    float3 c;
    if (kind == hairKind) {
        // Strands shine along rings: one pale lobe, one that has been through the hair and took its colour.
        float3 strand = normalize(t.v + smoothNormal * .25);
        float tl = dot(strand, l), th = dot(strand, h), th2 = dot(normalize(strand - smoothNormal * .16), h);
        float through = sqrt(max(0., 1. - tl * tl)) * saturate(.35 + .65 * dot(smoothNormal, l));
        float first = pow(max(0., 1. - th * th), 60.), second = pow(max(0., 1. - th2 * th2), 18.);
        c = sun * cast * through * (s.albedo * 1.1 / pi + .022 * first + s.albedo * .16 * second);
        c += skylight(smoothNormal, sh) * s.open * s.albedo / pi;
    } else {
        c = shade(s, toEye, cast, f, sh, sky);
    }
    if (kind == skinKind) {
        // Light that enters skin comes out a little farther on, red the farthest: shade ends turn warm and
        // soft.
        float soft = dot(smoothNormal, l), sharp = dot(s.normal, l);
        float3 bent = float3(mix(sharp, soft, .85), mix(sharp, soft, .45), mix(sharp, soft, .2));
        const float3 wrap = float3(.10, .045, .026);
        float3 spread = saturate((bent + wrap) / (1. + wrap)) / (1. + wrap * .5);
        c += sun * s.albedo * .96 / pi * (spread - nl) * cast;
        // Ears and fingertips glow with the sun behind them.
        float behind = saturate(dot(-smoothNormal, l) * .7 + .3) * saturate(dot(-toEye, l) * .6 + .4);
        c += sun * float3(.42, .075, .028) * in.more.z * behind * farShadow(world, ridges).x * .35;
        c += skylight(-smoothNormal, sh) * float3(.05, .009, .004) * in.more.z;
        // Hollows of a face are lit by the skin around them.
        c += skylight(smoothNormal, sh) * (1. - s.open) * s.albedo * s.albedo / pi;
        // A second, sharper film of oil.
        c += sun * cast * nl * .006 * glint(s.roughness * .6, nl, nv, saturate(dot(s.normal, h)));
    }
    if (fuzz > 0.) {
        float edge = pow(1. - nv, 3.5);
        c += fuzz * edge * (s.albedo * .6 + .03) *
             (sun * cast * saturate(dot(smoothNormal, l) * .8 + .2) + skylight(smoothNormal, sh) * s.open) * .6;
    }
    // The lake throws light back up at anything close above it.
    float3 bounce = float3(.058, .076, .078) / pi *
                    (f.sunlight.rgb * saturate(f.sun.y) * .9 + skylight(float3(0., 1., 0.), sh));
    c += s.albedo * bounce * saturate(.5 - .5 * smoothNormal.y) * s.open * dark;
    Shaded out;
    out.color = float4(throughAir(c, in.offset, air), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}
