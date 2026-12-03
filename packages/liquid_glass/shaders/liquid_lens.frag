#version 460 core

#include <flutter/runtime_effect.glsl>

// Auto-bound by Flutter ImageFilter.shader.
// FlutterFragCoord().xy spans [0, u_size] in snapshot-local pixels.
uniform vec2 u_size;
uniform sampler2D u_texture;

// Geometry & optical parameters in logical widget pixels.
uniform vec2 u_viewSize;     // Widget logical size (w, h)
uniform vec4 u_shape1;       // (cx, cy, halfW, halfH)
uniform vec4 u_radii1;       // (TL, TR, BR, BL)
uniform vec4 u_shape2;       // Optional secondary shape for smin cluster
uniform float u_radius2;
uniform float u_blendK;

uniform float u_bevel;       // Bevel band width (48 default, clamped for small controls)
uniform float u_refractPx;   // Max refraction offset at rim (160 default)
uniform float u_falloff;     // Inverse-power falloff exponent (2.0 default)
uniform float u_dispersion;  // RGB chromatic dispersion strength (0.10 default)

uniform vec2 u_lightDir;     // Normalized light direction (default 30 deg top-left)
uniform float u_specStrength;// Specular rim multiplier (1.0 regular, 1.2 clear)
uniform float u_rimBandMax;  // Max inner rim glow width (6.0 default)

uniform vec4 u_tintColor;    // Base tint (straight alpha RGBA)
uniform float u_adaptiveTint;// 1.0 = per-pixel luminance adaptive (Regular), 0.0 = static tint (Clear)
uniform vec4 u_glassTint;    // Optional colored medium tint (e.g. Signal Blue)
uniform float u_dimAmount;   // Clear material dimming layer (0.0 regular, 0.16 clear)
uniform float u_satFactor;   // Saturation multiplier (1.40 default)

uniform float u_press;       // 0..1 press liquid state
uniform vec2 u_touchPos;     // Logical touch position inside widget
uniform float u_touchAmp;    // Touch local bulge amplitude (0..1)

out vec4 frag_color;

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

// Per-corner radii: r = (TL, TR, BR, BL)
float sdRoundedBox4(vec2 p, vec2 b, vec4 r) {
  float rx = (p.x > 0.0)
      ? ((p.y > 0.0) ? r.z : r.y)
      : ((p.y > 0.0) ? r.w : r.x);
  vec2 q = abs(p) - b + rx;
  return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - rx;
}

float sminPoly(float a, float b, float k) {
  float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
  return mix(b, a, h) - k * h * (1.0 - h);
}

float lensSDF(vec2 p) {
  float d = sdRoundedBox4(p - u_shape1.xy, u_shape1.zw, u_radii1);
  if (u_shape2.z > 0.5) {
    float d2 = sdRoundedBox(p - u_shape2.xy, u_shape2.zw, u_radius2);
    if (u_blendK > 0.5) {
      d = sminPoly(d, d2, u_blendK);
    } else {
      d = min(d, d2);
    }
  }
  return d;
}

vec2 toUv(vec2 localLogical) {
  vec2 uv = localLogical / max(u_viewSize, vec2(1.0));
  vec2 eps = vec2(1.0) / max(u_size, vec2(2.0));
  return clamp(uv, eps, vec2(1.0) - eps);
}

void main() {
  vec2 uv0 = FlutterFragCoord().xy / max(u_size, vec2(1.0));
  vec2 p = uv0 * u_viewSize;

  bool inBounds =
      p.x >= 0.0 && p.y >= 0.0 && p.x <= u_viewSize.x && p.y <= u_viewSize.y;
  float d = inBounds ? lensSDF(p) : 100.0;
  float cov = inBounds ? clamp(0.5 - d / 1.5, 0.0, 1.0) : 0.0;
  if (cov <= 0.004) {
    frag_color = vec4(0.0);
  } else {
    // Numerical gradient -> outward normal
    vec2 n = vec2(
      lensSDF(p + vec2(1.0, 0.0)) - lensSDF(p - vec2(1.0, 0.0)),
      lensSDF(p + vec2(0.0, 1.0)) - lensSDF(p - vec2(0.0, 1.0))
    );
    float nLen = length(n);
    n = (nLen > 0.0001) ? (n / nLen) : vec2(0.0, -1.0);

    // Bevel thickness profile & gravitational-lens inverse-power falloff
    float t = clamp(-d / max(u_bevel, 1.0), 0.0, 1.0);
    float edge = 1.0 - t;
    float slope;
    if (u_falloff > 0.001) {
      float gB = pow(5.0, -u_falloff);
      slope = (pow(1.0 + 4.0 * t, -u_falloff) - gB) / (1.0 - gB);
    } else {
      slope = edge * edge;
    }

    // Inward refraction along normal (iOS 26 compressed rim mirror) + press boost
    float refr = u_refractPx * (1.0 + 0.6 * u_press);
    vec2 offset = -n * (slope * refr);

    // Local liquid press bulge under finger/pointer
    if (u_touchAmp > 0.001) {
      vec2 tp = p - u_touchPos;
      float tr = length(tp);
      float sigma = max(max(u_shape1.z, u_shape1.w), 1.0);
      float bump = u_touchAmp * exp(-(tr * tr) / (sigma * sigma * 0.30));
      if (tr > 1.0) {
        offset -= (tp / tr) * (bump * refr * 0.5);
      }
    }

    // RGB chromatic dispersion along normal
    vec2 pR = p + offset * (1.0 - u_dispersion * slope);
    vec2 pG = p + offset;
    vec2 pB = p + offset * (1.0 + u_dispersion * slope);

    vec3 col = vec3(
      texture(u_texture, toUv(pR)).r,
      texture(u_texture, toUv(pG)).g,
      texture(u_texture, toUv(pB)).b
    );

    // Non-linear vibrancy saturation curve (boosts muted hues, protects highlights)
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

    // Per-pixel adaptive tint (Regular) or fixed tint (Clear) + Clear dimming layer
    if (u_adaptiveTint > 0.5) {
      float lumT = dot(col, vec3(0.2126, 0.7152, 0.0722));
      float e = smoothstep(0.35, 0.75, lumT);
      col = mix(col, vec3(1.0 - e), 0.14 + 0.08 * e);
    } else {
      col = mix(col, u_tintColor.rgb, u_tintColor.a);
    }
    col *= (1.0 - u_dimAmount);

    // Colored glass medium absorption + subtle scatter
    if (u_glassTint.a > 0.002) {
      float lumTint = dot(col, vec3(0.2126, 0.7152, 0.0722));
      vec3 absorbed = col * mix(vec3(1.0), u_glassTint.rgb, 0.85);
      vec3 scattered = u_glassTint.rgb * (0.38 * (1.0 - lumTint));
      col = mix(col, clamp(absorbed + scattered, vec3(0.0), vec3(1.0)), u_glassTint.a);
    }

    // Dual symmetric specular rim lobes (30 deg / 210 deg) + inner glow on facing side
    float facing = dot(n, -u_lightDir);
    float lobeF = pow(max(facing, 0.0), 4.5);
    float lobeB = pow(max(-facing, 0.0), 4.5);

    float bandW = clamp(u_bevel * 0.3, 2.0, u_rimBandMax);
    float glowIn = clamp((-d - 1.0) / 2.0, 0.0, 1.0);
    float glow = glowIn * pow(clamp(1.0 - (-d - 3.0) / bandW, 0.0, 1.0), 1.5) * cov;
    float hair = clamp(1.0 - abs(d + 1.0) / 2.0, 0.0, 1.0) * cov;
    float spec = (hair * 0.70 * (lobeF + lobeB) + glow * 0.10 * lobeF)
        * u_specStrength * (1.0 - 0.35 * u_press);
    col += vec3(spec);

    col = clamp(col, vec3(0.0), vec3(1.0));
    frag_color = vec4(col * cov, cov);
  }
}
