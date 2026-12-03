#version 460 core

#include <flutter/runtime_effect.glsl>

uniform vec2 u_size;
uniform sampler2D u_texture;
uniform float u_satFactor;

out vec4 frag_color;

void main() {
  vec2 uv = clamp(FlutterFragCoord().xy / max(u_size, vec2(1.0)), vec2(0.0), vec2(1.0));
  vec4 src = texture(u_texture, uv);
  float a = src.a;
  if (a < 0.001) {
    frag_color = vec4(0.0);
  } else {
    vec3 col = src.rgb / a;
    float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
    if (u_satFactor <= 1.0) {
      col = mix(vec3(lum), col, u_satFactor);
    } else {
      float satNow = max(col.r, max(col.g, col.b)) - min(col.r, min(col.g, col.b));
      float room = 1.0 - smoothstep(0.2, 0.85, satNow);
      float hl = 1.0 - smoothstep(0.75, 0.98, lum);
      float amount = 1.0 + (u_satFactor - 1.0) * mix(0.3, 1.0, room * hl);
      col = clamp(mix(vec3(lum), col, amount), vec3(0.0), vec3(1.0));
    }
    frag_color = vec4(col * a, a);
  }
}
