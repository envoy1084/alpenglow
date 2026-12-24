#include "Near.h"
#include "Light.h"
#include "Normals.h"

struct CrowdVertex {
    packed_float3 place;
    packed_short2 normal;
    packed_half2 uv;
    packed_uchar4 bones;
    packed_uchar4 weights;
    packed_uchar4 look; // kind, tone, sky seen
};

// Mirrors `CrowdRenderer.stride` in Swift.
struct Dressed {
    float4x4 now[19];
    float4x4 before[19];
    float4 colors[11]; // w: roughness, above 1 striped
    float4 lamp;       // place from the eye, w: 1 where there is one
};

enum Worn {
    skinWorn,
    browWorn,
    eyeWorn,
    hairWorn,
    topWorn,
    bottomWorn,
    shoeWorn,
    soleWorn,
    hatWorn,
    trimWorn,
    webbingWorn
};

struct CrowdPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
    float2 more; // tone, open
    float4 color [[flat]];
    float4 lamp [[flat]];
    int kind [[flat]];
    float above [[clip_distance]][1];
};

struct CrowdIn {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
    float2 more;
    float4 color [[flat]];
    float4 lamp [[flat]];
    int kind [[flat]];
};

// Across the hair, level.
inline float3 acrossHair(float3 n) {
    return normalize(cross(n, float3(0., 1., .01)));
}

inline float4x4 carried(const device CrowdVertex &v, const device float4x4 *bones) {
    float4 w = float4(uchar4(v.weights)) / 255.;
    uchar4 b = v.bones;
    return bones[b.x] * w.x + bones[b.y] * w.y + bones[b.z] * w.z + bones[b.w] * w.w;
}

vertex CrowdPoint placeCrowd(uint id [[vertex_id]], uint who [[instance_id]], constant Frame &f [[buffer(0)]],
                             const device CrowdVertex *points [[buffer(1)]],
                             const device Dressed *people [[buffer(5)]]) {
    const device CrowdVertex &v = points[id];
    const device Dressed &person = people[who];
    float4 p = float4(float3(v.place), 1.);
    float4x4 m = carried(v, person.now);
    CrowdPoint out;
    out.offset = (m * p).xyz;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4((carried(v, person.before) * p).xyz, 1.);
    out.normal = normalize((m * float4(unfold(short2(v.normal)), 0.)).xyz);
    out.uv = float2(half2(v.uv));
    uchar4 look = v.look;
    out.more = float2(look.yz) / 255.;
    out.kind = look.x;
    out.color = person.colors[look.x];
    out.lamp = person.lamp;
    out.above[0] = f.air.z > 0. ? out.offset.y + f.eye.y + .01 : 1.;
    return out;
}

vertex float4 castCrowd(uint id [[vertex_id]], uint who [[instance_id]],
                        const device CrowdVertex *points [[buffer(1)]], constant ShadowView &view [[buffer(4)]],
                        const device Dressed *people [[buffer(5)]]) {
    float3 q =
        (carried(points[id], people[who].now) * float4(float3(points[id].place), 1.)).xyz - view.centre.xyz;
    return onShadow(q, view);
}

fragment Shaded paintCrowd(CrowdIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                           device const float4 *sh [[buffer(3)]], texture2d<float> sky [[texture(2)]],
                           texture3d<float> air [[texture(3)]], texture2d<float> ridges [[texture(4)]],
                           depth2d_array<float> shadow [[texture(5)]],
                           texture2d<float> nearLight [[texture(21)]],
                           texture2d<float> nearPlace [[texture(22)]]) {
    float3 toEye = normalize(-in.offset), n = normalize(in.normal), world = in.offset + f.eye.xyz;
    if (dot(n, toEye) < 0.)
        n = normalize(n - dot(n, toEye) * 1.02 * toEye);
    float tone = in.more.x, pixel = length(in.offset) * f.up.w;
    Surface s;
    s.normal = n;
    s.albedo = in.color.rgb;
    s.roughness = min(1., in.color.w > 1. ? in.color.w - 1. : in.color.w);
    s.metal = s.coat = 0.;
    s.leaf = 0.;
    s.open = in.more.y;
    bool skin = in.kind == skinWorn,
         cloth = in.kind == topWorn || in.kind == bottomWorn || in.kind == trimWorn || in.kind == webbingWorn;
    if (skin) {
        // More blood takes out green and blue.
        s.albedo *= exp(-(tone - .42) * float3(.25, 1.25, 1.05));
    } else if (in.kind == eyeWorn) {
        float r = length(in.uv);
        float3 white = float3(.56, .52, .48);
        s.albedo = mix(mix(float3(.01), in.color.rgb, smoothstep(.15, .19, r)), white, smoothstep(.43, .49, r));
        s.coat = 1.;
    } else if (in.kind == hairWorn || in.kind == browWorn) {
        // Locks a finger wide show from afar, single strands only close by.
        float lock = valueNoise(float2(in.uv.x * 260. + 2. * valueNoise(in.uv * 40.), in.uv.y * 22.));
        float strand = valueNoise(float2(in.uv.x * 1400., in.uv.y * 60.));
        float close = saturate(1.5 - pixel / .002), near = saturate(1.6 - pixel / .008);
        s.albedo *=
            mix(.55, 1.5, tone) * mix(1., .6 + .8 * strand, close * .7) * mix(1., .55 + .9 * lock, near);
        s.normal = normalize(n + acrossHair(n) * (lock - .5) * .9 * near);
        s.open *= mix(1., .45 + .75 * lock, near);
    } else {
        if (in.kind == topWorn && in.color.w > 1.) {
            float band = in.uv.y * 24., wide = pixel * 24.;
            float stripe = smoothstep(.5 - wide, .5 + wide, abs(fract(band) - .5) * 2.);
            s.albedo = mix(s.albedo, mix(float3(.75), s.albedo, .12), mix(stripe, .5, saturate(wide * 1.5)));
        }
        if (cloth) {
            s.albedo *= .75 + .5 * tone;
            float close = saturate(1.4 - pixel / .0012);
            s.albedo *= 1. + .12 * close * (valueNoise(in.uv * 900.) - .5);
        }
    }
    // Swimmers and wet hems.
    float wet = smoothstep(.10, .0, world.y);
    s.coat = max(s.coat, wet * .6);
    if (cloth)
        s.albedo *= mix(1., .55, wet);

    float cast = farShadow(world, ridges).x * nearShadow(in.offset + n * .01, n, in.clip.xy, f, shadow);
    Near nigh = nearTo(in.before, f, nearLight, nearPlace);
    s.open *= nigh.open;
    cast *= nigh.sun;
    float3 c = shade(s, toEye, cast, f, sh, sky), sun = f.sunlight.rgb;
    c += s.albedo * nigh.bounce;
    float nl = dot(n, f.sun.xyz), nv = saturate(dot(n, toEye));
    if (skin) {
        const float3 wrap = float3(.16, .06, .035);
        c += sun * s.albedo / pi * (saturate((nl + wrap) / (1. + wrap)) / (1. + wrap * .5) - saturate(nl)) *
             cast;
    } else if (cloth || in.kind == hatWorn) {
        c += .10 * pow(1. - nv, 3.5) * (s.albedo + .03) *
             (sun * cast * saturate(nl * .8 + .2) + skylight(n, sh) * s.open);
    }
    float3 bounce =
        float3(.10, .11, .10) / pi * (sun * saturate(f.sun.y) * .8 + skylight(float3(0., 1., 0.), sh));
    c += s.albedo * bounce * saturate(.5 - .5 * n.y) * s.open;
    // Lamps come on as the windows do. One lights a face at five metres like a lit room lights its window.
    float dusk = smoothstep(.05, -.09, f.day.y) * in.lamp.w;
    if (dusk > 0.) {
        float3 to = in.lamp.xyz - in.offset;
        float far = dot(to, to), nl = dot(n, to) / sqrt(far);
        c += s.albedo * float3(1., .62, .34) * dusk * .07 * (.25 + .75 * saturate(nl * .8 + .2)) / (far + 22.);
    }
    Shaded out;
    out.color = float4(throughAir(c, in.offset, air), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}
