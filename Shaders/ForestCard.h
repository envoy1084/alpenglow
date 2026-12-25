#pragma once
#include "Forest.h"

// The atlas already holds each species' colour. Only the leaf pixels take the tint of this tree.
inline float3 cardAlbedo(float4 color, float3 tint, float leafy) {
    return color.rgb / color.a * mix(float3(1.), tint, saturate(leafy * 5.));
}

// A sloping bank lets a bough or an exposed root descend below the foot of the tree.
inline float3 cardCentre(Kind k) {
    return float3(0., .5 * (k.height + k.bottom), 0.);
}

inline float halfHeight(Kind k) {
    return .5 * (k.height - k.bottom);
}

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
    p.half_ = float2(k.radius, halfHeight(k) * cos(e) + k.radius * abs(sin(e))) * 1.08;
    return p;
}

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
    float2 half_ = float2(k.radius, halfHeight(k) * cos(e) + k.radius * abs(sin(e)));
    float2 c = float2(corner & 1, corner >> 1) * 2. - 1.;
    out.local = right * c.x * half_.x + up * c.y * half_.y;
    return out;
}
