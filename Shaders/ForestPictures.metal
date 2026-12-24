#include "Near.h"
#include "Forest.h"

// Pictures of whole trees, drawn once when the game starts and shown in place of distant ones.

struct Pose {
    float3 right, up, toEye;
    float2 half_; // of what the picture shows, metres in tree axes
};

inline Pose pose(int turn, int tilt, Kind k) {
    float a = float(turn) / float(turns) * 2. * pi, e = tiltAngle[tilt];
    Pose p;
    p.toEye = float3(sin(a) * cos(e), sin(e), cos(a) * cos(e));
    p.right = float3(cos(a), 0., -sin(a));
    p.up = cross(p.toEye, p.right);
    p.half_ = float2(k.radius, .5 * k.height * cos(e) + k.radius * abs(sin(e))) * 1.08;
    return p;
}

struct SitterPoint {
    float4 clip [[position]];
    float3 normal;
    float3 color;
    float2 uv;
    float open, depth;
    float4 view;
    uint layer [[flat]];
};

vertex SitterPoint sit(uint id [[vertex_id]], const device TreeVertex *points [[buffer(1)]],
                       constant Kind &k [[buffer(2)]], constant int2 &view [[buffer(3)]]) {
    TreeVertex v = points[id];
    Pose p = pose(view.x, view.y, k);
    float3 q = float3(v.place) - float3(0., k.height * .5, 0.);
    float deep = length(float2(k.radius, k.height * .5));
    SitterPoint out;
    float z = dot(q, p.toEye);
    out.clip = float4(dot(q, p.right) / p.half_.x, dot(q, p.up) / p.half_.y, z / deep * .49 + .5, 1.);
    out.depth = z / deep * .5 + .5;
    out.normal = unfold(short2(v.normal));
    out.uv = float2(v.uv);
    out.layer = v.tag.y;
    out.open = float(v.tag.x) / 255.;
    out.view = float4(v.view) / 255.;
    // Limb by limb variation is painted in, tree by tree variation comes later.
    out.color = v.tag.y < firstBark
                    ? mix(float3(.86, .95, 1.10), float3(1.14, 1.05, .90), float(v.tag.w) / 255.)
                    : barkTint(float(v.tag.z) / 255.);
    return out;
}

struct Picture {
    float4 color [[color(0)]];
    float4 relief [[color(1)]]; // folded normal, openness, depth
    float4 view [[color(2)]];
};

fragment Picture paintSitter(SitterPoint in [[stage_in]], constant float *cover [[buffer(1)]],
                             texture2d_array<float> colors [[texture(0)]]) {
    float4 c = colors.sample(tiled, in.uv, in.layer);
    float lod = colors.calculate_unclamped_lod(tiled, in.uv);
    bool leaf = in.layer < firstBark;
    if (leaf && wholeLeaf(c.a, lod, in.layer, cover) < .5)
        discard_fragment();
    Picture out;
    out.color = float4(c.rgb * in.color, 1.);
    out.relief = float4(fold(normalize(in.normal)) * .5 + .5, in.open, in.depth);
    out.view = in.view;
    return out;
}

struct CardPoint {
    float4 clip [[position]];
    float4 before;
    float3 local; // on the card, tree axes from the middle of the tree
    float3 toEye [[flat]];
    float3 offset;
    float share [[flat]];
    float turn [[flat]], tilt [[flat]];
    uint plant [[flat]];
    float above [[clip_distance]][1];
};

struct CardIn {
    float4 clip [[position]];
    float4 before;
    float3 local;
    float3 toEye [[flat]];
    float3 offset;
    float share [[flat]];
    float turn [[flat]], tilt [[flat]];
    uint plant [[flat]];
};

struct Card {
    float3 local, toEye;
    float turn, tilt;
};

// A card through the middle of the tree, square to the eye in the tree's own unscaled axes.
inline Card card(uint corner, float3 view, Kind k) {
    Card out;
    out.toEye = normalize(view);
    float e = asin(clamp(out.toEye.y, -1., 1.));
    float a = atan2(out.toEye.x, out.toEye.z);
    out.turn = (a < 0. ? a + 2. * pi : a) / (2. * pi) * float(turns);
    out.tilt = 0.;
    for (int i = 0; i + 1 < tilts; ++i)
        out.tilt += saturate((e - tiltAngle[i]) / (tiltAngle[i + 1] - tiltAngle[i]));
    float3 right = normalize(float3(out.toEye.z, 0., -out.toEye.x)), up = cross(out.toEye, right);
    float2 half_ = float2(k.radius, .5 * k.height * cos(e) + k.radius * abs(sin(e)));
    float2 c = float2(corner & 1, corner >> 1) * 2. - 1.;
    out.local = right * c.x * half_.x + up * c.y * half_.y;
    return out;
}

vertex CardPoint placeCard(uint id [[vertex_id]], uint instance [[instance_id]],
                           constant Frame &f [[buffer(0)]], const device Plant *plants [[buffer(2)]],
                           constant Kind *kinds [[buffer(3)]], const device Seen *seen [[buffer(4)]]) {
    Seen one = seen[instance];
    Plant p = plants[one.plant];
    Kind k = kinds[p.kind];
    Stance t = stand(p, k, f);
    float3 middle = float3(0., k.height * .5, 0.);
    Card c = card(id, t.in(-t.offset) / t.scale.xyx - middle, k);
    CardPoint out;
    out.local = c.local;
    out.toEye = c.toEye;
    out.turn = c.turn;
    out.tilt = c.tilt;
    float3 local = (c.local + middle) * t.scale.xyx, spot = t.offset + t.out(local);
    float3 past, moved = sway(local, 0., p, t, f, past);
    out.offset = spot + moved;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(spot + past, 1.);
    out.share = one.share;
    out.plant = one.plant;
    out.above[0] = f.air.z > 0. ? out.offset.y + f.eye.y + .01 : 1.;
    return out;
}

struct Look {
    float4 color, relief;
    float depth; // metres towards the eye, tree axes
    float2 at;   // on the map
    float2 dx, dy;
};

inline Look lookAt(int turn, int tilt, float3 local, float3 toEye, uint kind, Kind k,
                   texture2d_array<float> colors, texture2d_array<float> reliefs) {
    constexpr sampler flat_(filter::linear, mip_filter::linear, address::clamp_to_edge, lod_clamp(0., 3.));
    turn = turn % turns;
    Pose p = pose(turn, tilt, k);
    float deep = length(float2(k.radius, k.height * .5)), slant = max(.3, dot(toEye, p.toEye));
    float2 tile = 1. / float2(turns, tilts);
    float2 inset = 4. / float2(colors.get_width(), colors.get_height());
    // Neighbouring pixels may look at different pictures, so only the card itself is compared between them.
    float3 across = dfdx(local), down = dfdy(local);
    float2 dx = float2(dot(across, p.right), -dot(across, p.up)) / p.half_ * .5 * tile * exp2(finer);
    float2 dy = float2(dot(down, p.right), -dot(down, p.up)) / p.half_ * .5 * tile * exp2(finer);
    bool beyond = false;
    auto spot = [&](float depth) {
        float3 q = local + toEye * ((depth - dot(local, p.toEye)) / slant);
        float2 at = float2(dot(q, p.right), -dot(q, p.up)) / p.half_ * .5 + .5;
        beyond = any(abs(at - .5) > .5);
        return clamp((float2(turn, tilt) + at) * tile, float2(turn, tilt) * tile + inset,
                     float2(turn + 1, tilt + 1) * tile - inset);
    };
    // Once along the ray to where the crown lies in this picture, so that two pictures agree when mixed.
    float depth = (reliefs.sample(flat_, spot(0.), kind, gradient2d(dx, dy)).a * 2. - 1.) * deep;
    Look out;
    float2 at = spot(depth);
    out.color = colors.sample(flat_, at, kind, gradient2d(dx, dy));
    // Past the edge of the picture there is no tree, whatever its last row shows.
    out.color.a *= beyond ? 0. : 1.;
    out.relief = reliefs.sample(flat_, at, kind, gradient2d(dx, dy));
    out.depth = (out.relief.a * 2. - 1.) * deep;
    out.at = at;
    out.dx = dx;
    out.dy = dy;
    return out;
}

fragment Shaded paintCard(CardIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                          const device Plant *plants [[buffer(2)]], device const float4 *sh [[buffer(3)]],
                          constant Kind *kinds [[buffer(4)]], texture2d_array<float> colors [[texture(0)]],
                          texture2d_array<float> reliefs [[texture(1)]], texture3d<float> air [[texture(2)]],
                          texture2d<float> ridges [[texture(3)]], depth2d_array<float> shadow [[texture(4)]],
                          texture2d<float> nearLight [[texture(21)]],
                          texture2d<float> nearPlace [[texture(22)]],
                          texture2d_array<float> views [[texture(5)]]) {
    float noise = dither(in.clip.xy, f.jitter.w);
    Plant p = plants[in.plant];
    Kind k = kinds[p.kind];
    // One picture at a time: two mixed are always softer than either. They swap over a short stretch between
    // turns.
    float swap = .5 + (noise - .5) * .16;
    int turn = int(in.turn + 1. - swap), tilt = min(tilts - 1, int(in.tilt + 1. - swap));
    Look a = lookAt(turn, tilt, in.local, in.toEye, p.kind, k, colors, reliefs);
    if (notMine(in.share, noise) || a.color.a < .42) {
        discard_fragment();
        return {};
    }
    constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
    Stance t = stand(p, k, f);
    Foliage leaf;
    leaf.albedo = a.color.rgb * leafTint(p, k, .5);
    leaf.normal = t.out(normalize(unfold(a.relief.xy * 2. - 1.)));
    leaf.open = a.relief.b;
    leaf.sunny = seeOut(views.sample(smooth, a.at, p.kind, gradient2d(a.dx, a.dy)), t.in(f.sun.xyz));
    leaf.leafy = .8;
    leaf.rough = .62;
    float3 q = in.local + in.toEye * a.depth;
    float3 offset = in.offset + t.out((q - in.local) * t.scale.xyx);
    Shaded out;
    out.color = float4(lightFoliage(leaf, p, nearTo(in.before, f, nearLight, nearPlace), q.y / k.height + .5,
                                    offset, in.clip.xy, f, sh, air, ridges, shadow),
                       1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}

struct CardShade {
    float4 clip [[position]];
    float3 local;
    float3 toEye [[flat]];
    float turn [[flat]], tilt [[flat]];
    float depthScale [[flat]];
    uint kind [[flat]];
};

struct Shade {
    float depth [[depth(any)]];
};

vertex CardShade castCard(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &f [[buffer(0)]],
                          const device Plant *plants [[buffer(2)]], constant Kind *kinds [[buffer(3)]],
                          constant ShadowView &view [[buffer(4)]], const device Seen *seen [[buffer(5)]]) {
    Plant p = plants[seen[instance].plant];
    Kind k = kinds[p.kind];
    Stance t = stand(p, k, f);
    float3 middle = float3(0., k.height * .5, 0.);
    Card c = card(id, t.in(f.sun.xyz) / t.scale.xyx, k);
    CardShade out;
    out.clip = onShadow(t.offset + t.out((c.local + middle) * t.scale.xyx) - view.centre.xyz, view);
    out.local = c.local;
    out.toEye = c.toEye;
    out.turn = c.turn;
    out.tilt = c.tilt;
    out.depthScale = t.scale.y / view.centre.w * view.right.w;
    out.kind = p.kind;
    return out;
}

fragment Shade cutCard(CardShade in [[stage_in]], constant Kind *kinds [[buffer(3)]],
                       texture2d_array<float> colors [[texture(0)]],
                       texture2d_array<float> reliefs [[texture(1)]]) {
    Look a = lookAt(int(in.turn + .5), int(in.tilt + .5), in.local, in.toEye, in.kind, kinds[in.kind], colors,
                    reliefs);
    if (a.color.a < .4)
        discard_fragment();
    return {in.clip.z + a.depth * in.depthScale};
}
