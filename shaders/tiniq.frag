#version 460 core
// Kichikroq aniqlikda chizilib, ekranga cho'zilgan sahnani tiklaydi:
// avval qirra bo'ylab tekislaydi (zinapoya yo'qoladi), keyin mahalliy
// kontrast chegarasidan chiqmasdan tiniqlashtiradi (oq hoshiya chiqmaydi).
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;    // dvigatel o'zi beradi
uniform float uStep;   // bitta asl piksel ekranda necha piksel
uniform float uAmount; // tiniqlash kuchi
uniform sampler2D uImage;

out vec4 fragColor;

float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  vec2 px = uStep / uSize;
  vec4 mid = texture(uImage, uv);
  vec3 n = texture(uImage, uv + vec2(0.0, -px.y)).rgb;
  vec3 s = texture(uImage, uv + vec2(0.0, px.y)).rgb;
  vec3 w = texture(uImage, uv + vec2(-px.x, 0.0)).rgb;
  vec3 e = texture(uImage, uv + vec2(px.x, 0.0)).rgb;

  // Qirra yorug'lik o'zgarishiga tik yo'naladi.
  vec2 g = vec2(luma(e) - luma(w), luma(s) - luma(n));
  float power = length(g);
  vec2 along = power > 1e-4 ? vec2(-g.y, g.x) / power : vec2(0.0);
  vec3 a = texture(uImage, uv + along * px * 0.6).rgb;
  vec3 b = texture(uImage, uv - along * px * 0.6).rgb;
  float edge = smoothstep(0.06, 0.35, power);
  vec3 c = mix(mid.rgb, (a + b + mid.rgb) / 3.0, edge * 0.7);

  vec3 lo = min(mid.rgb, min(min(n, s), min(w, e)));
  vec3 hi = max(mid.rgb, max(max(n, s), max(w, e)));
  vec3 mean = (n + s + w + e) * 0.25;
  fragColor = vec4(clamp(c + (c - mean) * uAmount, lo, hi), mid.a);
}
