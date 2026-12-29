## GLSL 430 compute shaders and SHA-256 cache key digest for Ticket G5-GPU.
## Pure Nim stdlib (ZERO GL/EGL dependencies).

import std/strutils

type
  PreviewStyle* = enum
    psReference = "reference"
    psStudioPbr = "studio-pbr"

const
  Sha256K: array[64, uint32] = [
    0x428a2f98'u32, 0x71374491'u32, 0xb5c0fbcf'u32, 0xe9b5dba5'u32,
    0x3956c25b'u32, 0x59f111f1'u32, 0x923f82a4'u32, 0xab1c5ed5'u32,
    0xd807aa98'u32, 0x12835b01'u32, 0x243185be'u32, 0x550c7dc3'u32,
    0x72be5d74'u32, 0x80deb1fe'u32, 0x9bdc06a7'u32, 0xc19bf174'u32,
    0xe49b69c1'u32, 0xefbe4786'u32, 0x0fc19dc6'u32, 0x240ca1cc'u32,
    0x2de92c6f'u32, 0x4a7484aa'u32, 0x5cb0a9dc'u32, 0x76f988da'u32,
    0x983e5152'u32, 0xa831c66d'u32, 0xb00327c8'u32, 0xbf597fc7'u32,
    0xc6e00bf3'u32, 0xd5a79147'u32, 0x06ca6351'u32, 0x14292967'u32,
    0x27b70a85'u32, 0x2e1b2138'u32, 0x4d2c6dfc'u32, 0x53380d13'u32,
    0x650a7354'u32, 0x766a0abb'u32, 0x81c2c92e'u32, 0x92722c85'u32,
    0xa2bfe8a1'u32, 0xa81a664b'u32, 0xc24b8b70'u32, 0xc76c51a3'u32,
    0xd192e819'u32, 0xd6990624'u32, 0xf40e3585'u32, 0x106aa070'u32,
    0x19a4c116'u32, 0x1e376c08'u32, 0x2748774c'u32, 0x34b0bcb5'u32,
    0x391c0cb3'u32, 0x4ed8aa4a'u32, 0x5b9cca4f'u32, 0x682e6ff3'u32,
    0x748f82ee'u32, 0x78a5636f'u32, 0x84c87814'u32, 0x8cc70208'u32,
    0x90befffa'u32, 0xa4506ceb'u32, 0xbef9a3f7'u32, 0xc67178f2'u32
  ]

func rotr32(x: uint32, n: uint32): uint32 {.inline.} =
  (x shr n) or (x shl (32'u32 - n))

func sha256Hex*(data: string): string =
  ## Pure-Nim SHA-256 hex digest for keying the GPU shader program cache.
  var h: array[8, uint32] = [
    0x6a09e667'u32, 0xbb67ae85'u32, 0x3c6ef372'u32, 0xa54ff53a'u32,
    0x510e527f'u32, 0x9b05688c'u32, 0x1f83d9ab'u32, 0x5be0cd19'u32
  ]
  let origLen = uint64(data.len)
  let totalBits = origLen * 8'u64
  var msg = newSeq[byte](data.len + 1)
  for i in 0 ..< data.len:
    msg[i] = byte(data[i])
  msg[data.len] = 0x80'u8
  while (msg.len mod 64) != 56:
    msg.add(0'u8)
  for i in countdown(7, 0):
    msg.add(byte((totalBits shr uint64(i * 8)) and 0xFF'u64))

  var w: array[64, uint32]
  var chunkStart = 0
  while chunkStart < msg.len:
    for i in 0 ..< 16:
      let j = chunkStart + i * 4
      w[i] = (uint32(msg[j]) shl 24) or (uint32(msg[j + 1]) shl 16) or
             (uint32(msg[j + 2]) shl 8) or uint32(msg[j + 3])
    for i in 16 ..< 64:
      let s0 = rotr32(w[i - 15], 7) xor rotr32(w[i - 15], 18) xor (w[i - 15] shr 3)
      let s1 = rotr32(w[i - 2], 17) xor rotr32(w[i - 2], 19) xor (w[i - 2] shr 10)
      w[i] = w[i - 16] + s0 + w[i - 7] + s1

    var a = h[0]; var b = h[1]; var c = h[2]; var d = h[3]
    var e = h[4]; var f = h[5]; var g = h[6]; var hv = h[7]

    for i in 0 ..< 64:
      let S1 = rotr32(e, 6) xor rotr32(e, 11) xor rotr32(e, 25)
      let ch = (e and f) xor ((not e) and g)
      let t1 = hv + S1 + ch + Sha256K[i] + w[i]
      let S0 = rotr32(a, 2) xor rotr32(a, 13) xor rotr32(a, 22)
      let maj = (a and b) xor (a and c) xor (b and c)
      let t2 = S0 + maj
      hv = g; g = f; f = e; e = d + t1
      d = c; c = b; b = a; a = t1 + t2

    h[0] += a; h[1] += b; h[2] += c; h[3] += d
    h[4] += e; h[5] += f; h[6] += g; h[7] += hv
    chunkStart += 64

  result = newStringOfCap(64)
  for v in h:
    result.add(toHex(v, 8).toLowerAscii())

const CommonHeaderGlsl = """#version 430 core
layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;

layout(std140, binding = 0) uniform PreviewCamera {
  vec4 camEyeNear;       // xyz = eye, w = nearM
  vec4 camFwdFar;        // xyz = forward, w = farM
  vec4 camRightHalfW;    // xyz = right, w = halfW
  vec4 camUpHalfH;       // xyz = correctedUp, w = halfH
  uvec4 dimsAndFlags;    // x = width, y = height, z = boxCount, w = indEnabled
  vec4 indCenterPulseR;  // xyz = centerW, w = pulseRadiusM
  vec4 indUAxisMaxR;     // xyz = uAxisW, w = maxRadiusM (0.055)
  vec4 indVAxisLocked;   // xyz = vAxisW, w = locked (1.0 or 0.0)
  vec4 indNAxisLabel;    // xyz = nUnitW, w = uintBitsToFloat(headLabel)
  vec4 indDiskColor;     // rgba
  vec4 indBezelColor;    // rgba
  vec4 indAxisLenSq;     // x = uLenSq, y = vLenSq
};

struct GpuBox {
  vec4 centerAndLabel;    // xyz = world center, w = uintBitsToFloat(label)
  vec4 halfExtentAndFlag; // xyz = 0.5 * extent, w = (isPureTranslation ? 1.0 : 0.0)
  vec4 albedoAndPad;      // xyz = linear albedo
  vec4 invCol0;           // xyz = inv(linear) col 0
  vec4 invCol1;           // xyz = inv(linear) col 1
  vec4 invCol2;           // xyz = inv(linear) col 2
};

layout(std430, binding = 1) readonly buffer SceneBoxes {
  GpuBox boxes[];
};
layout(std430, binding = 2) writeonly buffer OutRgba {
  vec4 outRgba[];
};
layout(std430, binding = 3) writeonly buffer OutDepth {
  float outDepth[];
};
layout(std430, binding = 4) writeonly buffer OutLabels {
  uint outLabels[];
};

const vec3 LIGHT_DIR = normalize(vec3(-3.0, 5.0, 4.0));
const vec4 BG_COLOR = vec4(0.025, 0.035, 0.055, 1.0);
const float TIE_EPS = 1e-6;

bool intersectBox(in GpuBox b, vec3 rayOrig, vec3 rayDir, float tNear, float tFar,
                  out float outT, out vec3 outNormal) {
  vec3 ro;
  vec3 rd;
  bool pureTrans = b.halfExtentAndFlag.w > 0.5;
  vec3 h = b.halfExtentAndFlag.xyz;
  if (pureTrans) {
    ro = rayOrig - b.centerAndLabel.xyz;
    rd = rayDir;
  } else {
    mat3 invM = mat3(b.invCol0.xyz, b.invCol1.xyz, b.invCol2.xyz);
    ro = invM * (rayOrig - b.centerAndLabel.xyz);
    rd = invM * rayDir;
  }

  float tEnter = -1e30;
  float tExit = 1e30;
  int enterAxis = 0;
  float enterSign = -1.0;
  int exitAxis = 0;
  float exitSign = 1.0;

  // X slab
  if (abs(rd.x) < 1e-20) {
    if (ro.x < -h.x || ro.x > h.x) return false;
  } else {
    float invD = 1.0 / rd.x;
    float t0 = (-h.x - ro.x) * invD;
    float t1 = ( h.x - ro.x) * invD;
    float s0 = -1.0;
    float s1 =  1.0;
    if (t0 > t1) { float tmp = t0; t0 = t1; t1 = tmp; s0 = 1.0; s1 = -1.0; }
    if (t0 > tEnter) { tEnter = t0; enterAxis = 0; enterSign = s0; }
    if (t1 < tExit)  { tExit  = t1; exitAxis  = 0; exitSign  = s1; }
    if (tEnter > tExit) return false;
  }

  // Y slab
  if (abs(rd.y) < 1e-20) {
    if (ro.y < -h.y || ro.y > h.y) return false;
  } else {
    float invD = 1.0 / rd.y;
    float t0 = (-h.y - ro.y) * invD;
    float t1 = ( h.y - ro.y) * invD;
    float s0 = -1.0;
    float s1 =  1.0;
    if (t0 > t1) { float tmp = t0; t0 = t1; t1 = tmp; s0 = 1.0; s1 = -1.0; }
    if (t0 > tEnter) { tEnter = t0; enterAxis = 1; enterSign = s0; }
    if (t1 < tExit)  { tExit  = t1; exitAxis  = 1; exitSign  = s1; }
    if (tEnter > tExit) return false;
  }

  // Z slab
  if (abs(rd.z) < 1e-20) {
    if (ro.z < -h.z || ro.z > h.z) return false;
  } else {
    float invD = 1.0 / rd.z;
    float t0 = (-h.z - ro.z) * invD;
    float t1 = ( h.z - ro.z) * invD;
    float s0 = -1.0;
    float s1 =  1.0;
    if (t0 > t1) { float tmp = t0; t0 = t1; t1 = tmp; s0 = 1.0; s1 = -1.0; }
    if (t0 > tEnter) { tEnter = t0; enterAxis = 2; enterSign = s0; }
    if (t1 < tExit)  { tExit  = t1; exitAxis  = 2; exitSign  = s1; }
    if (tEnter > tExit) return false;
  }

  float hitT;
  int hitAxis;
  float hitSign;
  if (tEnter >= tNear && tEnter <= tFar && tEnter > 0.0) {
    hitT = tEnter;
    hitAxis = enterAxis;
    hitSign = enterSign;
  } else if (tExit >= tNear && tExit <= tFar && tExit > 0.0) {
    hitT = tExit;
    hitAxis = exitAxis;
    hitSign = exitSign;
  } else {
    return false;
  }

  vec3 nLocal = vec3(0.0);
  if (hitAxis == 0) nLocal.x = hitSign;
  else if (hitAxis == 1) nLocal.y = hitSign;
  else nLocal.z = hitSign;

  if (pureTrans) {
    outNormal = nLocal;
  } else {
    mat3 invM = mat3(b.invCol0.xyz, b.invCol1.xyz, b.invCol2.xyz);
    outNormal = normalize(transpose(invM) * nLocal);
  }
  outT = hitT;
  return true;
}
"""

const ReferenceMainGlsl = """
void main() {
  uint px = gl_GlobalInvocationID.x;
  uint py = gl_GlobalInvocationID.y;
  uint W = dimsAndFlags.x;
  uint H = dimsAndFlags.y;
  if (px >= W || py >= H) return;

  float u = 2.0 * (float(px) + 0.5) / float(W) - 1.0;
  float v = 1.0 - 2.0 * (float(py) + 0.5) / float(H);
  vec3 rayOrig = camEyeNear.xyz;
  vec3 rayDir = normalize(
    camFwdFar.xyz +
    camRightHalfW.xyz * (u * camRightHalfW.w) +
    camUpHalfH.xyz * (v * camUpHalfH.w)
  );

  float cosA = dot(rayDir, camFwdFar.xyz);
  float nearM = camEyeNear.w;
  float farM = camFwdFar.w;
  float tNear = nearM / max(cosA, 1e-6);
  float tFar  = farM / max(cosA, 1e-6);

  uint boxCount = dimsAndFlags.z;
  float bestT = 1e30;
  uint bestLabel = 0u;
  vec3 bestNormal = vec3(0.0);
  vec3 bestAlbedo = vec3(0.0);

  for (uint i = 0u; i < boxCount; i++) {
    float hitT;
    vec3 hitN;
    if (intersectBox(boxes[i], rayOrig, rayDir, tNear, tFar, hitT, hitN)) {
      if (bestLabel == 0u || hitT < bestT - TIE_EPS) {
        bestT = hitT;
        bestLabel = floatBitsToUint(boxes[i].centerAndLabel.w);
        bestNormal = hitN;
        bestAlbedo = boxes[i].albedoAndPad.xyz;
      }
    }
  }

  vec4 color = BG_COLOR;
  float depth = 0.0;
  uint label = bestLabel;

  if (bestLabel != 0u) {
    float ndotl = max(0.0, dot(bestNormal, LIGHT_DIR));
    float factor = 0.22 + 0.78 * ndotl;
    color = vec4(factor * bestAlbedo, 1.0);
    depth = bestT * cosA;
  }

  // Optional SPEC §9.2 mounted head indicator pass.
  if (dimsAndFlags.w != 0u) {
    vec3 indCenter = indCenterPulseR.xyz;
    vec3 indN = indNAxisLabel.xyz;
    if (dot(rayOrig - indCenter, indN) > 1e-6) {
      float denom = dot(rayDir, indN);
      if (denom < -1e-6) {
        float tInd = dot(indCenter - rayOrig, indN) / denom;
        if (tInd > 0.0) {
          float indDepth = tInd * cosA;
          if (indDepth >= nearM && indDepth <= farM) {
            vec3 hitPos = rayOrig + rayDir * tInd;
            vec3 rel = hitPos - indCenter;
            float lx = dot(rel, indUAxisMaxR.xyz) / indAxisLenSq.x;
            float ly = dot(rel, indVAxisLocked.xyz) / indAxisLenSq.y;
            float maxR = indUAxisMaxR.w;
            if (lx * lx + ly * ly <= maxR * maxR) {
              uint headLbl = floatBitsToUint(indNAxisLabel.w);
              bool occluded = (bestLabel != 0u && bestLabel != headLbl &&
                               depth > 0.0 && depth < indDepth - 1e-4);
              if (!occluded) {
                float pulseR = indCenterPulseR.w;
                float nx = lx / pulseR;
                float ny = ly / pulseR;
                float diskVal = nx * nx + ny * ny - 1.0;
                color = (diskVal <= 0.0) ? indDiskColor : indBezelColor;
                depth = indDepth;
                label = headLbl;
              }
            }
          }
        }
      }
    }
  }

  uint idx = py * W + px;
  outRgba[idx] = color;
  outDepth[idx] = depth;
  outLabels[idx] = label;
}
"""

const StudioPbrMainGlsl = """
const float PI = 3.14159265359;

vec3 acesToneMap(vec3 x) {
  const float a = 2.51;
  const float b = 0.03;
  const float c = 2.43;
  const float d = 0.59;
  const float e = 0.14;
  return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

float distributionGGX(vec3 N, vec3 H, float roughness) {
  float a = roughness * roughness;
  float a2 = a * a;
  float ndh = max(dot(N, H), 0.0);
  float denom = ndh * ndh * (a2 - 1.0) + 1.0;
  return a2 / max(PI * denom * denom, 1e-6);
}

float geometrySchlickGGX(float ndv, float roughness) {
  float r = roughness + 1.0;
  float k = (r * r) / 8.0;
  return ndv / max(ndv * (1.0 - k) + k, 1e-6);
}

vec3 fresnelSchlick(float cosTheta, vec3 F0) {
  return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

bool inShadow(vec3 hitPos, vec3 hitN, uint boxCount) {
  vec3 sOrig = hitPos + hitN * 2e-3;
  float dummyT;
  vec3 dummyN;
  for (uint i = 0u; i < boxCount; i++) {
    if (intersectBox(boxes[i], sOrig, LIGHT_DIR, 1e-3, 50.0, dummyT, dummyN)) {
      return true;
    }
  }
  return false;
}

void main() {
  uint px = gl_GlobalInvocationID.x;
  uint py = gl_GlobalInvocationID.y;
  uint W = dimsAndFlags.x;
  uint H = dimsAndFlags.y;
  if (px >= W || py >= H) return;

  float u = 2.0 * (float(px) + 0.5) / float(W) - 1.0;
  float v = 1.0 - 2.0 * (float(py) + 0.5) / float(H);
  vec3 rayOrig = camEyeNear.xyz;
  vec3 rayDir = normalize(
    camFwdFar.xyz +
    camRightHalfW.xyz * (u * camRightHalfW.w) +
    camUpHalfH.xyz * (v * camUpHalfH.w)
  );

  float cosA = dot(rayDir, camFwdFar.xyz);
  float nearM = camEyeNear.w;
  float farM = camFwdFar.w;
  float tNear = nearM / max(cosA, 1e-6);
  float tFar  = farM / max(cosA, 1e-6);

  uint boxCount = dimsAndFlags.z;
  float bestT = 1e30;
  uint bestLabel = 0u;
  vec3 bestNormal = vec3(0.0);
  vec3 bestAlbedo = vec3(0.0);

  for (uint i = 0u; i < boxCount; i++) {
    float hitT;
    vec3 hitN;
    if (intersectBox(boxes[i], rayOrig, rayDir, tNear, tFar, hitT, hitN)) {
      if (bestLabel == 0u || hitT < bestT - TIE_EPS) {
        bestT = hitT;
        bestLabel = floatBitsToUint(boxes[i].centerAndLabel.w);
        bestNormal = hitN;
        bestAlbedo = boxes[i].albedoAndPad.xyz;
      }
    }
  }

  // Procedural studio sky backdrop.
  float skyT = clamp(0.5 * rayDir.y + 0.5, 0.0, 1.0);
  vec3 skyCol = mix(vec3(0.025, 0.035, 0.06), vec3(0.11, 0.16, 0.25), skyT);
  vec4 color = vec4(skyCol, 1.0);
  float depth = 0.0;
  uint label = bestLabel;

  if (bestLabel != 0u) {
    vec3 hitPos = rayOrig + rayDir * bestT;
    vec3 V = -rayDir;
    vec3 N = bestNormal;
    // Derive plausible roughness/metallicity from albedo chroma for studio preview.
    float maxC = max(bestAlbedo.r, max(bestAlbedo.g, bestAlbedo.b));
    float minC = min(bestAlbedo.r, min(bestAlbedo.g, bestAlbedo.b));
    float sat = maxC - minC;
    float metallic = (bestAlbedo.g > 0.45 && bestAlbedo.b > 0.45) ? 0.55 : 0.08;
    float roughness = clamp(sat > 0.3 ? 0.34 : 0.62, 0.045, 0.95);

    vec3 F0 = mix(vec3(0.04), bestAlbedo, metallic);
    vec3 H = normalize(V + LIGHT_DIR);
    float ndv = max(dot(N, V), 1e-4);
    float ndl = max(dot(N, LIGHT_DIR), 0.0);

    float D = distributionGGX(N, H, roughness);
    float G = geometrySchlickGGX(ndv, roughness) * geometrySchlickGGX(max(ndl, 1e-4), roughness);
    vec3 F = fresnelSchlick(max(dot(H, V), 0.0), F0);
    vec3 spec = (D * G * F) / max(4.0 * ndv * max(ndl, 1e-4), 1e-4);
    vec3 kD = (vec3(1.0) - F) * (1.0 - metallic);

    float shadow = inShadow(hitPos, N, boxCount) ? 0.18 : 1.0;
    vec3 keyRadiance = vec3(2.4, 2.32, 2.2) * shadow;
    vec3 direct = (kD * bestAlbedo / PI + spec) * keyRadiance * ndl;

    // Cool sky fill + subtle ground bounce.
    vec3 hemi = mix(vec3(0.08, 0.09, 0.11), vec3(0.22, 0.28, 0.38), 0.5 * N.y + 0.5);
    vec3 hdr = direct + hemi * bestAlbedo;
    color = vec4(acesToneMap(hdr), 1.0);
    depth = bestT * cosA;
  }

  // Mounted G4 indicator pass (emissive when locked).
  if (dimsAndFlags.w != 0u) {
    vec3 indCenter = indCenterPulseR.xyz;
    vec3 indN = indNAxisLabel.xyz;
    if (dot(rayOrig - indCenter, indN) > 1e-6) {
      float denom = dot(rayDir, indN);
      if (denom < -1e-6) {
        float tInd = dot(indCenter - rayOrig, indN) / denom;
        if (tInd > 0.0) {
          float indDepth = tInd * cosA;
          if (indDepth >= nearM && indDepth <= farM) {
            vec3 hitPos = rayOrig + rayDir * tInd;
            vec3 rel = hitPos - indCenter;
            float lx = dot(rel, indUAxisMaxR.xyz) / indAxisLenSq.x;
            float ly = dot(rel, indVAxisLocked.xyz) / indAxisLenSq.y;
            float maxR = indUAxisMaxR.w;
            if (lx * lx + ly * ly <= maxR * maxR) {
              uint headLbl = floatBitsToUint(indNAxisLabel.w);
              bool occluded = (bestLabel != 0u && bestLabel != headLbl &&
                               depth > 0.0 && depth < indDepth - 1e-4);
              if (!occluded) {
                float pulseR = indCenterPulseR.w;
                float nx = lx / pulseR;
                float ny = ly / pulseR;
                float diskVal = nx * nx + ny * ny - 1.0;
                if (diskVal <= 0.0) {
                  vec3 emissive = (indVAxisLocked.w > 0.5)
                    ? vec3(0.18, 2.4, 0.42)
                    : vec3(0.55, 0.22, 0.05);
                  color = vec4(acesToneMap(emissive), 1.0);
                } else {
                  color = indBezelColor;
                }
                depth = indDepth;
                label = headLbl;
              }
            }
          }
        }
      }
    }
  }

  uint idx = py * W + px;
  outRgba[idx] = color;
  outDepth[idx] = depth;
  outLabels[idx] = label;
}
"""

func emitSceneRaytraceGlsl*(style: PreviewStyle): string =
  case style
  of psReference: CommonHeaderGlsl & ReferenceMainGlsl
  of psStudioPbr: CommonHeaderGlsl & StudioPbrMainGlsl
