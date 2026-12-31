#version 460 core
#include <flutter/runtime_effect.glsl>

// Moves the face in a still photo. Every point is a fraction of the picture.
uniform vec2 uSize;
uniform vec2 uMouthLeft;
uniform vec2 uMouthRight;
uniform vec2 uMouthMiddle;
uniform vec2 uChin;
uniform vec2 uEyes[8];
uniform float uOpen;
uniform float uWide;
uniform float uBlink;
uniform float uTilt;
uniform float uNod;
uniform float uBreath;
uniform sampler2D uPhoto;

out vec4 fragColor;

// Pulls the skin above the eye down over it, lashes included.
vec2 blink(vec2 p, vec2 left, vec2 right, vec2 top, vec2 bottom) {
  vec2 along = right - left;
  float width = length(along) * 0.5;
  along /= width * 2.0;
  vec2 down = vec2(-along.y, along.x);
  vec2 middle = (left + right) * 0.5;
  float u = dot(p - middle, along) / width;
  float bow = 1.0 - u * u;
  if (bow <= 0.0) return p;
  float v = dot(p - middle, down);
  float lid = dot(top - middle, down) * bow;
  float under = dot(bottom - middle, down) * bow;
  float edge = mix(lid, under, uBlink);
  float crease = lid - width * 0.75 * sqrt(bow);
  if (v <= crease || v >= edge) return p;
  // The lashes slide down as they are, only the lid above them stretches.
  float lash = min(width * 0.2, (lid - crease) * 0.45);
  float source = v > edge - lash
      ? lid - (edge - v)
      : mix(crease, lid - lash, (v - crease) / max(edge - lash - crease, 1e-5));
  return p + down * (source - v);
}

void main() {
  vec2 p = FlutterFragCoord().xy / uSize;

  // The head turns and nods on the neck, the shoulders stay.
  float head = 1.0 - smoothstep(uChin.y - 0.04, uChin.y + 0.24, p.y);
  vec2 neck = uChin + vec2(0.0, 0.12);
  float angle = uTilt * head;
  vec2 r = p - neck;
  p = neck + vec2(r.x * cos(angle) + r.y * sin(angle), r.y * cos(angle) - r.x * sin(angle));
  p.y -= uNod * head;
  p.y += uBreath * (1.0 - head) * smoothstep(uChin.y, 1.0, p.y);
  p = 0.5 + (p - 0.5) * 0.96;

  p = blink(p, uEyes[0], uEyes[1], uEyes[2], uEyes[3]);
  p = blink(p, uEyes[4], uEyes[5], uEyes[6], uEyes[7]);

  vec2 along = uMouthRight - uMouthLeft;
  float width = length(along) * 0.5;
  along /= width * 2.0;
  vec2 down = vec2(-along.y, along.x);
  vec2 middle = (uMouthLeft + uMouthRight) * 0.5;
  float u = dot(p - middle, along) / width;
  float reach = exp(-0.5 * pow(max(abs(u) - 0.55, 0.0) / 0.55, 2.0));
  float line = dot(uMouthMiddle - middle, down) * max(1.0 - u * u, 0.0);
  float v = dot(p - middle, down) - line;
  float chin = dot(uChin - middle, down);

  float drop = uOpen * width * 0.40;
  float bow = sqrt(max(1.0 - u * u * 1.12, 0.0));
  float lower = drop * bow;
  float upper = -drop * 0.16 * bow;
  float jaw = drop * 0.85 * reach;

  // Lips narrow for "oo" and spread for "ee".
  float near = exp(-0.5 * pow(v / (width * 0.7), 2.0)) * reach;
  float pull = (uWide * 0.07 - 0.05 * uOpen) * near;

  float shift = 0.0;
  if (v >= lower) {
    float t = v - lower;
    shift = mix(lower, jaw, smoothstep(0.0, width * 0.55, t)) * (1.0 - smoothstep(chin * 0.9, chin * 2.1, v));
  } else if (v <= upper) {
    shift = upper * (1.0 - smoothstep(0.0, width * 0.6, upper - v));
  }
  vec2 q = p - down * shift - along * u * width * pull;
  vec4 skin = texture(uPhoto, clamp(q, 0.0, 1.0));

  // What an open mouth shows: teeth, tongue, and dark behind them.
  float soft = 1.4 / uSize.x;
  float inside = smoothstep(upper - soft, upper + soft, v) * (1.0 - smoothstep(lower - soft, lower + soft, v));
  inside *= smoothstep(0.0, soft * 2.0, lower - upper);
  float round = 1.0 - smoothstep(0.25, 0.9, abs(u));
  vec3 mouth = mix(vec3(0.10, 0.03, 0.03), vec3(0.17, 0.05, 0.05), round);
  float tongue = smoothstep(width * 0.20, width * 0.42, v) * round;
  mouth = mix(mouth, vec3(0.52, 0.22, 0.21), tongue * 0.75);
  // The front teeth are the widest, the gaps between them soft and faint.
  float place = abs(u) < 0.17 ? abs(u) / 0.17 : (abs(u) - 0.17) / 0.135;
  float gap = 1.0 - smoothstep(0.0, 0.16, min(fract(place), 1.0 - fract(place)));
  float bite = width * (0.155 - 0.022 * gap) * (1.0 - 0.45 * u * u);
  float teeth = (1.0 - smoothstep(bite - soft * 1.5, bite + soft * 1.5, v)) * (0.25 + 0.75 * round);
  mouth = mix(mouth, vec3(0.79, 0.74, 0.68) * (0.70 + 0.25 * smoothstep(upper, bite, v)) * (1.0 - 0.20 * gap), teeth);
  mouth *= 0.55 + 0.45 * smoothstep(0.0, width * 0.10, v - upper);

  fragColor = vec4(mix(skin.rgb, mouth, inside), 1.0);
}
