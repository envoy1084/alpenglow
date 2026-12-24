#include "Ground.h"
#include "Streams.h"

constant int rowPoints = 13;

struct StreamPoint {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float3 way;
    float2 at; // metres from the middle, seconds since this water left the spring
    float edge;
    float white;
    float fall;
    float speed;
    float layer [[flat]];
    float above [[clip_distance]][1];
};

struct StreamIn {
    float4 clip [[position]];
    float4 before;
    float3 offset;
    float3 normal;
    float3 way;
    float2 at;
    float edge;
    float white;
    float fall;
    float speed;
    float layer [[flat]];
};

// Falling water is drawn as three curtains, one behind the other. Elsewhere the outer two fold away.
vertex StreamPoint pourStream(uint id [[vertex_id]], uint layer [[instance_id]],
                              constant Frame &f [[buffer(0)]], const device StreamRow *rows [[buffer(1)]]) {
    const device StreamRow &r = rows[id / rowPoints];
    int k = id % rowPoints;
    float across = float(k) / float(rowPoints - 1) * 2. - 1.;
    float3 way = float3(r.way), side = normalize(float3(-way.z, 0., way.x)), n = normalize(cross(side, way));
    n *= n.y + dot(n.xz, way.xz) < 0. ? -1. : 1.;
    float wide = r.width * (1. + .10 * (float(layer) - 1.) * r.fall);
    float born = r.time - f.eye.w, a = across * wide * .5;
    // Lumps ride down with the water. Standing waves stay over the stones that make them.
    float lumps = valueNoise(float2(a * .9 + float(layer) * 17., born * 2.2)) * .6 +
                  valueNoise(float2(a * 2.1, born * 4.1)) * .4 - .5;
    float stand = brokenNoise(float2(a * .8, r.run * .7) + 5.) - .45;
    float quick = saturate(r.speed / 7.);
    float bulge = lumps * mix(.10 + .22 * quick * r.white, .75, r.fall) + stand * .5 * quick * (1. - r.fall);
    float round_ = (1. - across * across) * mix(.10, .35, r.fall);
    float3 root = float3(r.place) + side * a + float3(0., r.lift[k], 0.);
    root += side * (brokenNoise(float2(r.run * .35, across * 2. + 40.)) - .47) * .8 * abs(across);
    root += n * (bulge * (1. - .7 * across * across) + round_ + (float(layer) - 1.) * .35 * r.fall);
    StreamPoint out;
    out.offset = root - f.eye.xyz;
    out.clip = f.clip * float4(out.offset, 1.);
    out.before = f.previous * float4(out.offset - way * r.speed * f.wake.w, 1.);
    out.normal = normalize(n - side * across * -.35);
    out.way = way;
    out.at = float2(a, born);
    out.edge = across;
    out.white = r.white;
    out.fall = r.fall;
    out.speed = r.speed;
    out.layer = float(layer);
    if (layer != 1 && r.fall < .02)
        out.clip = float4(0., 0., -1., 1.);
    out.above[0] = f.air.z > 0. ? root.y : 1.;
    return out;
}

// Both are blended over the bed by their last number, how much of it the water hides.
struct Poured {
    float4 color [[color(0)]];
    float4 motion [[color(1)]];
};

// Strands of white water. Noise is laid out over seconds of travel, so it stretches as the water gains speed.
inline float strands(float2 at, float layer, float footprint) {
    float2 p = float2(at.x + (valueNoise(float2(at.x * .9, at.y * 1.3)) - .5) * .5 + layer * 31., at.y);
    float sum = valueNoise(p * float2(.8, 1.9)) * .24 + valueNoise(p * float2(2.3, 4.1) + 11.) * .22;
    sum += mix(valueNoise(p * float2(5.7, 7.3) + 23.), .5, smoothstep(.08, .25, footprint)) * .23;
    sum += mix(valueNoise(p * float2(15., 14.) + 37.), .5, smoothstep(.03, .09, footprint)) * .19;
    sum += mix(valueNoise(p * float2(43., 27.) + 51.), .5, smoothstep(.01, .03, footprint)) * .12;
    return sum;
}

fragment Poured paintStream(StreamIn in [[stage_in]], constant Frame &f [[buffer(0)]],
                            constant Survey &survey [[buffer(2)]], device const float4 *sh [[buffer(3)]],
                            texture2d<float> sky [[texture(0)]], texture3d<float> air [[texture(1)]],
                            texture2d<float> ridges [[texture(2)]], depth2d_array<float> shadow [[texture(3)]],
                            texture2d<float> cover [[texture(4)]], texture2d<float> fallsCover [[texture(5)]]) {
    float range = length(in.offset), footprint = range * f.up.w;
    float3 toEye = -in.offset / range, world = in.offset + f.eye.xyz;
    float body = strands(in.at, in.layer, footprint);
    float e = max(.03, footprint * 1.5);
    float2 slope = float2(strands(in.at + float2(e, 0.), in.layer, footprint) - body,
                          strands(in.at + float2(0., e / max(in.speed, 1.)), in.layer, footprint) - body) /
                   e;
    // Water that has fallen a while comes apart into plumes with air between them.
    float rim = pow(abs(in.edge), 4.);
    float torn = mix(.68 - in.white * .30, .40 + .05 * abs(in.layer - 1.), in.fall) + rim * .22;
    float foam = smoothstep(torn, torn + mix(.20, .16, in.fall), body);
    float3 n = normalize(in.normal);
    n *= dot(n, toEye) < 0. ? -1. : 1.;
    float3 side = normalize(cross(in.way, n));
    slope = clamp(slope * mix(.10, .30, in.white), -.8, .8);
    n = normalize(n - side * slope.x - in.way * slope.y);
    // Clear water shows its bed. What it adds is a tint and a shine.
    float clear = (1. - in.fall) * smoothstep(1., .86, abs(in.edge));
    float edge = .02 + .98 * pow(1. - saturate(dot(n, toEye)), 5.);
    float glass = clear * saturate(.35 + edge);
    float seen = foam + (1. - foam) * glass;
    if (seen < .02)
        discard_fragment();
    float share = foam / max(seen, .001);
    Surface s;
    s.normal = n;
    s.metal = 0.;
    s.coat = 0.;
    s.albedo = mix(float3(.018, .040, .038),
                   mix(float3(.20, .27, .28), float3(.78, .81, .82), smoothstep(.36, .70, body)), share);
    s.roughness = mix(.12, .55, share);
    s.leaf = s.albedo * share * .55;
    float2 far = farShadow(world, ridges);
    // Under the trees water is lit by leaves, not by the open sky.
    float roof = overhung(world.xz, survey, cover, fallsCover) * (1. - .7 * in.fall);
    float hollow = far.y * mix(.4, 1., smoothstep(.34, .62, body));
    s.open = hollow * mix(1., .25, roof);
    float lit = far.x * nearShadow(in.offset, n, in.clip.xy, f, shadow);
    float3 c = shade(s, toEye, lit * heightLight(world.y, f), f, sh, sky);
    c += s.albedo * leafLight(roof, world.y, f, sh) * hollow;
    Poured out;
    out.color = float4(throughAir(c, in.offset, air), seen);
    out.motion = float4(screenMotion(f.clip * float4(in.offset, 1.), in.before, f), 0., seen);
    return out;
}
