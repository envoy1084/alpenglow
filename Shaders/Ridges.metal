#include "Mountains.h"

// The shade of the mountains over a square survey. Each place keeps the height that the shade reaches, how open
// the sky is, a place for the clouds' shade and half the width of the shade's edge. Extents are lowest height,
// range, width and texel. A strip is as high as the grid it runs over and starts at row `row`.

// How much of the sky a place sees over the horizon. The sun has no part in it, so once is enough.
kernel void measureOpenness(constant float4 &extent [[buffer(1)]], texture2d<float> survey [[texture(0)]],
                            texture2d<float, access::write> shade [[texture(2)]],
                            uint2 at [[thread_position_in_grid]]) {
    float2 uv = (float2(at) + .5) / float2(shade.get_width(), shade.get_height());
    auto height = [&](float2 p, float blur) {
        return survey.sample(smooth_, p, level(log2(max(1., blur / extent.w)))).r * extent.y + extent.x;
    };
    float first = extent.z / 600., here = height(uv, 24.), open = 0.;
    for (int k = 0; k < 12; ++k) {
        float a = (float(k) + .5) * pi / 6., most = 0., r = first;
        float2 step = float2(cos(a), sin(a)) / extent.z;
        for (int i = 0; i < 18; ++i, r *= 1.35)
            most = max(most, (height(uv + step * r, clamp(r / 33., 12., 192.)) - here) / r);
        open += 1. / (1. + most * most);
    }
    shade.write(float4(0., open / 12., 1., 12.), at);
}

// Traces a strip towards a sun that stands a little ahead of the real one, and keeps what it held for the sun
// before: height and edge for the earlier, then for the later. `wide` takes over at the survey's edge.
kernel void castRidges(constant float4 &sun [[buffer(0)]], constant float4 &extent [[buffer(1)]],
                       constant float4 &wideExtent [[buffer(2)]], constant uint &row [[buffer(3)]],
                       constant bool &anew [[buffer(4)]], texture2d<float> survey [[texture(0)]],
                       texture2d<float> wide [[texture(1)]],
                       texture2d<float, access::read_write> course [[texture(2)]],
                       uint2 at [[thread_position_in_grid]]) {
    at.y += row;
    float2 uv = (float2(at) + .5) / float2(course.get_width(), course.get_height());
    // `blur` is the width of a sample in metres.
    auto height = [&](float2 p, float blur) {
        return survey.sample(smooth_, p, level(log2(max(1., blur / extent.w)))).r * extent.y + extent.x;
    };
    float2 way = sun.xz / max(.001, length(sun.xz)) / extent.z;
    float climb = sun.y / max(.001, length(sun.xz)), ceiling = -1000., t = extent.z / 600., edge = 12.;
    auto raise = [&](float top, float away) {
        if (top > ceiling) {
            ceiling = top;
            edge = max(12., away * .0047);
        }
    };
    for (int i = 0; i < 170 && t < 36000.; ++i) {
        float2 p = uv + way * t;
        float blur = clamp(t / 66., 12., 96.);
        if (any(p < 0.) || any(p > 1.)) {
            p = (p - .5) * extent.z / wideExtent.z + .5;
            float h = wide.sample(smooth_, p, level(1.)).r * wideExtent.y + wideExtent.x;
            raise(h - climb * t, t);
        } else
            raise(height(p, blur) - climb * t, t);
        t *= 1.041;
    }
    // Once the sun is below the horizon, the Earth's own shadow climbs the slopes.
    float dip = min(0., sun.y + .004);
    if (dip < 0.)
        raise(dip * dip * .5 * 6.36e6, -dip * 6.36e6);
    float2 now = float2(ceiling, edge);
    course.write(float4(anew ? now : course.read(at).ba, now), at);
}

// Moves the shade of a strip on to where the sun is now. The shade of clouds is cast anew in steps. Under a
// quick sun it comes a `gain` at a time, or whole meadows would light up at once.
kernel void moveRidges(constant uint &row [[buffer(0)]], constant float &share [[buffer(1)]],
                       constant float &gain [[buffer(2)]], texture2d<float> course [[texture(0)]],
                       texture2d<float> clouds [[texture(1)]],
                       texture2d<float, access::read_write> shade [[texture(2)]],
                       uint2 at [[thread_position_in_grid]]) {
    at.y += row;
    float4 c = course.read(at), before = shade.read(at);
    float2 now = mix(c.rg, c.ba, share);
    shade.write(float4(now.x, before.g, mix(before.b, clouds.read(at).r, gain), now.y), at);
}
