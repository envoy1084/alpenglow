#include "LitAir.h"

// Shafts of light under broken cloud. The bake of the air knows the shade of mountains and clouds only in cells
// six degrees wide. Here each ray looks again at what the sun lights on it, and what the bake put there is
// taken off.

constant int shaftSteps = 18;
constant float shaftReach = 9000.;

// Light added, which may be less than none.
kernel void castShafts(constant Frame &f [[buffer(0)]], depth2d<float> depth [[texture(0)]],
                       texture2d<float> ridges [[texture(1)]], texture2d<float> wide [[texture(2)]],
                       texture2d<float> clear [[texture(3)]], texture3d<float> known [[texture(4)]],
                       texture2d<float, access::write> out [[texture(5)]],
                       texture2d<float, access::write> away [[texture(6)]],
                       uint2 at [[thread_position_in_grid]]) {
    float2 uv = (float2(at) + .5) / float2(out.get_width(), out.get_height());
    float3 ray = cameraRay(uv, f);
    float stretch = length(ray), whole = min(.05 / max(depth.sample(smooth_, uv), 1e-6) * stretch, 60000.);
    float3 d = ray / stretch;
    away.write(whole, at);
    float reach = min(whole, shaftReach);
    if (d.y > 0.)
        reach = min(reach, max(0., (f.veil.w - lakeHeight) * 1000. - f.eye.y) / max(d.y, 1e-3));
    float c = dot(d, f.sun.xyz), view = smoothstep(.1, .5, c) * smoothstep(400., 1500., reach);
    if (view <= 0.) {
        out.write(0., at);
        return;
    }
    float start = stagger(float2(at), f.jitter.w), before = 0.;
    float3 light = 0., through = 1.;
    for (int i = 0; i < shaftSteps; ++i) {
        float t = float(i + 1) / float(shaftSteps), next = reach * t * sqrt(t), step = (next - before) * .001;
        float3 p = f.eye.xyz + d * mix(before, next, start);
        before = next;
        float altitude = max(0., p.y * .001) + lakeHeight;
        Medium m = medium(altitude, f);
        float3 sun = clear.sample(smooth_, transmittanceSpot(altitude, f.sun.y)).rgb;
        light += through * beamLight(sun, m, c) * beamShade(p, 60., f, ridges, wide) * step;
        through *= exp(-m.loss * step);
    }
    light *= f.sunlight.w;
    light -= known.sample(around, airSpot(d, reach * .001), level(0)).rgb;
    light *= view * (1. - f.veil.z) * mix(.45, 1., smoothstep(150., 2500., whole));
    out.write(float4(light, 0.), at);
}
