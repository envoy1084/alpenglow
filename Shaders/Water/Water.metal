#include "Boathouse.h"
#include "HullField.h"
#include "Foam.h"
#include "Flotsam.h"
#include "Mist.h"
#include "Wash.h"
#include "Water.h"
#include "Whirl.h"

struct WaterPoint {
    float4 clip [[position]];
    float3 offset;
    float2 rest; // where this water sits when the lake is flat
};

// The nearest water of a pixel, kept in tile memory until the whole lake is drawn. Far waves are thinner than a
// pixel, so shading each triangle as it comes would paint most pixels several times.
struct WaterPlace {
    float4 offset [[color(2)]]; // from the eye. w: 1 seen from above, -1 from below, 0 no water
    float2 rest [[color(3)]];
    float4 footprint [[color(4)]]; // how far `rest` moves from this pixel to the next, across and down
};

vertex WaterPoint raiseWater(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                             constant float4 *grid [[buffer(1)]], constant Survey &survey [[buffer(2)]],
                             texture2d<float> swell [[texture(0)]], texture2d<float> wake [[texture(1)]],
                             texture2d<float> basin [[texture(2)]], texture2d<float> shore [[texture(3)]],
                             texture2d<float> falls [[texture(4)]]) {
    float4 g = grid[id];
    float step = g.z;
    float2 at = floor(f.eye.xz / (2. * step)) * 2. * step + g.xy;
    float2 away = abs(g.xy);
    float fold = smoothstep(.72 * g.w, .94 * g.w, max(away.x, away.y));
    at = mix(at, floor(at / (2. * step) + .5) * 2. * step, fold);
    float range = distance(at, f.eye.xz);
    step *= 1. + fold;
    float detail = saturate(1.4 - step / 1.2);
    float3 move = swell.sample(tiled, at / swellSpan, level(max(0., log2(step / .25)))).xyz * detail;
    float raised = wakeAt(at, f, wake).x * saturate(1.5 - step * 2.);
    move.y += raised;
    // A high wave beside the hull leans away from it until it folds.
    float2 abeam = float2(f.boat[0].x, f.boat[2].x);
    float beside = (f.boat * float4(float3(at.x, 0., at.y) - f.eye.xyz, 1.)).x;
    move.xz +=
        abeam * clamp(beside * 12., -1., 1.) * clamp(raised - .02, 0., .06) * smoothstep(1.4, .7, abs(beside));
    if (range < 160.) {
        Shoal s = shoaling(at, groundHeight(at, step, survey, Land{basin, shore, falls}), f);
        move = move * s.gain + float3(0., s.runUp, 0.);
    }
    move.y += washAt(at, f).height * (1. - smoothstep(200., 420., range));
    WaterPoint out;
    out.rest = at;
    out.offset = float3(at.x, -range * range / 1.272e7, at.y) + move - f.eye.xyz;
    out.clip = f.clip * float4(out.offset, 1.);
    return out;
}

inline float2 screenPlace(float4 clip, constant Frame &f) {
    return (clip.xy / max(clip.w, .001) - f.jitter.xy) * float2(.5, -.5) + .5;
}

// Follow a ray through a depth picture until it goes behind something there. Metres, or 0 for nothing.
// A thin thing, like a paddle, only counts while the ray is close behind it. A ray that slips behind something
// and never comes out gives minus the metres where it went in.
inline float meet(float4 from, float4 way, float first, float growth, int steps, constant Frame &f,
                  depth2d<float> depths, bool strict = false) {
    float last = 0., reach = first, lost = 0.;
    for (int i = 0; i < steps; ++i, last = reach, reach *= growth) {
        float4 p = from + way * reach;
        float2 uv = screenPlace(p, f);
        if (p.w < .05 || any(uv < 0.) || any(uv > 1.))
            break;
        float past = p.w - .05 / max(depths.sample(smooth_, uv), 1e-6);
        if (past <= 0. || past > (reach - last) * (abs(way.w) + .15) + first * 2.) {
            lost = past <= 0. ? 0. : lost < 0. ? lost : -reach;
            continue;
        }
        for (int k = 0; k < 5; ++k) {
            float middle = .5 * (last + reach);
            float4 q = from + way * middle;
            bool behind = q.w * depths.sample(smooth_, screenPlace(q, f)) > .05;
            last = behind ? last : middle;
            reach = behind ? middle : reach;
        }
        // Still well behind it means the ray passed under an edge and never touched that surface.
        float4 q = from + way * reach;
        if (strict && q.w - .05 / max(depths.sample(smooth_, screenPlace(q, f)), 1e-6) > .06 + .13 * reach)
            continue;
        return reach;
    }
    return lost;
}

inline float3 mirrored(float3 offset, float3 ray, float reach, float blur, constant Frame &f,
                       texture2d<float> mirror, depth2d<float> depths, texture2d<float> sky) {
    float3 hit = offset + ray * reach;
    hit.y = -(hit.y + f.eye.y) - f.eye.y;
    float2 uv = screenPlace(f.mirror * float4(hit, 1.), f);
    // The picture ends somewhere. Open sky goes on above it, and so do the trees of a bank.
    float2 rim = max(-uv, uv - 1.), held = clamp(uv, .001, .999);
    // Above its horizon the picture holds open sky that no shore hides. A blurred copy would mix the low sun
    // into far water, so it is read below that line by all that a blurred pixel covers.
    float line = screenPlace(f.mirror * float4(ray.x, 0., ray.z, 0.), f).y;
    float below = line + 1.5 * exp2(ceil(blur)) / float(mirror.get_height());
    float3 c = mirror.sample(smooth_, float2(held.x, clamp(below, held.y, .999)), level(blur)).rgb;
    if (rim.y <= 0. || depths.sample(smooth_, held) > 0.)
        return c;
    return mix(c, sky.sample(around, skySpot(ray), level(1.)).rgb, smoothstep(0., .12, rim.y));
}

// Where the ray bent at the surface lands on what lies below: a place on the screen and metres of water.
inline float3 refracted(float3 offset, float3 toEye, float3 n, float2 uv, float water, constant Frame &f,
                        depth2d<float> bed) {
    // Ripples act as lenses that tear what lies deeper than their focus into bits, so they bend light less over
    // deep water. A fish wobbles and stays whole.
    float bend = .5 / (.5 + clamp(water, 0., 2.));
    float3 ray = refract(-toEye, normalize(float3(n.x * bend, n.y, n.z * bend)), 1. / 1.333);
    float4 from = f.clip * float4(offset, 1.), way = f.clip * float4(ray, 0.);
    float path = meet(from, way, .025, 1.45, 17, f, bed, true);
    if (path > 0.)
        return float3(screenPlace(from + way * path, f), path);
    // Nothing on the screen there, so go down to the surveyed bed.
    path = max(.02, water) / max(-ray.y, .3);
    float2 at = screenPlace(from + way * path, f);
    // Past the edge of the picture, fold back in. More bed looks like the bed beside it.
    at = clamp(1. - abs(1. - abs(at)), .001, .999);
    float seen = .05 / max(bed.sample(smooth_, at), 1e-6), over = seen - from.w - way.w * path;
    // A stone there stands higher than the survey, with less water over it.
    if (over > -.25)
        return float3(at, over > 1. || path > 6.
                              ? path
                              : clamp((offset.y - cameraRay(at, f).y * seen) / -ray.y, .02, path));
    // Something nearer hides it, so show what lies straight ahead, under as much water as if the ray went
    // there.
    seen = .05 / max(bed.sample(smooth_, uv), 1e-6);
    return float3(uv, max(.02, seen > from.w ? (offset.y - cameraRay(uv, f).y * seen) / -ray.y : 0.));
}

// The place on the screen that shows bare bed and how far below the water it lies, or a negative place. The
// kayak covers what it floats over, so bed that lies hidden is taken from a little further out on the same
// side: gravel looks like the gravel beside it.
inline float3 bareBed(float2 at, float3 offset, float3 spot, constant Frame &f, constant HullField &hull,
                      texture3d<float> field, depth2d<float> bed) {
    float3 right = float3(f.boat[0].x, f.boat[1].x, f.boat[2].x);
    float out = (f.boat * float4(spot, 1.)).x < 0. ? -.1 : .1;
    for (int k = 0; k < 7; ++k) {
        // A filtered depth between the kayak and the lake bed is a false hit. Check the nearest of the
        // four texels whose colour would come through, or a little orange paint leaks into open water.
        float4 z = bed.gather(smooth_, at);
        float3 shown = cameraRay(at, f) * .05 / max(max(max(z.x, z.y), max(z.z, z.w)), 1e-6);
        float3 aboard = (f.boat * float4(shown, 1.)).xyz;
        bool over = shown.y > offset.y && abs(aboard.x) < 1.4 && abs(aboard.z) < 3.4;
        if (k > 0 && shown.y > offset.y + .3)
            break;
        if (!over && hullDistance(aboard, hull, field) > .015)
            return float3(at, max(.02, offset.y - shown.y));
        at = screenPlace(f.clip * float4(spot + right * out, 1.), f);
        if (any(at < 0.) || any(at > 1.))
            break;
        out *= 1.55;
    }
    return -1.;
}

// Sun inside the lake along a ray into it, relative to a flat lake in the open. Ripples gather it into beams
// that lean away from the sun, and the boat cuts its shadow out of them.
inline float beams(float3 offset, float3 toEye, float3 n, float path, float range, float2 pixel,
                   constant Frame &f, depth2d_array<float> shadow, texture2d<float> caustics) {
    constexpr sampler compare(filter::linear, compare_func::greater_equal, address::clamp_to_edge);
    const int steps = 8;
    const float thick = waterLoss.g * 1.8;
    float3 ray = refract(-toEye, n, 1. / 1.333), down = refract(-f.sun.xyz, float3(0., 1., 0.), 1. / 1.333);
    float start = stagger(pixel, f.jitter.w), sum = 0.;
    // Places are dense where most of the light that comes back is scattered.
    float whole = 1. - exp(-thick * path), slant = length(ray.xz - down.xz / down.y * ray.y);
    for (int i = 0; i < steps; ++i) {
        float left = 1. - whole * (float(i) + start) / float(steps), reach = -log(left) / thick;
        // Each place stands for a stretch of the ray, so it reads the light spread over that stretch.
        float seen = max(range, .4 * slant * whole / (thick * float(steps) * left) / f.up.w);
        float3 p = offset + ray * reach;
        float depth = max(0., offset.y - p.y);
        float light =
            pow(gathered((p + f.eye.xyz).xz + down.xz / down.y * depth, depth, seen, f, caustics), 1.5);
        float3 in = p - down * (depth / -down.y) + float3(0., .02, 0.);
        for (int k = 0; k < 3; ++k) {
            float3 q = (in - f.cascade[k].xyz) / f.cascade[k].w;
            float2 across = float2(dot(q, f.squareRight[k].xyz), dot(q, f.squareUp[k].xyz));
            if (max(abs(across.x), abs(across.y)) > .97)
                continue;
            light *= shadow.sample_compare(compare, across * float2(.5, -.5) + .5, k,
                                           max(0., dot(q, f.squareSun[k].xyz) * f.sunRight.w + .5));
            break;
        }
        sum += light;
    }
    return sum / float(steps);
}

// The lake from below: the world above squeezed into Snell's window, and the deep mirrored around it.
inline float3 fromBelow(float3 offset, float3 toEye, float3 n, float3 day, constant Frame &f,
                        texture2d<float> behind, texture2d<float> sky) {
    float3 up = refract(-toEye, -n, 1.333);
    float3 deep = waterGlow / pi * day * 2.2;
    if (dot(up, up) < .5)
        return deep;
    float ci = saturate(dot(toEye, -n)), ct = saturate(dot(up, n));
    float rs = (1.333 * ci - ct) / (1.333 * ci + ct), rp = (1.333 * ct - ci) / (1.333 * ct + ci);
    float back = saturate(.5 * (rs * rs + rp * rp));
    float3 c = sky.sample(around, skySpot(up), level(.5)).rgb;
    float4 p = f.clip * float4(offset + up * 60., 1.);
    float2 uv = screenPlace(p, f);
    if (p.w > .1 && all(uv > .002) && all(uv < .998))
        c = behind.sample(smooth_, uv, level(0)).rgb;
    float h = saturate(dot(up, f.sun.xyz));
    c += f.sunlight.rgb * 60. * smoothstep(.9992, .99995, h);
    // The cone of light narrows as it enters the lake, so it is brighter there by the square of the index.
    return mix(c * 1.777, deep, back);
}

fragment WaterPlace placeWater(WaterPoint in [[stage_in]], bool under [[front_facing]],
                               constant Frame &f [[buffer(0)]], texture2d<float> wake [[texture(1)]],
                               texture2d<float> shape [[texture(14)]], texture3d<float> field [[texture(17)]],
                               constant HullField &hull [[buffer(8)]]) {
    // The lake stays out of the boat.
    if (hullDistance((f.boat * float4(in.offset, 1.)).xyz, hull, field) < -.004)
        discard_fragment();
    // A lens half under water sees each side of the surface only from its own side.
    bool wet = lensDepth(in.clip.xy * f.size.zw, f, shape, wake) > 0.;
    if (wet != under && (f.eye.y < 1.6))
        discard_fragment();
    return {float4(in.offset, under ? -1. : 1.), in.rest, float4(dfdx(in.rest), dfdy(in.rest))};
}

fragment Shaded paintWater(float4 pixel [[position]], WaterPlace in, constant Frame &f [[buffer(0)]],
                           constant Survey &survey [[buffer(2)]], device const float4 *sh [[buffer(3)]],
                           constant Swirl *swirls [[buffer(6)]], constant int &whirls [[buffer(7)]],
                           texture2d<float> swell [[texture(0)]], texture2d<float> wake [[texture(1)]],
                           texture2d<float> chop [[texture(2)]], texture2d<float> ripple [[texture(3)]],
                           texture2d<float> mirror [[texture(4)]], texture2d<float> behind [[texture(5)]],
                           depth2d<float> bed [[texture(6)]], texture2d<float> sky [[texture(7)]],
                           texture3d<float> air [[texture(8)]], texture2d<float> ridges [[texture(9)]],
                           depth2d_array<float> shadow [[texture(10)]], texture2d<float> trail [[texture(11)]],
                           texture2d<float> basin [[texture(12)]], texture2d<float> shore [[texture(13)]],
                           texture2d<float> shape [[texture(14)]], depth2d<float> mirrorDepth [[texture(15)]],
                           texture2d<float> falls [[texture(16)]], texture3d<float> field [[texture(17)]],
                           texture2d<float> caustics [[texture(20)]], texture3d<float> noise [[texture(21)]],
                           constant Room &room [[buffer(14)]], constant HullField &hull [[buffer(8)]],
                           constant Lane &lane [[buffer(9)]]) {
    if (in.offset.w == 0.)
        discard_fragment();
    float3 offset = in.offset.xyz;
    float2 uv = pixel.xy * f.size.zw;
    float2 at = in.rest;
    float range = length(offset);
    float3 toEye = -offset / range;
    float3 world = offset + f.eye.xyz;
    float3 aboard = (f.boat * float4(offset, 1.)).xyz;
    float gap = hullDistance(aboard, hull, field);

    // Slopes of the swell, the ripples and the wake. What is too small to see becomes roughness.
    float4 w = wakeAt(at, f, wake), drift = wakeAt(at, f, trail);
    // The temporal upscaler rebuilds detail finer than one pixel of this picture, so let some of it through.
    const float keen = .6;
    Facets s = waterFacets(at, in.footprint.xy * keen, in.footprint.zw * keen, range, drift.y, laneAt(at, lane),
                           f, swell, chop, ripple);
    Wash wash = washAt(at, f);
    float foam = saturate(drift.x + wash.foam);
    float2 slope = s.slope + w.yz + wash.slope;
    // The wake breaks where it stands high and steep.
    // Its lip tears into threads and beads, with clear water between them.
    float lip = smoothstep(.05, .13, w.x) * smoothstep(.25, .75, length(w.yz));
    if (lip > .01) {
        float torn = brokenNoise(at * 9. + brokenNoise(at * 23.) * .8) * .6 + brokenNoise(at * 41.) * .4;
        foam = saturate(foam + .55 * lip * smoothstep(.56 - .16 * lip, .74 - .10 * lip, torn));
    }
    if (range < 25.) {
        float3 whirl = whirlShape(at, swirls, whirls, f.eye.w);
        slope += whirl.xy;
        foam = saturate(foam + whirl.z);
    }
    float ground = groundHeight(at, range * f.up.w, survey, Land{basin, shore, falls});
    if (range < 160.) {
        Shoal swash = shoaling(at, ground, f);
        // A wave breaks where its crest outruns the water in the shallows.
        float deep = max(0., world.y - ground);
        float breaker = smoothstep(.09, .24, swash.height) * smoothstep(.95, .32, deep / swash.height);
        if (breaker * swash.front > .01) {
            float gaps = smoothstep(.32, .63, brokenNoise(at * 3.6 + f.eye.w * .23));
            foam = saturate(foam + breaker * swash.front * gaps * .82);
        }
        slope *= mix(1., swash.gain, .7);
    }
    float4 shapeHere = shape.sample(tiled, at / swellSpan,
                                    gradient2d(in.footprint.xy / swellSpan, in.footprint.zw / swellSpan));
    // A crest breaks in torn clumps. What it leaves is drawn out along the wind and thins for some seconds.
    float broken = shapeHere.w;
    float2 raft = at, sunward = f.sun.xz;
    if (broken > .02) {
        float2x2 down = transpose(float2x2(f.wind.xy, float2(-f.wind.y, f.wind.x)));
        float2 lane = down * at;
        raft = lane * float2(.5, 1.2);
        sunward = down * sunward;
        float fresh = smoothstep(.45, .95, broken);
        float clumps = brokenNoise(lane * float2(3.1, 1.7) + 3.) * .6 + brokenNoise(lane * 8.3) * .4;
        float streaks = brokenNoise(lane * float2(.7, 4.6)) * .65 + brokenNoise(lane * float2(2.3, 13.)) * .35;
        foam = saturate(foam +
                        broken * mix(.75 * smoothstep(.42, .66, streaks), smoothstep(.30, .70, clumps), fresh));
    }
    float3 n = normalize(float3(-slope.x, 1., -slope.y));

    float2 far = farShadow(world, ridges);
    float lit = far.x * nearShadow(offset, float3(0., 1., 0.), pixel.xy, f, shadow);
    // The side of the boat hides part of the sky from the water beside it.
    float3 overcast = skylight(float3(0., 1., 0.), sh) * far.y * (.5 + .5 * gap / sqrt(gap * gap + .04));
    float3 day = f.sunlight.rgb * saturate(f.sun.y) * (.35 + .65 * lit) * far.x + overcast;
    Shaded out;
    out.motion = screenMotion(f.clip * float4(offset, 1.), f.previous * float4(offset, 1.), f);
    if (in.offset.w < 0.) {
        out.color = float4(foamed(fromBelow(offset, toEye, n, day, f, behind, sky), foam, at, range * f.up.w,
                                  day * .5, float2(0.)),
                           1.);
        return out;
    }

    // Water climbs a few millimetres up the hull.
    bool beside = range < 14. && gap < 1.6;
    if (beside && gap < .04) {
        float3 away = (float4(hullNormal(aboard, hull, field), 0.) * f.boat).xyz;
        n = normalize(n + float3(away.x, 0., away.z) * exp(-max(gap, 0.) / .006) * smoothstep(9., 2., range));
    }
    // A wave facing away from the eye cannot be seen, so tilt it back to edge on.
    float facing = dot(n, toEye);
    if (facing < .02)
        n = normalize(n + toEye * (.02 - facing));
    float nv = max(.02, dot(n, toEye));
    float2 ahead = toEye.xz / max(length(toEye.xz), .001);
    float rough = sqrt(min(dot(ahead * ahead, s.spread) + 1e-5, .12));
    float fresnel = .02 + .98 * pow(1. - nv, 5. * exp(-2.69 * rough)) / (1. + 22.7 * pow(rough, 1.5));

    // Reflections, spread over the waves that are too small to draw.
    float3 middle = reflect(-toEye, n);
    middle.y = abs(middle.y) + .003;
    middle = normalize(middle);
    float reach = meet(f.mirror * float4(offset.x, -(offset.y + f.eye.y) - f.eye.y, offset.z, 1.),
                       f.mirror * float4(middle.x, -middle.y, middle.z, 0.), .06, 1.75, 16, f, mirrorDepth);
    // Right at the bank the picture has a gap where the lake cuts it off, so look a little past that.
    reach = reach != 0. ? max(abs(reach), .7) : 600.;
    if (beside) {
        float side = meetHull(aboard, (f.boat * float4(middle, 0.)).xyz, 1.6, hull, field);
        reach = side > 0. ? side : reach;
    }
    // Unseen ripples smear a reflection towards the eye far more than sideways, so the samples stand in a line
    // and a blurred copy of the picture fills the gaps between them. What stands close to the water smears
    // less.
    float along = sqrt(dot(ahead * ahead, s.spread) + 1e-6),
          pixels = 2. * along / f.up.w * reach / (reach + range);
    float blur = clamp(log2(max(1., pixels * (.16 + .5 * nv))), 0., 6.);
    float3 image = 0.;
    const float normal[6] = {-1.38, -.67, -.21, .21, .67, 1.38};
    float shift = (dither(pixel.xy, f.jitter.w) - .5) * .4;
    for (int i = 0; i < 6; ++i) {
        float2 lean = ahead * along * (normal[i] + shift);
        float3 ray = reflect(-toEye, normalize(n + float3(-lean.x, 0., -lean.y)));
        ray.y = abs(ray.y) + .003;
        image += mirrored(offset, normalize(ray), reach, blur, f, mirror, mirrorDepth, sky);
    }
    image *= shownOnSlip(offset, middle, reach, room) / 6.;
    // The mirrored picture is drawn without the mist that lies between the bank and the water.
    if (f.sunUp.w > .05) {
        float4 veil = mistAlong(world, middle, reach, f.sunUp.w, .5, f, sh, noise, ridges);
        image = image * veil.a + veil.rgb;
    }

    // Sun glitter from the slopes inside this pixel.
    float3 h = normalize(f.sun.xyz + toEye);
    float2 want = -h.xz / max(h.y, .05) - slope;
    float2 var = max(s.spread, float2(5e-5)) + 1.2e-5;
    float chance = exp(-.5 * dot(want * want, 1. / var)) / (2. * pi * sqrt(var.x * var.y));
    float vh = saturate(dot(toEye, h));
    float3 glitter =
        f.sunlight.rgb * lit * chance * (.02 + .98 * pow(1. - vh, 5.)) / (4. * nv * pow(max(h.y, .05), 4.));

    // Down into the lake.
    float3 dive = refract(-toEye, n, 1. / 1.333), sunken = 0.;
    float path = beside ? meetHull(aboard, (f.boat * float4(dive, 0.)).xyz, 1.2, hull, field) : -1.;
    if (path > 0.)
        sunken = sunkenHull(aboard + (f.boat * float4(dive, 0.)).xyz * path, path * -dive.y, lit, overcast, day,
                            range, hull, f, field, caustics);
    else {
        float3 land = refracted(offset, toEye, n, uv, world.y - ground, f, bed);
        path = land.z;
        if (beside) {
            float straight = max(.02, world.y - ground) / -dive.y;
            float3 open = bareBed(land.xy, offset, offset + dive * straight, f, hull, field, bed);
            path = all(open.xy == land.xy) ? path : open.x < 0. ? straight : open.z / -dive.y;
            land.xy = open.xy;
        }
        if (land.x >= 0.)
            sunken = behind.sample(smooth_, land.xy, level(0)).rgb;
    }
    float depth = path * max(.3, -dive.y);
    // Flour spreads the light on its way up, so outlines go sooner than colour: a metre down the bed is a
    // shade.
    float3 pass = exp(-waterLoss * min(path, 60.) * (1. + 1.6 * depth * depth));
    // Light enters the side of a wave that faces the sun and leaves from the side that faces the eye.
    float through = saturate(.5 + world.y * 2.5) * pow(saturate(dot(-toEye.xz, f.sun.xz) * .5 + .5), 2.);
    float sideways = saturate(dot(n.xz, toEye.xz) * 2.2 + .15);
    float3 inside = day;
    float close = smoothstep(22., 9., range) * step(.03, f.sun.y);
    if (close > 0.) {
        float sun = beams(offset, toEye, n, min(path, 9.), range, pixel.xy, f, shadow, caustics);
        inside = mix(day, f.sunlight.rgb * saturate(f.sun.y) * far.x * (.2 + .8 * sun) + overcast, close);
    }
    float3 body = waterGlow * flour(at, f) / pi * inside * (1. - pass * exp(-waterLoss * depth * .8));
    body *= .94 + .12 * sideways + .4 * through * sideways;
    // Air beaten into the water makes it milky before it turns white.
    body += day / pi * float3(.05, .12, .12) * smoothstep(0., .7, max(foam, broken * .42));
    float3 below = (body + sunken * pass) * slipDaylight(offset, room);

    float3 c = mix(below, image, fresnel) + min(glitter, 4000.);
    // Foam is matt, so the side of a wave that faces the sun is the brighter one.
    float turned = clamp(dot(n, f.sun.xyz) / max(f.sun.y, .25), .45, 1.35);
    c = foamed(c, foam, raft, range * f.up.w, day * mix(1., turned, .7 * lit), sunward);
    if (range < 13. && ground > -1.35 && f.wind.z < 3.)
        c = flotsam(c, at, day, ground, range, f);
    // The film of water thins to nothing where it meets stones and the hull.
    float straight = .05 / max(bed.sample(smooth_, uv), 1e-7) - dot(offset, normalize(f.forward.xyz));
    float edge = smoothstep(-1., -.27, ground) * smoothstep(40., 26., range);
    float film = saturate(straight / (beside ? .004 : .025 + edge * .13));
    c = mix(behind.sample(smooth_, uv, level(0)).rgb, c, film);
    out.color = float4(throughAir(c, offset, air), 1.);
    return out;
}
