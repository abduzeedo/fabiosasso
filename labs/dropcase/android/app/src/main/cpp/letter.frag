#version 450
layout(location=0) in vec3 normal;
layout(location=1) in vec2 uv;
layout(location=2) in vec2 mask;
layout(location=0) out vec4 color;
layout(binding=0) uniform sampler2D black;
layout(binding=1) uniform sampler2D orange;
layout(binding=2) uniform sampler2D normals;
layout(binding=3) uniform sampler2D shadows;
layout(binding=4) uniform sampler2D relief;
layout(push_constant) uniform Draw { vec4 placement, angles, size, material; } d;
void main() {
    bool accent = d.material.y > 0.;
    if (d.material.z > 0.) {
        bool white = d.material.x > 0.;
        float a = white ? texture(relief,mask).a : texture(shadows,mask).a;
        color = vec4((white ? vec3(57,81,107) : vec3(43,25,9)) * a / 255., a);
    } else if (d.material.x > 0.) {
        vec3 face = d.material.x == 1. ? (accent ? vec3(114,201,190) : vec3(255,253,247))
                                      : (accent ? vec3(255,245,223) : vec3(255,218,75));
        vec3 rgb = pow((face / 255. + .055) / 1.055, vec3(2.4)) * max(normal, vec3(0));
        color = vec4(mix(1.055 * pow(rgb,vec3(1./2.4)) - .055, rgb * 12.92, lessThanEqual(rgb,vec3(.0031308))),1);
    } else {
        vec3 n = normalize(normal);
        vec2 xy = (texture(normals,mask).xy * 2. - 1.) * vec2(1,-1);
        vec2 du = dFdx(uv), dv = dFdy(uv);
        vec2 slope = vec2(dot(du,xy),-dot(dv,xy)) / max(.00001,max(length(du),length(dv)));
        n = normalize(n + vec3(slope,0) * max(0., n.z));
        vec2 light = vec2(n.x,-n.y) * .495 + .5;
        color = vec4(accent ? texture(orange,light).rgb : texture(black,light).rgb,1);
    }
}
