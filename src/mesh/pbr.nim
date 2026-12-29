## PBR Direct-Light Material Profile & Mesh Scene Renderer (SPEC §13).
##
## Owns: src/mesh/pbr.nim
## Kept completely separate from G2's deterministic Lambert reference (`src/reference/`).
## Features:
## - Linear albedo & emission, named metallic & roughness controls, pinned outward
##   normal convention, declared HDR exposure, and explicit ACES filmic display transform.
## - GGX microfacet specular (D), height-correlated Smith-GGX visibility (Vis),
##   Schlick Fresnel (F), energy-conserving diffuse kD = (1 - F) * (1 - metallic).
## - Explicit zero-roughness policy (`MinRoughness = 0.045`) and grazing-angle stability.
## - Preserves untonemapped linear HDR values (`hdrRgba`) alongside tone-mapped display
##   `Image` for diagnosis.

import std/math
import ../../contracts/v1
import ../math/api as mathApi
import ./geometry
import ./bvh

const
  MinRoughness* = 0.045'f32
  MaxPbrPixels* = 16_777_216'i64
  GrazingNdotVEps = 1e-5'f64

type
  PbrMaterial* = object
    albedo*: Vec3       ## linear diffuse/baseColor in [0, 1]
    emission*: Vec3     ## linear HDR emission >= 0
    metallic*: float32  ## in [0, 1]
    roughness*: float32 ## in [0, 1]; clamped internally to >= MinRoughness
    exposure*: float32  ## linear HDR exposure scale > 0

  DirectionalLight* = object
    direction*: Vec3    ## direction TOWARD light (normalized internally)
    radiance*: Vec3     ## linear HDR color * intensity

  PbrSample* = object
    diffuseLinear*: Vec3
    specularLinear*: Vec3
    hdrLinear*: Vec3     ## untonemapped linear HDR radiance
    exposedLinear*: Vec3 ## hdrLinear * exposure
    displayLinear*: Vec3 ## ACES filmic tone-mapped linear [0, 1]

  PbrMeshInstance* = object
    id*: Id
    mesh*: TriangleMesh
    bvh*: MeshBvh
    toWorld*: Affine[Local, World]
    material*: PbrMaterial

  PbrRenderResult* = object
    width*, height*: int32
    hdrRgba*: seq[Vec4]  ## untonemapped linear HDR RGBA for diagnosis
    displayImage*: Image ## tone-mapped linear [0, 1] RGBA + linear view depthM + labels

# ---------------------------------------------------------------------------
# Material Validation & Display Transform
# ---------------------------------------------------------------------------

func defaultPbrMaterial*(
    albedo: Vec3 = [0.7'f32, 0.7'f32, 0.7'f32],
    metallic: float32 = 0.0'f32,
    roughness: float32 = 0.5'f32,
    emission: Vec3 = [0.0'f32, 0.0'f32, 0.0'f32],
    exposure: float32 = 1.0'f32
): PbrMaterial {.inline.} =
  PbrMaterial(
    albedo: albedo,
    emission: emission,
    metallic: metallic,
    roughness: roughness,
    exposure: exposure,
  )

func validatePbrMaterial*(mat: PbrMaterial, subject: Id = Id("")): seq[Issue] =
  if not mathApi.isFinite(mat.albedo) or
     mat.albedo[0] < 0.0'f32 or mat.albedo[1] < 0.0'f32 or mat.albedo[2] < 0.0'f32:
    result.add meshIssue("MATH001", "PBR albedo must be finite and >= 0.", "Supply valid linear RGB albedo.", stage = "render", subject = subject)
  if not mathApi.isFinite(mat.emission) or
     mat.emission[0] < 0.0'f32 or mat.emission[1] < 0.0'f32 or mat.emission[2] < 0.0'f32:
    result.add meshIssue("MATH001", "PBR emission must be finite and >= 0.", "Supply finite nonnegative linear emission.", stage = "render", subject = subject)
  if not mathApi.isFinite(mat.metallic) or mat.metallic < 0.0'f32 or mat.metallic > 1.0'f32:
    result.add meshIssue("MATH001", "PBR metallic must be finite in [0, 1].", "Clamp metallic to [0, 1].", stage = "render", subject = subject)
  if not mathApi.isFinite(mat.roughness) or mat.roughness < 0.0'f32 or mat.roughness > 1.0'f32:
    result.add meshIssue("MATH001", "PBR roughness must be finite in [0, 1].", "Clamp roughness to [0, 1].", stage = "render", subject = subject)
  if not mathApi.isFinite(mat.exposure) or mat.exposure <= 0.0'f32:
    result.add meshIssue("MATH001", "PBR exposure must be finite and > 0.", "Provide positive HDR exposure.", stage = "render", subject = subject)

func acesChannel(x: float64): float32 {.inline.} =
  let c = max(0.0'f64, x)
  let num = c * (2.51'f64 * c + 0.03'f64)
  let den = c * (2.43'f64 * c + 0.59'f64) + 0.14'f64
  float32(clamp(num / den, 0.0'f64, 1.0'f64))

func acesFilmic*(hdr: Vec3, exposure: float32 = 1.0'f32): Vec3 {.inline.} =
  ## Explicit ACES filmic display transform (Narkowicz 2015 fit) after exposure scaling.
  let e = max(0.0'f64, float64(exposure))
  [
    acesChannel(float64(hdr[0]) * e),
    acesChannel(float64(hdr[1]) * e),
    acesChannel(float64(hdr[2]) * e),
  ]

# ---------------------------------------------------------------------------
# GGX Microfacet Direct-Light Evaluator (float64 internal)
# ---------------------------------------------------------------------------

func evaluatePbrDirect*(
    normal, viewDir: Vec3,
    mat: PbrMaterial,
    lights: openArray[DirectionalLight],
    ambientRadiance: Vec3 = [0.0'f32, 0.0'f32, 0.0'f32]
): PbrSample =
  ## Evaluate GGX + Schlick Fresnel + energy-conserving Lambert diffuse across `lights`.
  ## Safe at zero roughness (`MinRoughness` clamp) and grazing angles (`NdotV >= 1e-5`).
  var nx = float64(normal[0]); var ny = float64(normal[1]); var nz = float64(normal[2])
  let nLen = sqrt(nx * nx + ny * ny + nz * nz)
  if nLen > 1e-12'f64:
    nx /= nLen; ny /= nLen; nz /= nLen
  else:
    nx = 0.0; ny = 1.0; nz = 0.0

  var vx = float64(viewDir[0]); var vy = float64(viewDir[1]); var vz = float64(viewDir[2])
  let vLen = sqrt(vx * vx + vy * vy + vz * vz)
  if vLen > 1e-12'f64:
    vx /= vLen; vy /= vLen; vz /= vLen
  else:
    vx = 0.0; vy = 0.0; vz = 1.0

  let rough = max(float64(MinRoughness), clamp(float64(mat.roughness), 0.0'f64, 1.0'f64))
  let alpha = rough * rough
  let alpha2 = alpha * alpha
  let met = clamp(float64(mat.metallic), 0.0'f64, 1.0'f64)

  let alb = [float64(mat.albedo[0]), float64(mat.albedo[1]), float64(mat.albedo[2])]
  let f0 = [
    0.04'f64 * (1.0'f64 - met) + alb[0] * met,
    0.04'f64 * (1.0'f64 - met) + alb[1] * met,
    0.04'f64 * (1.0'f64 - met) + alb[2] * met,
  ]

  let ndotv = max(nx * vx + ny * vy + nz * vz, GrazingNdotVEps)

  var diffAcc = [0.0'f64, 0.0'f64, 0.0'f64]
  var specAcc = [0.0'f64, 0.0'f64, 0.0'f64]

  for light in lights:
    var lx = float64(light.direction[0])
    var ly = float64(light.direction[1])
    var lz = float64(light.direction[2])
    let lLen = sqrt(lx * lx + ly * ly + lz * lz)
    if lLen <= 1e-12'f64: continue
    lx /= lLen; ly /= lLen; lz /= lLen

    let ndotl = nx * lx + ny * ly + nz * lz
    if ndotl <= 0.0'f64: continue

    var hx = vx + lx; var hy = vy + ly; var hz = vz + lz
    let hLen = sqrt(hx * hx + hy * hy + hz * hz)
    if hLen <= 1e-12'f64: continue
    hx /= hLen; hy /= hLen; hz /= hLen

    let ndoth = max(nx * hx + ny * hy + nz * hz, 0.0'f64)
    let vdoth = clamp(vx * hx + vy * hy + vz * hz, 0.0'f64, 1.0'f64)

    # GGX NDF D
    let denom = ndoth * ndoth * (alpha2 - 1.0'f64) + 1.0'f64
    let D = alpha2 / max(PI * denom * denom, 1e-30'f64)

    # Height-correlated Smith-GGX Visibility term Vis = G / (4 * NdotV * NdotL)
    let lamV = ndotl * sqrt(ndotv * ndotv * (1.0'f64 - alpha2) + alpha2)
    let lamL = ndotv * sqrt(ndotl * ndotl * (1.0'f64 - alpha2) + alpha2)
    let Vis = 0.5'f64 / max(lamV + lamL, 1e-12'f64)

    # Schlick Fresnel F
    let omv = 1.0'f64 - vdoth
    let omv2 = omv * omv
    let fresFactor = omv2 * omv2 * omv

    let rad = [float64(light.radiance[0]), float64(light.radiance[1]), float64(light.radiance[2])]
    for c in 0..2:
      let F = f0[c] + (1.0'f64 - f0[c]) * fresFactor
      let kD = (1.0'f64 - F) * (1.0'f64 - met)
      let diff = (kD * alb[c] / PI) * rad[c] * ndotl
      let spec = (D * Vis * F) * rad[c] * ndotl
      diffAcc[c] += diff
      specAcc[c] += spec

  # Simple energy-conserving hemisphere ambient (dielectric diffuse + subtle metallic reflection)
  let amb = [float64(ambientRadiance[0]), float64(ambientRadiance[1]), float64(ambientRadiance[2])]
  let hemi = 0.5'f64 + 0.5'f64 * ny
  var hdr: Vec3
  for c in 0..2:
    let ambTerm = (alb[c] * (1.0'f64 - met) + f0[c] * met * (1.0'f64 - 0.5'f64 * rough)) * amb[c] * hemi
    hdr[c] = float32(float64(mat.emission[c]) + ambTerm + diffAcc[c] + specAcc[c])

  let expScale = max(0.0'f64, float64(mat.exposure))
  let exposed: Vec3 = [
    float32(float64(hdr[0]) * expScale),
    float32(float64(hdr[1]) * expScale),
    float32(float64(hdr[2]) * expScale),
  ]
  PbrSample(
    diffuseLinear: [float32(diffAcc[0]), float32(diffAcc[1]), float32(diffAcc[2])],
    specularLinear: [float32(specAcc[0]), float32(specAcc[1]), float32(specAcc[2])],
    hdrLinear: hdr,
    exposedLinear: exposed,
    displayLinear: acesFilmic(hdr, mat.exposure),
  )

# ---------------------------------------------------------------------------
# PBR Mesh Scene Renderer (BVH-accelerated, HDR + tone-mapped display Image)
# ---------------------------------------------------------------------------

proc renderPbrScene*(
    cam: Camera,
    instances: seq[PbrMeshInstance],
    lights: seq[DirectionalLight],
    width, height: int32,
    ambientRadiance: Vec3 = [0.08'f32, 0.10'f32, 0.14'f32],
    bgColor: Vec3 = [0.025'f32, 0.035'f32, 0.055'f32],
    exposure: float32 = 1.0'f32
): Report[PbrRenderResult] =
  ## Render a PBR triangle-mesh scene using per-instance BVHs, producing both
  ## untonemapped HDR RGBA (`hdrRgba`) and tone-mapped display `Image`.
  if width <= 0 or height <= 0:
    return mathApi.failReport[PbrRenderResult](meshIssue(
      "CAP001", "Invalid PBR render dimensions " & $width & "x" & $height & ".", "Pass width > 0 and height > 0.", stage = "render"
    ))
  let pixelCount = int64(width) * int64(height)
  if pixelCount > MaxPbrPixels:
    return mathApi.failReport[PbrRenderResult](meshIssue(
      "CAP001", "Requested pixel count " & $pixelCount & " exceeds limit " & $MaxPbrPixels & ".", "Reduce resolution.", stage = "render"
    ))

  let basisRep = mathApi.cameraBasis(cam)
  if mathApi.hasErrors(basisRep):
    return Report[PbrRenderResult](issues: basisRep.issues)

  type PreparedInst = object
    invXf: Affine[World, Local]
    label: uint32

  var preps = newSeq[PreparedInst](instances.len)
  for idx, inst in instances:
    let matIssues = validatePbrMaterial(inst.material, inst.id)
    if matIssues.len > 0:
      return Report[PbrRenderResult](issues: matIssues)
    let invRep = mathApi.inverse(inst.toWorld)
    if mathApi.hasErrors(invRep):
      return Report[PbrRenderResult](issues: invRep.issues)
    preps[idx] = PreparedInst(invXf: invRep.value, label: uint32(idx + 1))

  let basis = basisRep.value
  let eyeV = mathApi.rawVec3(basis.eye)
  let fwdV = mathApi.rawVec3(basis.forward)
  let rgtV = mathApi.rawVec3(basis.right)
  let upV  = mathApi.rawVec3(basis.correctedUp)
  let halfH = tan(float64(cam.vfovRad) * 0.5'f64)
  let halfW = halfH * (float64(width) / float64(height))
  let near64 = float64(cam.nearM)
  let far64 = float64(cam.farM)

  let n = int(pixelCount)
  var res = PbrRenderResult(
    width: width,
    height: height,
    hdrRgba: newSeq[Vec4](n),
    displayImage: Image(
      width: width,
      height: height,
      rgba: newSeq[Vec4](n),
      depthM: newSeq[float32](n),
      labels: newSeq[uint32](n),
    ),
  )

  let bgDisp = acesFilmic(bgColor, exposure)
  let bgHdr4: Vec4 = [bgColor[0], bgColor[1], bgColor[2], 1.0'f32]
  let bgDisp4: Vec4 = [bgDisp[0], bgDisp[1], bgDisp[2], 1.0'f32]

  var pIdx = 0
  for j in 0 ..< int(height):
    let v = 1.0'f64 - 2.0'f64 * (float64(j) + 0.5'f64) / float64(height)
    let vy = v * halfH
    for i in 0 ..< int(width):
      let u = 2.0'f64 * (float64(i) + 0.5'f64) / float64(width) - 1.0'f64
      let ux = u * halfW
      let rx = float64(fwdV[0]) + float64(rgtV[0]) * ux + float64(upV[0]) * vy
      let ry = float64(fwdV[1]) + float64(rgtV[1]) * ux + float64(upV[1]) * vy
      let rz = float64(fwdV[2]) + float64(rgtV[2]) * ux + float64(upV[2]) * vy
      let invLen = 1.0'f64 / sqrt(rx * rx + ry * ry + rz * rz)
      let dirW: Vec3 = [float32(rx * invLen), float32(ry * invLen), float32(rz * invLen)]
      let cosTheta = float64(dirW[0]) * float64(fwdV[0]) +
                     float64(dirW[1]) * float64(fwdV[1]) +
                     float64(dirW[2]) * float64(fwdV[2])
      let tMinClip = near64 / max(cosTheta, 1e-12'f64)
      let tMaxClip = far64 / max(cosTheta, 1e-12'f64)

      var bestT = tMaxClip
      var bestInst = -1
      var bestHit: MeshHit

      for idx in 0 ..< instances.len:
        let locOrig = mathApi.rawVec3(mathApi.apply(preps[idx].invXf, Point[World](eyeV)))
        let locDir = mathApi.rawVec3(mathApi.apply(preps[idx].invXf, Direction[World](dirW)))
        let h = intersectBvh(instances[idx].bvh, instances[idx].mesh, locOrig, locDir, tMinClip, bestT)
        if h.hit and h.t < bestT - 1e-12'f64:
          bestT = h.t
          bestInst = idx
          bestHit = h

      if bestInst < 0:
        res.hdrRgba[pIdx] = bgHdr4
        res.displayImage.rgba[pIdx] = bgDisp4
        res.displayImage.depthM[pIdx] = 0.0'f32
        res.displayImage.labels[pIdx] = 0'u32
      else:
        let inst = instances[bestInst]
        let wnRep = mathApi.transformNormal(inst.toWorld, Normal[Local](bestHit.shadeNormal))
        var wn =
          if not mathApi.hasErrors(wnRep): mathApi.rawVec3(wnRep.value)
          else: [0.0'f32, 1.0'f32, 0.0'f32]
        let viewDir: Vec3 = [-dirW[0], -dirW[1], -dirW[2]]
        # Ensure normal faces the viewer for double-sided stability
        if mathApi.dot(wn, viewDir) < 0.0'f32:
          wn = [-wn[0], -wn[1], -wn[2]]

        var mat = inst.material
        mat.exposure = inst.material.exposure * exposure
        let sample = evaluatePbrDirect(wn, viewDir, mat, lights, ambientRadiance)
        res.hdrRgba[pIdx] = [sample.hdrLinear[0], sample.hdrLinear[1], sample.hdrLinear[2], 1.0'f32]
        res.displayImage.rgba[pIdx] = [sample.displayLinear[0], sample.displayLinear[1], sample.displayLinear[2], 1.0'f32]
        res.displayImage.depthM[pIdx] = float32(bestT * cosTheta)
        res.displayImage.labels[pIdx] = preps[bestInst].label

      inc pIdx

  mathApi.okReport(res)
