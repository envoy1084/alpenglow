#include "Frame.h"

// Mends the borders of a generated picture. What leaves or enters the picture between two frames can only be
// seen in one of them, and there the interpolator leaves torn blocks. This takes it from the frame that does
// show it. One thread mends two by two pixels.
kernel void mendBorders(texture2d<float> now [[texture(0)]], texture2d<float> before [[texture(1)]],
                        texture2d<float> motion [[texture(2)]], depth2d<float> depth [[texture(3)]],
                        texture2d<float, access::write> middle [[texture(4)]],
                        uint2 at [[thread_position_in_grid]]) {
    float2 size = float2(middle.get_width(), middle.get_height()), uv = (float2(at) * 2. + 1.) / size;
    // Little moves farther than this between two frames, so the rest of the picture needs no look.
    const float band = .08;
    if (all(uv > band) && all(uv < 1. - band))
        return;
    // Something close by may have passed over this spot, though by now it has moved on. Each motion found
    // around is followed to where that thing is now, and corrected by the motion there, since limbs turn. Of
    // all that did pass, the nearest thing hides the others.
    float2 move = 0.;
    float nearest = -1.;
    for (int i = 0; i < 50; ++i) {
        // First close by, then as far off as a hand moves in a thirtieth of a second.
        float2 p = saturate(uv + (float2(i % 5, i / 5 % 5) - 2.) * (i < 25 ? 20. : 75.) / size);
        float2 m = motion.sample(smooth_, p, level(0)).xy, from = uv - m * .5;
        // Past the border the motion goes on as it is where the limb comes in.
        for (int k = 0; k < 3; ++k) {
            m = motion.sample(smooth_, saturate(from), level(0)).xy;
            from = uv - m * .5;
        }
        bool isHidden = any(from < 0.) || any(from > 1.);
        float z = depth.sample(smooth_, saturate(from));
        if (z > nearest && (isHidden || length((motion.sample(smooth_, from, level(0)).xy - m) * size) < 3.)) {
            nearest = z;
            move = m;
        }
    }
    // The torn blocks reach much farther in than the motion itself.
    float2 reach = abs(move) * 1.5 + 90. / size;
    if (length(move * size) < 1. || (all(uv > reach) && all(uv < 1. - reach)))
        return;
    for (uint i = 0; i < 4; ++i) {
        uint2 pixel = at * 2 + uint2(i % 2, i / 2);
        float2 spot = (float2(pixel) + .5) / size, later = spot - move * .5;
        bool isSeen = all(later > 0.) && all(later < 1.);
        middle.write(isSeen ? now.sample(smooth_, later, level(0))
                            : before.sample(smooth_, saturate(spot + move * .5), level(0)),
                     pixel);
    }
}
