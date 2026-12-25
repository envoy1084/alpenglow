#include "Beads.h"
#include "Boathouse.h"
#include "DeckLight.h"
#include "Near.h"
#include "Woodlight.h"
#include "Normals.h"
#include "OwnLens.h"
#include "Skin.h"
#include "Watch.h"

struct PersonVertex {
    packed_float3 place;
    packed_short2 normal;
    packed_float2 uv;
    packed_uchar4 bones[2];
    packed_uchar4 weights[2];
    float seam; // metres to the nearest sewn edge, negative on the other panel
    // Sky seen, transmission, then: how firmly the arm keeps a sleeve out and how far, or how loosely a sleeve
    // hangs and how near it is to the cuff, or how deep a nostril is.
    packed_uchar4 open;
};

// Mirrors `PersonRenderer.Look` in Swift.
struct Look {
    float4 color;  // w: kind
    float4 trim;   // w: weave strength
    float4 finish; // roughness, weave repeats per metre, fuzz, wet line
};

enum Kind { skinKind, clothKind, hardKind, hairKind, eyeKind, steelKind, sheetKind, knitKind, dialKind };

struct PersonPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
    float4 more; // seam, open, soft, deep in a nostril or near the cuff
    float above [[clip_distance]][1];
};

struct PersonIn {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float2 uv;
    float4 more;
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

constant uint expressionShapes = 11;

struct ShapeOffset {
    packed_short3 place;
    packed_char4 normal;
};

// Mirrors `PersonRenderer.Expression` in Swift.
struct Expression {
    float4 shapes[3];
    float4 globes[2];
    uint vertices;
    float reach;
};

// Moves a point of the face from the pose it was built in.
inline void express(uint id, thread float3 &p, thread float3 &n, const device ShapeOffset *offsets,
                    constant Expression &e) {
    if (id >= e.vertices)
        return;
    float3 built = p;
    for (uint k = 0; k < expressionShapes; ++k) {
        float w = e.shapes[k / 4][k % 4];
        if (w < .002)
            continue;
        const device ShapeOffset &o = offsets[id * expressionShapes + k];
        p += float3(short3(o.place)) * (w * e.reach / 32767.);
        n += float3(char4(o.normal).xyz) * (w * 2. / 127.);
    }
    // A lid closes along straight lines, so it is lifted over the ball halfway.
    for (uint k = 0; k < 2; ++k) {
        float3 q = p - e.globes[k].xyz, rest = built - e.globes[k].xyz;
        float r = e.globes[k].w + .0004 + .0016 * smoothstep(.84, .97, -normalize(q).z);
        float far = length(q);
        if (far < r && rest.z < 0. && length(rest) > e.globes[k].w - .0002)
            p = e.globes[k].xyz + q * (r / far);
    }
}

constant uint poseKeys = 24;

// Mirrors `PersonRenderer.Folds` in Swift.
struct Folds {
    float4 near[12]; // how near the left arm is to each key pose, then the right arm
    uint start, count;
    float reach;
};

// Folds of cloth and the shape of a bent arm, blended between the key poses of the arm on that side.
inline void fold(uint id, thread float3 &p, thread float3 &n, const device ShapeOffset *offsets,
                 constant Folds &folds) {
    uint row = id - folds.start;
    if (id < folds.start || row >= folds.count)
        return;
    float right = smoothstep(-.06, .06, p.x);
    for (uint k = 0; k < poseKeys; ++k) {
        float w = mix(folds.near[k / 4][k % 4], folds.near[6 + k / 4][k % 4], right);
        if (w < .004)
            continue;
        const device ShapeOffset &o = offsets[row * poseKeys + k];
        p += float3(short3(o.place)) * (w * folds.reach / 32767.);
        n += float3(char4(o.normal).xyz) * (w * 2. / 127.);
    }
}

constant uint sleeveRings = 24, sleeveTurns = 48;

// Mirrors `PersonRenderer.sleeves` in Swift. How far the skin of an upper arm reaches from its bone.
struct Sleeve {
    float4 root, along, first, second; // root.w: the bone that carries it, along.w: length
    float reach[sleeveRings * sleeveTurns];
};

// Pushes a sleeve off the arm inside it.
inline float3 keepOut(float3 p, const device PersonVertex &v, constant Joint *bones, constant Sleeve *sleeves) {
    float firm = float(uchar4(v.open).z) / 255.;
    if (firm == 0.)
        return p;
    constant Sleeve &arm = sleeves[v.place[0] > 0.];
    Joint q = bones[uint(arm.root.w)];
    float3 q0 = 2. * (q.real.w * q.dual.xyz - q.dual.w * q.real.xyz + cross(q.real.xyz, q.dual.xyz));
    float3 local = orient({float4(-q.real.xyz, q.real.w), 0.}, p - q0) - arm.root.xyz;
    float s = dot(local, arm.along.xyz);
    float3 out = local - arm.along.xyz * s;
    float r = max(length(out), 1e-5);
    float ring = clamp(s / arm.along.w, 0., 1.) * float(sleeveRings - 1);
    float turn = atan2(dot(out, arm.second.xyz), dot(out, arm.first.xyz)) / (2. * pi);
    turn = fract(turn + 1.) * float(sleeveTurns);
    uint a = min(uint(ring), sleeveRings - 2), b = uint(turn) % sleeveTurns, c = (b + 1) % sleeveTurns;
    float2 near = float2(arm.reach[a * sleeveTurns + b], arm.reach[(a + 1) * sleeveTurns + b]);
    float2 far = float2(arm.reach[a * sleeveTurns + c], arm.reach[(a + 1) * sleeveTurns + c]);
    float2 across = mix(near, far, fract(turn));
    float skin = mix(across.x, across.y, ring - float(a)) + float(uchar4(v.open).w) / 25500.;
    return p + orient(q, out / r) * max(0., skin - r) * firm;
}

// Mirrors `PersonRenderer.Cloth` in Swift.
struct Cloth {
    float3 sway[4];
    uint kind;
};
enum ClothKind { noCloth, shortSleeve, longSleeve };

vertex PersonPoint placePerson(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                               const device PersonVertex *points [[buffer(1)]],
                               constant Joint *now [[buffer(5)]], constant Joint *before [[buffer(6)]],
                               constant Folds &folds [[buffer(8)]], constant Folds &oldFolds [[buffer(9)]],
                               const device ShapeOffset *offsets [[buffer(10)]],
                               constant Expression &expression [[buffer(11)]],
                               constant Expression &oldExpression [[buffer(12)]],
                               const device ShapeOffset *creases [[buffer(13)]],
                               constant Sleeve *sleeves [[buffer(14)]], constant Cloth &cloth [[buffer(15)]]) {
    const device PersonVertex &v = points[id];
    float3 p = v.place, old = p;
    float3 n = unfold(short2(v.normal)), ignored = n;
    express(id, p, n, offsets, expression);
    express(id, old, ignored, offsets, oldExpression);
    fold(id, p, n, creases, folds);
    fold(id, old, ignored, creases, oldFolds);
    Joint m = skinned(v, now);
    PersonPoint out;
    out.offset = moveJoint(m, p);
    float3 past = moveJoint(skinned(v, before), old);
    if (cloth.kind == longSleeve) {
        float loose = float(uchar4(v.open).z) / 255.;
        uint side = v.place[0] > 0. ? 1 : 0;
        out.offset += cloth.sway[side] * loose;
        past += cloth.sway[2 + side] * loose;
    } else if (cloth.kind == shortSleeve) {
        out.offset = keepOut(out.offset, v, now, sleeves);
        past = keepOut(past, v, before, sleeves);
    }
    out.clip = onPicture(out.offset, f);
    out.before = onLastPicture(past, f);
    out.normal = orient(m, normalize(n));
    out.uv = v.uv;
    float4 more = float4(uchar4(v.open)) / 255.;
    out.more = float4(v.seam, more.xy, cloth.kind == longSleeve ? more.w : more.z);
    out.above[0] = f.air.z > 0. ? out.offset.y + f.eye.y + .01 : 1.;
    return out;
}

vertex float4 castPerson(uint id [[vertex_id]], const device PersonVertex *points [[buffer(1)]],
                         constant ShadowView &view [[buffer(4)]], constant Joint *now [[buffer(5)]],
                         constant Folds &folds [[buffer(8)]],
                         const device ShapeOffset *creases [[buffer(13)]]) {
    float3 p = points[id].place, n = 0.;
    fold(id, p, n, creases, folds);
    float3 q = moveJoint(skinned(points[id], now), p) - view.centre.xyz;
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
    float3 iris = mix(float3(.030, .025, .015), float3(.165, .112, .058), fibre);
    iris = mix(float3(.150, .088, .036), iris, smoothstep(.17, .30, d + fibre * .06));
    iris *= mix(1., .16, smoothstep(.38, .465, d));
    iris *= smoothstep(.189, .220, d);
    float veins = smoothstep(.62, .80, brokenNoise(spot * 9. + 3.)) * smoothstep(.6, 1.2, r);
    float3 white = mix(float3(.305, .262, .241), float3(.36, .15, .115),
                       saturate(veins * .6 + smoothstep(.75, 1.5, r) * .45));
    return mix(iris, white, smoothstep(.467, .515, r));
}

fragment Shaded paintPerson(PersonIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                            constant Look &look [[buffer(2)]], device const float4 *sh [[buffer(3)]],
                            constant float4 &water [[buffer(7)]], constant Room &room [[buffer(14)]],
                            constant float4 &deck [[buffer(16)]], texture2d<float> color [[texture(0)]],
                            texture2d<float> map [[texture(1)]], texture2d<float> sky [[texture(2)]],
                            texture3d<float> air [[texture(3)]], texture2d<float> ridges [[texture(4)]],
                            depth2d_array<float> shadow [[texture(5)]], texture2d<float> pores [[texture(6)]],
                            texture2d<float> diffusion [[texture(7)]],
                            texture2d<float> nearLight [[texture(21)]],
                            texture2d<float> nearPlace [[texture(22)]],
                            texture2d<ushort> woodTiles [[texture(24)]],
                            texture2d<float> woodFloor [[texture(25)]],
                            texture3d<float> woodSky [[texture(26)]]) {
    int kind = int(look.color.w + .5);
    float3 toEye = normalize(-in.offset), smoothNormal = normalize(in.normal);
    // Seen from behind it is the inside of cloth, or the rounded edge of a shape.
    if (dot(smoothNormal, toEye) < 0.)
        smoothNormal = normalize(smoothNormal - dot(smoothNormal, toEye) * 2. * toEye);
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
    float fuzz = look.finish.z;

    float transmission = 0.;
    if (kind == skinKind) {
        float4 m = map.sample(smooth_, in.uv, bias(rebuilt));
        float4 skin = color.sample(smooth_, in.uv, bias(rebuilt));
        // Four millimetres of flesh let a third of the red through: ears and the edges of fingers, not a whole
        // hand.
        transmission = powr(in.more.z, 2.2) * smoothstep(.02, .12, skin.a);
        float3 pore = pores.sample(tiled, in.uv * 23., bias(rebuilt)).xyz;
        s.albedo = skin.rgb;
        float2 slope = (m.xy * 2. - 1.) * float2(1., -1.) + .32 * (pore.xy * 2. - 1.);
        s.normal = relief(smoothNormal, t, slope);
        s.roughness = clamp(m.z + (pore.z - .45) * .14, .28, .78);
        // Light that does get into a nostril comes back dark and red.
        s.albedo *= mix(float3(1.), float3(.22, .09, .07), in.more.w);
        // The eye sockets, the nose and the jaw model a face only if their hollows stay dark.
        s.open = pow(s.open, 1.045) * mix(.68, 1., m.w);
    } else if (kind == eyeKind) {
        float2 slant = float2(dot(toEye, t.u), dot(toEye, t.v));
        s.albedo = eyeColor(in.uv, slant);
        s.albedo *= mix(1., .62, smoothstep(.6, 1.2, abs(in.uv.x)));
        // The upper lid and its lashes shade the top of the ball.
        s.open = mix(.80, .30, smoothstep(-.28, .34, in.uv.y));
    } else if (kind == hairKind) {
        float4 m = map.sample(smooth_, in.uv, bias(rebuilt));
        // Hairs thinner than a pixel only glitter. Skin that carries them painted takes over.
        float thin = look.trim.w * smoothstep(.00016, .00034, pixel);
        if (cuts && (m.w < .31 + .22 * dither(in.clip.xy, f.jitter.w) || thin > dither(in.clip.yx, f.jitter.w)))
            discard_fragment();
        s.albedo =
            look.color.rgb * mix(.5, 1.3, m.x) * mix(float3(.62, .60, .58), float3(1.30, 1.30, 1.30), seam);
        s.open *= mix(.45, 1., in.uv.y);
    } else {
        float4 m = map.sample(tiled, in.uv * look.finish.y, bias(rebuilt));
        float strength = look.trim.w;
        s.normal = relief(smoothNormal, t, (m.xy * 2. - 1.) * strength);
        // Past the seam lies the other panel.
        float side = smoothstep(-.0008 - pixel * .5, .0008 + pixel * .5, seam);
        s.albedo = mix(look.trim.rgb, look.color.rgb, side);
        s.roughness = clamp(s.roughness * mix(.85, 1.1, m.z), .05, 1.);
        if (kind == clothKind || kind == sheetKind || kind == knitKind) {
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
            if (kind != knitKind)
                s.albedo += float3(.008, .007, .006) * salt * near * (.35 + .65 * row);
            s.roughness = min(1., s.roughness + .05 * salt * near);
            s.open *= mix(.7, 1., m.w);
            if (kind == knitKind) {
                // Mottled yarn: pale and dark fibres lie side by side along each course.
                float yarn = valueNoise(in.uv * float2(2300., 520.)) - .5 +
                             .5 * (valueNoise(in.uv * float2(1100., 260.) + 7.) - .5);
                s.albedo *= 1. + .42 * yarn * saturate(1.5 - pixel / .0007);
            }
        } else {
            s.metal = kind == steelKind ? 1. : 0.;
            if (kind == dialKind)
                s.albedo = mix(s.albedo, float3(.58, .67, .55), watchHands(in.uv, deck.w, pixel));
        }
    }

    // Splashed up to a ragged line. Cloth soaks it up and darkens, skin only shines.
    float ragged = (brokenNoise(in.uv * (kind == skinKind ? 26. : 11.)) - .5) * .13;
    float wet = smoothstep(.03, -.03, world.y - look.finish.w - ragged);
    float splash = smoothstep(.55, .0, world.y - look.finish.w);
    float drops = kind == skinKind ? 0.
                                   : max(beadLayer(in.uv, .0052, .34, pixel).cover,
                                         beadLayer(in.uv + 2.3, .0026, .30, pixel).cover) *
                                         splash * saturate(1.4 - pixel / .001);
    wet = max(wet, water.x * smoothstep(-.1, .25, water.x - brokenNoise(in.uv * 6. + 4.) * .2));
    // Cloth drinks from the cuff up, farther along some threads than along others.
    if (kind == clothKind && in.more.w > 0.) {
        float line = 1. - water.z + .16 * (brokenNoise(in.uv * float2(38., 11.)) - .5);
        wet = max(wet, smoothstep(line - .015, line + .03, in.more.w) * step(.01, water.z));
    }
    float beads = 0.;
    if (kind == sheetKind) {
        // Water stands on neoprene in beads, and runs off towards the rim until it finds a way over.
        Beads b = waterBeads(in.uv, water.y, .35 + .65 * water.x, pixel);
        beads = b.cover;
        s.normal = relief(s.normal, t, b.slope);
        s.albedo *= mix(1., .55, beads);
    }
    if (kind == knitKind) {
        // Knitwear drinks drops. They leave dark spots that never shine.
        wet = max(wet, drops * .7);
        drops = 0.;
    }
    if (kind == clothKind || kind == knitKind)
        s.albedo *= mix(1., .52, wet);
    else if (kind == hairKind)
        s.albedo *= mix(1., .55, water.x);
    if (kind == skinKind && max(water.x, splash) > .02) {
        // Drops cling to wet skin, and now and then one runs down.
        Beads b = faceDrops(in.uv, water.y, max(water.x, .18 * splash), pixel);
        // The skin under a drop keeps its own shape, only the light on the drop bends.
        s.normal = relief(s.normal, t, b.slope * .35);
        s.roughness = mix(s.roughness, .22, wet * .7);
        drops = max(drops, b.cover);
    }
    wet = max(wet * (kind == knitKind                         ? .06
                     : kind == clothKind || kind == sheetKind ? .28
                                                              : .5),
              kind == hairKind || kind == eyeKind ? 0. : max(drops * .5, beads));
    s.coat = max(s.coat, wet);
    fuzz *= 1. - wet;

    // Light spreads under skin past the edge of its own shade, so that shade is looked up a little outside it.
    float3 outside =
        in.offset + (kind == skinKind ? smoothNormal * .004 + f.sun.xyz * .006 : smoothNormal * .0015);
    float cast = farShadow(world, ridges).x * nearShadow(outside, smoothNormal, in.clip.xy, f, shadow);
    // The shadow map cannot see into a nostril.
    if (kind == skinKind)
        cast *= 1. - in.more.w;
    // The moving upper lid shades the cornea even when the world shadow texel spans the whole socket.
    if (kind == eyeKind)
        cast *= .62 * smoothstep(.30, -.24, in.uv.y);
    Near nigh = nearTo(in.before, f, nearLight, nearPlace);
    DeckLight under = deckLight(in.offset, s.normal, deck.rgb, farShadow(world, ridges).x, f, sh);
    float open = s.open * nigh.open;
    Shelter shelter = shelterAt(world, Woodlight{woodTiles, woodFloor, woodSky});
    float3 leaves = leafLight(shelter.roof(), world.y, f, sh) * open * farShadow(world, ridges).x;
    open *= shelter.open(s.normal);
    s.open = open * (1. - under.hidden);
    cast *= nigh.sun;

    float3 l = f.sun.xyz, h = normalize(l + toEye), sun = f.sunlight.rgb;
    float nl = saturate(dot(s.normal, l)), nv = max(.03, dot(s.normal, toEye));
    float3 c;
    if (kind == skinKind) {
        float turn = length(dfdx(smoothNormal)) + length(dfdy(smoothNormal));
        float metres = length(dfdx(in.offset)) + length(dfdy(in.offset));
        SkinLight k;
        k.toEye = toEye;
        k.smoothNormal = smoothNormal;
        k.cast = cast;
        // The sun that comes out on this side went in a few centimetres farther up its rays.
        k.behind = transmission < .03 ? 0.
                                      : farShadow(world, ridges).x *
                                            nearShadow(in.offset + f.sun.xyz * .045, 0., in.clip.xy, f, shadow);
        k.wet = wet;
        k.transmission = transmission;
        k.curvature = saturate(turn / max(.00001, metres * 160.));
        c = skinShade(s, k, f, sh, sky, diffusion);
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
        float catchlight = smoothstep(.976, .990, dot(reflected, bright));
        c += roughSky(sky, bright, .055, 0.) * catchlight * opening * 1.12;
    } else {
        c = shade(s, toEye, cast, f, sh, sky);
    }
    if (fuzz > 0.) {
        float edge = pow(saturate(1. - nv), 3.5);
        c += fuzz * edge * (s.albedo * .6 + .03) *
             (sun * cast * saturate(dot(smoothNormal, l) * .8 + .2) + skylight(smoothNormal, sh) * s.open) * .6;
    }
    // Both know the deck in view, so the stronger one counts and not their sum. The fingers and the shaft keep
    // a part of it from the hand.
    c += s.albedo * (max(nigh.bounce, under.glow * open) * .6 + leaves);
    c = onSlip(c, s, in.offset, toEye, room);
    Shaded out;
    out.color = float4(throughAir(c, in.offset, air), 1.);
    out.motion = lensMotion(in.clip.xy, in.before, f);
    return out;
}
