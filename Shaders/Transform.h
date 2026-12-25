#pragma once
#include "Frame.h"

// One pass of a wave transform over a line of `points`, a power of two, inside threadgroup memory. A thread
// owns four points and does one butterfly of four for each stage, and two of two where the count asks for them.
constant int points [[function_constant(0)]];
constant bool columns [[function_constant(1)]];
constant bool inverse_ [[function_constant(2)]];

inline float2 turned(float2 v, float2 by) {
    return float2(v.x * by.x - v.y * by.y, v.x * by.y + v.y * by.x);
}

// Two signals side by side.
inline float4 turned(float4 v, float2 by) {
    return float4(turned(v.xy, by), turned(v.zw, by));
}

// Four of them.
inline float2x4 turned(float2x4 v, float2 by) {
    return float2x4(turned(v[0], by), turned(v[1], by));
}

inline uint2 onLine(uint line, uint k) {
    return columns ? uint2(line, k) : uint2(k, line);
}

// The line starts in `a`. Returns the one of the two that ends up holding the result, without its scale.
template <typename Wave>
inline threadgroup Wave *transformLine(threadgroup Wave *a, threadgroup Wave *b, uint i, bool back = inverse_) {
    uint n = uint(points), quarter = n / 4, span = 1;
    float sign_ = back ? 1. : -1.;
    threadgroup Wave *from = a, *to = b;
    for (; span * 4 <= n; span *= 4) {
        uint k = i & (span - 1), j = ((i - k) << 2) + k;
        float angle = sign_ * 2. * pi * float(k) / float(span * 4);
        float2 once = float2(cos(angle), sin(angle)), twice = turned(once, once);
        Wave p = from[i], q = turned(from[i + quarter], once), r = turned(from[i + 2 * quarter], twice),
             s = turned(from[i + 3 * quarter], turned(twice, once));
        Wave even = p + r, odd = p - r, sum = q + s, difference = turned(q - s, float2(0., sign_));
        to[j] = even + sum;
        to[j + span] = odd + difference;
        to[j + 2 * span] = even - sum;
        to[j + 3 * span] = odd - difference;
        threadgroup_barrier(mem_flags::mem_threadgroup);
        threadgroup Wave *last = from;
        from = to;
        to = last;
    }
    if (span == n)
        return from;
    for (uint k = i; k < n / 2; k += quarter) {
        float angle = sign_ * pi * float(k) / float(span);
        Wave p = from[k], q = turned(from[k + n / 2], float2(cos(angle), sin(angle)));
        to[k] = p + q;
        to[k + span] = p - q;
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    return to;
}
