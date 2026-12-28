#include <metal_stdlib>
using namespace metal;

struct MeshVertex {
    packed_float3 position;
    packed_float3 normal;
    float2 uv;
};

struct Draw {
    float4 placement; // Center in points, unit in points, height in cells
    float4 angles;    // Pitch, yaw, roll, atlas slot
    float4 size;      // View width, view height, glyph stretch X/Y
    float finish;
    float accent;
};

struct Raster {
    float4 position [[position]];
    float3 normal;
    float2 uv;
    float2 maskUV;
    float finish [[flat]];
};

static float4 project(float3 point, constant Draw &draw) {
    float2 screen = draw.placement.xy + float2(point.x, -point.y) * draw.placement.z;
    float2 clip = screen / draw.size.xy * 2.0 - 1.0;
    return float4(clip.x, -clip.y, 0.5 - (point.z + draw.placement.w) * 0.18, 1);
}

static float2 atlasUV(float2 uv, float slot) {
    return (clamp(uv, 0.0, 1.0) + float2(fmod(slot, 8.0), floor(slot / 8.0))) / float2(8, 5);
}

vertex Raster letterVertex(uint index [[vertex_id]], const device MeshVertex *mesh [[buffer(0)]],
                           constant Draw *placements [[buffer(1)]], uint instance [[instance_id]]) {
    constant Draw &draw = placements[instance];
    MeshVertex glyph = mesh[index];
    float3 s = sin(draw.angles.xyz);
    float3 c = cos(draw.angles.xyz);
    float3x3 pitch = float3x3(float3(1, 0, 0), float3(0, c.x, s.x), float3(0, -s.x, c.x));
    float3x3 yaw = float3x3(float3(c.y, 0, -s.y), float3(0, 1, 0), float3(s.y, 0, c.y));
    float3x3 roll = float3x3(float3(c.z, s.z, 0), float3(-s.z, c.z, 0), float3(0, 0, 1));
    float3x3 rotation = pitch * yaw * roll;
    float3 stretch = float3(draw.size.zw, 1);
    float3 point = rotation * (float3(glyph.position) * stretch);
    float3 normal = rotation * (float3(glyph.normal) / stretch);
    if (draw.finish > 0) normal = float3(glyph.normal); // Baked linear RGB
    return {project(point, draw), normal, glyph.uv, atlasUV(glyph.uv, draw.angles.w), draw.finish};
}

fragment float4 lacquerFragment(Raster input [[stage_in]], texture2d<float> lacquer [[texture(0)]],
                                 texture2d<float> normals [[texture(1)]]) {
    constexpr sampler linearFilter(filter::linear, address::clamp_to_edge);
    if (input.finish > 0) {
        constexpr float3 palette[] = {float3(255,253,247), float3(114,201,190),
                                      float3(255,218,75), float3(255,245,223)};
        float3 face = palette[int(input.finish) - 1] / 255.0;
        float3 linear = pow((face + 0.055) / 1.055, 2.4) * input.normal;
        return float4(select(1.055 * pow(linear, 1.0 / 2.4) - 0.055,
                             linear * 12.92, linear <= 0.0031308), 1);
    }
    float3 n = normalize(input.normal);
    float2 normalXY = normals.sample(linearFilter, input.maskUV).xy * 2.0 - 1.0;
    // The original normal map models the slightly raised center of each stroke.
    float2 du = dfdx(input.uv);
    float2 dv = dfdy(input.uv);
    float2 slope = float2(dot(du, float2(normalXY.x, -normalXY.y)),
                         -dot(dv, float2(normalXY.x, -normalXY.y)));
    float gradient = max(length(du), length(dv));
    n = normalize(n + float3(slope / max(0.00001, gradient), 0) * max(0.0, n.z));
    float2 light = float2(n.x, -n.y) * 0.495 + 0.5;
    return float4(lacquer.sample(linearFilter, light).rgb, 1);
}

vertex Raster shadowVertex(uint index [[vertex_id]], constant Draw *placements [[buffer(1)]], uint instance [[instance_id]]) {
    constant Draw &draw = placements[instance];
    constexpr float2 quad[] = {float2(0, 0), float2(0, 1), float2(1, 0), float2(1, 1)};
    float2 uv = quad[index];
    float2 p = (uv - 0.5) * float2(2, -2) * draw.size.zw;
    float2 tilt = draw.angles.yx - (draw.finish == 0 ? float2(-0.035, 0.028) : float2(0));
    p *= max(float2(0.2, 0.28), cos(tilt));
    float s = sin(draw.angles.z), c = cos(draw.angles.z);
    p = float2(c * p.x - s * p.y, s * p.x + c * p.y);
    p += draw.placement.w * float2(draw.finish > 0 ? -0.18 : 0.16, -0.23);
    return {project(float3(p, -0.33), draw), float3(0, 0, 1), uv, atlasUV(uv, draw.angles.w), draw.finish};
}

fragment float4 shadowFragment(Raster input [[stage_in]], texture2d<float> shadows [[texture(0)]]) {
    constexpr sampler linearFilter(filter::linear, address::clamp_to_edge);
    float alpha = shadows.sample(linearFilter, input.maskUV).a;
    // Match the web mask; the render target uses standard sRGB channel values.
    return float4((input.finish > 0 ? float3(57, 81, 107) : float3(43, 25, 9)) / 255.0 * alpha, alpha);
}

struct Spark {
    float2 center;
    float radius;
    float angle;
    float4 color;
};

struct SparkRaster {
    float4 position [[position]];
    float4 color;
};

vertex SparkRaster sparkVertex(uint corner [[vertex_id]], uint index [[instance_id]],
                               constant Spark *sparks [[buffer(0)]], constant float2 &viewport [[buffer(1)]]) {
    constexpr float2 diamond[] = {float2(-1, 0), float2(0, -0.56), float2(0, 0.56), float2(1, 0)};
    Spark spark = sparks[index];
    float s = sin(spark.angle), c = cos(spark.angle);
    float2 p = diamond[corner] * spark.radius;
    float2 point = spark.center + float2(c * p.x - s * p.y, s * p.x + c * p.y);
    float2 clip = point / viewport * 2.0 - 1.0;
    return {float4(clip.x, -clip.y, 0.1, 1), spark.color};
}

fragment float4 sparkFragment(SparkRaster input [[stage_in]]) {
    return float4(input.color.rgb * input.color.a, input.color.a);
}
