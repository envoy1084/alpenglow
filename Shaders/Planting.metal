#include "Planted.h"

// Chooses what of the shore to draw this frame, and grows everything small around the eye.

struct Drawing {
    atomic_uint indexCount, instances, firstIndex, baseVertex, firstInstance;
};

// Where the instances of one kind, level and view go: first slot, how many fit.
struct Bucket {
    uint start, room;
};

struct Field {
    float spacing;
    int cells;
    int group;
    float reach;
};

constant int levels = 3;

// What the views besides the eye's reach. Mirrors `Others` in ScatterRenderer.swift.
struct Others {
    float4 mirror[4]; // the sides of the mirror's view, facing in
    float4 right, up; // across the sun's rays
    float4 square[3]; // the middle of each square of shadow from the eye, and half its width
    int4 drawn;       // whether each square and then the mirror is drawn this frame
};

struct Stage {
    constant Frame *f;
    constant Kind *kinds;
    int count;
    device Drawing *drawings;
    constant Bucket *buckets;
    device Planted *seen;
    float reach; // how far things lie, against the usual
    constant Others *others;
};

inline void put(Planted p, int view, int level_, Stage s) {
    int index = (view * s.count + int(p.kind)) * levels + level_;
    uint slot = atomic_fetch_add_explicit(&s.drawings[index].instances, 1, memory_order_relaxed);
    if (slot < s.buckets[index].room)
        s.seen[s.buckets[index].start + slot] = p;
}

// Whether a thing can be in the mirror, or in the column of light that falls on a square of shadow.
inline bool mirrored(float3 o, float radius, constant Others &others) {
    bool in = others.drawn.w != 0;
    for (int i = 0; i < 4; ++i)
        in &= dot(others.mirror[i], float4(o, 1.)) > -radius;
    return in;
}

inline bool shades(float3 o, float radius, int square, constant Others &others) {
    float3 aside = o - others.square[square].xyz;
    float room = others.square[square].w + radius;
    return others.drawn[square] != 0 && abs(dot(aside, others.right.xyz)) < room &&
           abs(dot(aside, others.up.xyz)) < room;
}

// View 0 is what the eye sees. The mirror and the squares of shadow take what is close by, one level coarser.
inline void offer(Planted p, Stage s) {
    constant Frame &f = *s.f;
    constant Kind &k = s.kinds[p.kind];
    float radius = k.shape.y * p.size;
    float3 o = float3(p.place) + spin(turnOf(p), float3(0., k.shape.x * p.size, 0.)) - f.eye.xyz;
    float range = length(o), pixels = radius / max(range, .1) / f.up.w;
    if (range - radius > k.shape.z * s.reach || pixels < 1.3 / min(1., s.reach))
        return;
    int level_ = k.use.z != 0 ? (pixels > 208.  ? 0
                                 : pixels > 44. ? 1
                                                : 2)
                              : (pixels > 95.   ? 0
                                 : pixels > 30. ? 1
                                                : 2);
    float ahead = dot(o, f.forward.xyz), wide = length(f.right.xyz), high = length(f.up.xyz);
    bool shown = ahead > -radius &&
                 abs(dot(o, f.right.xyz)) / wide < ahead * wide + radius * sqrt(1. + wide * wide) &&
                 abs(dot(o, f.up.xyz)) / high < ahead * high + radius * sqrt(1. + high * high);
    if (k.shape.w > 0.)
        p.brushed = float(length((f.boat * float4(o, 1.)).xyz) < 2.5 + radius);
    if (shown)
        put(p, 0, level_, s);
    if (k.use.y == 0 || o.y + f.eye.y + radius <= -.08 || range >= (k.use.x == stone ? 260. : 90.))
        return;
    level_ = min(level_ + 1, 2);
    // Wind bends it, and its middle may lie beside its root.
    radius = radius * 1.3 + (k.use.x > wood ? .5 : 0.);
    if (mirrored(o, radius, *s.others))
        put(p, 1, level_, s);
    // Leaves only matter in the sharpest square.
    for (int square = 0; square < (k.use.x > wood ? 1 : 3); ++square)
        if (shades(o, radius, square, *s.others))
            put(p, 2 + square, level_, s);
}

kernel void siftScatter(constant Frame &f [[buffer(0)]], constant Kind *kinds [[buffer(1)]],
                        constant int &count [[buffer(2)]], device Drawing *drawings [[buffer(3)]],
                        constant Bucket *buckets [[buffer(4)]], device Planted *seen [[buffer(5)]],
                        const device Planted *all [[buffer(6)]], constant float &reach_ [[buffer(9)]],
                        constant Others &others [[buffer(10)]], uint id [[thread_position_in_grid]]) {
    Planted p = all[id];
    // The baked record uses the brush slot for a shorter reach on loose stone and wood.
    // Grown plants and older bakes leave it zero. Only visible instances need the brush state.
    if (p.brushed > 0.) {
        float range = distance(float3(p.place), f.eye.xyz);
        float reach = p.brushed * reach_;
        if (range >= reach)
            return;
        p.size *= smoothstep(reach, reach * .8, range);
        p.brushed = 0.;
    }
    offer(p, Stage{&f, kinds, count, drawings, buckets, seen, reach_, &others});
}

// The order of Art/Shore/kinds.json.
enum Name {
    wedge = 2,
    flat = 5,
    round_ = 6,
    mossA = 10,
    cobble = 18,
    fernA = 22,
    fernB,
    shrub,
    creeper,
    weedPlant,
    sedge,
    reed,
    pondweed,
    ivy,
    fallenLeaves,
    alpenrose,
    daisies,
    buttercups,
    bells,
    meadow,
    seedling,
    turf,
    rootlets,
    wall,
    malefern,
    karst = 42,
    flakes = 54,
    hartstongue = 60,
    bramble,
    chara,
    cushion,
    shells
};

struct Site {
    float2 at;
    float height;
    float3 normal;
    float wood, wet, green, mist;
    float luck, second, size;
    bool lakeside;
    bool tended; // a garden, where nobody lets ferns and brambles grow
    float mown;  // 1 on a lawn beside a house
    float edge;  // 1 where a bank breaks off just downhill
};

struct Choice {
    int kind;
    float size;
    float follow; // how far it leans with the ground
    float bury;   // metres
    bool out;     // turned to look down the slope
};

constant Choice nothing = {-1, 0., 0., 0., false};

inline Choice pebbles(Site s) {
    if (s.height > .5 || s.height < -3.5 || s.normal.y < .72)
        return nothing;
    if (s.lakeside && s.height < -.1 && s.height > -2. && s.normal.y > .94 && s.luck < .003)
        return {shells, .68 + .40 * s.size, 1., .001};
    float thick = smoothstep(.35, .62, brokenNoise(s.at * .21)) * smoothstep(.5, .2, s.height) *
                  mix(.35, 1., smoothstep(-2.5, -.3, s.height));
    if (s.luck > thick * .9)
        return nothing;
    float size = exp((s.size - .5) * 1.9) * .95;
    return {cobble + int(s.second * 3.99), size, .8, .02 * size};
}

inline Choice stones(Site s) {
    float shore = smoothstep(1.3, .5, s.height) * smoothstep(-4.5, -2., s.height);
    float thick = max(shore * smoothstep(.42, .66, brokenNoise(s.at * .16 + 40.)) * .8,
                      max(smoothstep(.4, .8, s.wet) * .7, .02));
    if (s.lakeside && s.height > -3. && s.height < .54 && s.normal.y > .93 && s.luck < .18 + .38 * thick)
        return {flakes + int(s.second * 5.99), .65 + .55 * s.size, 1., .011};
    if (s.luck > thick || s.normal.y < .72 || s.wet > .42)
        return nothing;
    if (s.lakeside && s.height < 3. && s.height > -3.) {
        // Partly embed each loose chip along the slope normal. The open base of
        // a scan shows through a steep lip when the terrain moves under it.
        float size = .065 + .09 * s.size * s.size;
        return {karst + int(s.second * 11.99), size, 1., .24 * size};
    }
    if (s.height < -3.5)
        return nothing;
    int kinds[4] = {wedge, flat, round_, mossA};
    float size = .10 + .30 * s.size * s.size;
    return {kinds[int(s.second * 3.99)], size, .5, .12 * size};
}

inline Choice carpet(Site s, bool bank) {
    if (s.height < .35 || s.normal.y < .62 || s.wet > .42)
        return nothing;
    if (s.lakeside && s.height < 3. && s.wood > .24 && s.luck < .20 && brokenNoise(s.at * 1.4) > .44)
        return {cushion, .65 + .72 * s.size, 1., .014};
    // Litter collects in pockets between the tufts on sheltered shelves.
    if (bank && s.wet < .28) {
        float pocket = brokenNoise(s.at * .65 + 14.);
        if (s.luck < .12 + .76 * smoothstep(.38, .69, pocket))
            return {fallenLeaves, .61 + .61 * s.size, 1., .004};
        return nothing;
    }
    if (s.wood < .3 && (s.green > .012 || (s.height < 5. && brokenNoise(s.at * .31 + 90.) > .38))) {
        float patch = brokenNoise(s.at * .19 + 60.);
        if (s.second < .10 && patch > .5)
            return {patch > .62   ? daisies
                    : patch > .55 ? buttercups
                                  : bells,
                    (.8 + .5 * s.size) * (1. - .55 * s.mown), .3, 0.};
        return {meadow, (.75 + .6 * s.size) * (1. - .72 * s.mown), .7, .01};
    }
    if (s.wood >= .3 && s.wet < .2 && s.luck < .55)
        return {fallenLeaves, .8 + .5 * s.size, 1., 0.};
    return nothing;
}

inline Choice undergrowth(Site s, bool bank) {
    float steep = 1. - s.normal.y, clump = brokenNoise(s.at * .17 + 80.);
    // Reeds stand in the few bays where the bed is almost flat.
    if (s.height > -.9 && s.height < .22 && s.normal.y > .982 && brokenNoise(s.at * .034 + 20.) > .54)
        return s.luck < .85 ? Choice{reed, .8 + .4 * s.size, 0., .02} : nothing;
    if (s.lakeside && s.height > -.12 && s.height < .34 && s.normal.y > .89 && clump > .52 && s.wet < .32)
        return {sedge, .62 + .67 * s.size, .3, .02};
    if (s.height < .16 || s.wet > .42)
        return nothing;
    // Spray keeps the banks of a fall as green as the edge of the lake.
    float edge = max(smoothstep(3.5, .5, s.height), s.mist);
    if (s.lakeside && s.height < 3. && steep > .26 && steep < .59 && s.luck < .22)
        return {s.second < .53 ? rootlets : turf, .72 + .49 * s.size, .25, .07, true};
    if (s.edge > 0. && s.wet < .3 && s.luck < .85)
        return s.second < .72 ? Choice{turf, .75 + .5 * s.size, .25, .03, true}
                              : Choice{rootlets, .7 + .7 * s.size, .4, .05, true};
    if (s.tended)
        return nothing;
    if (s.lakeside && s.height < 4. && steep < .52 && s.wood + edge > .6) {
        // Ferns grow together in damp hollows. Leave dry patches open down to the litter.
        float hollow = brokenNoise(s.at * .58 + 34.);
        if (bank && hollow > .43 && s.luck < .73 && steep < .43)
            return {s.second < .73 ? malefern : fernA, .78 + .64 * s.size, .26, .028};
        if (s.second < .30 && clump > .38)
            return {hartstongue, .88 + .24 * s.size, .34, .012};
        if (s.second > .84 && s.height > .48)
            return {bramble, .67 + .41 * s.size, .29, .018};
    }
    if (steep > .30) {
        float ivied = s.height < 9. ? .36 : .44;
        if (s.luck < (.8 - .45 * s.mist) * smoothstep(ivied, ivied + .12, brokenNoise(s.at * .23 + 11.)))
            return {ivy, .7 + 1.1 * s.size * s.size, 1., 0., true};
        // A bank of earth by the lake grows over with ferns and brambles.
        float low = smoothstep(9., 5., s.height);
        if (s.luck > (s.mist > .3 ? .40 : mix(.88, .52, low)) && steep < .62)
            return {s.second < .30 * low            ? shrub
                    : s.second < .35 && s.mist < .3 ? alpenrose
                    : s.second < .85                ? malefern
                                                    : fernB,
                    .5 + .7 * s.size, .4, .02};
        return nothing;
    }
    if (s.height < .8 && s.luck < .5 * smoothstep(.38, .6, clump))
        return {sedge, .7 + .8 * s.size, .3, .01};
    if (s.wood < .3 && s.green < .012 && s.wet < .05)
        return nothing;
    float shade = max(s.wood, edge);
    if (s.luck < .5 * shade * smoothstep(.36, .52, clump + .1 * s.mist))
        return {s.second < .84 ? malefern : s.second < .92 ? fernA : fernB, .6 + .8 * s.size, .4, .01};
    float rest = s.luck - .5;
    if (rest > 0. && rest < .16 * edge + .06 * s.wood)
        return {shrub, .6 + .7 * s.size, .15, .02};
    if (rest > .2 && rest < .2 + .16 * shade)
        return {creeper, .7 + .8 * s.size, .4, .02};
    if (rest > .37 && rest < .44 && s.wood > .3)
        return {weedPlant, .8 + .7 * s.size, .6, 0.};
    if (rest > .30 && rest < .37 && s.wood > .3)
        return {seedling, .5 + 1. * s.size, .1, .01};
    if (rest > .45 && rest < .47 && steep > .12)
        return {alpenrose, .7 + .6 * s.size, .3, .02};
    return nothing;
}

// Ferns can reach 130 m. Restore the old cover between 40 and 60 m, one site at a time.
inline Choice groundCover(Site s, int group, float range) {
    auto choose = [&](bool bank) { return group == 2 ? carpet(s, bank) : undergrowth(s, bank); };
    if (!s.lakeside || s.height >= 4. || s.wood <= .24 || range >= 60.)
        return choose(false);
    float offset = range - (44. + 12. * fract(s.luck * 29.));
    Choice c = choose(offset < 0.);
    if (c.kind < 0 || abs(offset) >= 4.)
        return c;
    Choice other = choose(offset >= 0.);
    float grown = smoothstep(0., 4., abs(offset));
    if (c.kind != other.kind) {
        c.size *= grown;
    } else {
        float share = .5 * (1. - grown);
        c.size = mix(c.size, other.size, share);
        c.follow = mix(c.follow, other.follow, share);
        c.bury = mix(c.bury, other.bury, share);
    }
    return c;
}

inline Choice under(Site s) {
    if (s.lakeside && s.height < -.4 && s.height > -3. && s.normal.y > .86 &&
        s.luck < .46 * smoothstep(.49, .67, brokenNoise(s.at * .32 + 18.)))
        return {chara, min(-s.height * 2., .68 + .42 * s.size), .2, .018};
    if (s.height > -.8 || s.height < -6.5 || s.normal.y < .8)
        return nothing;
    if (s.luck > .75 * smoothstep(.5, .66, brokenNoise(s.at * .09 + 70.)))
        return nothing;
    return {pondweed, min(1.2, -s.height * .55) * (.6 + .4 * s.size), .2, .02};
}

kernel void growScatter(constant Frame &f [[buffer(0)]], constant Kind *kinds [[buffer(1)]],
                        constant int &count [[buffer(2)]], device Drawing *drawings [[buffer(3)]],
                        constant Bucket *buckets [[buffer(4)]], device Planted *seen [[buffer(5)]],
                        constant Survey &survey [[buffer(6)]], constant Field &field [[buffer(7)]],
                        const device uchar *lakeside [[buffer(8)]], constant float &reach_ [[buffer(9)]],
                        constant Others &others [[buffer(10)]], texture2d<float> basin [[texture(0)]],
                        texture2d<float> shore [[texture(1)]], texture2d<float> falls [[texture(2)]],
                        texture2d<float> cover [[texture(3)]], texture2d<float> fallsCover [[texture(4)]],
                        texture2d<float> photo [[texture(5)]], texture2d_array<float> reliefs [[texture(6)]],
                        uint2 id [[thread_position_in_grid]]) {
    float2 cell = floor(f.eye.xz / field.spacing) - float(field.cells / 2) + float2(id);
    float2 key = cell + float(field.group) * 17.;
    Site s;
    s.at = (cell + hash2(key)) * field.spacing;
    float range = distance(s.at, f.eye.xz);
    if (range > field.reach)
        return;
    // The Giessbach landing sits over grass in the aerial survey. Leave the track and stairs clear.
    if (s.at.x > 3349. && s.at.x < 3368. && abs(s.at.y + 1992.5 + (s.at.x - 3363.) * (46.8 / 305.)) < 3.55)
        return;
    Land land{basin, shore, falls};
    s.height = groundHeight(s.at, .5, survey, land);
    if (s.height < -7. || s.height > 420.)
        return;
    uint width = basin.get_width();
    uint2 xy = uint2(clamp(floor(s.at / survey.basin.w + float(width) * .5), 0., float(width - 1)));
    uint tile = xy.y * width + xy.x;
    s.lakeside = (lakeside[tile >> 3] & (1 << (tile & 7))) != 0;
    s.normal = groundNormal(s.at, .5, survey, land);
    float3 here = standing(s.at, survey, cover, fallsCover);
    float3 seen_ = photo.sample(smooth_, s.at / (3. * 8192.) + .5, level(0)).rgb;
    s.mist = misted(s.at, survey, fallsCover);
    s.wood = max(max(here.x, here.z), s.mist);
    // Art/Gardens/place.py marks the gardens in the alpha of the cover map.
    float wild =
        max(abs(s.at.x), abs(s.at.y)) < 2040. ? cover.sample(smooth_, s.at / 4096. + .5, level(0)).a : 1.;
    s.tended = wild < .97;
    s.mown = smoothstep(.93, .89, wild);
    s.wet = here.y;
    s.green = seen_.g - max(seen_.r, seen_.b * 1.08);
    float2 a = hash2(key + 71.3), b = hash2(key + 133.7);
    s.luck = a.x;
    s.second = a.y;
    s.size = b.x;
    s.edge = 0.;
    if (field.group == 3 && s.height > .7 && s.height < 9. && s.normal.y > .8 && s.normal.y < .995) {
        float2 down = normalize(s.normal.xz + 1e-5);
        s.edge = float(groundHeight(s.at + down * 1.3, .5, survey, land) < s.height - .75);
    }
    // Far off, trunks and leaves hide most of what grows under trees, so leave the room to open banks.
    if (field.group == 3 && fract(a.y * 7.) < here.x * .85 * smoothstep(25., 60., range))
        return;
    Choice c = field.group == 0   ? pebbles(s)
               : field.group == 1 ? stones(s)
               : field.group <= 3 ? groundCover(s, field.group, range)
                                  : under(s);
    if (c.kind < 0)
        return;
    if (c.kind == reed || c.kind == sedge) {
        // Boats keep a channel clear through the reed bed at the Iseltwald slip.
        float2 p = s.at - float2(-878., 531.);
        if (abs(dot(p, float2(.5105, -.8599))) < 2.55 && abs(dot(p, float2(.8599, .5105))) < 8.1)
            return;
        // The bathing steps beside the public jetty are kept clear too.
        if (all(abs(s.at - float2(-936.8, 604.)) < float2(3.2, 2.15)))
            return;
    }
    float reach = min(field.reach, kinds[c.kind].shape.z * reach_);
    // Cut short, grass is smaller than a pixel much sooner.
    if (c.kind == meadow)
        reach *= 1. - .6 * s.mown;
    float grown = smoothstep(reach, reach * .75, range);
    if (grown <= .05)
        return;
    float3 up = normalize(mix(float3(0., 1., 0.), s.normal, c.follow) +
                          float3(b.y - .5, 0., a.y - .5) * (field.group < 2 && c.kind < karst ? .7 : .12));
    float turn = c.out ? atan2(s.normal.x, s.normal.z) + (b.y - .5) * .7 : b.y * 2. * pi;
    float4 lean = normalize(float4(up.z, 0., -up.x, 1. + up.y));
    float4 yaw = float4(0., sin(turn * .5), 0., cos(turn * .5));
    float4 q = float4(lean.w * yaw.xyz + yaw.w * lean.xyz + cross(lean.xyz, yaw.xyz),
                      lean.w * yaw.w - dot(lean.xyz, yaw.xyz));
    Planted p;
    p.place = raised(s.at, .1, range, s.height, s.wet, survey, land, reliefs) - up * c.bury;
    p.size = c.size * grown;
    p.turn = short4(q * 32767.);
    p.kind = ushort(c.kind);
    p.seed = ushort(a.x * 65535.);
    p.brushed = 0.;
    offer(p, Stage{&f, kinds, count, drawings, buckets, seen, reach_, &others});
}

// Never draw more than were stored.
kernel void capScatter(device Drawing *drawings [[buffer(3)]], constant Bucket *buckets [[buffer(4)]],
                       uint id [[thread_position_in_grid]]) {
    uint wanted = atomic_load_explicit(&drawings[id].instances, memory_order_relaxed);
    atomic_store_explicit(&drawings[id].instances, min(wanted, buckets[id].room), memory_order_relaxed);
}
