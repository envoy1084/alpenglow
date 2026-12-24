#include "Forest.h"

// Pictures of whole trees, drawn once when the game starts and shown in place of distant ones.

struct Pose {
    float3 right, up, toEye;
    float2 half_; // of what the picture shows, metres in tree axes
};

inline Pose pose(int turn, int tilt, Kind k) {
    float a = float(turn) / float(tilt < 2 ? turns : turns / 2) * 2. * pi, e = tiltAngle[tilt];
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
    float depth;
    float3 local;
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
    out.local = q;
    out.view = float4(v.view) / 255.;
    // Limb by limb variation is painted in, tree by tree variation comes later.
    out.color = v.tag.y < firstBark
                    ? mix(float3(.86, .95, 1.10), float3(1.14, 1.05, .90), float(v.tag.w) / 255.)
                    : barkTint(float(v.tag.z) / 255.);
    return out;
}

struct Picture {
    float4 color [[color(0)]];
    float4 relief [[color(1)]]; // first moment of the leaf normals, depth
    float4 view [[color(2)]];
};

fragment Picture paintSitter(SitterPoint in [[stage_in]], constant float *cover [[buffer(1)]],
                             texture2d_array<float> colors [[texture(0)]],
                             texture2d_array<float> surfaces [[texture(1)]]) {
    float4 c = colors.sample(tiled, in.uv, in.layer);
    float lod = colors.calculate_unclamped_lod(tiled, in.uv);
    bool leaf = in.layer < firstBark;
    float4 surface = surfaces.sample(tiled, in.uv, in.layer);
    float3 n = mapNormal(normalize(in.normal), in.local, in.uv, (surface.xy * 2. - 1.) * .82);
    if (leaf && wholeLeaf(c.a, lod, in.layer, cover) < .5)
        discard_fragment();
    Picture out;
    out.color = float4(c.rgb * in.color, 1.);
    // Average unit vectors in tree space. At a smaller mip their length is the concentration
    // of the normals, which lets the lighting integrate both sides of the leaf distribution.
    out.relief = float4(n * .5 + .5, in.depth);
    // Fit the visible sky to three terms. Use the upper hemisphere for the vertical component.
    out.view = float4(in.view.xz, saturate(in.view.w + (in.view.y * 4. - 2.) * .6), leaf ? surface.b : 0.);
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
    float3 past, moved = sway(local, 0., p, f, past);
    out.offset = spot + moved;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(spot + past, 1.);
    out.share = one.share;
    out.plant = one.plant;
    out.above[0] = f.air.z > 0. ? out.offset.y + f.eye.y + .01 : 1.;
    return out;
}

struct Look {
    float4 color;
    float3 normal;
    float coherence;
    float depth; // metres towards the eye, tree axes
    float2 at;   // on the map
    float2 dx, dy;
};

inline Look lookAt(int turn, int tilt, float3 local, float3 toEye, uint kind, Kind k,
                   texture2d_array<float> colors, texture2d_array<float> reliefs) {
    constexpr sampler flat_(filter::linear, mip_filter::linear, address::clamp_to_edge, lod_clamp(0., 3.));
    int count = tilt < 2 ? turns : turns / 2;
    turn = turn % count;
    float2 cell = float2(tilt == 3 ? turn + count : turn, min(tilt, 2));
    Pose p = pose(turn, tilt, k);
    float deep = length(float2(k.radius, k.height * .5)), slant = max(.3, dot(toEye, p.toEye));
    float2 tile = 1. / float2(turns, tilts - 1);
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
        return clamp((cell + at) * tile, cell * tile + inset, (cell + 1.) * tile - inset);
    };
    // Once along the ray to where the crown lies in this picture, so that two pictures agree when mixed.
    float depth = (reliefs.sample(flat_, spot(0.), kind, gradient2d(dx, dy)).a * 2. - 1.) * deep;
    Look out;
    float2 at = spot(depth);
    out.color = colors.sample(flat_, at, kind, gradient2d(dx, dy));
    // Past the edge of the picture there is no tree, whatever its last row shows.
    out.color.a *= beyond ? 0. : 1.;
    float4 relief = reliefs.sample(flat_, at, kind, gradient2d(dx, dy));
    float inv = 1. / max(out.color.a, .15);
    float3 mean = (relief.xyz * 2. - 1.) * inv;
    float coherence = length(mean);
    out.normal = coherence > .04 ? mean / coherence : p.toEye;
    out.coherence = saturate(coherence);
    out.depth = clamp((relief.a * 2. - 1.) * inv, -1., 1.) * deep;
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
    float swap = .5 + (noise - .5) * .36;
    int tilt = min(tilts - 1, int(in.tilt + 1. - swap));
    int turn = int(in.turn * (tilt < 2 ? 1. : .5) + .5 + (fract(noise * 3.71) - .5) * .36);
    Look a = lookAt(turn, tilt, in.local, in.toEye, p.kind, k, colors, reliefs);
    if (notMine(in.share, noise) || a.color.a < .07 + fract(noise * 5.13) * .82) {
        discard_fragment();
        return {};
    }
    constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
    Stance t = stand(p, k, f);
    Foliage leaf;
    float4 light = views.sample(smooth, a.at, p.kind, gradient2d(a.dx, a.dy));
    float2 slope = (light.xy * 4. - 2.) / a.color.a;
    leaf.leafy = saturate(light.a / a.color.a);
    leaf.albedo = a.color.rgb / a.color.a * mix(float3(1.), leafTint(p, k, .5), saturate(leaf.leafy * 5.));
    leaf.normal = t.out(a.normal);
    leaf.open = saturate(light.b / a.color.a);
    leaf.sunny = saturate(leaf.open + dot(slope, t.in(f.sun.xyz).xz));
    leaf.coherence = a.coherence;
    leaf.rough = .62;
    float3 q = in.local + in.toEye * a.depth;
    float3 offset = in.offset + t.out((q - in.local) * t.scale.xyx);
    Near nigh = {float3(0.), 1., 1.};
    if (f.air.z <= 0. && in.before.w < 900.)
        nigh = nearTo(in.before, f, nearLight, nearPlace);
    Shaded out;
    out.color = float4(
        lightFoliage(leaf, p, nigh, q.y / k.height + .5, offset, in.clip.xy, f, sh, air, ridges, shadow, true),
        1.);
    float4 before = in.before + f.previous * float4(offset - in.offset, 0.);
    out.motion = screenMotion(f.clip * float4(offset, 1.), before, f);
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
    int tilt = int(in.tilt + .5);
    int turn = int(in.turn * (tilt < 2 ? 1. : .5) + .5);
    Look a = lookAt(turn, tilt, in.local, in.toEye, in.kind, kinds[in.kind], colors, reliefs);
    if (a.color.a < .4)
        discard_fragment();
    return {in.clip.z + a.depth * in.depthScale};
}
