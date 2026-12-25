#include "Boathouse.h"
#include "Caustics.h"
#include "Droplets.h"
#include "Near.h"
#include "Models.h"
#include "OwnLens.h"
#include "Waterline.h"
#include "Wear.h"
#include "Woodlight.h"

// The deck lines have no paint, so `accent` tells how far out and down the slack one hangs, now and a frame
// ago. It runs along the left edge between its fittings at 1.42 and 1.08 m before the seat.
inline float3 slack(float3 at, float2 hang, constant Item &item) {
    if (item.paint.w > 0. || at.x > -.125 || at.z < -1.42 || at.z > -1.08)
        return 0.;
    float middle = sin(pi * (at.z + 1.42) / .34);
    return float3(-hang.x, -hang.y, 0.) * middle * middle;
}

vertex ModelPoint placeModel(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                             const device ModelVertex *points [[buffer(1)]],
                             constant Item &item [[buffer(2)]]) {
    ModelVertex v = points[id];
    float3 p = float3(v.place);
    ModelPoint out;
    out.offset = (item.now * float4(p + slack(p, item.accent.xy, item), 1.)).xyz;
    out.clip = onPicture(out.offset, f);
    out.before = onLastPicture((item.before * float4(p + slack(p, item.accent.zw, item), 1.)).xyz, f);
    out.normal = (item.now * float4(unfold(short2(v.normal)), 0.)).xyz;
    out.uv = v.uv;
    out.above[0] = f.air.z > 0. ? out.offset.y + f.eye.y + .01 : 1.;
    return out;
}

// Water that ran over the fore deck. Stations as in DeckWater.swift, bow first.
struct DeckWater {
    float film;  // metres
    float damp;  // 0 to 1
    float3 lean; // of its surface, in the boat's axes
};

DeckWater deckWater(float3 at, float up, constant Item &item, float time) {
    float s = clamp((at.z + 2.) / .21 - .5, 0., 6.999);
    int i = int(s), j = i + 1;
    DeckWater w;
    w.film = mix(item.film[i / 4][i % 4], item.film[j / 4][j % 4], fract(s));
    w.damp = mix(item.damp[i / 4][i % 4], item.damp[j / 4][j % 4], fract(s));
    w.lean = 0.;
    if (w.damp < .001 || at.z > -.3)
        return {0., 0., float3(0.)};
    float level = smoothstep(-.1, .35, up), ragged = brokenNoise(at.xz * float2(23., 11.));
    w.damp = level * smoothstep(ragged * .8, ragged * .8 + .15, w.damp);
    // The sheet slides aft and thins to ropes over the camber.
    float2 flow = float2(at.x * 34., at.z * 15. - time * 9.);
    float here = valueNoise(flow), side = valueNoise(flow + float2(.35, 0.)),
          aft = valueNoise(flow + float2(0., .35));
    w.film *= level * (.25 + 1.5 * here);
    w.lean = float3(here - side, 0., here - aft) * 1.3;
    return w;
}

// How much of the second colour a place on the boat has. `at` is in the boat's axes.
float patternShare(float3 at, float edge, int pattern) {
    float side = abs(at.x), end = abs(at.z);
    // Half the width of the deck, from the lines of the hull.
    float half_ = .325 * sqrt(max(0., 1. - pow(end / 2.15, 2.4)));
    float d = -1.;
    if (pattern == 1)
        d = .032 - side;
    else if (pattern == 2)
        d = end - 1.48;
    else if (pattern == 3) {
        float v = at.z < 0. ? -at.z - 1.02 + side * 1.1 : at.z - 1.32 + side * 1.1;
        d = max(min(v, .16 - v), min(v - .24, .30 - v));
    } else if (pattern == 4)
        d = min(side - half_ * .74, 1.70 - end); // The ends are too slim for an edge of their own.
    else if (pattern == 5)
        return smoothstep(-1.2, 1.5, at.z);
    return smoothstep(-edge, edge, d);
}

// Lacquer and water lie smooth over the weave of a paddle, and drops stand on it. Returns how wet it is.
inline float paddleWater(float3 offset, float3 n, constant Item &item, float wet, float dry, float pixel,
                         thread Surface &s) {
    float3 along = normalize(item.now[0].xyz), up = normalize(item.now[1].xyz), side = cross(along, up);
    float3 p = offset - item.now[3].xyz;
    float3 at = float3(dot(p, along), dot(p, up), dot(p, side));
    float3 girth = normalize(cross(along, n));
    // Round the shaft the drops follow its girth, on a blade they lie on its face.
    bool tube = length(at.yz) < .021 && abs(at.x) < .66;
    float across = tube ? atan2(at.z, at.y) * .0145 : dot(p, girth);
    float3 drop = dropletsOn(float2(across, abs(at.x)), .62 * smoothstep(.10, -.02, dry), pixel);
    s.normal = normalize(mix(s.normal, n, .94 * max(wet, saturate(item.finish.x))));
    s.normal = normalize(s.normal + (girth * drop.x + along * sign(at.x) * drop.y) * drop.z);
    return max(wet * .75, drop.z);
}

// Rain on the boat: beads at first, then a film in the hollows that the next drops ring. Cord and cloth drink
// it.
inline void rainOnDeck(float3 at, float3 n, float pixel, bool shell, constant Frame &f, thread Surface &s) {
    float soak = f.squall.z, up = (f.boat * float4(n, 0.)).y, level = smoothstep(-.05, .45, up);
    bool smooth = shell || s.coat > .1 || s.roughness < .42;
    if (!smooth) {
        s.albedo *= mix(1., .55, soak * (.4 + .6 * level));
        s.roughness = mix(s.roughness, .34, soak * level * .8);
        s.coat = max(s.coat, soak * level * .45);
    }
    float hollow = brokenNoise(at.xz * float2(13., 7.) + 3.);
    float film =
        level * smoothstep(1.05 - .62 * soak, 1.25 - .62 * soak, hollow + .25 * smoothstep(.8, 1., up));
    float3 drop =
        dropletsOn(at.xz, (smooth ? .95 : .4) * smoothstep(0., .4, soak) * level * (1. - film), pixel);
    float2 lean = drop.xy * drop.z;
    // Each drop that falls into the film leaves one ring, gone in a third of a second.
    if (film > 0. && f.air.w > 0. && pixel < .003) {
        float2 p = at.xz / .034, cell = floor(p);
        float beat = f.eye.w * 1.9 + hash(cell) * 9., age = fract(beat), luck = hash(cell + floor(beat) * 1.7);
        float2 d = p - cell - .5 - (hash2(cell + floor(beat)) - .5) * .5;
        float r = length(d), front = age * 1.1, ring = exp(-pow((r - front) * 14., 2.)) * exp(-age * 5.);
        lean += d / max(r, .05) * ring * step(luck, .15 + .5 * f.air.w) * film * 1.4;
    }
    s.normal = normalize(mix(s.normal, n, film * .9) + (float4(lean.x, 0., lean.y, 0.) * f.boat).xyz);
    float water = max(film, drop.z);
    s.roughness = mix(s.roughness, .05, water);
    s.coat = max(s.coat, water);
}

// What the blades and the shaft shed at every stroke stands in beads by the cockpit, most of it off to the
// sides.
inline void dripsOnDeck(float3 at, float3 n, float pixel, constant Frame &f, thread Surface &s) {
    float up = (f.boat * float4(n, 0.)).y, side = abs(at.x);
    float place =
        smoothstep(-1.45, -.75, at.z) * smoothstep(.75, .25, at.z) * (.35 + .65 * smoothstep(.05, .22, side));
    float amount = .9 * f.squall.w * place * smoothstep(.2, .7, up);
    if (amount < .01)
        return;
    float3 drop = dropletsOn(at.xz, amount, pixel);
    s.normal = normalize(s.normal + (float4(drop.x, 0., drop.y, 0.) * f.boat).xyz * drop.z);
    s.roughness = mix(s.roughness, .05, drop.z);
    s.coat = max(s.coat, drop.z);
}

fragment Shaded paintModel(
    ModelIn in [[stage_in]], constant Room &room [[buffer(14)]], bool front [[front_facing]],
    constant Frame &f [[buffer(0)]], constant Item &item [[buffer(2)]], device const float4 *sh [[buffer(3)]],
    texture2d<float> color [[texture(0)]], texture2d<float> surface [[texture(1)]],
    texture2d<float> sky [[texture(2)]], texture3d<float> air [[texture(3)]],
    texture2d<float> ridges [[texture(4)]], depth2d_array<float> shadow [[texture(5)]],
    texture2d<float> caustics [[texture(20)]], texture2d<float> nearLight [[texture(21)]],
    texture2d<float> nearPlace [[texture(22)]], texture2d<ushort> woodTiles [[texture(24)]],
    texture2d<float> woodFloor [[texture(25)]], texture3d<float> woodSky [[texture(26)]]) {
    modelCoverage(item.glow.w, in.clip.xy, f);
    float4 map = surface.sample(tiled, in.uv, bias(rebuilt));
    float3 n = normalize(in.normal), toEye = normalize(-in.offset);
    if (dot(n, toEye) < 0. && !front)
        n = -n;
    float3 world = in.offset + f.eye.xyz;
    Surface s;
    s.albedo = color.sample(tiled, in.uv, bias(rebuilt)).rgb;
    float3 aboard = (f.boat * float4(in.offset, 1.)).xyz;
    if (item.paint.w > 0.) {
        float share = patternShare(aboard, max(.0008, fwidth(aboard.x) + fwidth(aboard.z)), int(item.accent.w));
        s.albedo = max3(s.albedo.r, s.albedo.g, s.albedo.b) * item.paint.w *
                   mix(item.paint.rgb, item.accent.rgb, share);
    } else
        s.albedo *= item.tint.rgb;
    s.normal = mapNormal(n, in.offset, in.uv, (map.xy * 2. - 1.) * item.finish.w);
    s.roughness = clamp(map.z * item.finish.z, .05, 1.);
    s.metal = item.tint.w;
    s.open = map.w;
    s.leaf = 0.;
    bool enamel = item.finish.x == 4.;
    s.coat = enamel ? .32 : saturate(abs(item.finish.x));
    // Splashed up to a ragged line above the water. A paddle is wet from its blades in to the drip rings
    // instead.
    bool held = item.finish.y < 0. && item.finish.y > -5.;
    float dry = held ? -item.finish.y - abs(dot(in.offset - item.now[3].xyz, normalize(item.now[0].xyz)))
                     : world.y - item.finish.y;
    bool shell = item.paint.w > 0.;
    if (shell && length_squared(in.offset) < 100.)
        season(aboard, n, length(in.offset) * f.up.w, f, s);
    if (enamel)
        plated(in.uv, world.y, in.offset, length(in.offset) * f.up.w, s);
    dry -= ((shell ? brokenNoise(float2(aboard.z * 7., aboard.y * 3. + f.eye.w * .35))
                   : brokenNoise(in.uv * 37.)) -
            .5) *
           .05;
    float wet = smoothstep(.03, -.03, held ? min(dry, world.y) : dry);
    // Beads cling above the edge of the film.
    if (shell) {
        float3 up = (f.boat * float4(n, 0.)).xyz;
        bool flank = abs(up.x) > .6;
        float2 on = flank ? aboard.zy : aboard.xz;
        float3 drop = length(in.offset) < 5.
                          ? dropletsOn(on, .75 * smoothstep(.16, .0, dry), length(in.offset) * f.up.w)
                          : 0.;
        drop.z *= 1. - wet;
        float3 lean = flank ? float3(0., drop.y, drop.x) : float3(drop.x, 0., drop.y);
        s.normal = normalize(s.normal + (float4(lean, 0.) * f.boat).xyz * drop.z);
        wet = max(wet, drop.z);
    } else if (held)
        wet = paddleWater(in.offset, n, item, wet, dry, length(in.offset) * f.up.w, s);
    else
        wet = max(wet, smoothstep(.70, .78, valueNoise(in.uv * 610.)) * smoothstep(.12, 0., dry));
    // Splash remains on the bottom boards between the ribs.
    if (item.finish.x < 0. && world.y < .20) {
        float pooled = smoothstep(.38, .67, brokenNoise(in.uv * 7.)) * smoothstep(.20, .065, world.y);
        wet = max(wet, pooled * saturate(n.y));
    }
    // Piles, walls and steps that stand in the lake have the same foot as the stones beside them.
    if (item.finish.y < -9.9 && world.y < 1. && world.y > -4.) {
        Foot foot = waterline(world.xz, world.y, brokenNoise(in.uv * 23.), map.z, f);
        s.albedo = stained(s.albedo, foot, .55, world.y);
        s.roughness = mix(s.roughness, .3, foot.wet * step(0., world.y));
        s.coat = max(s.coat, foot.wet * .4 * step(0., world.y));
    }
    // Wood and cloth drink water and darken. Gelcoat and paint only turn glossier.
    s.albedo *= mix(1., mix(.7, .985, smoothstep(.1, .3, s.coat)), wet);
    s.roughness = mix(s.roughness, min(s.roughness, held ? .2 : .12), wet);
    s.coat = max(s.coat, wet);
    DeckWater deck = deckWater(aboard, (f.boat * float4(n, 0.)).y, item, f.eye.w);
    if (deck.damp > 0.) {
        // Water running off sideways draws its froth out into threads.
        float sheet = smoothstep(.0006, .003, deck.film),
              froth = smoothstep(.52, .95, brokenNoise(aboard.xz * float2(17., 74.))) *
                      (.5 + .5 * valueNoise(aboard.xz * 420.));
        s.albedo = mix(s.albedo * mix(1., mix(.72, .96, smoothstep(.1, .3, s.coat)), deck.damp), float3(.75),
                       .5 * froth * smoothstep(.006, .018, deck.film));
        s.roughness = mix(mix(s.roughness, .16, deck.damp * .85), .04, sheet);
        s.coat = max(s.coat, max(deck.damp * .8, sheet));
        // `f.boat` only turns and moves, so its transpose turns back.
        s.normal = normalize(mix(s.normal, n, sheet) + (float4(deck.lean, 0.) * f.boat).xyz * sheet);
    }
    if (f.squall.z > 0. && abs(aboard.x) < .5 && abs(aboard.z) < 2.8 && aboard.y > -.1 && !held)
        rainOnDeck(aboard, n, length(in.offset) * f.up.w, shell, f, s);
    if (f.squall.w > 0. && shell && aboard.y > -.1)
        dripsOnDeck(aboard, n, length(in.offset) * f.up.w, f, s);
    // The sky's light from below is the lake's green. Under an awning or a balcony lie boards instead.
    s.albedo *=
        mix(float3(1.), float3(1.32, .80, .86), smoothstep(-.1, -.7, n.y) * smoothstep(1.4, 3.2, world.y));
    float lit = farShadow(world, ridges).x * nearShadow(in.offset, n, in.clip.xy, f, shadow);
    float range = length(in.offset);
    Near nigh = nearTo(in.before, f, nearLight, nearPlace);
    s.open *= nigh.open;
    lit *= nigh.sun;
    Shelter shelter = shelterAt(world, Woodlight{woodTiles, woodFloor, woodSky});
    float3 under = leafLight(shelter.roof(), world.y, f, sh) * s.open * farShadow(world, ridges).x;
    s.open *= shelter.open(s.normal);
    float3 c = shade(s, toEye, lit * causticSun(world, range, f, caustics), f, sh, sky);
    c += s.albedo * (1. - s.metal) * under;
    if (item.finish.x > 1. && !enamel) {
        float3 r = reflect(-toEye, s.normal);
        float edge = .075 + .925 * pow(1. - saturate(dot(s.normal, toEye)), 5.);
        if (item.finish.x > 2.) {
            float3 light = skylight(n, sh) * s.open + f.sunlight.rgb * lit * saturate(dot(n, f.sun.xyz));
            float seed = fract(floor(in.uv.x) * .731);
            float lamp = smoothstep(.05, -.09, f.day.y) * .017;
            c = roomBehind(fract(in.uv), -toEye, n, seed, light, lamp);
        }
        c = mix(c, mirroredView(r, f, sh, sky), edge * s.open);
    }
    c += s.albedo * (1. - s.metal) * nigh.bounce;
    c += s.albedo * (1. - s.metal) * rippleLight(world, s.normal, range, f, caustics) *
         farShadow(world, ridges).x;
    if (world.y < 0.)
        c *= exp(float3(.30, .115, .105) * world.y);
    c = onSlip(c, s, in.offset, toEye, room);
    if (item.glow.g < 0.)
        c += item.glow.r * flameInGlass(in.offset, toEye, (item.now * float4(item.accent.xyz, 1.)).xyz,
                                        normalize(item.now[1].xyz), item.accent.w, f);
    else
        c += s.albedo * item.glow.rgb;
    Shaded out;
    out.color = float4(throughAir(c, in.offset, air), 1.);
    out.motion = lensMotion(in.clip.xy, in.before, f);
    return out;
}

vertex float4 castModel(uint id [[vertex_id]], const device ModelVertex *points [[buffer(1)]],
                        constant Item &item [[buffer(2)]], constant ShadowView &view [[buffer(4)]]) {
    float3 p = float3(points[id].place);
    float3 q = (item.now * float4(p + slack(p, item.accent.xy, item), 1.)).xyz - view.centre.xyz;
    return onShadow(q, view);
}
