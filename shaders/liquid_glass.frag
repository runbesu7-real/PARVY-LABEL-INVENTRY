#version 320 es
// Pure GPU Liquid Glass shader matching rdev/liquid-glass-react & CodePen MYwrMNy:
// - Modes: 0 = Standard, 1 = Polar, 2 = Prominent, 3 = Shader (liquidGlass SDF + curl)
// - Global/local texture coordinate auto-resolution via u_widget_rect
// - rdev/liquid-glass-react R/G/B staggered displacement channels + edge mask
// - Optical edge mirroring (total internal reflection along curved bevel lip)
// - 2-ring Gaussian optical bokeh (0.0 blur = razor-clear liquid water refraction)
// - Configurable color saturation (u_saturation) & overLight adaptive tint

precision highp float;

#include <flutter/runtime_effect.glsl>

// Required first vec2 uniform (auto-populated by Flutter Impeller)
uniform vec2 u_size;
uniform float u_corner_radius;
uniform float u_displacement;
uniform float u_aberration;
uniform float u_is_light;
uniform vec2 u_touch_uv;
uniform float u_touch_strength;
uniform float u_elasticity;
uniform float u_blur_px;
uniform vec4 u_widget_rect; // (leftPx, topPx, widthPx, heightPx)
uniform float u_saturation; // 1.0 = 100%, 1.4 = 140%, etc.
uniform float u_mode;       // 0=standard, 1=polar, 2=prominent, 3=shader

// Required backdrop texture sampler (auto-populated by Flutter Impeller)
uniform sampler2D u_texture;

out vec4 frag_color;

float roundedRectSDF(vec2 p, vec2 halfSize, float r) {
  vec2 q = abs(p) - halfSize + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

vec2 roundedRectNormal(vec2 p, vec2 halfSize, float r) {
  vec2 q = abs(p) - halfSize + vec2(r);
  vec2 s = vec2(p.x >= 0.0 ? 1.0 : -1.0, p.y >= 0.0 ? 1.0 : -1.0);
  if (q.x > 0.0 || q.y > 0.0) {
    vec2 m = max(q, vec2(0.0));
    float len = length(m);
    return len > 0.0001 ? s * (m / len) : vec2(0.0);
  }
  return q.x > q.y ? vec2(s.x, 0.0) : vec2(0.0, s.y);
}

vec2 sampleTexUv(vec2 screenUv) {
  vec2 clamped = clamp(screenUv, vec2(0.002), vec2(0.998));
#ifdef IMPELLER_TARGET_OPENGLES
  clamped.y = 1.0 - clamped.y;
#endif
  return clamped;
}

vec3 adjustSaturation(vec3 color, float sat) {
  float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
  return mix(vec3(luma), color, sat);
}

// Computes primary pixel displacement vector in texture pixels according to refraction mode
vec2 computeModeDisplacementPx(
    vec2 centered,
    vec2 pillSize,
    vec2 localUv,
    vec2 normal,
    float meniscus,
    float depthIn,
    float domeProfile,
    float dispPx,
    vec2 turb,
    float touchWave) {
  // Mode 3: rdev/liquid-glass-react shaderUtils.ts `liquidGlass` + CodePen MYwrMNy curl
  if (u_mode > 2.5) {
    vec2 ixy = localUv - vec2(0.5);
    float distToEdge = roundedRectSDF(ixy, vec2(0.30, 0.20), 0.60);
    float rawDisp = smoothstep(0.80, 0.0, distToEdge - 0.15);
    float scaled = smoothstep(0.0, 1.0, rawDisp);
    vec2 rdevDeltaUv = (ixy * scaled + vec2(0.5)) - localUv;
    vec2 rdevShift = rdevDeltaUv * (dispPx * 2.35);
    vec2 rimBend = normal * (meniscus * dispPx * 0.72);
    vec2 liquidCurl = turb * (dispPx * (0.24 * meniscus + 0.22 * touchWave));
    return rdevShift + rimBend + liquidCurl;
  }

  // Mode 1: Polar radial glass bubble warp
  if (u_mode > 0.5 && u_mode < 1.5) {
    vec2 normCoord = centered / max(pillSize * 0.5, vec2(1.0));
    float r = length(normCoord);
    vec2 radDir = r > 0.0001 ? normalize(centered) : vec2(0.0);
    float polarCurve = smoothstep(0.25, 1.15, r);
    vec2 swirl = vec2(-radDir.y, radDir.x) * (sin(r * 6.28318) * dispPx * 0.24);
    return radDir * (polarCurve * dispPx * 1.35) + swirl - centered * (0.055 * domeProfile);
  }

  // Mode 2: Prominent thick bezel refraction
  if (u_mode >= 1.5 && u_mode <= 2.5) {
    vec2 heavyBend = normal * (pow(1.0 - depthIn, 1.35) * dispPx * 1.65);
    vec2 curl = turb * (dispPx * (0.26 * meniscus + 0.20 * touchWave));
    return heavyBend + curl - centered * (0.068 * domeProfile);
  }

  // Mode 0: Standard balanced liquid bevel + subtle dome magnification
  vec2 edgeBend = normal * (meniscus * dispPx * 1.15);
  vec2 liquidWarp = turb * (dispPx * (0.16 * meniscus * meniscus + 0.22 * touchWave));
  vec2 domeMagnify = -centered * (0.045 * domeProfile);
  return edgeBend + liquidWarp + domeMagnify;
}

void main() {
  vec2 safeSize = max(u_size, vec2(2.0));
  vec2 fragPx = FlutterFragCoord().xy;
  vec2 screenUv = fragPx / safeSize;

  // Distinguish tight local-bounds textures from global/padding-restored textures
  bool hasWidgetRect = u_widget_rect.z > 2.0 && u_widget_rect.w > 2.0;
  bool isLocalTexture = !hasWidgetRect ||
      (abs(safeSize.x - u_widget_rect.z) <= 10.0 &&
       abs(safeSize.y - u_widget_rect.w) <= 10.0);

  vec2 pillSize = isLocalTexture ? safeSize : max(u_widget_rect.zw, vec2(2.0));
  vec2 localPx = isLocalTexture ? fragPx : (fragPx - u_widget_rect.xy);

  vec2 halfSize = pillSize * 0.5;
  vec2 centered = localPx - halfSize;
  float minHalf = min(halfSize.x, halfSize.y);
  float radius = clamp(u_corner_radius, 2.0, minHalf);

  float sdf = roundedRectSDF(centered, halfSize, radius);
  vec2 normal = roundedRectNormal(centered, halfSize, radius);

  // Curved optical bezel zone & inner convex dome lens
  float bevelScale = (u_mode >= 1.5 && u_mode <= 2.5) ? 0.72 : 0.62;
  float bevelWidth = clamp(minHalf * bevelScale, 16.0, 68.0);
  float clampedIn = clamp(-sdf, 0.0, bevelWidth);
  float depthIn = clampedIn / bevelWidth;
  float meniscus = pow(1.0 - depthIn, 1.72);
  float radialRatio = length(centered / max(halfSize, vec2(1.0)));
  float domeProfile = clamp(1.0 - radialRatio * radialRatio * 0.50, 0.0, 1.0);

  // Local normalized UV & interactive touch/cursor wave
  vec2 localUv = clamp(localPx / pillSize, vec2(0.0), vec2(1.0));
  vec2 touchDelta = localUv - u_touch_uv;
  float touchDist = length(touchDelta * vec2(pillSize.x / max(pillSize.y, 1.0), 1.0));
  float touchWave = exp(-touchDist * 4.5) * u_touch_strength * (0.65 + u_elasticity * 1.5);
  vec2 touchPull = -touchDelta * pillSize * (touchWave * 0.10);

  // Organic liquid turbulence curl (CodePen MYwrMNy feTurbulence feel)
  float waveScale = max(bevelWidth * 0.65, 18.0);
  vec2 tp = centered / waveScale + touchDelta * 3.2;
  vec2 turb = vec2(
    sin(tp.y * 1.9 + sin(tp.x * 1.3)) * 0.60 + sin(tp.x * 2.8 - tp.y * 2.0) * 0.40,
    cos(tp.x * 1.7 + cos(tp.y * 1.4)) * 0.60 + cos(tp.y * 2.6 + tp.x * 1.8) * 0.40
  );

  // Full displacement in both Dark (0.0) and Light (1.0); damped in OverLight dark-tint mode (2.0)
  float activeDisp = (u_is_light > 1.5) ? (u_displacement * 0.65) : u_displacement;
  float dispPx = activeDisp * 0.34;
  float hasDisp = clamp(u_displacement, 0.0, 1.0);

  vec2 modeShift = computeModeDisplacementPx(
      centered, pillSize, localUv, normal, meniscus, depthIn, domeProfile, dispPx, turb, touchWave);
  vec2 totalShift = (modeShift * hasDisp) + touchPull;
  vec2 displacedUv = screenUv - (totalShift / safeSize);

  // Edge mirror fold (total internal reflection along curved bezel lip)
  float foldDepth = bevelWidth * 0.25;
  float mirrorBand = clamp(1.0 - clampedIn / max(foldDepth * 2.0, 1.0), 0.0, 1.0);
  float mirrorMask = pow(mirrorBand, 1.25) * hasDisp;
  float foldShift = clamp(2.0 * (foldDepth - clampedIn), -foldDepth * 1.8, foldDepth * 2.0);
  vec2 mirrorShiftPx = -normal * foldShift + turb * (dispPx * 0.16);
  vec2 mirrorUv = screenUv + (mirrorShiftPx / safeSize);

  // Staggered R/G/B channels following rdev/liquid-glass-react (1.0, 1 - 0.05*ab, 1 - 0.10*ab)
  vec2 gUv = screenUv - (totalShift * (1.0 - clamp(u_aberration * 0.015, 0.0, 0.45)) / safeSize);
  vec2 bUv = screenUv - (totalShift * (1.0 - clamp(u_aberration * 0.032, 0.0, 0.70)) / safeSize);

  vec4 centerTex = texture(u_texture, sampleTexUv(displacedUv));
  vec3 centerRgb = centerTex.rgb;

  // 2-ring Gaussian optical frost when u_blur_px > 0.05; zero-blur crisp sample at 0
  if (u_blur_px > 0.05) {
    vec2 r1 = vec2(u_blur_px * 0.48) / safeSize;
    vec2 r2 = vec2(u_blur_px) / safeSize;
    vec3 acc = centerRgb * 0.14;
    acc += texture(u_texture, sampleTexUv(displacedUv + vec2( 1.00,  0.00) * r1)).rgb * 0.09;
    acc += texture(u_texture, sampleTexUv(displacedUv + vec2(-1.00,  0.00) * r1)).rgb * 0.09;
    acc += texture(u_texture, sampleTexUv(displacedUv + vec2( 0.50,  0.866) * r1)).rgb * 0.09;
    acc += texture(u_texture, sampleTexUv(displacedUv + vec2(-0.50,  0.866) * r1)).rgb * 0.09;
    acc += texture(u_texture, sampleTexUv(displacedUv + vec2( 0.50, -0.866) * r1)).rgb * 0.09;
    acc += texture(u_texture, sampleTexUv(displacedUv + vec2(-0.50, -0.866) * r1)).rgb * 0.09;
    acc += texture(u_texture, sampleTexUv(displacedUv + vec2( 0.866,  0.50) * r2)).rgb * 0.0533;
    acc += texture(u_texture, sampleTexUv(displacedUv + vec2(-0.866,  0.50) * r2)).rgb * 0.0533;
    acc += texture(u_texture, sampleTexUv(displacedUv + vec2( 0.866, -0.50) * r2)).rgb * 0.0533;
    acc += texture(u_texture, sampleTexUv(displacedUv + vec2(-0.866, -0.50) * r2)).rgb * 0.0533;
    acc += texture(u_texture, sampleTexUv(displacedUv + vec2( 0.00,   1.00) * r2)).rgb * 0.0534;
    acc += texture(u_texture, sampleTexUv(displacedUv + vec2( 0.00,  -1.00) * r2)).rgb * 0.0534;
    centerRgb = acc;
  }

  // Combine edge RGB dispersion only along the curved rim (`EDGE_MASK` pattern)
  float edgeMask = clamp(meniscus * (0.45 + u_aberration * 0.04) + touchWave * 0.45, 0.0, 1.0);
  float gChan = texture(u_texture, sampleTexUv(gUv)).g;
  float bChan = texture(u_texture, sampleTexUv(bUv)).b;
  vec3 edgeRgb = vec3(centerRgb.r, mix(centerRgb.g, gChan, edgeMask), mix(centerRgb.b, bChan, edgeMask));
  vec3 refracted = mix(centerRgb, edgeRgb, step(0.01, u_aberration));

  // Blend mirrored bevel fold
  vec3 mirroredRgb = vec3(
    texture(u_texture, sampleTexUv(mirrorUv)).r,
    texture(u_texture, sampleTexUv(mirrorUv)).g,
    texture(u_texture, sampleTexUv(mirrorUv)).b
  );
  float mirrorWeight = (u_mode >= 1.5 && u_mode <= 2.5) ? 0.50 : 0.36;
  refracted = mix(refracted, mirroredRgb * 1.08, mirrorMask * mirrorWeight);

  // Backdrop color saturation (1.0 = 100%, 1.4 = 140%)
  refracted = adjustSaturation(refracted, clamp(u_saturation, 0.0, 3.0));

  // Edge light coupling + overLight contrast adaptation
  float fresnel = pow(1.0 - depthIn, 4.0);
  vec2 lightDir = normalize(vec2(-0.55, -0.84));
  float specTop = clamp(dot(-normal, lightDir) * 0.5 + 0.5, 0.0, 1.0);
  float specBottom = clamp(dot(normal, lightDir) * 0.5 + 0.5, 0.0, 1.0);
  float caustic = pow(specTop, 2.2) * 0.85 + pow(specBottom, 2.8) * 0.44 + touchWave * 0.35;

  // Light (1.0): airy white/pastel frost + strong top-edge specular thickness;
  // Dark (0.0): smoked obsidian satin; OverLight override (2.0): dark tint veil.
  vec3 rimColorCoupling = max(refracted - vec3(0.06), vec3(0.0)) * 1.35;
  float specThickness = pow(specTop, 1.8) * pow(1.0 - depthIn, 2.2);
  vec3 glassColor;
  float highlightAmount;
  if (u_is_light > 1.5) {
    glassColor = mix(refracted, vec3(0.14, 0.16, 0.22), 0.18 + 0.08 * (1.0 - fresnel));
    highlightAmount = 0.24 * fresnel * caustic;
  } else if (u_is_light > 0.5) {
    glassColor = mix(refracted, vec3(0.97, 0.985, 1.0), 0.30 + 0.18 * fresnel);
    highlightAmount = 0.46 * fresnel * caustic + 0.16 * specThickness;
  } else {
    // Dark mode: low-opacity deep navy-slate/teal tint + low-glare colored rim catch
    glassColor = mix(refracted, vec3(0.045, 0.062, 0.105), 0.22 + 0.12 * (1.0 - fresnel));
    highlightAmount = 0.22 * fresnel * caustic;
  }

  float rimCoupleStrength = (u_is_light > 0.5 && u_is_light <= 1.5) ? 0.30 : 0.44;
  vec3 finalColor = clamp(
    glassColor + rimColorCoupling * (fresnel * rimCoupleStrength) + vec3(1.0) * highlightAmount,
    0.0,
    1.0
  );

  frag_color = vec4(finalColor * centerTex.a, centerTex.a);
}
