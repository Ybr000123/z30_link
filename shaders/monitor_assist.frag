#version 460 core
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform vec2 uTexSize;
uniform float uCoverMode;
uniform float uZebraEnabled;
uniform float uZebraThreshold;
uniform float uPeakingEnabled;
uniform float uPeakingThresh;
uniform vec3 uPeakingColor;
uniform float uTime;

uniform sampler2D uTexture;

out vec4 fragColor;

float luma(vec3 c) {
  return dot(c, vec3(0.299, 0.587, 0.114));
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 safeSize = max(uSize, vec2(1.0));
  vec2 safeTex = max(uTexSize, vec2(1.0));
  vec2 uv = frag / safeSize;

  float viewAspect = safeSize.x / safeSize.y;
  float texAspect = safeTex.x / safeTex.y;

  vec2 texUv = uv;
  bool inBounds = true;
  if (uCoverMode > 0.5) {
    // Aspect Fill (cover): crop to eliminate black bars completely
    if (viewAspect > texAspect) {
      float scale = texAspect / viewAspect;
      texUv.y = (uv.y - 0.5) * scale + 0.5;
    } else {
      float scale = viewAspect / texAspect;
      texUv.x = (uv.x - 0.5) * scale + 0.5;
    }
  } else {
    // Aspect Fit (contain)
    if (viewAspect > texAspect) {
      float scale = viewAspect / texAspect;
      texUv.x = (uv.x - 0.5) * scale + 0.5;
    } else {
      float scale = texAspect / viewAspect;
      texUv.y = (uv.y - 0.5) * scale + 0.5;
    }
    inBounds = texUv.x >= 0.0 && texUv.x <= 1.0 && texUv.y >= 0.0 && texUv.y <= 1.0;
  }

  texUv = clamp(texUv, vec2(0.0), vec2(1.0));
  vec3 color = texture(uTexture, texUv).rgb;
  vec2 px = 1.0 / safeTex;

  // Lightweight 4-neighbor contrast-adaptive sharpening (CAS-lite) for crisp
  // LiveView monitoring with near-zero GPU cost and halo suppression.
  if (inBounds) {
    vec3 cN = texture(uTexture, clamp(texUv + vec2(0.0, -px.y), 0.0, 1.0)).rgb;
    vec3 cS = texture(uTexture, clamp(texUv + vec2(0.0, px.y), 0.0, 1.0)).rgb;
    vec3 cW = texture(uTexture, clamp(texUv + vec2(-px.x, 0.0), 0.0, 1.0)).rgb;
    vec3 cE = texture(uTexture, clamp(texUv + vec2(px.x, 0.0), 0.0, 1.0)).rgb;
    vec3 minC = min(color, min(min(cN, cS), min(cW, cE)));
    vec3 maxC = max(color, max(max(cN, cS), max(cW, cE)));
    vec3 avgN = (cN + cS + cW + cE) * 0.25;
    vec3 sharpened = color + (color - avgN) * 0.38;
    color = clamp(sharpened, minC, maxC);
  }

  // Focus Peaking (3x3 Sobel edge detection)
  if (inBounds && uPeakingEnabled > 0.5) {
    float tl = luma(texture(uTexture, clamp(texUv + vec2(-px.x, -px.y), 0.0, 1.0)).rgb);
    float tc = luma(texture(uTexture, clamp(texUv + vec2(0.0, -px.y), 0.0, 1.0)).rgb);
    float tr = luma(texture(uTexture, clamp(texUv + vec2(px.x, -px.y), 0.0, 1.0)).rgb);
    float ml = luma(texture(uTexture, clamp(texUv + vec2(-px.x, 0.0), 0.0, 1.0)).rgb);
    float mr = luma(texture(uTexture, clamp(texUv + vec2(px.x, 0.0), 0.0, 1.0)).rgb);
    float bl = luma(texture(uTexture, clamp(texUv + vec2(-px.x, px.y), 0.0, 1.0)).rgb);
    float bc = luma(texture(uTexture, clamp(texUv + vec2(0.0, px.y), 0.0, 1.0)).rgb);
    float br = luma(texture(uTexture, clamp(texUv + vec2(px.x, px.y), 0.0, 1.0)).rgb);

    float gx = -tl - 2.0 * ml - bl + tr + 2.0 * mr + br;
    float gy = -tl - 2.0 * tc - tr + bl + 2.0 * bc + br;
    float edge = length(vec2(gx, gy));

    if (edge > uPeakingThresh) {
      float strength = clamp((edge - uPeakingThresh) * 3.0 + 0.55, 0.55, 1.0);
      color = mix(color, uPeakingColor, strength);
    }
  }

  // Zebra stripes (animated 45-degree overexposure warning)
  if (inBounds && uZebraEnabled > 0.5) {
    float lum = luma(texture(uTexture, texUv).rgb);
    if (lum >= uZebraThreshold) {
      float stripe = fract((frag.x + frag.y - uTime * 28.0) / 14.0);
      if (stripe < 0.5) {
        color = mix(color, vec3(0.08), 0.72);
      } else {
        color = mix(color, vec3(1.0), 0.35);
      }
    }
  }

  fragColor = inBounds ? vec4(color, 1.0) : vec4(0.0, 0.0, 0.0, 1.0);
}
