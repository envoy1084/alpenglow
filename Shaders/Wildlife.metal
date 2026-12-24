#include "Caustics.h"
#include "Near.h"
#include "Water.h"

// Birds, grazers and insects bend with bones. Fish bend with a wave that runs down the body.

struct AnimalVertex {
    packed_float3 place;
    packed_short2 normal;
    packed_half2 uv;
    packed_uchar4 bones;
    packed_uchar4 weights;
    packed_uchar4 extra; // surface, openness to the sky or sRGB feather colour
};

// Mirrors `WildlifeRenderer.Instance` in Swift.
struct Creature {
    uint now, before; // first bone in the palette
    float2 look;      // brightness, warmth
    float4 swim;      // phase, strength, bend and fin spread, or beat, swing, wing opening and span
    float4 swimBefore;
    float4 hinge; // root of the right pectoral fin, body length. Zero length: not a fish
    float coverage;
};

struct Bone {
    float4 x, y, z; // rows, to metres relative to the eye
};

struct AnimalPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float3 side; // flank direction, for the mirror layers in fish skin
    float2 uv;
    float coverage [[flat]];
    float4 look; // brightness, warmth, surface, open
    float above [[clip_distance]][1];
};

struct AnimalIn {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float3 side;
    float2 uv;
    float coverage [[flat]];
    float4 look;
};

struct Flesh {
    float3 place, normal, side;
};

inline float3 unfolded(short2 packed) {
    float2 e = max(float2(packed) / 32767., -1.);
    float3 n = float3(e, 1. - abs(e.x) - abs(e.y));
    float t = max(-n.z, 0.);
    n.xy += select(float2(t), float2(-t), n.xy >= 0.);
    return normalize(n);
}

// A carangiform swimmer: hardly any motion at the shoulder, a fifth of a body length at the tail.
inline Flesh swimming(float3 p, float3 n, uchar fin, float4 swim, float4 hinge) {
    if (fin > 0) {
        // Paired fins row about their roots. Folded they lie along the flank.
        float side = fin == 1 ? -1. : 1.;
        float3 root = hinge.xyz * float3(side, 1., 1.);
        float open = swim.w + .22 * swim.w * sin(swim.x * .5 + side);
        float c = cos(open * side), s = sin(open * side);
        float3 q = p - root;
        p = root + float3(q.x * c + q.z * s, q.y, q.z * c - q.x * s);
        n = float3(n.x * c + n.z * s, n.y, n.z * c - n.x * s);
    }
    float size = hinge.w, s = saturate(p.z / size + .5);
    float reach = swim.y * size * (.018 - .075 * s + .165 * s * s);
    float slope = swim.y * (-.075 + .33 * s);
    float wave = 2. * pi * .95 * s - swim.x;
    float across = reach * sin(wave) + swim.z * size * (s - .35) * (s - .35);
    float lean = slope * sin(wave) + reach / size * 2. * pi * .95 * cos(wave) + 2. * swim.z * (s - .35);
    float c = rsqrt(1. + lean * lean), t = lean * c;
    // Turn each section to stay square to the bent spine. Its offset from the spine keeps its length.
    float3 out = float3(across + p.x * c, p.y, (s - .5) * size - p.x * t + (p.z - (s - .5) * size));
    Flesh f;
    f.place = out;
    f.normal = float3(n.x * c + n.z * t, n.y, n.z * c - n.x * t);
    f.side = float3(c, 0., -t);
    return f;
}

inline Flesh posed(AnimalVertex v, constant Creature &c, device const Bone *palette, bool earlier) {
    float3 p = v.place, n = unfolded(short2(v.normal));
    uint first = earlier ? c.before : c.now;
    Flesh f = {p, n, float3(1., 0., 0.)};
    Bone m;
    if (c.hinge.w > 0.) {
        f = swimming(p, n, v.bones[0], earlier ? c.swimBefore : c.swim, c.hinge);
        m = palette[first];
    } else {
        // Long primaries flex under load and fan apart on the upstroke. The roots stay on the wrist.
        float4 wing = earlier ? c.swimBefore : c.swim;
        if (wing.w > 0. && v.extra[0] > 127 && (v.bones[0] == 11 || v.bones[0] == 17)) {
            float tip = smoothstep(.35, .52, abs(p.x) / wing.w);
            float load = cos(wing.x - .7) * wing.y * wing.z;
            f.place.y -= wing.w * .058 * load * tip;
            f.place.z += p.z * .18 * max(0., load) * tip;
            f.normal.x += sign(p.x) * .33 * load * tip;
        }
        m = {float4(0.), float4(0.), float4(0.)};
        for (int i = 0; i < 4; ++i) {
            float w = float(v.weights[i]) / 255.;
            if (w == 0.)
                continue;
            Bone b = palette[first + v.bones[i]];
            m.x += b.x * w;
            m.y += b.y * w;
            m.z += b.z * w;
        }
    }
    float4 q = float4(f.place, 1.);
    f.place = float3(dot(m.x, q), dot(m.y, q), dot(m.z, q));
    f.normal = float3(dot(m.x.xyz, f.normal), dot(m.y.xyz, f.normal), dot(m.z.xyz, f.normal));
    f.side = float3(dot(m.x.xyz, f.side), dot(m.y.xyz, f.side), dot(m.z.xyz, f.side));
    return f;
}

vertex AnimalPoint placeAnimal(uint id [[vertex_id]], uint which [[instance_id]],
                               constant Frame &f [[buffer(0)]], const device AnimalVertex *points [[buffer(1)]],
                               constant Creature *all [[buffer(2)]], device const Bone *palette [[buffer(5)]]) {
    AnimalVertex v = points[id];
    constant Creature &c = all[which];
    Flesh now = posed(v, c, palette, false);
    AnimalPoint out;
    out.offset = now.place;
    out.normal = now.normal;
    out.side = now.side;
    out.clip = f.clip * float4(now.place, 1.);
    out.before = f.previous * float4(posed(v, c, palette, true).place, 1.);
    out.uv = float2(half2(v.uv));
    out.coverage = c.coverage;
    out.look = float4(c.look, float(v.extra[0]), float(v.extra[1]) / 255.);
    if (v.extra[0] == 254 || v.extra[0] == 251 || v.extra[0] == 4) {
        float3 tint = float3(v.extra[1], v.extra[2], v.extra[3]) / 255.;
        out.side = tint * (tint * (tint * .305306011 + .682171111) + .012522878);
        out.look.w = 1.;
    }
    out.above[0] = f.air.z > 0. ? now.place.y + f.eye.y + .004 : 1.;
    return out;
}

inline float3 reliefNormal(float3 n, float3 p, float2 uv, float2 slope) {
    float3 dx = dfdx(p), dy = dfdy(p);
    float2 ux = dfdx(uv), uy = dfdy(uv);
    float3 a = cross(dy, n), b = cross(n, dx);
    float3 t = a * ux.x + b * uy.x, s = a * ux.y + b * uy.y;
    float scale = rsqrt(max(max(dot(t, t), dot(s, s)), 1e-20));
    return normalize(t * scale * slope.x - s * scale * slope.y + n * sqrt(max(.04, 1. - dot(slope, slope))));
}

// Light arriving under water from a direction: a bright window overhead, blue-green all round, dim below.
inline float3 lightUnder(float3 way, float3 day) {
    float window = smoothstep(.55, .80, way.y);
    float3 around = waterGlow / pi * day * mix(.55, 1.5, saturate(way.y * .5 + .5)) * 3.;
    return mix(around, day / pi * .9, window);
}

// Thin film colours of the crystal layers in silver scales.
inline float3 film(float angle) {
    return .5 + .5 * cos(2. * pi * (angle + float3(0., .33, .67)));
}

fragment Shaded paintAnimal(AnimalIn in [[stage_in]], bool front [[front_facing]],
                            constant Frame &f [[buffer(0)]], constant float4 &kind [[buffer(2)]],
                            device const float4 *sh [[buffer(3)]], texture2d<float> color [[texture(0)]],
                            texture2d<float> surface [[texture(1)]], texture2d<float> sky [[texture(2)]],
                            texture3d<float> air [[texture(3)]], texture2d<float> ridges [[texture(4)]],
                            depth2d_array<float> shadow [[texture(5)]],
                            texture2d<float> caustics [[texture(20)]],
                            texture2d<float> nearLight [[texture(21)]],
                            texture2d<float> nearPlace [[texture(22)]]) {
    if (in.coverage != 1. && f.air.z <= 0.) {
        float pick = dither(in.clip.xy, f.jitter.w);
        if (signbit(in.coverage) ? pick < -in.coverage : pick >= in.coverage)
            discard_fragment();
    }
    if (kind.w > 0.) {
        float3 light = skylight(float3(0., 1., 0.), sh) + f.sunlight.rgb * saturate(f.sun.y) * .35;
        Shaded out;
        out.color = float4(throughAir(light * kind.xyz / pi, in.offset, air), 1.);
        out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
        return out;
    }
    float4 paint = color.sample(tiled, in.uv), map = surface.sample(tiled, in.uv);
    float tag = round(in.look.z);
    bool tinted = tag == 254. || tag == 251.;
    float thin = step(128., tag), shine = thin > .5 ? 0. : paint.a;
    float3 shaft = dfdy(in.offset) * dfdx(in.uv.x) - dfdx(in.offset) * dfdy(in.uv.x);
    // Feather edges and fin skin let part of the picture through. The temporal pass evens out the grain.
    // Seen through the lake the grain would dance with the ripples, so fins get a clean edge there.
    bool through = f.eye.y > 0. && in.offset.y + f.eye.y < -.05;
    if (thin > .5 && paint.a < (through ? .4 : dither(in.clip.xy, f.jitter.w) * .92 + .04))
        discard_fragment();
    float3 n = normalize(in.normal), toEye = normalize(-in.offset);
    if (thin > .5 && dot(n, toEye) < 0.)
        n = -n;
    float3 world = in.offset + f.eye.xyz;
    Surface s;
    s.albedo = paint.rgb * in.look.x * mix(float3(1.), float3(1.1, 1., .86), in.look.y);
    if (tinted)
        s.albedo *= in.side;
    s.normal = reliefNormal(n, in.offset, in.uv, map.xy * 2. - 1.);
    s.roughness = clamp(map.z, .05, 1.);
    s.metal = 0.;
    s.open = map.w * in.look.w;
    if (tag == 4.) {
        s.normal = n;
        s.open = 1.;
    }
    s.leaf = thin > .5 ? s.albedo * kind.x : float3(0.);
    s.coat = 0.;
    float sun = farShadow(world, ridges).x * nearShadow(in.offset, n, in.clip.xy, f, shadow);
    float depth = max(0., -world.y), range = length(in.offset);
    sun *= causticSun(world, range, f, caustics);
    float3 day = f.sunlight.rgb * saturate(f.sun.y) * sun + skylight(float3(0., 1., 0.), sh);
    float3 c;
    if (tag > 0. && tag < 255.) {
        // The lake contributes a soft, low-saturation fill beneath the wing.
        float3 env = skylight(s.normal, sh);
        env = mix(env, float3(dot(env, float3(.25, .65, .1))), .64);
        float3 direct = f.sunlight.rgb * sun * heightLight(world.y, f);
        float nl = dot(s.normal, f.sun.xyz);
        float nv = saturate(dot(s.normal, toEye));
        float3 h = normalize(f.sun.xyz + toEye);
        float nh = saturate(dot(h, s.normal));
        float3 light = (env + day * .10) * s.open + direct * saturate((nl + .18) / 1.18);
        if (tag == 1. || tag == 252. || tinted) {
            // Backlit vanes transmit more towards the tip. The barbs scatter across the shaft.
            float edge = pow(1. - nv, 3.);
            float3 tangent = shaft * rsqrt(max(1e-22, dot(shaft, shaft)));
            float across = 1. - abs(dot(tangent, h));
            float rough = clamp(s.roughness, .8, .95);
            float fuzz = edge * (.12 + .16 * across) + (1. - rough) * across * nh * nh;
            float3 through = direct * saturate(-nl) * (.075 + thin * (1. - paint.a) * .33);
            light += through + fuzz * (env + direct * .6);
            if (tag == 251. || shine > .12)
                s.albedo *= mix(float3(1.), .5 + film(nv * .82), .33);
            float wet = 1. - smoothstep(.002, .014, world.y);
            c = (s.albedo * (1. - .29 * wet) * light + .007 * wet * day * edge) / pi;
        } else {
            c = s.albedo * light / pi;
            if (tag == 4.) {
                float2 eye = in.uv;
                float r = length(eye);
                float pupil = 1. - smoothstep(.52, .66, r);
                float lid = smoothstep(1.02, 1.19, r);
                float3 iris = mix(in.side, float3(.0018), pupil);
                float2 glint = eye - float2(-.21, .30);
                float skySpot = 1. - smoothstep(.089, .18, length(glint));
                c = (mix(iris, float3(.024, .017, .012), lid) * light + day * skySpot * .72) / pi;
            } else {
                c += direct / pi * .012 * pow(nh, 5. / max(.2, s.roughness));
            }
        }
        c *= exp(-float3(4., 1.9, 1.6) * depth);
    } else if (depth > 0.) {
        float nv = saturate(dot(s.normal, toEye));
        // Fish are dark along the back, where the silver layers lie flat to the eye above and let the skin
        // show. Seen from a boat they are shadows that flash only when they roll.
        float back = through ? smoothstep(-.35, .45, s.normal.y) : 0., glow = through ? .2 : 1.;
        s.albedo *= 1. - .7 * back;
        shine *= 1. - .85 * back;
        // Half of the light comes straight down, half is scattered light from all round.
        float3 down = normalize(float3(f.sun.x, f.sun.y + 1.1, f.sun.z));
        float3 fill = f.sunlight.rgb * sun * saturate(f.sun.y) * saturate(dot(s.normal, down) * .85 + .15) +
                      skylight(s.normal, sh) * s.open;
        // Diffuse Lake Brienz light reaches the downward-facing belly too. The scales reflect
        // an additional, narrow strip of the bright refracted sky as the fish rolls.
        fill += (pi * lightUnder(s.normal, day) * .28 + day * mix(.18, .38, nv)) * glow;
        c = s.albedo / pi * fill;
        c += s.leaf / pi * day * saturate(.55 - .45 * dot(s.normal, down));
        // Silver scales are stacks of tiny upright mirrors: they hand back the light from beside the fish,
        // so from the side it all but vanishes and flashes when it rolls.
        if (shine > 0.) {
            float3 flank = normalize(in.side) * sign(dot(in.side, toEye));
            float3 m = normalize(mix(flank, s.normal, .44));
            float3 r = reflect(-toEye, m);
            float3 tint = mix(float3(.96, .97, .96), film(dot(m, toEye) * 1.6 + m.y * .5), .13);
            float3 h = normalize(down + toEye);
            float flash = pow(saturate(dot(m, h)), mix(125., 35., s.roughness)) * 4.;
            float3 reflected = lightUnder(r, day) + f.sunlight.rgb * sun * flash / pi;
            c = mix(c, tint * (reflected + .38 * glow * day / pi), shine * .55);
        }
        float3 reflected = reflect(-toEye, s.normal);
        float coat = 1. - smoothstep(.08, .20, s.roughness);
        c += lightUnder(reflected, day) * (.016 + .04 * coat + .10 * pow(1. - nv, 3.));
        c += f.sunlight.rgb * sun * (.025 + .48 * coat) * pow(saturate(dot(reflected, down)), 92.);
        c *= exp(float3(.30, .115, .105) * world.y);
    } else {
        if (kind.y > 0.) {
            s.coat = .6;
            s.metal = shine * .7;
        } else if (shine > 0.) {
            s.albedo *= mix(float3(1.), .35 + 1.5 * film(dot(s.normal, toEye) * .8), shine);
        }
        if (kind.y < 0.) {
            // Fine wet barbs break up the reflection at the waterline.
            s.coat = (1. - smoothstep(.006, .095, world.y)) * .42 * s.open;
        }
        Near nigh = nearTo(in.before, f, nearLight, nearPlace);
        s.open *= nigh.open;
        sun *= nigh.sun;
        c = shade(s, toEye, sun * heightLight(world.y, f), f, sh, sky);
        // The lake or the meadow throws light up at the belly.
        float3 up = f.sunlight.rgb * saturate(f.sun.y) * .9 + skylight(float3(0., 1., 0.), sh);
        c += (s.albedo + s.leaf * .5) * nigh.bounce;
        c += s.albedo * sun * rippleLight(world, s.normal, range, f, caustics);
        c += (s.albedo + s.leaf * .5) * float3(.035, .075, .07) / pi * up * saturate(.5 - .5 * n.y) * s.open;
        // Loose tips of down and hair light up at the outline.
        c += s.albedo * kind.z * pow(1. - saturate(dot(s.normal, toEye)), 3.) *
             (f.sunlight.rgb * sun * saturate(dot(-toEye, f.sun.xyz) + .35) + skylight(s.normal, sh) * .4) / pi;
    }
    Shaded out;
    // Near uses the depth of a small bird's breast to bound its contact shadow.
    float thickness = kind.w < 0. ? kind.w * (tag == 2. || tag == 3. ? .32 : 1.) : 1.;
    out.color = float4(depth > 0. ? c : throughAir(c, in.offset, air), thickness);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}

struct AnimalShadow {
    float4 clip [[position]];
    float2 uv;
    uint thin [[flat]];
};

vertex AnimalShadow castAnimal(uint id [[vertex_id]], uint which [[instance_id]],
                               const device AnimalVertex *points [[buffer(1)]],
                               constant Creature *all [[buffer(2)]], constant ShadowView &view [[buffer(4)]],
                               device const Bone *palette [[buffer(5)]]) {
    AnimalVertex v = points[id];
    AnimalShadow out;
    out.clip = onShadow(posed(v, all[which], palette, false).place - view.centre.xyz, view);
    out.uv = float2(half2(v.uv));
    out.thin = v.extra[0];
    return out;
}

// Shadows use the light model. Clip the empty corners of its broad tail and wing cards.
fragment void cutAnimal(AnimalShadow in [[stage_in]], texture2d<float> color [[texture(0)]]) {
    if (in.thin > 127 && color.sample(tiled, in.uv).a < .44)
        discard_fragment();
}
