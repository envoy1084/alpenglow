#include "ForestCard.h"

// At a few dozen pixels tall the whole crown sees the same mountains and cloud.
// Project into its closest atlas view at the four corners and interpolate across it.
struct Distant {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float2 uv;
    half4 tint [[flat]]; // w is 1 on conifers
    half2 turn [[flat]];
    float2 slide [[flat]];
    float2 tile [[flat]];
    half3 sun;
    half3 light; // open sky, the gap above the neighbours, and how much of a wood it is
    uint picture [[flat]];
    float share [[flat]];
};

struct DistantPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float2 uv;
    half4 tint [[flat]];
    half2 turn [[flat]];
    float2 slide [[flat]];
    float2 tile [[flat]];
    half3 sun;
    half3 light; // open sky, the gap above the neighbours, and how much of a wood it is
    uint picture [[flat]];
    float share [[flat]];
    float above [[clip_distance]][1];
};

vertex DistantPoint placeDistant(uint id [[vertex_id]], uint instance [[instance_id]],
                                 constant Frame &f [[buffer(0)]], device const Plant *plants [[buffer(2)]],
                                 constant Kind *kinds [[buffer(3)]], device const Seen *seen [[buffer(4)]],
                                 texture2d<float> ridges [[texture(0)]],
                                 texture2d<ushort> woodTiles [[texture(24)]],
                                 texture2d<float> woodFloor [[texture(25)]],
                                 texture3d<float> woodSky [[texture(26)]]) {
    Seen one = seen[instance];
    Plant plant = plants[one.plant];
    Kind k = kinds[plant.kind];
    Stance t = stand(plant, k, f);
    float3 middle = cardCentre(k);
    Card c = card(id, t.in(-t.offset) / t.scale.xyx - middle, k);
    int tilt = int(c.tilt + .5), count = tilt < 2 ? turns : turns / 2;
    int turn = int(c.turn * float(count) / turns + .5) % count;
    Pose p = pose(turn, tilt, k);
    float2 cell = float2(tilt == 3 ? turn + count : turn, min(tilt, 2));
    float2 tile = 1. / float2(turns, tilts - 1);
    float slant = max(.3, dot(c.toEye, p.toEye));
    float3 q = c.local - c.toEye * dot(c.local, p.toEye) / slant;
    float2 size = .5 * tile / p.half_;
    DistantPoint out;
    out.tile = cell * tile;
    out.uv = out.tile + .5 * tile + float2(dot(q, p.right), -dot(q, p.up)) * size;
    float deep = length(float2(k.radius, halfHeight(k)));
    out.slide = float2(dot(c.toEye, p.right), -dot(c.toEye, p.up)) * size * deep / slant;
    float3 local = (c.local + middle) * t.scale.xyx;
    out.offset = t.offset + t.out(local);
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(out.offset, 1.);
    out.above[0] = f.air.z > 0. ? out.offset.y + f.eye.y + .01 : 1.;
    out.tint = half4(half3(leafTint(plant, f)), half(k.conifer));
    out.turn = half2(t.s, t.c);
    float3 world = out.offset + f.eye.xyz;
    float2 far = farShadow(world, ridges);
    out.sun = half3(far.x * heightLight(world.y, f));
    Shelter shelter = shelterAt(world, Woodlight{woodTiles, woodFloor, woodSky});
    float shut = shelter.known ? shutBy(shelter, float3(0., 1., 0.))
                               : float(plant.closed) / 255. * saturate(1. - local.y / plant.height);
    // The sky lights the top of each crown in a wood. Its foot stands in the dark between its neighbours.
    float wood = farWood(length(t.offset.xz)),
          rise = saturate((t.offset.y + local.y - float(plant.place.y) + f.eye.y) / plant.height);
    out.light = half3(far.y, (1. - .70 * shut) * mix(1., mix(.04, 1.1, rise), wood), wood);
    out.picture = pictureOf(plant.kind);
    out.share = one.share;
    return out;
}

fragment Shaded paintDistant(Distant in [[stage_in]], constant Frame &f [[buffer(0)]],
                             device const float4 *sh [[buffer(3)]],
                             texture2d_array<float> colors [[texture(0)]],
                             texture2d_array<float> reliefs [[texture(1)]], texture3d<float> air [[texture(2)]],
                             depth2d_array<float> shadow [[texture(4)]],
                             texture2d_array<float> views [[texture(5)]]) {
    constexpr sampler flat_(filter::linear, mip_filter::linear, address::clamp_to_edge, lod_clamp(0., 3.));
    float2 inset = 4. / float2(colors.get_width(), colors.get_height());
    float2 low = in.tile + inset, high = in.tile + 1. / float2(turns, tilts - 1) - inset;
    gradient2d grad(dfdx(in.uv) * .5, dfdy(in.uv) * .5);
    float depth = reliefs.sample(flat_, clamp(in.uv, low, high), in.picture, grad).a * 2. - 1.;
    float2 at = in.uv + in.slide * depth;
    float2 uv = clamp(at, low, high);
    float4 c = colors.sample(flat_, uv, in.picture, grad);
    float noise = dither(in.clip.xy, f.jitter.w);
    if (any(abs(at - uv) > inset) || notMine(in.share, noise) ||
        c.a * (1. + .9 * in.light.z) < .07 + leafNoise(in.clip.xy, f.jitter.w) * .82) {
        discard_fragment();
        return {};
    }
    float3 v = (reliefs.sample(flat_, uv, in.picture, grad).xyz * 2. - 1.) / c.a;
    float4 light = views.sample(flat_, uv, in.picture, grad);
    float s = in.turn.x, co = in.turn.y;
    float3 mean = float3(co * v.x + s * v.z, v.y, -s * v.x + co * v.z);
    float open = saturate(light.b / c.a);
    float2 slope = (light.xy * 4. - 2.) / c.a;
    float2 sun = float2(co * f.sun.x - s * f.sun.z, s * f.sun.x + co * f.sun.z);
    float sunny = saturate(open + dot(sun, slope));
    float lit = smoothstep(.10, .62, sunny);
    float thickness = saturate(light.a / c.a);
    float3 albedo = cardAlbedo(c, float3(in.tint.rgb), thickness);
    // Leaf over leaf takes more of the blue than one leaf does.
    albedo *= mix(float3(1.),
                  mix(float3(.78, .71, .53), float3(.80, .78, .69), float(in.tint.w)) *
                      mix(.3, 1., saturate(thickness * 5.)),
                  in.light.z);
    float3 toEye = normalize(-in.offset);
    if (thickness > 0. && dot(mean, toEye) < 0.)
        mean = -mean;
    float m = dot(mean, f.sun.xyz);
    float absolute = sqrt(m * m + .25 * saturate(1. - dot(mean, mean)));
    float3 through = leafTransmission(albedo, thickness, in.tint.w > 0.);
    float3 direct = leafSun(albedo, through, m, absolute, dot(-toEye, f.sun.xyz), sunny);
    float cover = spraySun(in.offset, thickness > 0. && m < 0. ? -mean : mean, f, shadow);
    float3 sky = max(sh[0].rgb * .282095 + sh[1].rgb * .488603 * mean.y, 0.);
    float3 daylight = f.sunlight.rgb * float3(in.sun);
    float3 result =
        daylight * (direct * lit * cover + albedo * crownBounce * saturate(f.sun.y) * (.05 + .95 * open));
    result += sky * (skyGap(open) * float(in.light.x * in.light.y)) *
              (albedo * 1.15 + through * .35 + .028 * thickness);
    if (thickness > 0.)
        result = limitLeaf(result, daylight, sh);
    Shaded out;
    out.color = float4(throughAir(result / pi, in.offset, air), 1.);
    out.motion = screenMotion(f.clip * float4(in.offset, 1.), in.before, f);
    return out;
}
