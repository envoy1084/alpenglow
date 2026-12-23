#include "Water.h"

enum DropKind { droplet = 0, sheet = 1, bubble = 2 };

struct Drop {
    packed_float3 place; // metres in the world
    float size;          // radius
    packed_float3 speed;
    float age;
    float life;
    float kind;
    float seed;
    float spare;
};

// A line that sheds drops. Mirrors `SprayRenderer.Spout`.
struct Spout {
    float4 from;  // one end; w: drops it sheds this frame
    float4 to;    // the other end; w: scatter in m/s
    float4 speed; // w: kind
    float4 look;  // smallest and largest radius, life, spare
};

kernel void shedDrops(constant Frame &f [[buffer(0)]], device Drop *drops [[buffer(1)]],
                      constant Spout *spouts [[buffer(2)]], constant uint4 &ring [[buffer(3)]],
                      uint id [[thread_position_in_grid]]) {
    // ring: first free slot, slots in all.
    uint left = id, at = 0;
    while (left >= uint(spouts[at].from.w)) {
        left -= uint(spouts[at].from.w);
        ++at;
    }
    Spout s = spouts[at];
    float2 key = float2(float(id) + .5, fract(f.eye.w * 7.31) * 911.);
    float2 a = hash2(key), b = hash2(key + 31.7), c = hash2(key + 77.1);
    float up = a.x * 2. - 1., turn = a.y * 2. * pi;
    float3 way = float3(sqrt(1. - up * up) * float2(cos(turn), sin(turn)), up).xzy;
    Drop d;
    d.place = mix(s.from.xyz, s.to.xyz, b.x) + way * .008;
    d.speed = s.speed.xyz * (.55 + .7 * c.x) + way * s.to.w * sqrt(b.y);
    // Many small drops to each large one.
    d.size = mix(s.look.x, s.look.y, c.y * c.y * c.y);
    d.age = 0.;
    d.life = s.look.z * (.6 + .6 * b.y);
    d.kind = s.speed.w;
    d.seed = fract(a.x * 91.7 + b.x);
    d.spare = 0.;
    drops[(ring.x + id) % ring.y] = d;
}

kernel void flyDrops(constant Frame &f [[buffer(0)]], device Drop *drops [[buffer(1)]],
                     device atomic_int *splashes [[buffer(5)]], texture2d<float> shape [[texture(0)]],
                     texture2d<float> wake [[texture(1)]], uint id [[thread_position_in_grid]]) {
    Drop d = drops[id];
    if (d.age >= d.life)
        return;
    float dt = f.wake.w;
    float3 p = d.place, v = d.speed;
    float surface = waterHeight(p.xz, f, shape, wake);
    if (int(d.kind) == bubble) {
        // A bubble of a millimetre or two rises at about 25 cm/s and wobbles.
        float rise = min(.27, d.size * 190.);
        float3 wobble = float3(sin(d.age * 31. + d.seed * 60.), 0., cos(d.age * 27. + d.seed * 90.)) * .05;
        v = mix(v, float3(0., rise, 0.) + wobble, 1. - exp(-dt * 7.));
        if (p.y > surface - d.size)
            d.age = d.life;
    } else {
        float3 air = v - float3(f.wind.x, 0., f.wind.y) * f.wind.z * .45;
        float drag = .375 * .5 * .00123 / d.size * length(air) * (int(d.kind) == sheet ? .5 : 1.);
        v = float3(f.wind.x, 0., f.wind.y) * f.wind.z * .45 + air / (1. + drag * dt);
        v.y -= 9.81 * dt;
        if (p.y < surface && v.y < 0.) {
            d.age = d.life;
            // The dent it leaves, shared over the cells around it. storeWake turns it into rings.
            uint n = wake.get_width();
            float cell = f.wake.z / float(n), deep = min(.0045, d.size * 1.1);
            int2 at = int2(floor(p.xz / cell));
            if (insideWake(p.xz, f) > .5 && int(d.kind) == droplet)
                for (int i = 0; i < 9; ++i) {
                    int2 o = int2(i % 3, i / 3) - 1;
                    uint2 q = uint2((at + o) % int(n) + int(n)) % n;
                    float share = exp(-.7 * dot(float2(o), float2(o)));
                    atomic_fetch_add_explicit(&splashes[q.y * n + q.x], int(deep * share * 1e6),
                                              memory_order_relaxed);
                }
        }
    }
    d.place = p + v * dt;
    d.speed = v;
    d.age += dt;
    drops[id] = d;
}

struct DropPoint {
    float4 clip [[position]];
    float4 now, before;
    float3 offset;
    float2 corner;
    float share; // part of the drawn size the drop really fills
    float seed;
    float age;
    float kind [[flat]];
};

vertex DropPoint placeDrop(uint corner [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                           const device Drop *drops [[buffer(1)]]) {
    Drop d = drops[id];
    DropPoint out;
    out.corner = float2(corner & 1, corner >> 1) * 2. - 1.;
    out.seed = d.seed;
    out.kind = d.kind;
    out.age = d.age / max(d.life, .01);
    out.offset = float3(d.place) - f.eye.xyz;
    float range = length(out.offset);
    float3 toEye = -out.offset / max(range, .001), v = d.speed;
    float size = d.size;
    if (int(d.kind) == sheet)
        size *= 1. + out.age * 2.2;
    float drawn = max(size, range * f.up.w * .75);
    // Smear along the path for the time the shutter is open.
    float3 along = v - toEye * dot(v, toEye);
    float speed = length(along);
    along = speed > .05 ? along / speed : normalize(f.up.xyz);
    float3 across = normalize(cross(along, toEye));
    float smear = int(d.kind) == bubble ? 0. : speed * (int(d.kind) == sheet ? .02 : .0045);
    float3 p = out.offset + across * out.corner.x * drawn + along * out.corner.y * (drawn + smear);
    bool gone = d.age >= d.life || range < .06;
    out.clip = gone ? float4(0., 0., -1., 1.) : f.clip * float4(p, 1.);
    out.now = f.clip * float4(p, 1.);
    out.before = f.previous * float4(p - v * f.wake.w, 1.);
    out.share = size * size / (drawn * drawn) * (drawn / (drawn + smear * .5));
    return out;
}

fragment Shaded paintDrop(DropPoint in [[stage_in]], Shaded old, constant Frame &f [[buffer(0)]],
                          device const float4 *sh [[buffer(3)]], texture2d<float> behind [[texture(0)]],
                          texture2d<float> sky [[texture(1)]], texture2d<float> ridges [[texture(2)]],
                          depth2d_array<float> shadow [[texture(3)]]) {
    float2 q = in.corner;
    float r2 = dot(q, q);
    float shape = 1. - smoothstep(.75, 1., r2);
    bool film = int(in.kind) == sheet;
    if (film) {
        // A sheet tears into strings, then beads.
        float torn = brokenNoise(float2(q.x * 2.6, q.y * 1.3) + in.seed * 57.);
        shape = (1. - smoothstep(.3, 1., r2)) * smoothstep(.30 + in.age * .34, .42 + in.age * .34, torn);
    }
    if (shape <= .002)
        discard_fragment();
    float3 toEye = normalize(-in.offset), side = normalize(f.right.xyz), up = normalize(f.up.xyz);
    float bulge = sqrt(max(.05, 1. - r2));
    float3 n = normalize(side * q.x + up * -q.y + toEye * bulge);
    if (film)
        n = normalize(n + side * (valueNoise(q * 4. + in.seed * 9.) - .5) * 1.4);
    // A drop shows the world behind it upside down, with a bright rim of sky.
    float2 uv = in.clip.xy * f.size.zw, bent = clamp(uv - q * float2(.06, -.10) * (film ? .3 : 1.), .002, .998);
    float3 inside = behind.sample(smooth_, bent, level(0)).rgb;
    float edge = .02 + .98 * pow(1. - saturate(dot(n, toEye)), 5.);
    float3 above = sky.sample(around, skySpot(reflect(-toEye, n)), level(1.)).rgb;
    float lit =
        farShadow(in.offset + f.eye.xyz, ridges).x * nearShadow(in.offset, float3(0.), in.clip.xy, f, shadow);
    float3 h = normalize(f.sun.xyz + toEye);
    float3 sun = f.sunlight.rgb * lit;
    // Once from the front and once from inside the far wall, where the sun comes to a point.
    float glint = pow(saturate(dot(n, h)), 380.) * 2.2 + pow(saturate(dot(-n, h)), 60.) * .5;
    float behindSun = pow(saturate(dot(-toEye, f.sun.xyz)), 8.);
    float3 c = mix(inside * .92, above, edge) + sun * (glint * .5 + .05 * behindSun + .012) +
               skylight(float3(0., 1., 0.), sh) * .03;
    float cover = saturate(shape * in.share * (film ? .7 * (1. - in.age) : 1.));
    Shaded out;
    out.color = float4(mix(old.color.rgb, c, cover), 1.);
    out.motion = cover > .4 ? screenMotion(in.now, in.before, f) : old.motion;
    return out;
}
