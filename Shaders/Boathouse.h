#pragma once
#include "Light.h"

// The Blender room uses X right, Y out over the slip and Z up.
struct Room {
    float4x4 axes;
    float4 lamps, sun;
    float4 settings; // doors open, strength of the lamps by day, distance, share of the sky inside
    float4 ends[2], before[2];
    float4 table; // mist, clouds, rain and autumn on the carved lake
};

constant float3 amber = float3(1., .56, .24);
constant float3 pendants[4] = {{-2.52, -1.85, 2.28}, {.15, -1.75, 2.75}, {-2.55, .75, 2.65}, {2.6, .72, 2.53}};
constant float4 bulbs = float4(330., 950., 260., 330.);

inline float3 roomPoint(float3 offset, constant Room &room) {
    return (float4(offset - room.axes[3].xyz, 0.) * room.axes).xyz;
}

inline float3 roomDirection(float3 v, constant Room &room) {
    return (float4(v, 0.) * room.axes).xyz;
}

// Strength near the centre of the downward spot. The measured light maps supply visibility on wood.
inline float spotAt(float3 d) {
    float r2 = max(dot(d, d), .025);
    float cosine = d.z * rsqrt(r2);
    return smoothstep(.34, .70, cosine) / r2;
}

inline float3 lampGlint(float3 d, float3 n, float3 v, float rough, float3 f0) {
    float3 l = normalize(d), h = normalize(l + v);
    return saturate(dot(n, l)) *
           glint(max(.18, rough), saturate(dot(n, l)), max(.04, dot(n, v)), saturate(dot(n, h))) *
           mix(f0, float3(1.), pow(1. - saturate(dot(v, h)), 5.));
}

inline float3 onSlip(float3 c, Surface s, float3 offset, float3 toEye, constant Room &room) {
    if (room.settings.z > 110.)
        return c;
    float3 p = roomPoint(offset, room);
    // The slip and the planks beside it, up to the doors.
    float edge = max(abs(p.x) - 3.6, abs(p.y + 3.3) - 4.9);
    if (edge >= .3 || p.z > 2.8)
        return c;
    float3 n = roomDirection(s.normal, room), v = roomDirection(toEye, room);
    float3 d = pendants[1] - p;
    // A bulb is small, and cloth would shine like varnish under it.
    float matt = saturate(1.15 - s.roughness);
    float3 wash = s.albedo * saturate(dot(n, normalize(d))) / pi +
                  lampGlint(d, n, v, s.roughness, float3(.04)) * matt * matt;
    float daylight = .006 * room.settings.w + .18 * room.settings.x * smoothstep(-3.7, 1.9, p.y);
    float beam = smoothstep(-1.8, -.35, p.y);
    // The planks and the walls throw some of it back, the bright floor more than the dark roof.
    float3 back = s.albedo * s.open * amber * room.lamps.y * .0026 * (1. - .35 * n.z);
    float3 lit = c * daylight + wash * amber * room.lamps.y * spotAt(d) * (.0015 + .19 * beam) + back;
    return mix(lit, c, smoothstep(-.15, .30, edge));
}

// Under the boards the water sees the doorway and the gaps. The live mirror still carries the room.
inline float slipDaylight(float3 offset, constant Room &room) {
    if (room.settings.z > 110.)
        return 1.;
    float3 p = roomPoint(offset, room);
    float cover = smoothstep(3.85, 3.60, abs(p.x)) * smoothstep(-8.25, -7.8, p.y) * smoothstep(1.94, 1.42, p.y);
    float entrance = room.settings.x * smoothstep(-4.5, 2.1, p.y) * smoothstep(2.2, 1.35, abs(p.x));
    return mix(1., .008 + .21 * entrance * entrance, cover);
}

// A reflection that passes under the edge of the planks finds only the dark there. `reach` is how far it went.
inline float shownOnSlip(float3 offset, float3 ray, float reach, constant Room &room) {
    if (room.settings.z > 110.)
        return 1.;
    float3 p = roomPoint(offset, room), r = roomDirection(ray, room);
    if (abs(p.x) > 3.85 || p.y < -8.25 || p.y > 1.6)
        return 1.;
    float side = abs(p.x) > 1.6 ? 0. : (1.6 - p.x * sign(r.x)) / max(abs(r.x), 1e-4);
    float back = p.y < -4.7 ? 0. : r.y < 0. ? (p.y + 4.7) / -r.y : 1e4;
    float edge = min(side, back);
    if (p.y + r.y * edge > 1.6)
        return 1.;
    float under = smoothstep(.42, .34, p.z + r.z * edge) * smoothstep(edge + .3, edge + .6, reach);
    return 1. - .96 * under;
}
