#include "Caustics.h"
#include "Near.h"
#include "FarGround.h"
#include "Mountains.h"
#include "Slopes.h"
#include "Water.h"

struct GroundPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset; // from the eye
    float lift;    // height above the lake
    float3 rest;   // the smooth survey, from the eye
    float above [[clip_distance]][1];
};

struct GroundIn {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float lift;
    float3 rest;
};

vertex GroundPoint raiseGround(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                               constant float4 *grid [[buffer(1)]], constant Survey &survey [[buffer(2)]],
                               texture2d<float> basin [[texture(0)]], texture2d<float> shore [[texture(1)]],
                               texture2d<float> falls [[texture(2)]],
                               texture2d_array<float> reliefs [[texture(3)]],
                               texture2d<float> cover [[texture(4)]],
                               texture2d<float> fallsCover [[texture(5)]],
                               texture2d<float> woods [[texture(6)]]) {
    Land land{basin, shore, falls};
    float4 g = grid[id];
    float step = g.z, half_ = g.w;
    float2 centre = floor(f.eye.xz / (2. * step)) * 2. * step;
    float2 at = centre + g.xy;
    // Fold the rim of each ring onto the coarser ring outside it.
    float2 away = abs(g.xy);
    float fold = smoothstep(.72 * half_, .94 * half_, max(away.x, away.y));
    float2 coarse = (floor(at / (2. * step) + .5)) * 2. * step;
    at = mix(at, coarse, fold);
    float h = groundHeight(at, step * (1. + fold), survey, land);
    float range = distance(at, f.eye.xz);
    GroundPoint out;
    float3 place = raised(at, step, range, h, range < 130. ? standing(at, survey, cover, fallsCover).y : 0.,
                          survey, land, reliefs);
    out.rest = float3(at.x, h, at.y) - f.eye.xyz;
    h = place.y + woodsLift(at, step, range, woods);
    out.offset = float3(place.x, h - range * range / 1.272e7, place.z) - f.eye.xyz;
    out.lift = h;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(out.offset, 1.);
    out.above[0] = f.air.z > 0. ? h + .02 : 1.;
    return out;
}

// Mountains past the rings of ground. A triangle that reaches in under the rings is cut off there.
vertex GroundPoint raiseMountains(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                                  constant packed_float3 *points [[buffer(1)]],
                                  texture2d<float> woods [[texture(6)]]) {
    float3 p = points[id];
    float2 away = abs(p.xz - f.eye.xz);
    float range = length(away);
    GroundPoint out;
    out.lift = p.y + woodsLift(p.xz, 50., range, woods);
    out.offset = float3(p.x, out.lift - range * range / 1.272e7, p.z) - f.eye.xyz;
    out.rest = p - f.eye.xyz;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(out.offset, 1.);
    out.above[0] = max(away.x, away.y) - ringReach;
    return out;
}

// Rock as the light sees it at any distance, and how far the place stands out. `rest` lies on the smooth
// survey.
inline float4 cliffNormal(float3 rest, float3 n, float footprint, texture2d_array<float> reliefs) {
    float4 wall = scannedWall(rest, n.xz, log2(max(.001, footprint) / .0015), reliefs);
    // The slope of the beds comes from the neighbouring pixels.
    float bed = beds(rest);
    float3 dx = dfdx(rest), dy = dfdy(rest), a = cross(dy, n), b = cross(n, dx);
    float area = dot(dx, a);
    float3 slope = (dfdx(bed) * a + dfdy(bed) * b) * sign(area) / max(abs(area), 1e-9);
    slope *= min(1., 1.4 / max(length(slope), 1e-4)) * .8;
    return float4(normalize(n + (wall.xyz - slope) / (1. + footprint * 1.5)), wall.w + bed);
}

// Crowns of the far forest, which the photograph shows flat: how high each stands and which way its side faces.
inline float3 crowns(float2 at) {
    float2 cell = floor(at / 7.5), t = at / 7.5 - cell;
    float best = 9.;
    float2 way = 0.;
    for (int j = -1; j <= 1; ++j)
        for (int i = -1; i <= 1; ++i) {
            float2 o = float2(i, j), d = o + hash2(cell + o) - t;
            float r = dot(d, d) * (.7 + .6 * hash(cell + o + 7.));
            if (r < best) {
                best = r;
                way = -d;
            }
        }
    return float3(way, saturate(1. - best));
}

struct Covering {
    float wood, wet, cliff, beach;
    float earth; // share of the steep ground that is a low bank of soil
    float mist;  // how much spray drifts over it
};

// What the bank is made of within a few hundred metres of the eye.
inline Sample bank(float3 world, float footprint, float3 n, float3 fine, float2 at, float3 seen,
                   thread Covering &on, texture2d_array<float> colors, texture2d_array<float> reliefs) {
    float grain = brokenNoise(world.xz * .31), broad = brokenNoise(world.xz * .047 + 9.);
    float steep = 1. - n.y;
    float shady = max(on.mist, on.wood * .85);
    Sample ground;
    if (on.wood > .02) {
        ground = matter(litter, at / 1.9, at, colors, reliefs);
        float old = smoothstep(.42, .58, broad), bare = smoothstep(.16, .30, steep + (grain - .5) * .3) * .7;
        if (old > 0.)
            ground = blend(ground, matter(mould, at / 1.5, at, colors, reliefs), old);
        if (bare > 0.)
            ground = blend(ground, matter(soil, at / 2.3, at, colors, reliefs), bare);
        // Moss runs over the shaded floor in cushions.
        float cushion = smoothstep(.40 - on.mist * .1, .58 - on.mist * .1,
                                   brokenNoise(world.xz * .53 + 31.) * .7 + ground.relief.z * .3);
        ground.color = mix(ground.color * .7, float3(.022, .034, .009) * (.5 + ground.relief.z), cushion * .85);
    }
    if (on.wood < .98) {
        Sample open = matter(grass, at / 2.1, at, colors, reliefs);
        // The photograph sets the broad colour of open ground and the scan its grain.
        float3 mean = colors.sample(tiled, at, int(grass), level(12)).rgb;
        // Turf runs down to the beach, whatever paths the photograph shows there.
        float bare = smoothstep(.08, -.15, 1. - max(seen.r, seen.b * 1.08) / max(seen.g, .01)) *
                     smoothstep(1.5, 5., world.y);
        float3 broadly =
            mix(float3(.075, .105, .030), seen, smoothstep(.0, .02, seen.g - max(seen.r, seen.b * 1.08)));
        broadly *= min(1., .085 / luminance(broadly));
        open.color *= mix(float3(1.), clamp(broadly / max(mean, .02), .35, 2.4), .8);
        // The scan was taken in a dry month. Between the blades of a wet summer lies more green than straw.
        open.color = mix(open.color, broadly * luminance(open.color) / luminance(broadly), .75);
        if (bare > 0.)
            open = blend(open, matter(path, at / 1.7, at, colors, reliefs), bare);
        ground = on.wood > .02 ? blend(open, ground, on.wood) : open;
    }
    float loose =
        smoothstep(.17, .3, steep + (grain - .5) * .22) * mix(.75, .22, on.wood) * mix(.12, 1., barren(seen));
    if (loose > 0. && on.cliff < 1.)
        ground = blend(ground, matter(scree, at / 2.6, at, colors, reliefs), loose);
    float stony = max(on.beach, smoothstep(.4, .8, on.wet) * .8);
    if (stony > 0.) {
        Sample stones = matter(shingle, at / .9, at, colors, reliefs);
        stones = blend(stones, matter(scree, at / 1.7, at, colors, reliefs), smoothstep(.4, .6, broad));
        // Where the wood comes down to the lake, moss and fallen leaves darken the stones.
        stones.color *= mix(1., .55, on.wood);
        ground = blend(ground, stones, stony);
    }
    if (on.cliff > 0.) {
        float2 side = at;
        // Walls under trees or beside a fall stay damp, dark and mossy.
        Sample crag = matter(rock, side / 3.7, side, colors, reliefs);
        Sample split = matter(face, side / 5.1, side * 1.7, colors, reliefs);
        crag = blend(crag, split, smoothstep(.4, .6, brokenNoise(side * .21)));
        // A finer read of the same stone keeps it crisp when the eye is close.
        Sample chip = matter(rock, side / .97, side * 3., colors, reliefs);
        crag.color *= clamp(luminance(chip.color) / .2, .45, 1.7);
        crag.relief.xy += chip.relief.xy * .7;
        crag.color *= float3(.66, .68, .70) * mix(1., .52, shady);
        // Water runs down in dark and chalky streaks. Moss sits on every ledge that holds soil.
        float along = dot(world.xz, float2(.83, -.56));
        float dark = smoothstep(.50, .72, brokenNoise(float2(along * .55, world.y * .035)));
        float chalk = smoothstep(.58, .78, brokenNoise(float2(along * .8 + 40., world.y * .05)));
        crag.color *= mix(1., .36, dark * .85);
        crag.color = mix(crag.color, float3(.42, .40, .35), chalk * .35);
        crag.color *= mix(float3(1.), float3(1.02, .97, .86), brokenNoise(side * .09 + 3.));
        float grown = smoothstep(.52, .75, brokenNoise(side * .4 + 17.)) * .55;
        if (grown > 0.)
            crag = blend(crag, matter(lichen, side / 1.6, side, colors, reliefs), grown);
        if (on.earth > 0.) {
            // A bank the waves have cut: dark soil with stones in it, damp towards the foot.
            Sample cut = matter(soil, side / 1.3, side, colors, reliefs);
            cut.color *= mix(.55, 1., smoothstep(.2, 2.5, world.y));
            Sample rubble = matter(scree, side / 1.1, side, colors, reliefs);
            cut = blend(cut, rubble, smoothstep(.5, .66, brokenNoise(side * .9 + 23.)));
            // Turf creeps down over it wherever the waves do not reach.
            float turf =
                smoothstep(.30, .46,
                           brokenNoise(world.xz * .7 + world.y * .5 + 61.) + .08 * (cut.relief.z - .5)) *
                smoothstep(.35, 1.3, world.y + grain - .5) * .92;
            if (turf > 0.) {
                Sample blades = matter(grass, side / 1.3, side, colors, reliefs);
                blades.color = luminance(blades.color) * (.35 + .75 * grain) * float3(.52, .66, .24);
                cut = blend(cut, blades, turf);
            }
            crag = blend(crag, cut, on.earth);
        }
        ground = blend(ground, crag, on.cliff);
    }
    // Moss sits in cushions on every ledge that holds soil, and over all that spray keeps damp but does not
    // scour.
    float damp = max(shady, smoothstep(.03, .26, on.wet + (grain - .5) * .12)) * smoothstep(.8, .5, on.wet);
    float holds = saturate(fine.y * 1.6 - .35) * max(on.cliff * .55, damp);
    float cushion = brokenNoise(at * 1.9 + 51.);
    float mossy =
        smoothstep(.0, .10, holds * (.62 + .14 * shady) + cushion * .55 + (.5 - ground.relief.z) * .30 - .52) *
        step(.01, holds);
    if (mossy > 0.) {
        Sample pile = matter(lichen, at / .62, at * 2., colors, reliefs);
        // Tips of single shoots, as fine as the pixels can hold.
        float shoots = mix(valueNoise(at * 310.), .5, smoothstep(.0015, .005, footprint));
        float tuft = saturate(.18 + (pile.relief.z - .5) * .4 + brokenNoise(at * 23.) * .28 +
                              brokenNoise(at * 97.) * .22 + shoots * .3);
        // Cushions a hand or a pace wide, dark where they meet.
        float lumps =
            .45 + .75 * smoothstep(.3, .62, brokenNoise(at * 4.3 + 9.)) * smoothstep(.2, .6, broad + .15);
        ground.color =
            mix(ground.color,
                mix(float3(.010, .018, .003), float3(.040, .058, .010), tuft * tuft * 1.7) * lumps, mossy);
        ground.relief.z = mix(ground.relief.z, .45 + tuft * .6, mossy);
        ground.relief.xy =
            mix(ground.relief.xy,
                pile.relief.xy * .5 + (float2(valueNoise(at * 140.), valueNoise(at * 140. + 70.)) - .5) * .7 *
                                          smoothstep(.010, .003, footprint),
                mossy);
        ground.roughness = mix(ground.roughness, .95, mossy);
    }
    return ground;
}

// The photograph shows mown meadows far greener than grass is. They keep its brightness and take the turf's
// hue.
inline float3 turfed(float3 seen, float2 at) {
    float green = smoothstep(.02, .08, seen.g - max(seen.r, seen.b)) * smoothstep(.05, .11, luminance(seen));
    float3 turf = float3(.060, .088, .024) * clamp(luminance(seen) / .11, .7, 1.25);
    // Swaths and tufts, which the photograph is too coarse to hold.
    turf *= .62 + .42 * brokenNoise(at * .11) + .36 * brokenNoise(at * .9 + 7.);
    return mix(seen, turf, green * .85);
}

// Metres of lake that light from the bed crosses on its way to an eye above it.
inline float murk(float3 offset, float height) {
    float out = length_squared(offset.xz) / dot(offset, offset);
    return max(0., -height) / sqrt(1. - out / 1.777);
}

// The bed under so much lake that less than a hundredth of it comes through: chalk, in its mean light.
inline float3 deepBed(float3 world, constant Frame &f, device const float4 *sh, texture2d<float> ridges) {
    float2 far = farShadow(world, ridges);
    float3 day = f.sunlight.rgb * saturate(f.sun.y) * far.x + skylight(float3(0., 1., 0.), sh) * far.y;
    return float3(.15, .145, .11) / pi * day * exp(float3(.30, .115, .105) * world.y);
}

fragment Shaded paintGround(GroundIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                            constant Survey &survey [[buffer(2)]], device const float4 *sh [[buffer(3)]],
                            texture2d<float> basin [[texture(0)]], texture2d<float> shore [[texture(1)]],
                            texture2d<float> photo [[texture(2)]], texture2d<float> cover [[texture(3)]],
                            texture2d_array<float> colors [[texture(4)]],
                            texture2d_array<float> reliefs [[texture(5)]], texture2d<float> sky [[texture(6)]],
                            texture3d<float> air [[texture(7)]], texture2d<float> ridges [[texture(8)]],
                            depth2d_array<float> shadow [[texture(9)]], texture2d<float> falls [[texture(10)]],
                            texture2d<float> fallsCover [[texture(11)]], texture2d<float> woods [[texture(12)]],
                            texture2d<float> widePhoto [[texture(13)]],
                            texture2d<float> wideNormals [[texture(14)]],
                            texture2d<float> wideShade [[texture(15)]], texture2d<float> older [[texture(16)]],
                            texture2d<float> newer [[texture(17)]], texture2d<float> caustics [[texture(20)]],
                            texture2d<float> nearLight [[texture(21)]],
                            texture2d<float> nearPlace [[texture(22)]]) {
    Land land{basin, shore, falls};
    float3 world = in.offset + f.eye.xyz;
    world.y = in.lift;
    if (murk(in.offset, world.y) > 9.)
        return {float4(deepBed(world, f, sh, ridges), 1.),
                screenMotion(f.clip * float4(in.offset, 1.), in.before, f)};
    float2 at = world.xz;
    float range = length(in.offset);
    float footprint = range * f.up.w;
    float3 n = groundNormal(at, footprint, survey, land), broad = n;
    float3 seen = turfed(photo.sample(smooth_, at / farSpan + .5).rgb, at);
    float2 across = dfdx(at) / mountainSpan, down = dfdy(at) / mountainSpan;
    float beyond = outsideBasin(at);
    n = woodsNormal(n, at, footprint, range, woods);
    if (beyond > 0.) {
        seen =
            mix(seen, widePhoto.sample(smooth_, at / mountainSpan + .5, gradient2d(across, down)).rgb, beyond);
        n = normalize(mix(n, mountainNormal(at, footprint, wideNormals), beyond));
    }
    seen = fields(seen, world, broad, range, footprint);
    float3 here = standing(at, survey, cover, fallsCover);
    // Woods too far for single trees: the lidar's canopy, dark where the photograph shows conifers.
    here.x = max(here.x, smoothstep(3., 9., 40. * woods.sample(smooth_, at / farSpan + .5).r) * (1. - beyond));
    here.x = max(here.x, darkWoods(seen, world.y, broad) * beyond);
    float3 leaves =
        mix(float3(.012, .026, .009), float3(.034, .060, .012), smoothstep(.03, .13, luminance(seen)));
    float grain = brokenNoise(at * .31);
    Covering on;
    // The walls stand out from the survey and draw a narrow ledge between them upright, so it is rock like
    // them.
    float3 wall = groundNormal(at, max(footprint, 5.), survey, land);
    float ledge = smoothstep(.34, .5, 1. - wall.y) * (1. - cliffShare(n.y, .5));
    n = normalize(mix(n, wall, ledge));
    on.cliff = max(cliffShare(n.y, grain), ledge);
    on.mist = misted(at, survey, fallsCover);
    on.wood = saturate(max(max(here.x * 1.6 - .15, here.z), on.mist));
    on.earth = 0.;
    on.wet = here.y;
    on.beach =
        saturate(smoothstep(.95, .2, world.y + (grain - .5) * 1.1) * smoothstep(.55, .3, 1. - n.y) * 1.6);
    Surface s;
    s.albedo = mix(seen * .9, leaves, saturate(here.x));
    float bare = max(on.cliff, barren(seen) * smoothstep(.14, .24, 1. - broad.y)) * (1. - saturate(here.x));
    if (bare > 0.)
        s.albedo = mix(s.albedo, limestone(seen, world, broad, footprint, colors), bare);
    s.roughness = .92;
    s.metal = 0.;
    s.leaf = 0.;
    s.coat = 0.;
    s.open = 1.;
    if (on.cliff > 0. && range < 500.)
        on.earth = lowBank(at, survey, land);
    if (bare > 0. && range < 6000.) {
        float4 crag = cliffNormal(in.rest + f.eye.xyz, n, footprint, reliefs);
        n = normalize(mix(n, crag.xyz, bare));
        // What lies back between the ledges sees less sky.
        s.open *= mix(1., clamp(.62 + crag.w * .55, .22, 1.), bare);
    }
    float far_ = smoothstep(500., 1400., range) * smoothstep(1600., 1000., range);
    if (far_ > 0. && footprint < 6.) {
        float leafy = smoothstep(.13, .07, luminance(seen)) * smoothstep(.0, .012, seen.g - seen.r) * far_;
        float3 crown = crowns(at);
        n = normalize(n + float3(crown.x, 0., crown.y) * leafy * 1.1 * smoothstep(6., 2., footprint));
        s.open *= mix(1., .45 + .75 * crown.z, leafy * smoothstep(6., 2., footprint));
    }
    s.normal = n;
    // From afar the floor of a wood is as dark as its leaves, and walls keep the look of rock.
    float near = smoothstep(1500., 500., range) * (1. - max(bare, on.wood) * smoothstep(150., 450., range)),
          roof = overhung(at, survey, cover, fallsCover);
    if (near > 0.) {
        // Each block of four pixels takes one of the three faces a slope could be painted from. The upscaler
        // blends them.
        float3 facing = normalize(cross(dfdx(in.offset), dfdy(in.offset)));
        float3 share = facing * facing * facing * facing;
        float pick = dither(floor(in.clip.xy * .5), f.jitter.w) * (share.x + share.y + share.z);
        int side = pick < share.y ? 1 : pick < share.y + share.x ? 0 : 2;
        float2 face_ = side == 1 ? world.xz : side == 0 ? world.zy : world.xy;
        Sample ground = bank(world, footprint, broad, n, face_, seen, on, colors, reliefs);
        // Stones darken and shine where the lake or a stream keeps them wet. Algae cover the bed below.
        float line = world.y + (grain - .5) * .12;
        // The wash climbs with the wind and leaves stones wet, then damp.
        float reach = .05 + .03 * f.wind.z;
        float damp = max(.55 * smoothstep(reach + .06, reach - .03, line), smoothstep(.03, -.01, line));
        float wet = max(max(damp, line < .6 && range < 160. ? swashFilm(at, line, f) : 0.),
                        max(on.wet, f.air.w * mix(1., .6, on.wood)) * .9);
        ground.color *= mix(1., .45, wet);
        float slime = smoothstep(.02, -.5, line) * (.45 + .4 * brokenNoise(at * 1.7));
        ground.color = mix(ground.color, float3(.060, .064, .022) * (.6 + ground.relief.z), slime);
        // Deeper down, fine lake chalk settles between the stones.
        float silt = smoothstep(-1.5, -6., world.y + (grain - .5) * 3.) * (1. - on.cliff);
        ground.color = mix(ground.color, float3(.17, .165, .125), silt * .75);
        ground.relief.xy *= 1. - silt * .7;
        ground.roughness = mix(ground.roughness, mix(.25, .5, on.wood), wet * step(0., world.y));
        // Light under leaves has lost its blue.
        ground.color *= mix(float3(1.), float3(1.12, 1.08, .70), max(roof, .8 * on.mist));
        s.albedo = mix(s.albedo, ground.color, near);
        s.roughness = mix(s.roughness, ground.roughness, near);
        float3 u = side == 0 ? float3(0., 0., 1.) : float3(1., 0., 0.),
               v = side == 1 ? float3(0., 0., 1.) : float3(0., 1., 0.);
        float3 fine = normalize(n + (u * ground.relief.x + v * ground.relief.y) * 1.15);
        s.normal = normalize(mix(n, fine, near * saturate(1.2 - footprint * 4.)));
        s.open *= mix(1., (.3 + .8 * ground.relief.z) * mix(1., .25, roof), near);
    }
    // Gaps between crowns and gullies in rock see less of the sky than what stands above them.
    float hollow = groundHeight(at, max(footprint, 5.), survey, land) -
                   groundHeight(at, max(footprint * 4., 28.), survey, land) +
                   woodsLift(at, max(footprint, 5.), range, woods) -
                   woodsLift(at, max(footprint * 4., 28.), range, woods);
    s.open *= mix(1., clamp(.72 + hollow * .055, .22, 1.), smoothstep(300., 1200., range));
    detailFarGround(s, world, seen, saturate(here.x), range, footprint, f);
    float2 far = mix(farShadow(world, ridges), farShadow(world, wideShade, mountainSpan), beyond);
    float lit = far.x * nearShadow(in.offset, broad, in.clip.xy, f, shadow);
    s.open *= far.y;
    Near nigh = nearTo(in.before, f, nearLight, nearPlace);
    s.open *= nigh.open;
    lit *= nigh.sun;
    Shaded out;
    float3 c = shade(s, normalize(-in.offset),
                     lit * heightLight(world.y, f) * causticSun(world, range, f, caustics), f, sh, sky);
    c += s.albedo * (nigh.bounce + lit * rippleLight(world, s.normal, range, f, caustics));
    c += s.albedo * leafLight(roof, f, sh) * far.x * nigh.open;
    // Light reaching the bed has crossed the water above it. Water.metal takes off the way back.
    if (world.y < 0.)
        c *= exp(float3(.30, .115, .105) * world.y);
    c = world.y < 0. ? c : behindClouds(throughAir(c, in.offset, air), in.offset, older, newer, f);
    out.color = float4(c, 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}

// Trace every place of a square survey towards the sun and around the horizon. `wide` takes over at its edge.
// Extents are lowest height, range, width and texel. Writes the height of the shade, openness, a place for the
// clouds' shade and half the width of the edge.
kernel void castRidges(constant Frame &f [[buffer(0)]], constant float4 &extent [[buffer(1)]],
                       constant float4 &wideExtent [[buffer(2)]], texture2d<float> survey [[texture(0)]],
                       texture2d<float> wide [[texture(1)]], texture2d<float, access::write> out [[texture(2)]],
                       uint2 at [[thread_position_in_grid]]) {
    float2 uv = (float2(at) + .5) / float2(out.get_width(), out.get_height());
    // `blur` is the width of a sample in metres.
    auto height = [&](float2 p, float blur) {
        return survey.sample(smooth_, p, level(log2(max(1., blur / extent.w)))).r * extent.y + extent.x;
    };
    float first = extent.z / 600.;
    float here = height(uv, 24.);
    float2 way = f.sun.xz / max(.001, length(f.sun.xz)) / extent.z;
    float climb = f.sun.y / max(.001, length(f.sun.xz)), ceiling = -1000., t = first, edge = 12.;
    auto raise = [&](float top, float away) {
        if (top > ceiling) {
            ceiling = top;
            edge = max(12., away * .0047);
        }
    };
    for (int i = 0; i < 170 && t < 36000.; ++i) {
        float2 p = uv + way * t;
        float blur = clamp(t / 66., 12., 96.);
        if (any(p < 0.) || any(p > 1.)) {
            p = (p - .5) * extent.z / wideExtent.z + .5;
            float h = wide.sample(smooth_, p, level(1.)).r * wideExtent.y + wideExtent.x;
            raise(h - climb * t, t);
        } else
            raise(height(p, blur) - climb * t, t);
        t *= 1.041;
    }
    // Once the sun is below the horizon, the Earth's own shadow climbs the slopes.
    float dip = min(0., f.sun.y + .004);
    if (dip < 0.)
        raise(dip * dip * .5 * 6.36e6, -dip * 6.36e6);
    float open = 0.;
    for (int k = 0; k < 12; ++k) {
        float a = (float(k) + .5) * pi / 6., most = 0., r = first;
        float2 step = float2(cos(a), sin(a)) / extent.z;
        for (int i = 0; i < 18; ++i, r *= 1.35)
            most = max(most, (height(uv + step * r, clamp(r / 33., 12., 192.)) - here) / r);
        open += 1. / (1. + most * most);
    }
    out.write(float4(ceiling, open / 12., 1., edge), at);
}
