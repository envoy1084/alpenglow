#include "Water.h"

enum DropKind { droplet = 0, sheet = 1, stream = 2, bubble = 3, plume = 4 }; // under water from bubble on

struct Drop {
    packed_float3 place; // metres in the world
    float size;          // radius
    packed_float3 speed;
    float age;
    float life;
    float kind;
    float seed;
    float share; // of a second that one piece of a stream stands for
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
    d.share = 0.;
    if (int(d.kind) == stream) {
        // Pieces of one jet leave in order, evenly, as if poured all through the frame.
        float count = s.from.w, late = (float(left) + .5) / count;
        // The first out has already fallen by what flyDrops gives in one step, so the frames join without a
        // kink.
        float fall = 9.81 * late * f.wake.w;
        d.speed = s.speed.xyz - float3(0., fall, 0.);
        d.place = mix(s.from.xyz, s.to.xyz, late) - float3(0., fall * f.wake.w * (1. + late) / 2., 0.);
        d.size = s.look.x;
        d.life = s.look.z;
        d.share = f.wake.w / count;
        // Ripples along the jet that grow until it breaks into drops.
        d.seed = fract((f.eye.w - late * f.wake.w) * 90.);
    }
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
    if (int(d.kind) >= bubble) {
        // A bubble of a millimetre or two rises at about 25 cm/s and wobbles.
        // The finest ones hang together as a cloud and hardly rise.
        float rise = int(d.kind) == plume ? .09 : min(.27, d.size * 190.);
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
            float cell = f.wake.z / float(n),
                  deep = min(.0045, d.size * 1.1) * (int(d.kind) == stream ? .3 : 1.);
            int2 at = int2(floor(p.xz / cell));
            if (insideWake(p.xz, f) > .5 && (int(d.kind) == droplet || int(d.kind) == stream))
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
    float3 offset;
    float2 corner;
    float2 uv;
    float round_ [[flat]]; // its width over the length it is smeared to
    float share;           // part of the drawn size the drop really fills
    float seed;
    float age;
    float kind [[flat]];
    float3 across [[flat]];
};

// Drops are finer and faster than the temporal rebuild can hold, so they go over the rebuilt picture.
vertex DropPoint placeDrop(uint corner [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                           const device Drop *drops [[buffer(1)]]) {
    Drop d = drops[id];
    DropPoint out;
    out.corner = float2(corner & 1, corner >> 1) * 2. - 1.;
    out.seed = d.seed;
    out.kind = d.kind;
    out.age = d.age / max(d.life, .01);
    float3 offset = float3(d.place) - f.eye.xyz;
    float range = length(offset);
    float3 toEye = -offset / max(range, .001), v = d.speed;
    float size = d.size;
    if (int(d.kind) == sheet || int(d.kind) == plume)
        size *= 1. + out.age * 2.2;
    float broken = 0.;
    if (int(d.kind) == stream) {
        broken = smoothstep(.24, .42, d.age);
        size *= mix(1., 1.7 * sqrt(max(0., cos((d.seed - .5) * 2. * pi) * .8 + .2)), broken);
    }
    float drawn = max(size, range * f.up.w * .45);
    // Smear along the path for the time the shutter is open.
    // The camera travels too, so it is the path over the screen that counts.
    float4 now = f.clip * float4(offset, 1.), then = f.previous * float4(offset - v * f.wake.w, 1.);
    if (f.forward.w > 0. && f.wake.w > 0. && now.w > .06 && then.w > .06) {
        float2 step_ = now.xy / now.w - f.jitter.xy - then.xy / then.w;
        v = (f.right.xyz * step_.x + f.up.xyz * step_.y) * now.w / f.wake.w;
    }
    float3 along = v - toEye * dot(v, toEye);
    float speed = length(along);
    along = speed > .05 ? along / speed : normalize(f.up.xyz);
    float3 across = normalize(cross(along, toEye));
    float smear = int(d.kind) >= bubble ? 0. : speed * (int(d.kind) == sheet ? .02 : .004);
    float half_ = drawn + smear;
    if (int(d.kind) == stream)
        half_ = .5 * speed * d.share; // end to end: where two clear pieces overlap, a rung shows
    out.across = across;
    out.round_ = drawn / half_;
    out.offset = offset + across * out.corner.x * drawn + along * out.corner.y * half_;
    float4 clip = f.clip * float4(out.offset, 1.);
    clip.xy -= f.jitter.xy * clip.w;
    out.uv = clip.xy / max(clip.w, .001) * float2(.5, -.5) + .5;
    out.clip = d.age >= d.life || range < .06 || size < .0002 ? float4(0., 0., -1., 1.) : clip;
    out.share =
        int(d.kind) == stream ? size / drawn : size * size / (drawn * drawn) * (drawn / (drawn + smear * .5));
    return out;
}

fragment float4 paintDrop(DropPoint in [[stage_in]], constant Frame &f [[buffer(0)]],
                          device const float4 *sh [[buffer(3)]], depth2d<float> depth [[texture(0)]],
                          texture2d<float> sky [[texture(1)]], texture2d<float> ridges [[texture(2)]],
                          depth2d_array<float> shadow [[texture(3)]]) {
    float2 q = in.corner;
    float r2 = dot(q, q);
    float shape = 1. - smoothstep(.75, 1., r2);
    bool film = int(in.kind) == sheet, jet = int(in.kind) == stream, cloud = int(in.kind) == plume;
    if (jet)
        shape = 1. - smoothstep(.8, 1., abs(q.x));
    bool flying = int(in.kind) == droplet;
    float round_ = min(in.round_, 1.);
    if (flying) {
        // While the shutter is open a drop draws itself out into a rod with faint ends.
        float rod = (1. - smoothstep(.6, 1., q.x * q.x)) * saturate((1. - abs(q.y)) / round_);
        shape = mix(rod, shape, smoothstep(.6, 1., round_));
    }
    if (film) {
        // A sheet tears into strings, then beads.
        float torn = brokenNoise(float2(q.x * 2.6, q.y * 1.3) + in.seed * 57.);
        shape = (1. - smoothstep(.3, 1., r2)) * smoothstep(.30 + in.age * .34, .42 + in.age * .34, torn);
    }
    if (cloud) {
        // Froth has no outline: torn wisps, each a haze of bubbles too small to see one by one.
        float c = cos(in.seed * 40.), z = sin(in.seed * 40.);
        float2 w = float2(c * q.x - z * q.y, z * q.x + c * q.y) * float2(1., 1.6) + in.seed * 57.;
        float torn = brokenNoise(w * 1.7) * .62 + brokenNoise(w * 5.3 + 9.) * .38;
        shape = smoothstep(.0, .42, torn - .62 * r2 - .16) * (1. - r2) * (.5 + valueNoise(w * 34.)) * .42 *
                smoothstep(0., .08, in.age) * (1. - in.age);
    }
    float room = .05 / max(depth.sample(smooth_, in.uv), 1e-6) - dot(in.offset, normalize(f.forward.xyz));
    shape *= smoothstep(-.004, cloud ? .15 : .008, room);
    if (shape <= .002)
        discard_fragment();
    float3 toEye = normalize(-in.offset), side = normalize(f.right.xyz), up = normalize(f.up.xyz);
    float3 flight = cross(toEye, in.across);
    float3 lean = jet      ? in.across * q.x
                  : flying ? in.across * q.x + flight * q.y * round_
                           : side * q.x - up * q.y;
    if (flying)
        r2 = min(1., q.x * q.x + q.y * q.y * round_ * round_);
    if (jet)
        r2 = q.x * q.x;
    float3 n = normalize(lean + toEye * sqrt(max(.05, 1. - r2)));
    if (film)
        n = normalize(n + side * (valueNoise(q * 4. + in.seed * 9.) - .5) * 1.4);
    float lit =
        farShadow(in.offset + f.eye.xyz, ridges).x * nearShadow(in.offset, float3(0.), in.clip.xy, f, shadow);
    float3 sun = f.sunlight.rgb * lit, soft = skylight(float3(0., 1., 0.), sh);
    // A drop is a strong lens: it holds the whole view upside down, sky below and lake above.
    float3 lake = waterGlow / pi * (f.sunlight.rgb * saturate(f.sun.y) + soft), inside = 0.;
    // In a rod every place along the flight has shown a whole run of that view. Two looks stand for it.
    float run = flying ? .6 * (1. - round_) * sqrt(max(0., 1. - q.x * q.x)) : 0.;
    for (int look = -1; look <= 1; look += 2) {
        float3 through = normalize(-toEye - (lean + flight * run * float(look)) * (film ? .5 : 1.5));
        inside +=
            .5 * mix(lake,
                     sky.sample(around, skySpot(float3(through.x, abs(through.y), through.z)), level(1.)).rgb,
                     smoothstep(-.6, .7, through.y));
    }
    float edge = .02 + .98 * pow(1. - saturate(dot(n, toEye)), 5.);
    float3 above = sky.sample(around, skySpot(reflect(-toEye, n)), level(1.)).rgb;
    float3 h = normalize(f.sun.xyz + toEye);
    // Once from the front and once from inside the far wall, where the sun comes to a point.
    float glint =
        pow(saturate(dot(n, h)), 260.) * 3. + .25 * pow(saturate(dot(normalize(lean * 1.3 - toEye), -h)), 90.);
    float3 bright = sun * (glint + .10 * pow(saturate(dot(-toEye, f.sun.xyz)), 6.));
    float3 c = mix(inside, above, edge);
    // Water is clear: what lies behind shows through the middle, and only the rim bends light from elsewhere.
    float body = film || int(in.kind) >= bubble ? 1. : .16 + .64 * smoothstep(.35, .95, r2);
    if (film)
        c += bright;
    if (int(in.kind) == bubble)
        c = (sun * saturate(f.sun.y) + soft) * (.16 + .7 * smoothstep(.4, .9, r2) + glint);
    if (cloud)
        c = (sun * saturate(f.sun.y) + soft) * float3(.14, .27, .23);
    float cover = saturate(shape * in.share * (film ? .75 * (1. - in.age) : 1.));
    if (film || int(in.kind) >= bubble)
        return float4(c * cover, cover);
    return float4((c * body + bright) * cover, body * cover);
}
