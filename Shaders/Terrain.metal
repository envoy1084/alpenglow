#include "Caustics.h"
#include "Near.h"
#include "FarGround.h"
#include "Mountains.h"
#include "Slopes.h"
#include "Bank.h"
#include "Water.h"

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

// The nearest ground of a pixel, kept in tile memory until everything solid is drawn. Its triangles are often
// thinner than a pixel, and the GPU shades four pixels for each, so only what stays in sight is painted, once.
struct GroundPlace {
    float4 stray [[color(2)]];  // w: metres ahead of the eye, 0 where something else is nearer
    float2 facing [[color(3)]]; // of the triangle, folded onto a square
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

// A unit vector on a square of -1 to 1 and back: the lower half folds out over the corners.
inline float2 folded(float3 n) {
    n /= abs(n.x) + abs(n.y) + abs(n.z);
    return n.y >= 0. ? n.xz : (1. - abs(n.zx)) * select(float2(-1.), float2(1.), n.xz >= 0.);
}

inline float3 unfolded(float2 p) {
    float3 n = float3(p.x, 1. - abs(p.x) - abs(p.y), p.y);
    n.xz -= saturate(-n.y) * select(float2(-1.), float2(1.), n.xz >= 0.);
    return normalize(n);
}

fragment GroundPlace placeGround(GroundIn in [[stage_in]]) {
    return {float4(in.stray, 1. / in.clip.w), folded(normalize(cross(dfdx(in.offset), dfdy(in.offset))))};
}

// Lines of sight: a place on the picture lies at `from` + way * metres ahead. The mirror looks up from below.
struct Sight {
    float3 from, way, across, down;
};

inline Sight sight(float2 uv, float2 pixel, constant Frame &f) {
    float2 step = float2(2., -2.) * pixel, ndc = uv * float2(2., -2.) - float2(1., -1.) - f.jitter.xy;
    float turn = 1.;
    Sight s;
    s.from = 0.;
    if (f.air.z > 0.) {
        ndc.y = (ndc.y - f.wash.w) / f.wash.z;
        step.y /= f.wash.z;
        turn = -1.;
        s.from.y = -2. * f.eye.y;
    }
    s.way = f.forward.xyz + f.right.xyz * ndc.x + f.up.xyz * ndc.y;
    s.across = s.way + f.right.xyz * step.x;
    s.down = s.way + f.up.xyz * step.y;
    s.way.y *= turn;
    s.across.y *= turn;
    s.down.y *= turn;
    return s;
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

fragment Shaded paintGround(Screen screen [[stage_in]], GroundPlace in, constant Frame &f [[buffer(0)]],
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
    float3 sx = dfdx(in.stray.xyz), sy = dfdy(in.stray.xyz);
    float2 pixel = float2(dfdx(screen.uv.x), dfdy(screen.uv.y));
    if (in.stray.w == 0.) {
        discard_fragment();
        return {};
    }
    Land land{basin, shore, falls};
    Sight eye = sight(screen.uv, pixel, f);
    float3 offset = eye.from + eye.way * in.stray.w, world = offset + f.eye.xyz;
    world.y += length_squared(offset.xz) / 1.272e7;
    float4 before = f.previous * float4(offset, 1.);
    float2 motion = screenMotion(f.clip * float4(offset, 1.), before, f);
    if (murk(offset, world.y) > 9.)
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
    float3 seen = turfed(photo.sample(smooth_, at / farSpan + .5, wide).rgb, at);
    float beyond = outsideBasin(at);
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
    seen = fields(seen, world, broad, range, footprint);
    float3 here = standing(spot, survey, cover, fallsCover);
    // Woods too far for single trees: the lidar's canopy, dark where the photograph shows conifers.
    here.x =
        max(here.x, smoothstep(3., 9., 40. * woods.sample(smooth_, at / farSpan + .5, wide).r) * (1. - beyond));
    here.x = max(here.x, darkWoods(seen, world.y, broad) * beyond);
    float3 leaves =
        mix(float3(.012, .026, .009), float3(.034, .060, .012), smoothstep(.03, .13, luminance(seen)));
    // A metre in plan can cover twenty metres of cliff. The canopy map projects the
    // trees above and below across that whole face. Use the slope the camera actually sees.
    // On the fine grid the displaced facets are smaller than the paint. Keep
    // its projection stable across them and follow the survey's larger breaks.
    float closeWall = smoothstep(42., 22., range);
    float3 facing = normalize(mix(abs(plane), abs(broad), closeWall * .87));
    float upright = smoothstep(.64, .32, min(facing.y, broad.y)) * smoothstep(1100., 800., range);
    float grain = brokenNoise(at * .31);
    Covering on;
    // The walls stand out from the survey and draw a narrow ledge between them upright, so it is rock like
    // them.
    float3 wall = groundNormal(at, max(footprint, 5.), survey, land);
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
    if (bare > 0.)
        s.albedo = mix(s.albedo, limestone(seen, world, n, footprint, colors), bare);
    s.roughness = .92;
    s.metal = 0.;
    s.leaf = 0.;
    s.coat = 0.;
    s.open = 1.;
    if (on.cliff > 0. && range < 500.)
        on.earth = lowBank(at, survey, land);
    if (bare > 0. && range < 6000.) {
        // Beside an edge the neighbour lies on another slope, and what it strays by says nothing here.
        sx *= step(length_squared(sx), length_squared(dx));
        sy *= step(length_squared(sy), length_squared(dy));
        float4 crag = cliffNormal(offset + in.stray.xyz + f.eye.xyz, dx + sx, dy + sy, n, footprint, reliefs);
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
          roof = overhung(at, survey, cover, fallsCover) * (1. - .85 * upright), beside = lakeside(world.y);
    if (near > 0.) {
        // Each block of four pixels takes one of the three faces a slope could be painted from. The upscaler
        // blends them.
        float3 share = facing * facing * facing * facing;
        share *= smoothstep(.08, .32, share / max(max(share.x, share.y), share.z));
        float pick = dither(floor(screen.clip.xy * .5), f.jitter.w) * (share.x + share.y + share.z);
        int side = pick < share.y ? 1 : pick < share.y + share.x ? 0 : 2;
        Spot face_ = side == 1 ? spot : side == 0 ? Spot{world.zy, dx.zy, dy.zy} : Spot{world.xy, dx.xy, dy.xy};
        Sample ground = bank(world, footprint, broad, n, face_, seen, on, colors, reliefs);
        // Stones darken and shine where the lake or a stream keeps them wet. Algae cover the bed below.
        float line = world.y + (grain - .5) * .12 + (ground.relief.z - .5) * .07;
        // The wash climbs with the wind and leaves stones wet, then damp.
        float reach = .05 + .03 * f.wind.z;
        float damp = max(.55 * smoothstep(reach + .06, reach - .03, line), smoothstep(.03, -.01, line));
        float wet = max(max(damp, line < .6 && range < 160. ? swashFilm(at, line, f) : 0.),
                        max(on.wet, f.air.w * mix(1., .6, on.wood)) * .9);
        ground.color *= mix(1., .42, wet * smoothstep(-.7, -.05, line));
        ground.color *= washTint(line, grain, ground.relief.z);
        // Deeper down, fine lake chalk settles between the stones.
        float silt = smoothstep(-1.5, -6., world.y + (grain - .5) * 3.) * (1. - on.cliff);
        ground.color = mix(ground.color, float3(.17, .165, .125), silt * .75);
        ground.relief.xy *= 1. - silt * .7;
        ground.roughness = mix(ground.roughness, mix(.25, .5, on.wood), wet * step(0., world.y));
        // Light under leaves has lost its blue.
        ground.color *= mix(float3(1.), float3(1.12, 1.08, .70), max(roof * (1. - .6 * beside), .8 * on.mist));
        s.albedo = mix(s.albedo, ground.color, near);
        s.roughness = mix(s.roughness, ground.roughness, near);
        float3 u = side == 0 ? float3(0., 0., 1.) : float3(1., 0., 0.),
               v = side == 1 ? float3(0., 0., 1.) : float3(0., 1., 0.);
        float3 tilt = u * ground.relief.x + v * ground.relief.y;
        float3 fine = normalize(n + (tilt - dot(tilt, n) * n) * 1.15);
        s.normal = normalize(mix(n, fine, near * saturate(1.2 - footprint * 4.)));
        s.open *= mix(1., (.3 + .8 * ground.relief.z) * mix(1., mix(.25, .62, beside), roof), near);
    }
    // Gaps between crowns and gullies in rock see less of the sky than what stands above them.
    float hollow = groundHeight(at, max(footprint, 5.), survey, land) -
                   groundHeight(at, max(footprint * 4., 28.), survey, land) +
                   woodsLift(at, max(footprint, 5.), range, woods) -
                   woodsLift(at, max(footprint * 4., 28.), range, woods);
    s.open *= mix(1., clamp(.72 + hollow * .055, .22, 1.), smoothstep(300., 1200., range));
    detailFarGround(s, world, seen, saturate(here.x), range, footprint, f);
    float2 far = mix(farShadow(world, ridges), farShadow(world, wideShade, mountainSpan), beyond);
    float lit = far.x * nearShadow(offset, mix(broad, wall, upright), screen.clip.xy, f, shadow);
    s.open *= far.y;
    Near nigh = nearTo(before, f, nearLight, nearPlace);
    s.open *= nigh.open;
    lit *= nigh.sun;
    Shaded out;
    float3 sunShare = lit * heightLight(world.y, f) * causticSun(world, range, f, caustics);
    float3 c = shade(s, normalize(-offset), sunShare, f, sh, sky);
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
    // Light reaching the bed has crossed the water above it. Water.metal takes off the way back.
    if (world.y < 0.)
        c *= exp(float3(.30, .115, .105) * world.y);
    c = world.y < 0. ? c : behindClouds(throughAir(c, offset, air), offset, older, newer, f);
    out.color = float4(c, 1.);
    out.motion = motion;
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
