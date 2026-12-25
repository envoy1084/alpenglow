#include "Boathouse.h"
#include "Caustics.h"
#include "Models.h"
#include "Waterline.h"

struct Timber {
    packed_float3 place;
    packed_short2 normal;
    packed_float2 uv;
    packed_ushort2 chart;
    uchar4 tone;
};

struct Piece {
    float4x4 hinge, before;
    float4 tint, surface;
};

struct RoomPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset, normal;
    float4 coords, tone;
    float above [[clip_distance]][1];
};

struct RoomIn {
    float4 clip [[position]];
    float4 before;
    float3 offset, normal;
    float4 coords, tone;
};

vertex RoomPoint placeBoathouse(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                                device const Timber *points [[buffer(1)]], constant Piece &item [[buffer(2)]],
                                constant Room &room [[buffer(14)]]) {
    Timber t = points[id];
    float4 p = float4(float3(t.place), 1.);
    RoomPoint out;
    float4 now = item.hinge * p, last = item.before * p;
    if (item.surface.z < 0.) {
        // Each line stays fixed to the planks at one end.
        int end = p.y < -1. ? 1 : 0;
        float weight = saturate(end ? (1.62 - p.x) / 1.35 : (p.x + 1.62) / 1.78);
        now += weight * room.ends[end];
        last += weight * room.before[end];
    }
    out.offset = (room.axes * now).xyz;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * (room.axes * last);
    out.normal = (room.axes * (item.hinge * float4(unfold(short2(t.normal)), 0.))).xyz;
    out.tone = float4(t.tone) / float4(128., 128., 128., 255.);
    out.coords = float4(float2(t.uv) * item.tint.w, float2(t.chart) / 65535.);
    out.above[0] = f.air.z > 0. ? out.offset.y + f.eye.y + .01 : 1.;
    return out;
}

vertex float4 castBoathouse(uint id [[vertex_id]], device const Timber *points [[buffer(1)]],
                            constant Piece &item [[buffer(2)]], constant ShadowView &view [[buffer(4)]],
                            constant Room &room [[buffer(14)]]) {
    float4 p = room.axes * item.hinge * float4(float3(points[id].place), 1.);
    return onShadow(p.xyz - view.centre.xyz, view);
}

constant float3 tableCentre = float3(-2.62, -1.75, 1.22);

inline float4 onCarving(float3 p, constant Room &room) {
    float3 z = normalize(room.sun.xyz);
    float3 x = normalize(cross(float3(0., 0., 1.), z)), y = cross(z, x);
    // A low pendant is close enough that its rays diverge across the whole map.
    float3 d = p - tableCentre - room.sun.xyz;
    float r = length(d);
    return float4(float2(dot(d, x), dot(d, y)) / r, 1. - r * .32, 1.);
}

vertex float4 carveShadow(uint id [[vertex_id]], device const Timber *points [[buffer(1)]],
                          constant Room &room [[buffer(14)]]) {
    return onCarving(float3(points[id].place), room);
}

constant float3 tableUp = float3(0., -.292372, .956305);

// Clouds small enough for the table, and the shade they throw. They drift up the lake.
inline float tableCloud(float2 uv, float time, float cover) {
    float2 at = uv * float2(9., 5.) - time * float2(.05, .012);
    float puff = brokenNoise(at) * .65 + brokenNoise(at * 2.7 + 9.) * .35;
    return smoothstep(.72 - .55 * cover, .92 - .5 * cover, puff);
}

inline float3 carving(float3 p, float3 v, float3 n, float2 uv, float3 wood, float time, constant Room &room,
                      texture2d<float> bed, depth2d<float> peaks, float3 outside) {
    float3 d = p - tableCentre;
    float height = dot(d, tableUp);
    float layer = round((height - .006) / .00881);
    float3 oak = wood * float3(1.7, 1.95, 2.3) * (.72 + .4 * hash(float2(layer, 5.)));
    float3 resin = bed.sample(smooth_, uv, bias(rebuilt)).rgb * float3(.85, .74, .65);
    float lake = smoothstep(.001, -.003, height) * step(.0, min(min(uv.x, uv.y), min(1. - uv.x, 1. - uv.y)));
    // In autumn the larches and beeches of the slopes glow, and the high ground bleaches.
    float wooded = smoothstep(.004, .02, height) * smoothstep(.115, .07, height);
    oak *= mix(float3(1.), mix(float3(1.12, 1.04, .9), float3(1.25, .70, .34), wooded), room.table.w * .8);
    float3 pigment = mix(oak, resin, lake);
    float wet = room.table.z * step(.5, saturate(dot(n, tableUp)) + lake);
    pigment *= 1. - .42 * wet * (1. - lake);
    float cover = room.sun.w * room.table.y, shine = 0.;
    float power = room.sun.w > 0. ? 1. : room.lamps.x;
    float3 light = outside * .003;
    // The boat lamp catches the near slopes even when the light above the table is off.
    float3 across = pendants[1] - p;
    light += amber * room.lamps.y * spotAt(across) * .09 * saturate(dot(n, normalize(across)));
    if (power > 0.) {
        constexpr sampler compare(filter::linear, compare_func::greater_equal, address::clamp_to_edge);
        float3 q = onCarving(p, room).xyz;
        float visibility = 0.;
        for (int i = 0; i < 6; i++) {
            float2 coord = q.xy * float2(.5, -.5) + .5 + disc[2 * i] * .0015;
            visibility += peaks.sample_compare(compare, coord, q.z + .0012) / 6.;
        }
        float3 l = normalize(room.sun.xyz - d);
        if (cover > .02)
            visibility *= 1. - .82 * tableCloud(uv, time, cover) * smoothstep(.02, .2, cover);
        float3 tint = room.sun.w > 0.
                          ? mix(float3(1., .51, .29), float3(1., .91, .75), smoothstep(.3, 1.5, room.sun.z))
                          : amber;
        float3 direct = tint * (.027 + visibility * saturate(dot(n, l)));
        float3 fill = float3(.105, .115, .165) * (.32 + .68 * saturate(n.z));
        float pool =
            room.sun.w > 0. ? 2.20 / max(.50, distance_squared(room.sun.xyz, d)) : spotAt(room.sun.xyz - d);
        if (room.sun.w == 0.)
            power *= .032;
        if (room.sun.w > 0.)
            // The film opens up for the dusk in the doorway, and the lamp has to step back with it.
            power *= 1.6 * (1. - .8 * room.table.z) * pow(room.settings.y / 32., .75);
        light += power * (direct * pool + fill);
        shine = power * pool * visibility * wet * pow(saturate(dot(n, normalize(l + v))), 90.) * .1;
    }
    float edge = min(min(uv.x, uv.y), min(1. - uv.x, 1. - uv.y));
    // Sawn through, the mountains show their layers. From above that edge is only a thin dark line.
    float upright = 1. - smoothstep(.3, .6, abs(dot(n, tableUp)));
    if (edge < .0008 && upright > 0. && dot(v, tableUp) < .75) {
        float groove = .62 + .38 * smoothstep(.0, .22, abs(fract((height - .006) / .00881) - .5));
        light += amber * (room.lamps.y * .0032 + room.lamps.x * .02) + outside * .006;
        return pigment * light * groove * upright;
    }
    float3 c = (pigment * light + shine * float3(1., .9, .75)) * mix(.031, 1., smoothstep(.0001, .0015, edge)) +
               lake * outside * .01 * pow(1. - saturate(dot(n, v)), 4.);
    float mist = room.sun.w * max(room.table.x, room.table.z * .3);
    if (mist > .01) {
        // It lies on the lake and fills the valley, thinner towards its ragged top.
        float2 at = uv * float2(7., 4.) - time * float2(.02, .006);
        float ragged = brokenNoise(at) * .6 + brokenNoise(at * 3.1 + 4.) * .4;
        float deep = max(0., .012 + .05 * ragged - height) / max(.3, dot(v, tableUp));
        float veil =
            .8 * (1. - exp(-deep * 26. * mist * smoothstep(.25, .7, ragged))) * smoothstep(0., .03, edge);
        c = mix(c, light * float3(.30, .33, .37), veil);
    }
    return c;
}

fragment Shaded paintBoathouse(RoomIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                               constant Piece &item [[buffer(2)]], device const float4 *sh [[buffer(3)]],
                               constant Room &room [[buffer(14)]], texture2d<float> sky [[texture(0)]],
                               texture3d<float> air [[texture(1)]], texture2d<float> ridges [[texture(2)]],
                               depth2d_array<float> shadow [[texture(3)]],
                               texture2d<float> lamps [[texture(4)]], texture2d<float> daylight [[texture(5)]],
                               texture2d<float> bed [[texture(6)]], depth2d<float> peaks [[texture(7)]],
                               texture2d<float> colour [[texture(8)]], texture2d<float> surface [[texture(9)]],
                               texture2d<float> caustics [[texture(20)]]) {
    modelCoverage(item.surface.w, in.clip.xy, f);
    int kind = int(item.surface.x);
    float3 world = in.offset + f.eye.xyz, p = roomPoint(in.offset, room);
    float3 toEye = normalize(-in.offset);
    float3 normal = normalize(in.normal);
    if (kind == 9)
        normal = normalize(cross(dfdy(in.offset), dfdx(in.offset)));
    if (dot(normal, toEye) < 0.)
        normal = -normal;
    float2 uv = in.coords.xy;
    bool mapped = item.surface.z > 0.;
    float3 base = item.tint.rgb * in.tone.rgb;
    float4 map = float4(.5, .5, .58, 0.);
    if (kind == 9) {
        // On the cut edges the survey coordinates collapse to a line. Run the grain across the strata.
        float3 local = roomDirection(normal, room);
        float height = dot(p - tableCentre, tableUp);
        float2 cut = float2(uv.x + uv.y, height);
        base *= colour.sample(tiled, abs(local.z) < .5 ? cut : uv, bias(rebuilt)).rgb;
    } else if (mapped) {
        base *= colour.sample(tiled, uv, bias(rebuilt)).rgb;
        map = surface.sample(tiled, uv, bias(rebuilt));
    }
    float3 ns = mapped && kind != 9
                    ? mapNormal(normal, in.offset, uv, (map.xy * 2. - 1.) * (kind < 4 ? .48 : 1.))
                    : normal;
    float3 n = roomDirection(ns, room), v = roomDirection(toEye, room);
    float metal = kind == 5 ? 1. : kind == 4 ? .68 : map.a;
    float rough = kind == 5 ? .2 : clamp(map.z * (kind == 1 ? .91 : 1.), .11, .95);
    bool timber = kind < 4;
    if (timber && in.tone.a < .5) {
        float rings = sin(length(fract(uv) - .5) * 340. + brokenNoise(uv * 45.) * 4.);
        base *= .82 + .22 * rings;
    }
    if (kind == 6) {
        // Three strands wind around the tube. Fade them before they cover less than two pixels.
        float phase = uv.x * (item.surface.z < 0. ? 95. : 550.) - 3. * uv.y;
        float laid = sin(phase * 2. * pi) * smoothstep(.5, .16, fwidth(phase));
        base *= .77 + .31 * laid + .12 * brokenNoise(uv * float2(2300., 24.));
    }
    float range = length(in.offset);
    float3 outside = skylight(float3(0., 1., 0.), sh) / pi;
    float3 c = 0.;
    if (kind == 10 && item.surface.w < 0.) {
        c = amber * item.surface.y * .042;
    } else if (kind == 9) {
        c = carving(p, v, n, uv, base, f.eye.w, room, bed, peaks, outside);
    } else {
        float3 outward = roomDirection(normal, room);
        bool exposed = kind == 2 || (abs(p.x) > 3.70 && p.x * outward.x > 1.) ||
                       (p.y > 1.59 && outward.y > .45) || (p.y < -8.19 && outward.y < -.45) ||
                       (kind == 3 && p.y > 1.7) ||
                       (kind == 0 && p.z > 2.72 && outward.z > .6 && p.z + .51 * abs(p.x) > 4.92);
        if (kind == 3)
            exposed = p.y > 1.68 || outward.y > .15;
        if (exposed || item.surface.w < 0.) {
            float2 far = farShadow(world, ridges);
            float lit = nearShadow(in.offset, normal, in.clip.xy, f, shadow) * far.x;
            float stain = brokenNoise(float2(p.x + p.y, p.z * .22) * 7.);
            base *= mix(.64, 1.13, stain);
            if (timber) {
                // Sun and rain turn the boards grey. Where waves keep them wet, a dark film of algae grows.
                float grey = dot(base, float3(.25, .62, .13)),
                      low = smoothstep(.62, .08, p.z - .3 * stain + .12);
                base = mix(base, float3(grey), mix(.48 + .22 * stain, .88, smoothstep(1.3, .5, p.z)));
                base *= mix(float3(1.), float3(.42, .47, .33), low);
                if (!mapped) {
                    float grain = brokenNoise(float2(p.x + p.y, p.z * .1) * 19.);
                    base *= kind == 2 ? float3(.74, .86, .99) : float3(.64, .78, .91);
                    base *= .72 + .53 * grain;
                }
                float eave = 5.05 - .51 * abs(p.x) - p.z;
                if (kind != 2)
                    base *= .67 * mix(.34, 1., smoothstep(.0, .4, eave));
            }
            float wet = smoothstep(.63, .02, p.z + .19 * stain);
            base *= 1. - .56 * wet;
            float open = exposed ? 1. : .035;
            Surface s = {base, ns, rough, metal, far.y * open, float3(0.), wet * .45 + f.air.w * .25};
            c = shade(s, toEye, lit * open, f, sh, sky);
            if (kind == 3)
                c *= .24;
        } else {
            float3 f0 = mix(float3(.04), base, metal);
            float3 skyTint = mix(outside, skylight(room.axes[1].xyz, sh) / pi, .45);
            float3 ray = reflect(-toEye, ns);
            float3 reflection = roughSky(sky, ray, rough, rough * 6.);
            float3 r = roomDirection(ray, room);
            float2 window = p.xz + r.xz * (1.61 - p.y) / max(.001, r.y);
            float portal = step(.001, r.y) * smoothstep(1.9, 1.35, abs(window.x)) *
                           smoothstep(3.45, 2.85, window.y) * room.settings.x;
            float3 spec =
                reflection * (.0005 + portal * .005) * mix(f0, float3(1.), pow(1. - saturate(dot(n, v)), 5.));
            float4 baked = 0.;
            float skyShare = .01 + .10 * room.settings.x * smoothstep(-5., 1.65, p.y);
            bool chart = in.coords.z > 0.;
            if (chart) {
                baked = (exp2(lamps.sample(smooth_, in.coords.zw).rgba * 16.) - 1.) / 2048.;
                float2 levels = (exp2(daylight.sample(smooth_, in.coords.zw).rg * 16.) - 1.) / 2048.;
                skyShare = mix(levels.y, levels.x, room.settings.x);
            }
            skyShare *= room.settings.w;
            if (kind == 3)
                skyShare += .013 * (1. - room.settings.x);
            float pool = 0.;
            for (int i = 0; i < 4; i++) {
                if (room.lamps[i] <= 0.)
                    continue;
                float3 d = pendants[i] - p;
                float direct = spotAt(d) * bulbs[i] * .0038;
                float energy = chart ? baked[i] : direct * saturate(dot(n, normalize(d)));
                pool += room.lamps[i] * energy * float4(.0021, .0044, .017, .025)[i];
                spec += room.lamps[i] * amber * lampGlint(d, n, v, rough, f0) * min(energy * 3., direct) *
                        (timber ? .002 : .032);
            }
            // The shade keeps the lamp off the upper prints, and one wants to see all of them.
            if (!timber && p.y > 1.55 && p.x < -1.9 && p.z > 1.4)
                pool = max(pool, room.lamps.z * .0105);
            c = base * (1. - metal * .72) * (skyTint * skyShare * .36 + amber * pool) + spec;
            if (timber && room.sun.w > 0.)
                c += base * amber * .003 * smoothstep(1.38, .72, distance(p, tableCentre));
            if (kind == 5 && distance(p, tableCentre) < 1.16) {
                float3 d = tableCentre + room.sun.xyz - p;
                float3 reflected = mix(float3(.055, .043, .03), float3(.92, .7, .45), pow(saturate(n.z), 4.));
                float strength = room.sun.w > 0. ? pow(room.settings.y / 32., .75) : room.lamps.x * .045;
                c += strength * (base * reflected + lampGlint(d, n, v, .18, base) * 2.);
            }
            if (kind == 11)
                c += reflection * (.00015 + .002 * pow(1. - saturate(dot(n, v)), 2.));
            if (kind == 10 || kind == 11) {
                float facing = saturate(dot(n, v));
                float glass = (.014 + .074 * pow(saturate(-n.z), 2.)) * (.74 + .74 * facing);
                c += amber * item.surface.y * (kind == 10 ? 1.2 : glass);
            }
            if (timber && p.z > .65) {
                float2 lake = room.axes[3].xz + f.eye.xz + room.axes[0].xz * (p.x * .4 + .15 * p.z) +
                              room.axes[1].xz * (p.y * .31 + .24 * p.z - 3.1);
                float pattern = gathered(lake, 1.2, range, f, caustics);
                float facing = saturate(dot(n, normalize(float3(-p.x, -.4 - p.y, -p.z))));
                float web = max(.15, pattern * pattern * pattern - .72);
                float bounce = .022 * (.52 + .48 * room.settings.x);
                if (kind == 3) {
                    float2 patch = lake + room.axes[0].xz * p.x + room.axes[1].xz * (p.z - 1.8);
                    float ripple = gathered(patch, 3.5, range, f, caustics);
                    web = .25 + 2. * max(0., ripple * ripple - .8);
                    bounce += .16 * (1. - room.settings.x) * smoothstep(1.1, -.7, p.x);
                }
                // Rough water in rain scatters the reflected skylight across a wider area.
                web = mix(web, .35, smoothstep(0., .9, f.air.w));
                c += base * facing * smoothstep(.65, 1.75, p.z) * web * bounce *
                     (skyTint + f.sunlight.rgb * .015);
            }
        }
    }
    if (world.y < 0.)
        c *= exp(float3(.30, .115, .105) * world.y);
    Shaded out;
    out.color = float4(throughAir(c, in.offset, air), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}
