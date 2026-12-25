#include "Bow.h"
#include "Foam.h"
#include "Streams.h"

// Mist, drops and foam round the foot of each fall, laid over the finished picture.
constant int puffs = 150;

struct SprayPoint {
    float4 clip [[position]];
    float3 offset;
    float2 at;
    float strength [[flat]];
    float seed [[flat]];
    float drop [[flat]];
    float size [[flat]];
};

inline float3 thrown(float key, float turn) {
    return float3(hash(float2(key, turn)), hash(float2(key + 61.7, turn * 1.3)),
                  hash(float2(key * 1.7, turn + 9.1)));
}

vertex SprayPoint throwSpray(uint id [[vertex_id]], uint one [[instance_id]], constant Frame &f [[buffer(0)]],
                             const device Splash *splashes [[buffer(1)]]) {
    Splash s = splashes[one];
    int which = id / 6;
    bool drop = which >= puffs;
    float key = float(which) + float(one) * 131.;
    float power = min(s.power, 14.), life = drop ? .55 + .05 * power : 1.6 + power * .28;
    life *= .7 + .6 * hash(float2(key, 3.));
    float clock = f.eye.w / life + hash(float2(key, 1.)), turn = floor(clock), age = (clock - turn) * life;
    float share = age / life;
    float3 a = thrown(key, fmod(turn, 911.)), b = thrown(key + 17., fmod(turn, 911.));
    float3 way = float3(s.way), side = float3(-way.z, 0., way.x);
    float3 root = float3(s.place) + side * (a.x - .5) * s.width * 1.15 + way * (a.y - .4) * 1.2;
    float hard = sqrt(power);
    float3 speed = side * (b.x - .5) * hard * 1.1 + way * (b.y * 1.5 - .3) * hard * .8;
    float3 centre, along;
    float size;
    if (drop) {
        speed = speed * 1.1 + float3(0., (.5 + 1.1 * b.z) * hard * 1.15, 0.);
        centre = root + speed * age - float3(0., 4.9 * age * age, 0.);
        along = (speed - float3(0., 9.81 * age, 0.)) / 120.;
        size = .004 + .008 * a.z * a.z;
    } else {
        // Air dragged down by the fall blows the mist outwards. It slows, rises and joins the wind.
        float slow = (1. - exp(-1.6 * age)) / 1.6;
        // Half of it boils along the foot of the fall and never leaves.
        float free = which % 2 ? 1. : .3;
        speed.y = (.25 + .5 * b.z) * hard * free;
        centre = root + speed * slow +
                 float3(f.wind.x, .10, f.wind.y) * min(f.wind.z, 6.) * .35 * age * share * free;
        size = (.35 + .16 * power * .6) * (.5 + a.z) * (.35 + 1.9 * sqrt(share)) * mix(.5, 1., free);
        centre.y += size * .3;
    }
    float2 corner =
        float2(id % 6 == 1 || id % 6 == 2 || id % 6 == 4, id % 6 == 2 || id % 6 == 4 || id % 6 == 5) * 2. - 1.;
    float3 offset = centre - f.eye.xyz;
    float range = length(offset);
    float3 right = normalize(f.right.xyz), up = normalize(f.up.xyz);
    SprayPoint out;
    float fine = 1.;
    if (drop) {
        float3 long_ = along;
        float3 thin = normalize(cross(long_, offset));
        // A drop thinner than a pixel is drawn a pixel wide and fainter.
        float shown = max(size, range * f.up.w * .7);
        fine = size / shown;
        out.offset = offset + thin * corner.x * shown + (long_ * .5 + normalize(long_) * shown) * corner.y;
    } else {
        float spin = a.x * 6.28 + age * (b.x - .5) * .6, c = cos(spin), z = sin(spin);
        float2 q = float2(c * corner.x - z * corner.y, z * corner.x + c * corner.y);
        out.offset = offset + (right * q.x + up * q.y) * size;
    }
    out.clip = f.clip * float4(out.offset, 1.);
    out.at = corner;
    out.seed = fract(a.x * 7.7 + b.y) * 50.;
    out.drop = drop;
    out.size = size;
    out.strength = drop ? fine * .75 * step(b.x, power * .12) * step(range, 140.)
                        : smoothstep(0., .12, share) * pow(1. - share, 1.4) * min(.13, .015 + .013 * power);
    // A trickle throws up only a few puffs.
    out.strength *= smoothstep(.3, 1.2, power);
    out.strength *= drop || float(which) < 8. + power * 40.;
    // Do not fill the lens.
    out.strength *= smoothstep(.4, 2.5, range);
    if (out.strength < .002)
        out.clip = float4(0., 0., -1., 1.);
    return out;
}

inline float3 mistLight(float3 offset, float3 world, constant Frame &f, device const float4 *sh,
                        texture2d<float> ridges, depth2d_array<float> shadow, float2 pixel) {
    float c = dot(normalize(offset), f.sun.xyz);
    const float g = .62, g2 = g * g;
    float phase = .6 * (1. - g2) / (4. * pi * powr(1. + g2 - 2. * g * c, 1.5)) + .4 / (4. * pi);
    float2 far = farShadow(world, ridges);
    float lit = far.x * nearShadow(offset, float3(0., 1., 0.), pixel, f, shadow);
    // Light scatters about inside the cloud, so a patch of sun lights more than itself.
    lit = mix(.18 * far.x, 1., lit);
    return f.sunlight.rgb * lit * phase * 1.1 + skylight(float3(0., 1., 0.), sh) / pi * far.y;
}

fragment float4 paintSpray(SprayPoint in [[stage_in]], constant Frame &f [[buffer(0)]],
                           device const float4 *sh [[buffer(3)]], depth2d<float> depth [[texture(0)]],
                           texture2d<float> ridges [[texture(1)]], depth2d_array<float> shadow [[texture(2)]]) {
    float behind = .05 / max(depth.sample(smooth_, in.clip.xy * f.size.zw), 1e-6),
          here = dot(in.offset, normalize(f.forward.xyz));
    float soft = in.drop > .5
                     ? step(here, behind)
                     : saturate((behind - here) / max(.15, in.size * .6) + .15) * step(here, behind + .3);
    float a = in.strength * soft;
    if (in.drop > .5)
        a *= saturate(1. - in.at.x * in.at.x) * saturate(1.3 - in.at.y * in.at.y);
    else {
        float r = dot(in.at, in.at);
        a *= smoothstep(1., .0, r) * smoothstep(.30, .80, brokenNoise(in.at * 3.4 + in.seed) + .22 * (1. - r)) *
             1.5;
    }
    if (a < .001)
        discard_fragment();
    float3 world = in.offset + f.eye.xyz;
    float3 c = mistLight(in.offset, world, f, sh, ridges, shadow, in.clip.xy);
    c += f.sunlight.rgb * farShadow(world, ridges).x * rainbow(normalize(in.offset), f) * .3;
    return float4(c * a, 1. - a);
}

struct ApronPoint {
    float4 clip [[position]];
    float3 offset;
    float2 at; // metres across and out from where the stream enters the lake
    float reach [[flat]];
    float power [[flat]];
    float width [[flat]];
};

// The lake where a stream runs in: foam that drifts out, and rings that run ahead of it.
vertex ApronPoint spreadFoam(uint id [[vertex_id]], uint one [[instance_id]], constant Frame &f [[buffer(0)]],
                             const device Splash *mouths [[buffer(1)]]) {
    Splash s = mouths[one];
    float2 corner = float2(id == 1 || id == 2 || id == 4, id == 2 || id == 4 || id == 5);
    ApronPoint out;
    out.width = s.width;
    out.power = s.power;
    out.reach = 5. + s.width * 2.6;
    out.at = float2((corner.x * 2. - 1.) * out.reach, corner.y * out.reach * 1.4 - out.reach * .4);
    float3 way = normalize(float3(s.way)), side = float3(-way.z, 0., way.x);
    out.offset = float3(s.place.x, 0., s.place.z) + side * out.at.x + way * out.at.y - f.eye.xyz;
    out.clip = f.clip * float4(out.offset, 1.);
    return out;
}

fragment float4 paintFoam(ApronPoint in [[stage_in]], constant Frame &f [[buffer(0)]],
                          device const float4 *sh [[buffer(3)]], depth2d<float> depth [[texture(0)]],
                          texture2d<float> ridges [[texture(1)]], depth2d_array<float> shadow [[texture(2)]],
                          depth2d<float> bed [[texture(4)]]) {
    float2 uv = in.clip.xy * f.size.zw;
    float range = length(in.offset);
    float behind = .05 / max(depth.sample(smooth_, uv), 1e-6), under = .05 / max(bed.sample(smooth_, uv), 1e-6);
    // Only on the lake itself, which moves up and down a little under this flat sheet.
    float slack = .25 + range * .04, here = dot(in.offset, normalize(f.forward.xyz));
    if (abs(behind - here) > slack || under < behind + .002)
        discard_fragment();
    float r = length(in.at), t = f.eye.w, seen = range * f.up.w;
    float fade = smoothstep(in.reach, in.reach * .35, r);
    // The jet carries foam straight out and slows, so foam gathers in lanes and then in rafts.
    float out_ = max(in.at.y, 0.), speed = 1.1 * sqrt(max(in.power, .2));
    float jet =
        exp(-pow(abs(in.at.x) / (in.width * .55 + out_ * .28), 2.)) * exp(-out_ / (in.width * 1.1 + 1.5));
    float2 q = float2(in.at.x + (valueNoise(in.at * .8 + t * .3) - .5) * .9, in.at.y - t * speed * .45);
    // Lanes that widen as they drift. Away from the plunge only thin nets of bubbles are left.
    float lanes = smoothstep(.36, .68, brokenNoise(q * float2(1.9, .55)));
    // The plunge tears its foam: green water shows between the clots right up to the fall.
    float torn = smoothstep(.30, .66, brokenNoise(q * float2(3.4, 1.5) + 7.) + .30 * jet);
    float fresh = smoothstep(.40, .95, jet) * mix(.22, 1., torn), worn = saturate(jet * 1.5) * lanes * .42;
    float thick = min(max(fresh, worn) * fade, .58); // above this no hole is left open
    float foam = foamCover(thick, q, seen) * mix(.45, 1.2, thick);
    float bubbles = mix(.5, valueNoise(q * 150.), smoothstep(.01, .003, seen));
    float heaped = brokenNoise(q * 6.5 + 20.); // clots stand up and shade each other
    // Rings from the plunge, crossed by the chop the jet makes.
    float k = 5.2, w = sqrt(9.81 * k), phase = k * r - w * t;
    float2 out2 = in.at / max(r, .1);
    float2 slope = out2 * cos(phase + 2.5 * valueNoise(in.at * .7)) * .05 * exp(-r / (in.reach * .4));
    float2 p = in.at * 2.3 - float2(0., t * 1.6);
    slope += (float2(valueNoise(p), valueNoise(p + 40.)) - .5) * .5 * jet +
             (float2(valueNoise(p * 2.7), valueNoise(p * 2.7 + 9.)) - .5) * .35 * jet;
    slope *= fade * smoothstep(.12, .03, seen) * sqrt(min(in.power, 2.));
    float3 toEye = -in.offset / range, flat = float3(0., 1., 0.), n = normalize(float3(slope.x, 1., slope.y));
    float fa = .02 + .98 * pow(1. - saturate(toEye.y), 5.),
          fb = .02 + .98 * pow(1. - saturate(dot(n, toEye)), 5.);
    float3 world = in.offset + f.eye.xyz;
    float2 far = farShadow(world, ridges);
    float lit = far.x * nearShadow(in.offset, flat, in.clip.xy, f, shadow);
    float3 day = f.sunlight.rgb * saturate(f.sun.y) * lit + skylight(flat, sh) * far.y;
    // The cliff may hide the bright sky entirely. Dim the actual reflection
    // instead of subtracting sky radiance from a dark, sheltered pool.
    float ripple = (fb - fa) * .52 * smoothstep(.05, .3, toEye.y) * (1. - foam);
    float light = (.16 + .42 * heaped + .2 * bubbles) * foam + max(0., ripple);
    return float4(day * light / pi, 1. - foam + min(0., ripple));
}
