#include "ForestLeaf.h"

struct Drip {
    float4 clip [[position]];
    float2 uv;
    float2 motion;
};

vertex Drip fallFromTwig(uint corner [[vertex_id]], uint id [[instance_id]], constant Frame &f [[buffer(0)]],
                         device const float4 *tips [[buffer(1)]], device const Plant *plants [[buffer(2)]],
                         constant Kind *kinds [[buffer(3)]], constant float &wet [[buffer(4)]]) {
    float4 tip = tips[id];
    float period = 1.38 + 3.4 * hash(tip.xz);
    float age = fract(f.eye.w / period + hash(tip.xy)) * period;
    if (age > .72 || hash(tip.zy) > wet)
        return {float4(2., 2., 2., 1.), 0., 0.};
    Plant p = plants[uint(tip.w)];
    Stance t = stand(p, kinds[p.kind], f);
    float3 local = tip.xyz * t.scale.xyx;
    float3 at = t.offset + t.out(local);
    if (length(at) > 14.)
        return {float4(2., 2., 2., 1.), 0., 0.};

    float3 past, moved = sway(local, 1., p, f, past);
    moved += giveWay(local, t, p, f, past);
    float3 acceleration = float3(f.wind.x * .3, -9.81, f.wind.y * .3);
    float3 centre = at + moved + acceleration * (.5 * age * age);
    if (centre.y + f.eye.y <= .01)
        return {float4(2., 2., 2., 1.), 0., 0.};

    float2 uv = float2(corner % 2, corner / 2) * 2. - 1.;
    float3 offset = normalize(f.right.xyz) * (.0038 * uv.x);
    offset.y += (.005 + .028 * age) * uv.y;
    float4 clip = f.clip * float4(centre + offset, 1.);
    float3 before = centre + past - moved - acceleration * (age * f.wake.w);
    float4 old = f.previous * float4(before + offset, 1.);
    return {clip, uv, screenMotion(clip, old, f)};
}

fragment Shaded paintDrip(Drip in [[stage_in]], device const float4 *sh [[buffer(3)]]) {
    float r = dot(in.uv, in.uv);
    if (r > 1.)
        discard_fragment();
    // A drop refracts the bright sky into its lower half.
    float3 sky = skylight(float3(0., 1., 0.), sh) / pi;
    float glint = smoothstep(.1, .8, -in.uv.y) + .56 * smoothstep(.5, 1., r);
    return {float4(sky * (.18 + glint), 1.), in.motion};
}
