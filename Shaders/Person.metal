#include "Near.h"
#include "Light.h"
#include "Normals.h"

struct PersonVertex {
    packed_float3 place;
    packed_short2 normal;
    packed_float2 uv;
    packed_uchar4 bones[2];
    packed_uchar4 weights[2];
    float seam;         // metres to the nearest sewn edge, negative on the other panel
    packed_uchar4 open; // sky seen, transmission, correction index and strength
};

// Mirrors `PersonRenderer.Look` in Swift.
struct Look {
    float4 color;  // w: kind
    float4 trim;   // w: weave strength
    float4 finish; // roughness, weave repeats per metre, fuzz, wet line
};

enum Kind { skinKind, clothKind, hardKind, hairKind, eyeKind, steelKind, sheetKind };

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

struct Joint {
    float4 real;
    float4 dual;
};

inline Joint skinned(const device PersonVertex &v, constant Joint *bones) {
    // Equivalent quaternions have opposite signs. Blend on the hemisphere of the strongest influence.
    Joint anchor = bones[v.bones[0].x];
    if (v.weights[0].x == 255)
        return anchor;
    Joint sum = {anchor.real * float(v.weights[0].x), anchor.dual * float(v.weights[0].x)};
    for (uint i = 1; i < 8; ++i) {
        float w = float(v.weights[i / 4][i % 4]);
        if (w == 0.)
            break;
        Joint q = bones[v.bones[i / 4][i % 4]];
        w *= dot(anchor.real, q.real) < 0. ? -1. : 1.;
        sum.real += q.real * w;
        sum.dual += q.dual * w;
    }
    float scale = rsqrt(dot(sum.real, sum.real));
    return {sum.real * scale, sum.dual * scale};
}

inline float3 orient(Joint q, float3 p) {
    return p + 2. * cross(q.real.xyz, cross(q.real.xyz, p) + q.real.w * p);
}

inline float3 moveJoint(Joint q, float3 p) {
    return orient(q, p) + 2. * (q.real.w * q.dual.xyz - q.dual.w * q.real.xyz + cross(q.real.xyz, q.dual.xyz));
}

inline float3 corrected(const device PersonVertex &v, float4 sleeve) {
    return float3(v.place) + unfold(short2(v.normal)) * (sleeve[v.open.z] * float(v.open.w) / 255.);
}

vertex PersonPoint placePerson(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                               const device PersonVertex *points [[buffer(1)]],
                               constant Joint *now [[buffer(5)]], constant Joint *before [[buffer(6)]],
                               constant float4 &sleeve [[buffer(8)]],
                               constant float4 &oldSleeve [[buffer(9)]]) {
    const device PersonVertex &v = points[id];
    float3 p = corrected(v, sleeve);
    Joint m = skinned(v, now);
    PersonPoint out;
    out.offset = moveJoint(m, p);
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(moveJoint(skinned(v, before), corrected(v, oldSleeve)), 1.);
    out.normal = orient(m, unfold(short2(v.normal)));
    out.uv = v.uv;
    out.more = float3(v.seam, float2(uchar4(v.open).xy) / 255.);
    out.above[0] = f.air.z > 0. ? out.offset.y + f.eye.y + .01 : 1.;
    return out;
}

vertex float4 castPerson(uint id [[vertex_id]], const device PersonVertex *points [[buffer(1)]],
                         constant ShadowView &view [[buffer(4)]], constant Joint *now [[buffer(5)]],
                         constant float4 &sleeve [[buffer(8)]]) {
    float3 q = moveJoint(skinned(points[id], now), corrected(points[id], sleeve)) - view.centre.xyz;
    return onShadow(q, view);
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

// Iris, pupil and white of an eye. `spot` is the angle off the line of sight in radians.
inline float3 eyeColor(float2 spot, float2 slant) {
    float r = length(spot);
    // The iris lies behind the cornea, so it slides against the view.
    float2 q = spot - slant * .13 * smoothstep(.50, .30, r);
    float d = length(q), turn = atan2(q.y, q.x);
    float fibre = brokenNoise(float2(turn * 9., d * 5.)) * .6 + valueNoise(float2(turn * 34., d * 9.)) * .4;
    float3 iris = mix(float3(.019, .015, .009), float3(.118, .072, .036), fibre);
    iris = mix(float3(.115, .064, .026), iris, smoothstep(.17, .30, d + fibre * .06));
    iris *= mix(1., .16, smoothstep(.38, .465, d));
    iris *= smoothstep(.189, .220, d);
    float veins = smoothstep(.62, .80, brokenNoise(spot * 9. + 3.)) * smoothstep(.6, 1.2, r);
    float3 white = mix(float3(.305, .262, .241), float3(.36, .15, .115),
                       saturate(veins * .6 + smoothstep(.75, 1.5, r) * .45));
    return mix(iris, white, smoothstep(.467, .515, r));
}

struct Beads {
    float cover;
    float2 slope;
};

// One bead in each cell of a grid `size` metres wide, if its luck is under `share`.
inline Beads beadLayer(float2 at, float size, float share, float pixel) {
    float2 cell = floor(at / size), luck = hash2(cell), q = fract(at / size) - .5 - (luck - .5) * .5;
    float r = mix(.14, .34, luck.y), d = length(q) / r;
    float here = step(fract(luck.x * 7.13), share) * saturate(1.6 - pixel / (size * .25));
    float cover = smoothstep(1., .82, d) * here;
    return {cover, q / r * smoothstep(1.05, .7, d) * here * 1.1};
}

inline Beads waterBeads(float2 uv, float time, float amount, float pixel) {
    Beads a = beadLayer(uv, .0075, .5 * amount, pixel), b = beadLayer(uv + 3.7, .0032, .55 * amount, pixel);
    // Runs: narrow lanes that a bead slides down, leaving the lane wet behind it.
    float lane = floor(atan2(uv.x, -uv.y - .02) * 22.), away = length(uv + float2(0., .02));
    float2 luck = hash2(float2(lane, 5.));
    float across =
        (fract(atan2(uv.x, -uv.y - .02) * 22.) - .5 + .25 * sin(away * 60. + luck.x * 6.)) * away / 22.;
    float head = fract(time * (.10 + .12 * luck.x) + luck.y) * .9;
    float behind = head - away, wide = .0016 + .0012 * luck.y;
    float run = smoothstep(wide, wide * .6, abs(across)) * smoothstep(-.002, .002, behind) *
                exp(-max(0., behind) * 9.) * step(luck.y, amount * .7);
    Beads out = a.cover > b.cover ? a : b;
    if (run > out.cover)
        out = {run, float2(across / wide, 0.) * run * .5};
    return out;
}

inline Beads faceDrops(float2 uv, float time, float amount, float pixel) {
    // The atlas shows half a head over half its width: about 0.55 m.
    float2 at = uv * .55;
    Beads a = beadLayer(at, .0060, .30 * amount, pixel), b = beadLayer(at + 1.3, .0028, .45 * amount, pixel);
    float lane = floor(at.x / .009);
    float2 luck = hash2(float2(lane, 9.));
    Beads c =
        beadLayer(float2(at.x, at.y * .45 - time * .012 * (.3 + luck.x) + luck.y), .009, .10 * amount, pixel);
    Beads out = a.cover > b.cover ? a : b;
    return c.cover > out.cover ? c : out;
}

fragment Shaded paintPerson(PersonIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                            constant Look &look [[buffer(2)]], device const float4 *sh [[buffer(3)]],
                            constant float2 &water [[buffer(7)]], texture2d<float> color [[texture(0)]],
                            texture2d<float> map [[texture(1)]], texture2d<float> sky [[texture(2)]],
                            texture3d<float> air [[texture(3)]], texture2d<float> ridges [[texture(4)]],
                            depth2d_array<float> shadow [[texture(5)]], texture2d<float> pores [[texture(6)]],
                            texture2d<float> diffusion [[texture(7)]],
                            texture2d<float> nearLight [[texture(21)]],
                            texture2d<float> nearPlace [[texture(22)]]) {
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

    float transmission = 0.;
    if (kind == skinKind) {
        float4 m = map.sample(smooth_, in.uv);
        float4 skin = color.sample(smooth_, in.uv);
        transmission = mix(skin.a, in.more.z, .54);
        float3 pore = pores.sample(tiled, in.uv * 23.).xyz;
        s.albedo = skin.rgb;
        float2 slope = (m.xy * 2. - 1.) * float2(1., -1.) + .32 * (pore.xy * 2. - 1.);
        s.normal = relief(smoothNormal, t, slope);
        s.roughness = clamp(m.z + (pore.z - .45) * .14, .28, .78);
        // The eye sockets, the nose and the jaw model a face only if their hollows stay dark.
        s.open = pow(s.open, 1.045) * mix(.68, 1., m.w);
    } else if (kind == eyeKind) {
        float2 slant = float2(dot(toEye, t.u), dot(toEye, t.v));
        s.albedo = eyeColor(in.uv, slant);
        s.albedo *= mix(1., .48, smoothstep(.5, 1.15, abs(in.uv.x)));
        // The upper lid and its lashes shade the top of the ball.
        s.open = mix(.62, .16, smoothstep(-.28, .29, in.uv.y));
    } else if (kind == hairKind) {
        float4 m = map.sample(smooth_, in.uv);
        if (m.w < .31 + .22 * dither(in.clip.xy, f.jitter.w))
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
        if (kind == clothKind || kind == sheetKind) {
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
            float salt = smoothstep(.52, .85, brokenNoise(in.uv * float2(145., 25.)) + .12 * worn);
            s.albedo *= mix(.92, 1.06, worn) * mix(.87, 1., m.w);
            s.albedo += float3(.008, .007, .006) * salt * near * (.35 + .65 * row);
            s.roughness = min(1., s.roughness + .05 * salt * near);
            s.open *= mix(.7, 1., m.w);
        } else {
            s.metal = kind == steelKind ? 1. : 0.;
        }
    }

    // Splashed up to a ragged line. Cloth soaks it up and darkens, skin only shines.
    float ragged = (brokenNoise(in.uv * (kind == skinKind ? 26. : 11.)) - .5) * .13;
    float wet = smoothstep(.03, -.03, world.y - look.finish.w - ragged);
    float drops = smoothstep(.70, .74, valueNoise(in.uv * (kind == skinKind ? 420. : 150.))) *
                  smoothstep(.55, .0, world.y - look.finish.w) * saturate(1.4 - pixel / .001);
    wet = max(wet, water.x * smoothstep(-.1, .25, water.x - brokenNoise(in.uv * 6. + 4.) * .2));
    float beads = 0.;
    if (kind == sheetKind) {
        // Water stands on neoprene in beads, and runs off towards the rim until it finds a way over.
        Beads b = waterBeads(in.uv, water.y, .35 + .65 * water.x, pixel);
        beads = b.cover;
        s.normal = relief(s.normal, t, b.slope);
        s.albedo *= mix(1., .55, beads);
    }
    if (kind == clothKind)
        s.albedo *= mix(1., .52, wet);
    else if (kind == hairKind)
        s.albedo *= mix(1., .55, water.x);
    else if (kind == skinKind)
        dark = .65;
    if (kind == skinKind && water.x > .02) {
        // Drops cling to a wet face, and now and then one runs down.
        Beads b = faceDrops(in.uv, water.y, water.x, pixel);
        s.normal = relief(s.normal, t, b.slope);
        s.roughness = mix(s.roughness, .22, wet * .7);
        drops = max(drops, b.cover);
    }
    wet = max(wet * (kind == clothKind || kind == sheetKind ? .28 : .5),
              kind == hairKind || kind == eyeKind ? 0. : max(drops * .5, beads));
    s.coat = max(s.coat, wet);
    fuzz *= 1. - wet;

    // Light spreads under skin past the edge of its own shade, so that shade is looked up a little outside it.
    float3 outside =
        in.offset + (kind == skinKind ? smoothNormal * .004 + f.sun.xyz * .006 : smoothNormal * .0015);
    float cast = farShadow(world, ridges).x * nearShadow(outside, smoothNormal, in.clip.xy, f, shadow);
    // The moving upper lid shades the cornea even when the world shadow texel spans the whole socket.
    if (kind == eyeKind)
        cast *= .62 * smoothstep(.30, -.24, in.uv.y);
    Near nigh = nearTo(in.before, f, nearLight, nearPlace);
    s.open *= nigh.open;
    cast *= nigh.sun;
    // Shade deep folds while preserving warm light close to the terminator.
    if (kind == skinKind)
        cast *= mix(.4, 1., smoothstep(.08, .61, s.open));

    float3 l = f.sun.xyz, h = normalize(l + toEye), sun = f.sunlight.rgb;
    float nl = saturate(dot(s.normal, l)), nv = max(.03, dot(s.normal, toEye));
    float3 c;
    if (kind == skinKind) {
        // Dry skin reflects less than clear varnish. The broad lobe integrates the horizon
        // over a wide cone so a cheek never carries a sharp image of the lake.
        float nh = saturate(dot(s.normal, h));
        float specular = mix(.024, .038, wet);
        float skyRough = mix(s.roughness, .20, wet);
        float3 reflected = reflect(-toEye, s.normal);
        float3 skyLight = skylight(s.normal, sh);
        float3 environment = mix(skylight(reflected, sh) / pi,
                                 roughSky(sky, reflected, skyRough, skyRough * 8.), mix(.24, .85, wet));
        float2 split = splitSum(skyRough, nv);
        float film = specular + (1. - specular) * pow(1. - saturate(dot(toEye, h)), 5.);
        c = s.albedo / pi * (sun * cast * nl * .96 + skyLight * s.open);
        c += sun * cast * nl * film * glint(s.roughness, nl, nv, nh);
        c += environment * (specular * split.x + split.y) * s.open;
    } else if (kind == hairKind) {
        // Strands shine along rings: one pale lobe, one that has been through the hair and took its colour.
        float3 strand = normalize(t.v + smoothNormal * .25);
        float tl = dot(strand, l), th = dot(strand, h), th2 = dot(normalize(strand - smoothNormal * .16), h);
        float through = sqrt(max(0., 1. - tl * tl)) * saturate(.35 + .65 * dot(smoothNormal, l));
        float first = pow(max(0., 1. - th * th), 60.), second = pow(max(0., 1. - th2 * th2), 18.);
        c = sun * cast * through * (s.albedo * 1.1 / pi + .022 * first + s.albedo * .16 * second);
        c += skylight(smoothNormal, sh) * s.open * s.albedo / pi;
    } else if (kind == eyeKind) {
        // The eyelids surround the ball. Only the central cornea reflects a clear sky.
        float opening = smoothstep(1.12, .38, length(in.uv)) * smoothstep(-.45, -.18, in.uv.y);
        float3 reflected = reflect(-toEye, smoothNormal);
        float3 irisLight = skylight(smoothNormal, sh) * s.open + sun * cast * (.18 + .82 * nl);
        c = s.albedo * irisLight / pi;
        c += sun * cast * nl * .025 * glint(.14, nl, nv, saturate(dot(smoothNormal, h))) * opening;
        // The cap cuts off the zenith. A narrow reflection of the sky remains under its rim.
        float window = smoothstep(.05, .20, reflected.y) * smoothstep(.74, .46, reflected.y);
        c += roughSky(sky, reflected, .055, 0.) * .023 * window * opening;
        // The bright opening below the peak is reflected in both corneas.
        float3 horizon = normalize(float3(toEye.x, 0., toEye.z) + float3(.0001, 0., 0.));
        float3 bright = normalize(horizon + float3(0., .32, 0.) + cross(horizon, float3(0., .26, 0.)));
        float catchlight = smoothstep(.994, .9996, dot(reflected, bright));
        c += roughSky(sky, bright, .055, 0.) * catchlight * opening * 1.12;
    } else {
        c = shade(s, toEye, cast, f, sh, sky);
    }
    if (kind == skinKind) {
        // Light that enters skin comes out a little farther on, red the farthest: shade ends turn warm and
        // soft.
        float radius = length(dfdx(smoothNormal)) + length(dfdy(smoothNormal));
        float metres = length(dfdx(in.offset)) + length(dfdy(in.offset));
        float curvature = saturate(radius / max(.00001, metres * 160.));
        float angle = dot(smoothNormal, l);
        float3 scatter = diffusion.sample(smooth_, float2(angle * .5 + .5, curvature), level(0)).rgb;
        float3 spread = mix(float3(nl), scatter, float3(.85, .50, .27));
        c += sun * s.albedo * .96 / pi * (spread - nl) * cast;
        // Ears and fingertips glow with the sun behind them.
        float behind = saturate(dot(-smoothNormal, l) * .7 + .3) * saturate(dot(-toEye, l) * .6 + .4);
        c += sun * float3(.42, .075, .028) * transmission * behind * farShadow(world, ridges).x * .20;
        c += skylight(-smoothNormal, sh) * float3(.05, .009, .004) * transmission;
        // Hollows of a face are lit by the skin around them.
        c += skylight(smoothNormal, sh) * (1. - s.open) * s.albedo * s.albedo * .35 / pi;
        // A second, sharper film of oil.
        c += sun * cast * nl * .004 * glint(s.roughness * .6, nl, nv, saturate(dot(s.normal, h)));
    }
    if (fuzz > 0.) {
        float edge = pow(saturate(1. - nv), 3.5);
        c += fuzz * edge * (s.albedo * .6 + .03) *
             (sun * cast * saturate(dot(smoothNormal, l) * .8 + .2) + skylight(smoothNormal, sh) * s.open) * .6;
    }
    c += s.albedo * nigh.bounce;
    // The lake throws light back up at anything close above it.
    float3 bounce = float3(.058, .076, .078) / pi *
                    (f.sunlight.rgb * saturate(f.sun.y) * .9 + skylight(float3(0., 1., 0.), sh));
    c += s.albedo * bounce * saturate(.5 - .5 * smoothNormal.y) * s.open * dark;
    Shaded out;
    out.color = float4(throughAir(c, in.offset, air), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}
