#include "Near.h"

// Light between things that stand close to each other, from what the screen shows, at half its size.
// The arc of directions around a place is cut into 32 parts and each thing on the way covers some of them. The
// first to cover a part also lights it. After "Screen Space Indirect Lighting with Visibility Bitmask" by
// Therrien, Levesque and Gilet, 2023. The idea to trace the screen first is Lumen's.

// Metres ahead of the eye at each second pixel, 0 for the sky.
kernel void halveScene(texture2d<float> color [[texture(0)]], depth2d<float> depth [[texture(1)]],
                       texture2d<float> motion [[texture(2)]],
                       texture2d<float, access::write> small [[texture(3)]],
                       texture2d<float, access::write> away [[texture(4)]], constant Frame &f [[buffer(0)]],
                       uint2 at [[thread_position_in_grid]]) {
    uint2 p = at * 2 + (uint(f.jitter.w) & 1 ? uint2(1, 0) : uint2(0, 1));
    p = min(p, uint2(depth.get_width() - 1, depth.get_height() - 1));
    float z = depth.read(p);
    away.write(z > 0. ? .05 / z : 0., at);
    // The sun's sparkle on water and wet skin is far too bright to light a neighbour evenly.
    float4 scene = color.read(p);
    float3 c = scene.rgb;
    float limit = luminance(f.sunlight.rgb) * .30 + .02;
    c *= limit / (limit + max(0., luminance(c) - limit * .5));
    small.write(float4(c, scene.a), at);
}

inline float3 placeAt(float2 uv, float away, constant Frame &f) {
    return cameraRay(uv, f) * away;
}

inline uint partsBetween(float low, float high) {
    uint first = uint(saturate(low) * 32.), count = uint(ceil(saturate(high) * 32.)) - min(first, 32u);
    return first > 31 || count == 0 ? 0 : (count > 31 ? 0xFFFFFFFF : ((1u << count) - 1u) << first);
}

// Planes through a place, none for the shadows alone, and looks along each of their two sides. Mirrors
// `GraphicsQuality.NearRays` in Swift.
struct Rays {
    int slices, steps;
};

kernel void gatherNear(texture2d<float> small [[texture(0)]], texture2d<float> away [[texture(1)]],
                       texture2d<float, access::write> light [[texture(2)]],
                       texture2d<float, access::write> place [[texture(3)]], constant Frame &f [[buffer(0)]],
                       constant Rays &rays [[buffer(1)]], uint2 at [[thread_position_in_grid]]) {
    float2 size = float2(away.get_width(), away.get_height()), texel = 1. / size,
           uv = (float2(at) + .5) * texel;
    float d = away.read(at).x;
    if (d <= 0. || d > 900.) {
        light.write(float4(0., 0., 0., 1.), at);
        place.write(float4(1., d, 0., 0.), at);
        return;
    }
    float3 here = placeAt(uv, d, f), v = -normalize(here);
    // The flatter of the two steps on each side belongs to the same surface.
    int2 p = int2(at), top = int2(size) - 1;
    float l = away.read(uint2(max(p - int2(1, 0), 0))).x, r = away.read(uint2(min(p + int2(1, 0), top))).x,
          u = away.read(uint2(max(p - int2(0, 1), 0))).x, b = away.read(uint2(min(p + int2(0, 1), top))).x;
    float3 across = abs(l - d) < abs(r - d) ? here - placeAt(uv - float2(texel.x, 0.), l, f)
                                            : placeAt(uv + float2(texel.x, 0.), r, f) - here;
    float3 down = abs(u - d) < abs(b - d) ? here - placeAt(uv - float2(0., texel.y), u, f)
                                          : placeAt(uv + float2(0., texel.y), b, f) - here;
    float3 n = normalize(cross(down, across));
    n = dot(n, v) < 0. ? -n : n;

    // Near by, a hand's breadth counts. A wood across the bay has gaps as wide as its crowns.
    float reach = .9 + .035 * d, thick = .10 + .010 * d;
    float wide = min(reach / (d * f.up.w * 2.), 96.);
    float turn = dither(float2(at), f.jitter.w), start = dither(float2(at) + 37.7, f.jitter.w + 11.);
    const int slices = rays.slices, steps = rays.steps;
    float3 sum = 0.;
    float free_ = 0.;
    float3 rightward = normalize(f.right.xyz), upward = normalize(f.up.xyz);
    for (int s = 0; s < slices; ++s) {
        float phi = (float(s) + turn) * pi / float(slices);
        float2 way = float2(cos(phi), sin(phi));
        float3 flat_ = rightward * way.x - upward * way.y, side = normalize(flat_ - v * dot(flat_, v));
        float3 axis = cross(side, v), leaning = n - axis * dot(n, axis);
        float tilt = atan2(dot(leaning, side), dot(leaning, v));
        uint covered = 0;
        for (int half_ = 0; half_ < 2; ++half_) {
            float sign_ = half_ == 0 ? 1. : -1.;
            for (int k = 0; k < steps; ++k) {
                float t = (float(k) + start) / float(steps), out = 1. + wide * t * t;
                float2 q = uv + way * sign_ * out * texel;
                if (any(q < 0.) || any(q > 1.))
                    break;
                uint2 cell = uint2(q * size);
                float far = away.read(cell).x;
                if (far <= 0.)
                    continue;
                float3 to = placeAt((float2(cell) + .5) * texel, far, f) - here;
                float gap = length(to);
                if (gap > reach * 1.6 || gap < 1e-4)
                    continue;
                float front = acos(clamp(dot(to, v) / gap, -1., 1.)),
                      back = acos(clamp(dot(normalize(to - v * thick), v), -1., 1.));
                float2 a = clamp(sign_ * float2(front, back) - tilt, -pi * .5, pi * .5);
                // Equal steps in the sine weigh each direction by how squarely its light falls.
                float2 share = .5 + .5 * sin(float2(min(a.x, a.y), max(a.x, a.y)));
                uint parts = partsBetween(share.x, share.y), fresh = parts & ~covered;
                sum += small.read(cell).rgb * float(popcount(fresh)) * saturate(dot(to, n) / gap * 4.);
                covered |= parts;
            }
        }
        free_ += 1. - float(popcount(covered)) / 32.;
    }

    // Small things right before the sun: straps, leaves, stones, fingers.
    float sun = 1.;
    if (f.sun.y > 0. && dot(n, f.sun.xyz) > 0. && d < 400.) {
        float length_ = .16 + .010 * d;
        float4 from = f.clip * float4(here + n * d * f.up.w * 7., 1.), towards = f.clip * float4(f.sun.xyz, 0.);
        const int looks = 9;
        for (int k = 0; k < looks; ++k) {
            float4 q = from + towards * length_ * pow((float(k) + start) / float(looks), 1.5);
            float2 spot = (q.xy / q.w - f.jitter.xy) * float2(.5, -.5) + .5;
            if (any(spot < 0.) || any(spot > 1.))
                break;
            uint2 cell = uint2(spot * size);
            float past = q.w - away.read(cell).x;
            if (past > .003 + .003 * d && past < .05 + .008 * d) {
                // A small bird can be thinner than the depth tolerance. Its negative
                // alpha gives the thickness in metres, so the shadow tapers behind it.
                float thickness = -small.read(cell).a;
                sun = thickness > 0. ? smoothstep(.35 * thickness, thickness, past) : 0.;
                break;
            }
        }
    }
    // Without looks around it every place stands free, and only small things before the sun count.
    light.write(slices > 0 ? float4(sum / float(32 * slices), free_ / float(slices)) : float4(0., 0., 0., 1.),
                at);
    place.write(float4(sun, d, 0., 0.), at);
}

// Smooths over neighbours on the same surface, then over time.
kernel void settleNear(texture2d<float> light [[texture(0)]], texture2d<float> place [[texture(1)]],
                       texture2d<float> oldLight [[texture(2)]], texture2d<float> oldPlace [[texture(3)]],
                       texture2d<float> motion [[texture(4)]],
                       texture2d<float, access::write> newLight [[texture(5)]],
                       texture2d<float, access::write> newPlace [[texture(6)]], constant Frame &f [[buffer(0)]],
                       uint2 at [[thread_position_in_grid]]) {
    int2 top = int2(place.get_width(), place.get_height()) - 1;
    float2 size = float2(top + 1), uv = (float2(at) + .5) / size;
    float d = place.read(at).y;
    float4 sum = 0.;
    float sun = 0., total = 0.;
    for (int y = -1; y <= 1; ++y)
        for (int x = -1; x <= 1; ++x) {
            uint2 q = uint2(clamp(int2(at) + int2(x, y), 0, top));
            float2 there = place.read(q).xy;
            float w = saturate(1. - abs(there.y - d) / (.01 + .02 * d)) * (x == 0 && y == 0 ? 1.5 : 1.);
            sum += light.read(q) * w;
            sun += there.x * w;
            total += w;
        }
    float4 now = total > 0. ? sum / total : light.read(at);
    float shine = total > 0. ? sun / total : 1.;
    float2 was = uv + motion.read(min(at * 2, uint2(motion.get_width() - 1, motion.get_height() - 1))).xy;
    if (f.forward.w > 0. && all(was > 0.) && all(was < 1.)) {
        float2 there = oldPlace.sample(smooth_, was).xy;
        float same = saturate(2. - abs(there.y - d) / (.02 + .03 * d)) * .90;
        now = mix(now, oldLight.sample(smooth_, was), same);
        shine = mix(shine, there.x, same * .94);
    }
    newLight.write(all(isfinite(now)) ? now : float4(0., 0., 0., 1.), at);
    newPlace.write(float4(shine, d, 0., 0.), at);
}
