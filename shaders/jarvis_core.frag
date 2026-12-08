#version 460 core
#include <flutter/runtime_effect.glsl>

// J.A.R.V.I.S. core — ported from the desktop Three.js scene in
// JARVIS/frontend/app.html (_initJarvisCore).
//
// The desktop builds six displaced 3D meshes — nucleus, plasma, corona, shell,
// rays, particles — each with its own GLSL material. A Flutter FragmentProgram
// is screen-space only, so the sphere is reconstructed analytically: for every
// pixel inside the disc, z is recovered from the radius and the same 3D noise
// is sampled on that surface. The turbulence, the colour ramp and the state
// parameters are the desktop's, unchanged.

precision highp float;

layout(location = 0) uniform vec2 uSize;
layout(location = 1) uniform float uTime;
layout(location = 2) uniform float uPulse;
layout(location = 3) uniform float uNucleusIntensity;
layout(location = 4) uniform float uNucleusScale;
layout(location = 5) uniform float uPlasmaTurbulence;
layout(location = 6) uniform float uPlasmaBrightness;
layout(location = 7) uniform float uCoronaIntensity;
layout(location = 8) uniform float uShellActivity;
layout(location = 9) uniform float uParticleActivity;

out vec4 fragColor;

// ── Desktop palette, verbatim ────────────────────────────────
const vec3 cVoid  = vec3(0.12, 0.03, 0.00);
const vec3 cCool  = vec3(0.55, 0.12, 0.02);
const vec3 cMid   = vec3(0.90, 0.38, 0.04);
const vec3 cHot   = vec3(1.00, 0.62, 0.10);
const vec3 cPeak  = vec3(1.00, 0.85, 0.45);
const vec3 whiteHot     = vec3(1.00, 0.97, 0.92);
const vec3 coronaColor  = vec3(1.00, 0.48, 0.05);
const vec3 shellRim     = vec3(1.00, 0.60, 0.14);

float hash(vec3 p) {
  return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float noise3D(vec3 p) {
  vec3 i = floor(p);
  vec3 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(
    mix(mix(hash(i),                    hash(i + vec3(1, 0, 0)), f.x),
        mix(hash(i + vec3(0, 1, 0)),    hash(i + vec3(1, 1, 0)), f.x), f.y),
    mix(mix(hash(i + vec3(0, 0, 1)),    hash(i + vec3(1, 0, 1)), f.x),
        mix(hash(i + vec3(0, 1, 1)),    hash(i + vec3(1, 1, 1)), f.x), f.y),
    f.z);
}

// Desktop getTurbulence. The fourth octave is dropped: at phone pixel density
// it is below the visible threshold and costs a full extra set of hashes per
// pixel, so the remaining weights are renormalised to keep the same amplitude.
float getTurbulence(vec3 p, float t) {
  float n1 = noise3D(p * 0.22 + vec3( t * 0.30, -t * 0.25,  t * 0.18)) * 2.0 - 1.0;
  float n2 = noise3D(p * 0.55 + vec3(-t * 0.70,  t * 0.60, -t * 0.50)) * 2.0 - 1.0;
  float n3 = noise3D(p * 1.30 + vec3( t * 1.40, -t * 1.10,  t * 1.60)) * 2.0 - 1.0;
  return (n1 * 0.50 + n2 * 0.28 + n3 * 0.15) / 0.93;
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = (frag - 0.5 * uSize) / (0.5 * min(uSize.x, uSize.y));

  float r = length(uv);
  float t = uTime;
  vec3 col = vec3(0.0);
  float alpha = 0.0;

  // ── Plasma body ────────────────────────────────────────────
  // Sphere of radius 0.62; z recovered analytically so the noise is sampled on
  // a real surface rather than a flat disc, which is what gives the churn its
  // sense of volume.
  float bodyR = 0.62;
  if (r < bodyR) {
    float z = sqrt(max(0.0, bodyR * bodyR - r * r));

    // The desktop displaces real geometry by the turbulence, so the structure
    // reads as depth. Flat 2D sampling instead washes out to a uniform disc,
    // so the surface point is pushed along its own normal by the coarse noise
    // before the detail octaves are sampled — the same trick, done in the
    // sample position rather than in vertices.
    vec3 n = vec3(uv, z) / bodyR;
    vec3 sp = vec3(uv, z) * 5.5;
    float coarse = getTurbulence(sp * 0.45, t * 0.8);
    sp += n * coarse * 2.4 * uPlasmaTurbulence;

    float turb = getTurbulence(sp, t) * uPlasmaTurbulence;
    // Widen the ramp: the raw noise clusters near the middle of the palette,
    // which is what flattened it into a solid orange ball.
    float tNorm = clamp(turb * 0.95 + 0.46 + coarse * 0.18, 0.0, 1.0);
    vec3 pc = mix(cVoid, cCool, smoothstep(0.00, 0.25, tNorm));
    pc = mix(pc, cMid,  smoothstep(0.25, 0.55, tNorm));
    pc = mix(pc, cHot,  smoothstep(0.55, 0.78, tNorm));
    pc = mix(pc, cPeak, smoothstep(0.78, 0.95, tNorm));

    // Bright filaments where the turbulence peaks.
    float filament = pow(max(0.0, tNorm - 0.6) * 2.5, 2.0);
    pc += vec3(0.30, 0.18, 0.04) * filament;
    // Thin incandescent threads at the very top of the ramp. These are the
    // visible structure; without them the churn reads as a flat wash.
    float thread = smoothstep(0.80, 0.94, tNorm);
    pc += mix(cPeak, whiteHot, 0.45) * thread * 0.85;

    // Limb darkening: the edge of the sphere turns away from the viewer.
    float ndv = z / bodyR;
    float rim = 1.0 - ndv;
    pc += cMid * pow(rim, 3.5) * 0.25;

    float edge = smoothstep(bodyR, bodyR - 0.10, r);
    // Alpha tracks the ramp far more steeply than the desktop's, so the dark
    // troughs actually read as gaps between filaments instead of dimming an
    // otherwise solid disc.
    float pa = clamp((0.04 + pow(tNorm, 1.8) * 0.78 + rim * 0.10) * uPlasmaBrightness, 0.0, 0.92);

    col += pc * (0.75 * uPlasmaBrightness) * edge;
    alpha = max(alpha, pa * edge);
  }

  // ── Nucleus ────────────────────────────────────────────────
  // Compact white-hot centre. Breathes with uPulse and swells slightly while
  // speaking via uNucleusScale.
  float nR = 0.19 * uNucleusScale;
  float nucleus = 1.0 - smoothstep(0.0, nR, r);
  nucleus = pow(nucleus, 1.7);
  float nGlow = exp(-r * 7.0 / max(uNucleusScale, 0.35));
  vec3 ncol = mix(cPeak, whiteHot, nucleus);
  col += ncol * (nucleus * 1.5 + nGlow * 0.55) * uNucleusIntensity * uPulse;
  alpha = max(alpha, clamp(nucleus * 1.3 + nGlow * 0.5, 0.0, 1.0));

  // ── Corona ─────────────────────────────────────────────────
  // Soft breathing halo outside the body.
  float breathe = 0.92 + 0.08 * sin(t * 1.3);
  float cR = 0.98 * breathe;
  float corona = exp(-pow(max(0.0, r - bodyR * 0.75) / (cR * 0.42), 1.8));
  corona *= uCoronaIntensity;
  col += coronaColor * corona * 0.45;
  alpha = max(alpha, corona * 0.40);

  // No shell ring and no orbiting motes. Both drew hard circular outlines
  // around the body, and a crisp geometric edge fights the thing that makes
  // the core read as alive — the smoke. uShellActivity now feeds the outward
  // drift of that smoke instead, so the parameter still does work.
  //
  // ── Outer wisps ────────────────────────────────────────────
  // Plasma escaping the body: the same turbulence sampled past the limb and
  // falling off smoothly, so the core dissolves into the dark instead of
  // ending at a line.
  float wispBand = smoothstep(bodyR * 1.52, bodyR * 0.88, r) *
                   smoothstep(bodyR * 0.80, bodyR * 1.0, r);
  if (wispBand > 0.001) {
    vec3 wp = vec3(uv, 0.0) * 4.2;
    float w = getTurbulence(wp + vec3(0.0, 0.0, t * 0.35), t * 0.7);
    float wn = clamp(w * 0.9 + 0.42, 0.0, 1.0);
    float plume = pow(wn, 2.6) * wispBand * uShellActivity;
    col += mix(coronaColor, cHot, 0.35) * plume * 0.85;
    alpha = max(alpha, plume * 0.5);
  }

  // Everything above is additive light on a near-black HUD, so premultiply and
  // let the widget composite it with BlendMode.plus.
  col = clamp(col, 0.0, 1.6);
  alpha = clamp(alpha, 0.0, 1.0);
  fragColor = vec4(col * alpha, alpha);
}
