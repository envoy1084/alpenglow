#include "Near.h"
#include "Models.h"

// What a building knows about each vertex. Written by Art/Structures/mesh.py.
struct Dressing {
    uchar4 tint; // square root of half the tint, then the share of sky it sees
    uchar4 wear; // moss, grime, a random number, spare
};

struct BuiltPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
    float4 tint;
    float3 wear;
    float above [[clip_distance]][1];
};

struct BuiltIn {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
    float4 tint;
    float3 wear;
};

vertex BuiltPoint placeBuilt(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                             const device ModelVertex *points [[buffer(1)]], constant Item &item [[buffer(2)]],
                             const device Dressing *dressing [[buffer(3)]]) {
    ModelVertex v = points[id];
    Dressing d = dressing[id];
    float4 p = float4(float3(v.place), 1.);
    BuiltPoint out;
    out.offset = (item.now * p).xyz;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4((item.before * p).xyz, 1.);
    out.normal = (item.now * float4(unfold(short2(v.normal)), 0.)).xyz;
    out.uv = v.uv;
    float4 t = float4(d.tint) / 255.;
    out.tint = float4(t.rgb * t.rgb * 2., t.a);
    out.wear = float3(d.wear.xyz) / 255.;
    out.above[0] = f.air.z > 0. ? out.offset.y + f.eye.y + .01 : 1.;
    return out;
}

// The land and lake that a window or a gutter mirrors. The sky map holds neither.
inline float3 mirroredView(float3 r, constant Frame &f, device const float4 *sh, texture2d<float> sky) {
    float3 above = sky.sample(around, skySpot(float3(r.x, max(r.y, .02), r.z)), level(1.)).rgb;
    float ridge = .20 + .07 * sin(atan2(r.x, r.z) * 5.) + .03 * sin(atan2(r.x, r.z) * 17.);
    float3 light = skylight(float3(0., 1., 0.), sh) / pi + f.sunlight.rgb * saturate(f.sun.y) * .12;
    float3 wooded = mix(float3(.035, .055, .028) * light, above, .16);
    float3 lake = mix(float3(.020, .092, .100) * light, above, .35);
    float3 land = mix(wooded, lake, smoothstep(.01, -.02, r.y));
    return mix(land, above, smoothstep(ridge - .015, ridge + .015, r.y));
}

// A room behind glass: net curtains at the sides, a pale ceiling, then the dark.
inline float3 roomBehind(float2 pane, float3 ray, float3 n, float seed, float3 light, float lamp) {
    float3 across = normalize(cross(float3(0., 1., 0.), n));
    float into = max(.15, -dot(ray, n));
    float2 slope = float2(dot(ray, across), ray.y) / into;
    float2 cloth = pane + slope * .05;
    float drawn = .16 + .2 * fract(seed * 7.13), side = abs(cloth.x - .5) * 2.;
    float fold = .72 + .28 * sin(cloth.x * 95. + sin(cloth.x * 31.) * 2.);
    float curtain = smoothstep(1. - drawn - .03, 1. - drawn, side) * step(.22, fract(seed * 13.7));
    float2 deep = pane + slope * 2.6;
    float ceiling = smoothstep(1., 1.15, deep.y), wall = smoothstep(.55, .5, abs(deep.x - .5));
    float3 room = light * mix(.010, .035, max(ceiling, 1. - wall));
    float3 warm = float3(1., .43, .13) * lamp;
    room += warm * mix(.45, 1., max(ceiling, .5 - .5 * wall));
    return mix(room, float3(.62, .59, .54) * fold * (light * .20 + warm * .8), curtain * .85);
}

fragment Shaded paintBuilt(BuiltIn in [[stage_in]], bool front [[front_facing]],
                           constant Frame &f [[buffer(0)]], constant Item &item [[buffer(2)]],
                           device const float4 *sh [[buffer(3)]], texture2d<float> color [[texture(0)]],
                           texture2d<float> surface [[texture(1)]], texture2d<float> sky [[texture(2)]],
                           texture3d<float> air [[texture(3)]], texture2d<float> ridges [[texture(4)]],
                           depth2d_array<float> shadow [[texture(5)]],
                           texture2d<float> nearLight [[texture(21)]],
                           texture2d<float> nearPlace [[texture(22)]]) {
    float3 n = normalize(in.normal), toEye = normalize(-in.offset), world = in.offset + f.eye.xyz;
    if (dot(n, toEye) < 0.)
        n = -n;
    float2 far = farShadow(world, ridges);
    float lit = far.x * nearShadow(in.offset, n, in.clip.xy, f, shadow);
    float open = in.tint.a;
    float3 c;
    if (item.finish.x < 0.) {
        // Old glass is never quite flat.
        float2 wave =
            float2(valueNoise(in.uv * 2.3 + in.wear.z * 91.), valueNoise(in.uv * 2.7 + in.wear.z * 53.)) - .5;
        // No two sashes hang quite alike.
        wave += (float2(fract(in.wear.z * 71.), fract(in.wear.z * 29.)) - .5) * 1.6;
        float3 g = normalize(n + float3(wave.x, wave.y, -wave.x) * .022);
        float3 r = reflect(-toEye, g);
        float3 light = skylight(n, sh) * open + f.sunlight.rgb * lit * saturate(dot(n, f.sun.xyz));
        float dusk = smoothstep(.05, -.09, f.day.y);
        float lamp = dusk * step(.58, in.wear.z) * (.5 + .5 * fract(in.wear.z * 37.)) * .022;
        float fresnel = .06 + .94 * pow(1. - saturate(dot(g, toEye)), 5.);
        c = roomBehind(in.uv, -toEye, n, in.wear.z, light, lamp) * (1. - fresnel);
        c += mirroredView(r, f, sh, sky) * fresnel * mix(.35, 1., open);
        float3 h = normalize(f.sun.xyz + toEye);
        c += f.sunlight.rgb * lit * fresnel *
             glint(.07, saturate(dot(g, f.sun.xyz)), saturate(dot(g, toEye)), saturate(dot(g, h)));
        // Distant windows carry their sashes and glazing bars in the pane, and the shadow of the reveal.
        if (in.wear.x > .5) {
            float2 soft = max(fwidth(in.uv), .004), away = abs(in.uv - .5);
            float bars = max(smoothstep(.43 - soft.x, .43 + soft.x, away.x),
                             smoothstep(.45 - soft.y, .45 + soft.y, away.y));
            bars = max(bars, smoothstep(.05 + soft.x, .05 - soft.x, away.x));
            bars = max(bars, .8 * smoothstep(.014 + soft.y, .014 - soft.y, abs(in.uv.y - .64)));
            c *= mix(1., .45, smoothstep(.78, .95, in.uv.y));
            c = mix(c, float3(.72, .69, .62) * light / pi, bars);
        }
    } else {
        float4 map = surface.sample(tiled, in.uv);
        Surface s;
        s.albedo = color.sample(tiled, in.uv).rgb * in.tint.rgb;
        s.normal = mapNormal(n, in.offset, in.uv, (map.xy * 2. - 1.) * item.finish.w);
        s.roughness = clamp(map.z, .05, 1.);
        s.metal = item.tint.w;
        s.open = map.w * open;
        s.leaf = item.finish.y * s.albedo * .7;
        s.coat = 0.;
        // Weather: broad fading, rain streaks below ledges, moss on what stays damp.
        float2 side = float2(world.x + world.z, world.y);
        float broad = brokenNoise(side * float2(.35, .5) + 3.1);
        s.albedo *= mix(1., .78 + .46 * broad, .55);
        float streak = brokenNoise(side * float2(3.7, .22)) * brokenNoise(side * float2(.7, .9) + 9.);
        float steep = 1. - abs(n.y);
        s.albedo *= 1. - in.wear.y * saturate(streak * 2.2 - .28) * steep * .75;
        s.albedo *= mix(1., .82, in.wear.y * (1. - open));
        float3 patch = world * float3(1.7, 2.3, 1.7);
        float damp = brokenNoise(patch.xz + patch.y * .7) * .75 + brokenNoise(patch.zx * 5.1 + patch.y) * .35;
        float moss = smoothstep(1.02 - in.wear.x * .62, 1.2 - in.wear.x * .62, damp + (1. - map.w) * .35);
        float3 green = mix(float3(.052, .062, .018), float3(.13, .125, .07), brokenNoise(patch.xz * 3.));
        s.albedo = mix(s.albedo, green, moss * .85);
        s.roughness = mix(s.roughness, .95, moss);
        // Whatever stands in the lake is dark and slick just above it.
        float wet = smoothstep(.22, .04, world.y + (brokenNoise(side * 4.) - .5) * .15);
        s.albedo *= mix(1., .45, wet);
        s.coat = max(wet, saturate(f.air.w) * saturate(n.y) * .7);
        Near nigh = nearTo(in.before, f, nearLight, nearPlace);
        s.open *= far.y * nigh.open;
        lit *= nigh.sun;
        c = shade(s, toEye, lit, f, sh, sky) + s.albedo * (1. - s.metal) * nigh.bounce;
        float3 bounce = f.sunlight.rgb * saturate(f.sun.y) * far.x * float3(.05, .06, .045) / pi;
        c += s.albedo * (1. - s.metal) * bounce * (1. - .5 * n.y) * s.open;
    }
    Shaded out;
    out.color = float4(throughAir(c, in.offset, air), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}
