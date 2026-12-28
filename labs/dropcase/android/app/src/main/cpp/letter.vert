#version 450
layout(location=0) in vec3 position;
layout(location=1) in vec3 surface;
layout(location=2) in vec2 tex;
layout(location=0) out vec3 normal;
layout(location=1) out vec2 uv;
layout(location=2) out vec2 mask;
layout(push_constant) uniform Draw {
    vec4 placement; // x, y, scale, lift
    vec4 angles;    // pitch, yaw, roll, slot
    vec4 size;      // viewport and squash
    vec4 material;  // poster, accent, shadow, unused
} d;

void main() {
    vec3 s = sin(d.angles.xyz), c = cos(d.angles.xyz);
    mat3 roll = mat3(c.z,s.z,0, -s.z,c.z,0, 0,0,1);
    vec3 p;
    if (d.material.z > 0.) {
        uv = vec2(gl_VertexIndex / 2, gl_VertexIndex % 2);
        p = roll * vec3((uv - .5) * vec2(2,-2) * d.size.zw *
            max(vec2(.2,.28), c.yx), -.33);
        p.xy += d.placement.w * vec2(d.material.x > 0. ? -.18 : .16, -.23);
        normal = vec3(0,0,1);
    } else {
        mat3 pitch = mat3(1,0,0, 0,c.x,s.x, 0,-s.x,c.x);
        mat3 yaw = mat3(c.y,0,-s.y, 0,1,0, s.y,0,c.y);
        mat3 rotation = pitch * yaw * roll;
        vec3 stretch = vec3(d.size.zw,1);
        p = rotation * (position * stretch);
        normal = d.material.x > 0. ? surface : rotation * (surface / stretch);
        uv = tex;
    }
    mask = (clamp(uv,0.,1.) + vec2(mod(d.angles.w,8.),floor(d.angles.w/8.))) / vec2(8,5);
    vec2 screen = d.placement.xy + vec2(p.x,-p.y)*d.placement.z;
    gl_Position = vec4(screen / d.size.xy * 2. - 1., .5 - (p.z + d.placement.w)*.18, 1);
}
