#include <metal_stdlib>
using namespace metal;
struct Vertex { packed_float2 pos, uv; uchar4 color; uint shape[3]; };
struct Raster { float4 position [[position]]; float2 uv; float4 color; };

vertex Raster mobile_vertex(uint i [[vertex_id]], device const Vertex *v [[buffer(0)]],
                            constant float2 &size [[buffer(1)]]) {
    float2 xy = float2(v[i].pos) / size * float2(2,-2) + float2(-1,1);
    return {float4(xy,0,1),float2(v[i].uv),float4(v[i].color)/255.0};
}
fragment float4 mobile_fragment(Raster in [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    return in.color * atlas.sample(s,in.uv);
}
