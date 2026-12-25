#include "DepthPyramid.h"

kernel void depthSquares(uint2 at [[thread_position_in_grid]],
                         depth2d<float, access::read> scene [[texture(0)]],
                         texture2d<float, access::write> pyramid [[texture(1)]]) {
    if (any((at + 1) * 4 > uint2(scene.get_width(), scene.get_height()))) {
        pyramid.write(0., at);
        return;
    }
    float farthest = 1., nearest = 0.;
    for (uint y = 0; y < 4; ++y)
        for (uint x = 0; x < 4; ++x) {
            float z = scene.read(at * 4 + uint2(x, y));
            farthest = min(farthest, z);
            nearest = max(nearest, z);
        }
    // One pixel of something close is enough: nobody knows what is behind it.
    pyramid.write(nearest > .05 / nearestCover ? 0. : farthest, at);
}

kernel void reduceDepth(uint2 at [[thread_position_in_grid]], constant uint &mip [[buffer(0)]],
                        texture2d<float, access::read_write> pyramid [[texture(1)]]) {
    float farthest = 1.;
    for (uint y = 0; y < 2; ++y)
        for (uint x = 0; x < 2; ++x)
            farthest = min(farthest, pyramid.read(at * 2 + uint2(x, y), mip - 1).x);
    pyramid.write(farthest, at, mip);
}
