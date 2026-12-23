#include "Caustics.h"

struct ModelVertex {
    packed_float3 place;
    packed_short2 normal;
    packed_float2 uv;
};

// Mirrors `ModelRenderer.Item` in Swift.
struct Item {
    float4x4 now;    // to metres relative to the eye
    float4x4 before; // last frame, relative to this frame's eye
    float4 tint;     // w: metal
    float4 finish;   // coat, wet line height, roughness scale, normal strength
};

struct ShadowView {
    float4 right, up, sun, centre;
};

struct ModelPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
    float above [[clip_distance]][1];
};

struct ModelIn {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
};

inline float3 unfold(short2 packed) {
    float2 e = max(float2(packed) / 32767., -1.);
    float3 n = float3(e, 1. - abs(e.x) - abs(e.y));
    float t = max(-n.z, 0.);
    n.xy += select(float2(t), float2(-t), n.xy >= 0.);
    return normalize(n);
}

vertex ModelPoint placeModel(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                             const device ModelVertex *points [[buffer(1)]],
                             constant Item &item [[buffer(2)]]) {
    ModelVertex v = points[id];
    float4 p = float4(float3(v.place), 1.);
    ModelPoint out;
    out.offset = (item.now * p).xyz;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4((item.before * p).xyz, 1.);
    out.normal = (item.now * float4(unfold(short2(v.normal)), 0.)).xyz;
    out.uv = v.uv;
    out.above[0] = f.air.z > 0. ? out.offset.y + f.eye.y + .01 : 1.;
    return out;
}

inline float3 mapNormal(float3 n, float3 p, float2 uv, float2 slope) {
    float3 dx = dfdx(p), dy = dfdy(p);
    float2 ux = dfdx(uv), uy = dfdy(uv);
    float3 a = cross(dy, n), b = cross(n, dx);
    float3 t = a * ux.x + b * uy.x, s = a * ux.y + b * uy.y;
    float scale = rsqrt(max(max(dot(t, t), dot(s, s)), 1e-20));
    // The game's V runs down the map, so the second axis turns over.
    return normalize(t * scale * slope.x - s * scale * slope.y + n * sqrt(max(.04, 1. - dot(slope, slope))));
}

fragment Shaded paintModel(ModelIn in [[stage_in]], bool front [[front_facing]],
                           constant Frame &f [[buffer(0)]], constant Item &item [[buffer(2)]],
                           device const float4 *sh [[buffer(3)]], texture2d<float> color [[texture(0)]],
                           texture2d<float> surface [[texture(1)]], texture2d<float> sky [[texture(2)]],
                           texture3d<float> air [[texture(3)]], texture2d<float> ridges [[texture(4)]],
                           depth2d_array<float> shadow [[texture(5)]],
                           texture2d<float> caustics [[texture(20)]]) {
    float4 map = surface.sample(tiled, in.uv);
    float3 n = normalize(in.normal), toEye = normalize(-in.offset);
    if (dot(n, toEye) < 0. && !front)
        n = -n;
    float3 world = in.offset + f.eye.xyz;
    Surface s;
    s.albedo = color.sample(tiled, in.uv).rgb * item.tint.rgb;
    s.normal = mapNormal(n, in.offset, in.uv, (map.xy * 2. - 1.) * item.finish.w);
    s.roughness = clamp(map.z * item.finish.z, .05, 1.);
    s.metal = item.tint.w;
    s.open = map.w;
    s.leaf = 0.;
    s.coat = item.finish.x;
    // Splashed up to a ragged line above the water.
    float line = item.finish.y + (brokenNoise(in.uv * 37.) - .5) * .05;
    float wet = smoothstep(line + .02, line - .02, world.y);
    s.albedo *= mix(1., .8, wet);
    s.coat = max(s.coat, wet);
    float lit = farShadow(world, ridges).x * nearShadow(in.offset, n, in.clip.xy, f, shadow);
    // The lake throws light back up at anything close above it.
    float range = length(in.offset);
    float3 c = shade(s, toEye, lit * causticSun(world, range, f, caustics), f, sh, sky);
    c += s.albedo * (1. - s.metal) * rippleLight(world, s.normal, range, f, caustics) *
         farShadow(world, ridges).x;
    if (world.y < 0.)
        c *= exp(float3(.30, .115, .105) * world.y);
    float3 bounce = float3(.020, .092, .100) / pi *
                    (f.sunlight.rgb * saturate(f.sun.y) * .9 + skylight(float3(0., 1., 0.), sh));
    c += s.albedo * (1. - s.metal) * bounce * saturate(.5 - .5 * n.y) * s.open;
    Shaded out;
    out.color = float4(throughAir(c, in.offset, air), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}

vertex float4 castModel(uint id [[vertex_id]], const device ModelVertex *points [[buffer(1)]],
                        constant Item &item [[buffer(2)]], constant ShadowView &view [[buffer(4)]]) {
    float3 q = (item.now * float4(float3(points[id].place), 1.)).xyz - view.centre.xyz;
    float3 p = float3(dot(q, view.right.xyz), dot(q, view.up.xyz), dot(q, view.sun.xyz)) / view.centre.w;
    return float4(p.xy, p.z * view.right.w + .5, 1.);
}
