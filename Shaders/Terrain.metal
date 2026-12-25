#include "Caustics.h"
#include "Near.h"
#include "FarGround.h"
#include "Mountains.h"
#include "Cliff.h"
#include "Slopes.h"
#include "Bank.h"
#include "Waterline.h"

struct GroundPoint {
    float4 clip [[position]];
    float3 offset; // from the eye
    float3 stray;  // from there back to the smooth survey
    float above [[clip_distance]][1];
};

struct GroundIn {
    float4 clip [[position]];
    float3 offset;
    float3 stray;
};

vertex GroundPoint raiseGround(uint id [[vertex_id]], constant Frame &f [[buffer(0)]],
                               constant float4 *grid [[buffer(1)]], constant Survey &survey [[buffer(2)]],
                               device const CliffPoint *wall [[buffer(3)]],
                               constant CliffPlace *walls [[buffer(4)]], constant int &wallCount [[buffer(5)]],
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
    place = behindCliff(place, at, h, walls, wallCount, wall);
    float3 rest = float3(at.x, h, at.y) - f.eye.xyz;
    h = place.y + woodsLift(at, step, range, woods);
    out.offset = float3(place.x, h - range * range / 1.272e7, place.z) - f.eye.xyz;
    out.stray = rest - out.offset;
    out.clip = f.clip * float4(out.offset, 1.);
    // Cut off at the lake, a far shore would leave a line of bright horizon under it in the mirror, and waves
    // would smear that. So it goes on down to the level of the mirrored eye.
    float foot = clamp((length(out.offset.xz) - 25.) * .03, 0., max(0., f.eye.y));
    out.above[0] = f.air.z > 0. ? h + .02 + foot : 1.;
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
    float lift = p.y + woodsLift(p.xz, 50., range, woods);
    out.offset = float3(p.x, lift - range * range / 1.272e7, p.z) - f.eye.xyz;
    out.stray = p - f.eye.xyz - out.offset;
    out.clip = f.clip * float4(out.offset, 1.);
    out.above[0] = max(away.x, away.y) - ringReach;
    return out;
}

fragment GroundPlace placeGround(GroundIn in [[stage_in]]) {
    return {float4(in.stray, 1. / in.clip.w), folded(normalize(cross(dfdx(in.offset), dfdy(in.offset))))};
}

// Rock as the light sees it at any distance, and how far the place stands out. `rest` lies on the smooth
// survey, `dx` and `dy` lead to the pixels beside and below.
inline float4 cliffNormal(float3 rest, float3 dx, float3 dy, float3 n, float footprint,
                          texture2d_array<float> reliefs) {
    float4 wall = scannedWall(rest, n.xz, log2(max(.001, footprint) / .0015), reliefs);
    float bed = beds(rest);
    float3 a = cross(dy, n), b = cross(n, dx);
    float area = dot(dx, a);
    float3 slope =
        ((beds(rest + dx) - bed) * a + (beds(rest + dy) - bed) * b) * sign(area) / max(abs(area), 1e-9);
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

// The photograph shows mown meadows far greener than grass is. They keep its brightness and take the turf's
// hue.
inline float3 turfed(float3 seen, float2 at, float footprint) {
    float green = smoothstep(.02, .08, seen.g - max(seen.r, seen.b)) * smoothstep(.05, .11, luminance(seen));
    if (green <= 0.)
        return seen;
    float3 turf = float3(.060, .088, .024) * clamp(luminance(seen) / .11, .7, 1.25);
    // Swaths and tufts, which the photograph is too coarse to hold.
    turf *=
        .62 + .42 * brokenNoise(at * .11, footprint * .11) + .36 * brokenNoise(at * .9 + 7., footprint * .9);
    return mix(seen, turf, green * .85);
}

// Relief measured on one of the three faces, X, Y or Z, as a lean in the world.
inline float3 tilted(float2 relief, int face) {
    float3 u = face == 0 ? float3(0., 0., 1.) : float3(1., 0., 0.),
           v = face == 1 ? float3(0., 0., 1.) : float3(0., 1., 0.);
    return u * relief.x + v * relief.y;
}

// Metres of lake that light from the bed crosses on its way to an eye above it.
inline float murk(float3 offset, float height) {
    float out = length_squared(offset.xz) / dot(offset, offset);
    return max(0., -height) / sqrt(1. - out / 1.777);
}

// Whether less than a hundredth of the bed comes through so much lake. Water.metal takes off the light that
// flour spreads, which grows with the depth. A lens in the water sees farther than one above it.
inline bool isDrowned(float3 offset, float height, constant Frame &f) {
    float path = murk(offset, height);
    return path > 9. || (f.eye.y > .3 && path * (1. + 1.6 * height * height) * .46 > 5.);
}

// Such a bed: chalk, in its mean light.
inline float3 deepBed(float3 world, constant Frame &f, device const float4 *sh, texture2d<float> ridges) {
    float2 far = farShadow(world, ridges);
    float3 day = f.sunlight.rgb * saturate(f.sun.y) * far.x + skylight(float3(0., 1., 0.), sh) * far.y;
    return float3(.15, .145, .11) / pi * day * exp(float3(.30, .115, .105) * world.y);
}

fragment Shaded
paintGround(Screen screen [[stage_in]], GroundPlace in, constant Frame &f [[buffer(0)]],
            constant Survey &survey [[buffer(2)]], device const float4 *sh [[buffer(3)]],
            texture2d<float> basin [[texture(0)]], texture2d<float> shore [[texture(1)]],
            texture2d<float> photo [[texture(2)]], texture2d<float> cover [[texture(3)]],
            texture2d_array<float> colors [[texture(4)]], texture2d_array<float> reliefs [[texture(5)]],
            texture2d<float> sky [[texture(6)]], texture3d<float> air [[texture(7)]],
            texture2d<float> ridges [[texture(8)]], depth2d_array<float> shadow [[texture(9)]],
            texture2d<float> falls [[texture(10)]], texture2d<float> fallsCover [[texture(11)]],
            texture2d<float> woods [[texture(12)]], texture2d<float> widePhoto [[texture(13)]],
            texture2d<float> wideNormals [[texture(14)]], texture2d<float> wideShade [[texture(15)]],
            texture2d<float> older [[texture(16)]], texture2d<float> newer [[texture(17)]],
            texture2d<float> conifers [[texture(18)]], texture2d<float> caustics [[texture(20)]],
            texture2d<float> nearLight [[texture(21)]], texture2d<float> nearPlace [[texture(22)]],
            texture2d<ushort> woodTiles [[texture(24)]], texture2d<float> woodFloor [[texture(25)]],
            texture3d<float> woodSky [[texture(26)]]) {
    bool cliff = in.stray.x >= cliffTag;
    float3 stray = cliff ? float3(0.) : in.stray.xyz;
    float3 sx = dfdx(stray), sy = dfdy(stray);
    float2 pixel = float2(dfdx(screen.uv.x), dfdy(screen.uv.y));
    if (in.stray.w <= 0.) {
        discard_fragment();
        return {};
    }
    Land land{basin, shore, falls};
    LineOfSight eye = lineOfSight(screen.uv, pixel, f);
    float3 offset = eye.from + eye.way * in.stray.w, world = offset + f.eye.xyz;
    world.y += length_squared(offset.xz) / 1.272e7;
    float4 before = f.previous * float4(offset, 1.);
    float2 motion = screenMotion(f.clip * float4(offset, 1.), before, f);
    if (isDrowned(offset, world.y, f))
        return {float4(deepBed(world, f, sh, ridges), 1.), motion};
    // Where the lines of sight through the pixels beside and below meet the triangle.
    float3 plane = unfolded(in.facing);
    float ahead = dot(plane, offset - eye.from);
    float3 dx = eye.from + eye.across * (ahead / dot(plane, eye.across)) - offset,
           dy = eye.from + eye.down * (ahead / dot(plane, eye.down)) - offset;
    float2 at = world.xz;
    Spot spot = {at, dx.xz, dy.xz};
    float range = length(offset);
    float footprint = range * f.up.w;
    float3 n = groundNormal(at, footprint, survey, land), broad = n;
    gradient2d wide(dx.xz / farSpan, dy.xz / farSpan);
    // By a cut wall all of it is stone. The photograph and what grows on the ground are only asked from afar.
    bool bareWall = cliff && range < 140.;
    float3 seen =
        bareWall ? float3(.2) : turfed(photo.sample(smooth_, at / farSpan + .5, wide).rgb, at, footprint);
    float beyond = outsideBasin(at);
    if (!bareWall)
        n = woodsNormal(n, at, footprint, range, woods);
    if (beyond > 0.) {
        seen = mix(
            seen,
            widePhoto
                .sample(smooth_, at / mountainSpan + .5, gradient2d(dx.xz / mountainSpan, dy.xz / mountainSpan))
                .rgb,
            beyond);
        n = normalize(mix(n, mountainNormal(at, footprint, wideNormals), beyond));
    }
    if (!bareWall)
        seen = fields(seen, world, broad, range, footprint);
    // High grass bleaches to straw weeks before the woods turn.
    float straw =
        smoothstep(.1, .7, f.year.x) * smoothstep(850., 1500., world.y) * smoothstep(0., .02, seen.g - seen.r);
    seen = mix(seen, float3(1.35, .98, .55) * luminance(seen) * 1.1, straw * .8);
    float3 here = bareWall ? float3(0.) : standing(spot, survey, cover, fallsCover);
    // Woods too far for single trees: the lidar's canopy, dark where the photograph shows conifers.
    if (!bareWall)
        here.x = max(here.x, smoothstep(3., 9., 40. * woods.sample(smooth_, at / farSpan + .5, wide).r) *
                                 (1. - beyond));
    here.x = max(here.x, darkWoods(seen, world.y, broad) * beyond);
    // Which of them have needles is known from the forest inventory, and beyond it from the height.
    float firs =
        bareWall ? 0.
                 : mix(conifers.sample(smooth_, at / farSpan + .5).r, smoothstep(350., 950., world.y), beyond);
    float3 leaves =
        mix(mix(float3(.024, .048, .010), float3(.044, .070, .013), smoothstep(.03, .13, luminance(seen))),
            float3(.012, .023, .012), firs);
    // The photograph is of summer. The broadleaf wood in it turns.
    leaves = mix(leaves, float3(.092, .052, .010),
                 smoothstep(.3, .9, f.year.x) * (1. - firs) * mix(.45, 1., valueNoise(at / 19.)));
    // A metre in plan can cover twenty metres of cliff. The canopy map projects the
    // trees above and below across that whole face. Use the slope the camera actually sees.
    // On the fine grid the displaced facets are smaller than the paint. Keep
    // its projection stable across them and follow the survey's larger breaks.
    float closeWall = smoothstep(42., 22., range);
    float projected = closeWall * .87;
    if (cliff) {
        // At arm's length a single triangle can cover a hand. Keep the grain continuous across it.
        float far = smoothstep(3., 10., range);
        n = broad = normalize(mix(unfolded(in.stray.yz), plane, .25 * far));
        projected = mix(1., .38, far);
    }
    float3 facing = normalize(mix(abs(plane), abs(broad), projected));
    if (cliff && range < 6.) {
        // When a fold turns edge-on to a projection its footprint collapses to a line.
        float3 safe = clamp(facing, .38 * abs(plane), .08 + 1.75 * abs(plane));
        facing = mix(safe, facing, smoothstep(3., 6., range));
    }
    float upright = smoothstep(.64, .32, min(facing.y, broad.y)) * smoothstep(1100., 800., range);
    float grain = brokenNoise(at * .31, footprint * .31);
    Covering on;
    // The walls stand out from the survey and draw a narrow ledge between them upright, so it is rock like
    // them.
    float3 wall = bareWall ? broad : groundNormal(at, max(footprint, 5.), survey, land);
    float ledge = smoothstep(.34, .5, 1. - wall.y) * (1. - cliffShare(n.y, .5));
    n = normalize(mix(n, wall, ledge));
    on.cliff = max(max(cliffShare(n.y, grain), ledge), upright);
    here.xz *= 1. - upright;
    // Smooth out survey noise along the fall line. Scanned relief supplies the smaller breaks.
    n = normalize(mix(n, wall, upright * smoothstep(45., 140., range)));
    on.mist = misted(at, survey, fallsCover);
    on.wood = saturate(max(max(here.x * 1.6 - .15, here.z), on.mist));
    on.earth = 0.;
    on.wet = here.y;
    on.beach =
        saturate(smoothstep(.95, .2, world.y + (grain - .5) * 1.1) * smoothstep(.55, .3, 1. - n.y) * 1.6);
    Surface s;
    s.albedo = mix(seen * .9, leaves, saturate(here.x));
    float bare = max(on.cliff, barren(seen) * smoothstep(.14, .24, 1. - broad.y)) * (1. - saturate(here.x));
    // Up to here only the scans show, and nothing of the colours seen from afar.
    if (bare > 0. && range > 150.)
        s.albedo = mix(s.albedo, limestone(seen, world, n, footprint, colors), bare);
    s.roughness = .92;
    s.metal = 0.;
    s.leaf = 0.;
    s.coat = 0.;
    s.open = 1.;
    if (cliff) {
        n = broad;
        on = Covering{0., 0., 1., 0., 0., 0.};
        bare = 1.;
        upright = 1.;
    } else if (on.cliff > 0. && range < 500.)
        on.earth = lowBank(at, survey, land);
    // From across the water a cut wall takes the look of the rock around it, so its edges do not show.
    float remote = cliff ? smoothstep(45., 125., range) : 1.;
    if (remote * bare > 0. && range < 6000.) {
        // Beside an edge the neighbour lies on another slope, and what it strays by says nothing here.
        sx *= step(length_squared(sx), length_squared(dx));
        sy *= step(length_squared(sy), length_squared(dy));
        float4 crag = cliffNormal(offset + stray + f.eye.xyz, dx + sx, dy + sy, n, footprint, reliefs);
        n = normalize(mix(n, crag.xyz, bare * remote));
        // What lies back between the ledges sees less sky.
        s.open *= mix(1., clamp(.62 + crag.w * .55, .22, 1.), bare * remote);
    }
    float far_ = smoothstep(500., 1400., range) * smoothstep(1600., 1000., range);
    if (far_ > 0. && footprint < 6.) {
        float leafy = smoothstep(.13, .07, luminance(seen)) * smoothstep(.0, .012, seen.g - seen.r) * far_;
        float3 crown = crowns(at);
        n = normalize(n + float3(crown.x, 0., crown.y) * leafy * 1.1 * smoothstep(6., 2., footprint));
        s.open *= mix(1., .45 + .75 * crown.z, leafy * smoothstep(6., 2., footprint));
    }
    s.normal = n;
    float sheen = .04;
    // From afar the floor of a wood is as dark as its leaves, and walls keep the look of rock.
    float near = smoothstep(1500., 500., range) * (1. - max(bare, on.wood) * smoothstep(150., 450., range)),
          leafage = overhung(at, survey, cover, fallsCover), roof = leafage * (1. - .85 * upright),
          beside = lakeside(world.y);
    Shelter shelter;
    if (near > 0.)
        shelter = shelterAt(world + n * .5, Woodlight{woodTiles, woodFloor, woodSky});
    if (shelter.known)
        roof = shelter.roof() * (1. - .85 * upright);
    if (near > 0.) {
        // A slope is painted from the face it turns to most. Where a second one is nearly as good, they meet
        // along a border as ragged as the stones, which lies still.
        float ragged = .7 * brokenNoise(world.xz * 6.1 + world.y * 4.3) - .35;
        float3 share = facing * facing;
        share *= share * float3(1., 1. + ragged, 1. - ragged);
        int side = share.y >= max(share.x, share.z) ? 1 : share.x >= share.z ? 0 : 2;
        Spot face_ = side == 1 ? spot : side == 0 ? Spot{world.zy, dx.zy, dy.zy} : Spot{world.xy, dx.xy, dy.xy};
        Sample ground = bank(world, footprint, broad, n, face_, seen, on, colors, reliefs);
        fineGround(ground, face_, range, reliefs);
        float3 tilt = tilted(ground.relief.xy, side);
        if (cliff) {
            float4 marks = cliffMarks(in.stray.x);
            marks.w *= 1. - remote;
            float seep = marks.y * smoothstep(.12, .54, ground.relief.z);
            float stain = smoothstep(.51, .71, brokenNoise(world.xy * float2(.92, .15)));
            float shelf = smoothstep(.28, .67, n.y);
            // Pale, weathered faces catch the light. Only the upward shelves retain the bank's moss.
            float wear = smoothstep(.65, .99, marks.x) * (1. - shelf);
            float3 chalk = float3(1.07, 1., .94) * mix(luminance(ground.color), .24, .26 * wear);
            float3 stone = mix(chalk, ground.color, shelf);
            stone *= mix(1., 2. * marks.z, .68) * mix(1., .32, seep);
            stone *= mix(.45, 1.08, smoothstep(.21, .67, world.y + grain * .21));
            stone *= mix(float3(1.), float3(1.35, .86, .53), stain * (.22 + .78 * seep));
            ground.color = mix(ground.color, stone, marks.w);
            tilt *= 1. - .26 * wear * marks.w;
            ground.roughness = mix(ground.roughness, .32, seep * marks.w);
            s.open *= mix(1., .06 + .94 * marks.x, marks.w);
            roof *= 1. - marks.w * smoothstep(.18, -.45, n.y);
        }
        // Stones darken and shine where the lake or a stream keeps them wet. Algae cover the bed below.
        float line = world.y + (grain - .5) * .12 + (ground.relief.z - .5) * .07;
        // Rock and stones, as against soil, litter and turf.
        float stone = saturate(max(on.cliff * (1. - on.earth), on.beach));
        Foot foot = waterline(at, world.y, grain, ground.relief.z, f);
        foot.wet = max(foot.wet, max(on.wet, f.air.w * mix(1., .6, on.wood)) * .9);
        ground.color = stained(ground.color, foot, mix(.42, .6, stone), line);
        float wet = foot.wet;
        // Deeper down, fine lake chalk settles between the stones.
        float silt = smoothstep(-1.5, -6., world.y + (grain - .5) * 3.) * (1. - on.cliff);
        ground.color = mix(ground.color, float3(.17, .165, .125), silt * .75);
        tilt *= 1. - silt * .7;
        ground.roughness = mix(ground.roughness, mix(.25, .5, on.wood), wet * step(0., world.y));
        // Light under leaves has lost its blue. Bare stone shows it only in `leafLight`, or it would look like
        // clay.
        ground.color *=
            mix(float3(1.), float3(1.12, 1.08, .70),
                max(max(roof * (1. - .6 * beside), leafage * upright), .8 * on.mist) * (1. - stone));
        s.albedo = mix(s.albedo, ground.color, near);
        // Soil, litter, turf and moss swallow the light that bare stone or a film of water would mirror.
        float hard = saturate(max(max(on.cliff * (1. - on.earth), on.beach), wet));
        sheen = mix(sheen, mix(.008, .035, hard) * saturate(.4 + ground.relief.z), near);
        s.roughness = mix(s.roughness, ground.roughness, near);
        float3 fine = normalize(n + (tilt - dot(tilt, n) * n) * 1.15);
        s.normal = normalize(mix(n, fine, near * saturate(1.2 - footprint * 4.)));
        s.open *= mix(1.,
                      (.3 + .8 * ground.relief.z) *
                          (shelter.known ? shelter.open(s.normal) : mix(1., mix(.25, .62, beside), roof)),
                      near);
    }
    // Gaps between crowns and gullies in rock see less of the sky than what stands above them.
    if (range > 300.) {
        float hollow = groundHeight(at, max(footprint, 5.), survey, land) -
                       groundHeight(at, max(footprint * 4., 28.), survey, land) +
                       woodsLift(at, max(footprint, 5.), range, woods) -
                       woodsLift(at, max(footprint * 4., 28.), range, woods);
        s.open *= mix(1., clamp(.72 + hollow * .055, .22, 1.), smoothstep(300., 1200., range));
    }
    detailFarGround(s, world, seen, saturate(here.x), firs, range, footprint, f);
    float2 far = mix(farShadow(world, ridges), farShadow(world, wideShade, mountainSpan), beyond);
    float lit = far.x * nearShadow(offset, mix(broad, wall, upright), screen.clip.xy, f, shadow);
    s.open *= far.y;
    Near nigh = nearTo(before, f, nearLight, nearPlace);
    s.open *= nigh.open;
    lit *= nigh.sun;
    Shaded out;
    float3 sunShare = lit * heightLight(world.y, f) * causticSun(world, range, f, caustics);
    float3 c = shade(s, normalize(-offset), sunShare, f, sh, sky, sheen);
    // Woods and meadows have no surface that could shine under a low sun. Blades and crowns shade each other
    // instead, and their rims let some of the light through.
    float crowned = saturate(max(here.x, 1. - bare)) * smoothstep(300., 900., range);
    if (crowned > 0.) {
        float along = saturate(dot(normalize(offset), f.sun.xyz)), nl = dot(s.normal, f.sun.xyz);
        float3 sun = f.sunlight.rgb * sunShare * (saturate(nl) + saturate(.25 + nl) * pow(along, 4.) * .5);
        c = mix(c, s.albedo / pi * (sun + skylight(s.normal, sh) * s.open), crowned);
    }
    c += s.albedo * (nigh.bounce + lit * rippleLight(world, s.normal, range, f, caustics));
    c += s.albedo * leafLight(roof, world.y, f, sh) * far.x * nigh.open;
    c += s.albedo / pi * secondGlow(s.normal, world.y, f, sh) * s.open;
    // Light reaching the bed has crossed the water above it. Water.metal takes off the way back.
    if (world.y < 0.)
        c *= exp(float3(.30, .115, .105) * world.y);
    c = world.y < 0. ? c : behindClouds(throughAir(c, offset, air), offset, older, newer, f);
    out.color = float4(c, 1.);
    out.motion = motion;
    return out;
}
