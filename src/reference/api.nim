## CPU Reference Renderer (Ticket V, SPEC §9.1).
##
## Owns: src/reference/
## Contract port: ports.Draw = proc(frame: Snapshot, width, height: int32): Report[Image] {.nimcall.}
##
## Features:
## - Pure CPU ray/box slab renderer with ZERO GL/EGL or probes/ dependencies.
## - Exact SPEC §9.1 camera ray generation, axis-aligned & general invertible affine
##   box slab intersection, explicit zero-direction slab handling, [nearM, farM]
##   linear view-depth clipping, stable ascending-index tie-breaking, outward face
##   normals, and fixed directional Lambert shading.
## - Checked dimension & byte-budget validation (CAP001) and camera/geometry
##   validation via src/math/api (MATH001).
## - Bounded single allocation per Image (or zero steady-state allocations via drawInto
##   with reusable Image and RenderScratch); zero heap allocations in the pixel loop.
## - No shared mutable globals.

import std/math
import ../../contracts/v1
import ../math/api as mathApi

const
  MaxImagePixels* = 16_777_216'i64
  BytesPerPixel* = 24'i64 ## Vec4 rgba (16B) + float32 depthM (4B) + uint32 label (4B)
  DefaultMaxImageBytes* = MaxImagePixels * BytesPerPixel
  DefaultMaxInstances* = 65_536'i32

  BackgroundColor*: Vec4 = [0.025'f32, 0.035'f32, 0.055'f32, 1.0'f32]
  LightDirectionRaw*: Vec3 = [-3.0'f32, 5.0'f32, 4.0'f32]

  AmbientTerm = 0.22'f64
  DiffuseTerm = 0.78'f64
  ParallelDirEps = 1e-200'f64
  TieEps = 1e-12'f64

  LightNorm64 = sqrt(50.0'f64)
  LightDir64: array[3, float64] = [
    -3.0'f64 / LightNorm64,
     5.0'f64 / LightNorm64,
     4.0'f64 / LightNorm64,
  ]

  LocalFaceNormals: array[6, Normal[Local]] = [
    Normal[Local]([-1.0'f32,  0.0'f32,  0.0'f32]), # 0: -X
    Normal[Local]([ 1.0'f32,  0.0'f32,  0.0'f32]), # 1: +X
    Normal[Local]([ 0.0'f32, -1.0'f32,  0.0'f32]), # 2: -Y
    Normal[Local]([ 0.0'f32,  1.0'f32,  0.0'f32]), # 3: +Y
    Normal[Local]([ 0.0'f32,  0.0'f32, -1.0'f32]), # 4: -Z
    Normal[Local]([ 0.0'f32,  0.0'f32,  1.0'f32]), # 5: +Z
  ]

type
  Vec3d = array[3, float64]
  Mat3d = array[3, Vec3d] # cols[col][row]

  PreparedBox = object
    isTranslationOnly: bool
    label: uint32
    dMin: Vec3d
    dMax: Vec3d
    insideSlab: array[3, bool]
    invLin: Mat3d
    faceColors: array[6, Vec4]

  CameraFrame64 = object
    eye: Vec3d
    forward: Vec3d
    right: Vec3d
    correctedUp: Vec3d
    nearM: float64
    farM: float64
    halfH: float64
    halfW: float64

  RenderOptions* = object
    maxPixels*: int64
    maxBytes*: int64
    maxInstances*: int32

  RenderScratch* = object
    boxes: seq[PreparedBox]

  Ray* = object
    origin*: Point[World]
    direction*: Direction[World]

# ---------------------------------------------------------------------------
# Public configuration, lighting, and ray helpers
# ---------------------------------------------------------------------------

func defaultRenderOptions*(): RenderOptions {.inline.} =
  RenderOptions(
    maxPixels: MaxImagePixels,
    maxBytes: DefaultMaxImageBytes,
    maxInstances: DefaultMaxInstances,
  )

func lightDirection*(): Direction[World] {.inline.} =
  ## Unit directional light vector normalize(-3, 5, 4) per SPEC §9.1.
  Direction[World]([
    float32(LightDir64[0]),
    float32(LightDir64[1]),
    float32(LightDir64[2]),
  ])

func shadeFace64(n: Vec3d, albedo: Vec3): Vec4 {.inline.} =
  let ndotl = n[0] * LightDir64[0] + n[1] * LightDir64[1] + n[2] * LightDir64[2]
  let lambert = if ndotl > 0.0'f64: ndotl else: 0.0'f64
  let factor = AmbientTerm + DiffuseTerm * lambert
  [
    float32(factor * float64(albedo[0])),
    float32(factor * float64(albedo[1])),
    float32(factor * float64(albedo[2])),
    1.0'f32,
  ]

func shadeLambert*(normal: Normal[World], albedo: Vec3): Vec4 {.inline.} =
  ## Exact SPEC §9.1 shading: (0.22 + 0.78 * max(0, dot(n, L))) * albedo, alpha = 1.0.
  let v = mathApi.rawVec3(normal)
  shadeFace64([float64(v[0]), float64(v[1]), float64(v[2])], albedo)

# ---------------------------------------------------------------------------
# Internal validation & camera/box preparation helpers
# ---------------------------------------------------------------------------

func safeTick(t: Tick): Tick {.inline.} =
  if int64(t) >= -1'i64: t else: Tick(-1)

func renderIssue(
    code, message, hint: string,
    subject: Id = Id(""),
    tick: Tick = Tick(-1)
): Issue {.inline.} =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: "render",
    severity: Severity.error,
    subject: subject,
    source: Span(path: "", line: 0, column: 0),
    tick: safeTick(tick),
  )

func remapIssues(issues: seq[Issue], subject: Id, tick: Tick): seq[Issue] =
  let st = safeTick(tick)
  result = newSeq[Issue](issues.len)
  for i, iss in issues:
    var copy = iss
    copy.stage = "render"
    copy.tick = st
    if string(copy.subject).len == 0:
      copy.subject = subject
    result[i] = copy

func isPureTranslation(m: Affine[Local, World]): bool {.inline.} =
  m.cols[0][0] == 1.0'f32 and m.cols[0][1] == 0.0'f32 and m.cols[0][2] == 0.0'f32 and m.cols[0][3] == 0.0'f32 and
  m.cols[1][0] == 0.0'f32 and m.cols[1][1] == 1.0'f32 and m.cols[1][2] == 0.0'f32 and m.cols[1][3] == 0.0'f32 and
  m.cols[2][0] == 0.0'f32 and m.cols[2][1] == 0.0'f32 and m.cols[2][2] == 1.0'f32 and m.cols[2][3] == 0.0'f32 and
  m.cols[3][3] == 1.0'f32

func isFiniteVec3d(v: Vec3d): bool {.inline.} =
  mathApi.isFinite(v[0]) and mathApi.isFinite(v[1]) and mathApi.isFinite(v[2])

func buildCameraFrame64(
    cam: Camera,
    width, height: int32,
    tick: Tick
): tuple[ok: bool, frame: CameraFrame64, issues: seq[Issue]] =
  let basisRep = mathApi.cameraBasis(cam)
  if mathApi.hasErrors(basisRep):
    return (false, CameraFrame64(), remapIssues(basisRep.issues, Id(""), tick))

  # Compute exact float64 orthonormal camera basis from validated camera parameters (SPEC §3.1).
  let eyeV = mathApi.rawVec3(cam.eye)
  let tgtV = mathApi.rawVec3(cam.target)
  let upV = mathApi.rawVec3(cam.up)

  let eye64: Vec3d = [float64(eyeV[0]), float64(eyeV[1]), float64(eyeV[2])]
  let fx = float64(tgtV[0]) - eye64[0]
  let fy = float64(tgtV[1]) - eye64[1]
  let fz = float64(tgtV[2]) - eye64[2]
  let fLen = sqrt(fx * fx + fy * fy + fz * fz)
  let fwd64: Vec3d = [fx / fLen, fy / fLen, fz / fLen]

  let ux = float64(upV[0])
  let uy = float64(upV[1])
  let uz = float64(upV[2])
  let uLen = sqrt(ux * ux + uy * uy + uz * uz)
  let upUnit: Vec3d = [ux / uLen, uy / uLen, uz / uLen]

  let rx = fwd64[1] * upUnit[2] - fwd64[2] * upUnit[1]
  let ry = fwd64[2] * upUnit[0] - fwd64[0] * upUnit[2]
  let rz = fwd64[0] * upUnit[1] - fwd64[1] * upUnit[0]
  let rLen = sqrt(rx * rx + ry * ry + rz * rz)
  let right64: Vec3d = [rx / rLen, ry / rLen, rz / rLen]

  let cux = right64[1] * fwd64[2] - right64[2] * fwd64[1]
  let cuy = right64[2] * fwd64[0] - right64[0] * fwd64[2]
  let cuz = right64[0] * fwd64[1] - right64[1] * fwd64[0]
  let cuLen = sqrt(cux * cux + cuy * cuy + cuz * cuz)
  let cup64: Vec3d = [cux / cuLen, cuy / cuLen, cuz / cuLen]

  let halfH = tan(float64(cam.vfovRad) * 0.5'f64)
  let aspect = float64(width) / float64(height)
  let halfW = halfH * aspect

  if not mathApi.isFinite(halfH) or not mathApi.isFinite(halfW) or halfH <= 0.0'f64 or halfW <= 0.0'f64:
    return (false, CameraFrame64(), @[renderIssue(
      code = "MATH001",
      message = "Camera frustum tangent is invalid or nonfinite (halfH=" & $halfH & ", halfW=" & $halfW & ").",
      hint = "Ensure camera vfovRad is strictly inside (0, pi) and dimensions are valid.",
      tick = tick,
    )])

  (true, CameraFrame64(
    eye: eye64,
    forward: fwd64,
    right: right64,
    correctedUp: cup64,
    nearM: float64(cam.nearM),
    farM: float64(cam.farM),
    halfH: halfH,
    halfW: halfW,
  ), @[])

func validateDimensions(
    width, height: int32,
    options: RenderOptions,
    tick: Tick
): tuple[ok: bool, pixelCount: int64, issues: seq[Issue]] =
  if options.maxPixels <= 0'i64 or options.maxBytes < BytesPerPixel or options.maxInstances < 0'i32:
    return (false, 0'i64, @[renderIssue(
      code = "CAP001",
      message = "Invalid renderer capacity budget (maxPixels=" & $options.maxPixels &
                ", maxBytes=" & $options.maxBytes & ", maxInstances=" & $options.maxInstances & ").",
      hint = "Provide positive pixel and byte budgets (>= 24 bytes) and nonnegative instance limit.",
      tick = tick,
    )])

  if width <= 0'i32 or height <= 0'i32:
    return (false, 0'i64, @[renderIssue(
      code = "CAP001",
      message = "Invalid render dimensions " & $width & "x" & $height & "; width and height must be positive.",
      hint = "Pass width > 0 and height > 0 (e.g. 640x360 or 1280x720).",
      tick = tick,
    )])

  # Checked 64-bit product (int32 * int32 fits in int64 without overflow).
  let pixelCount = int64(width) * int64(height)
  let pixelLimit = min(MaxImagePixels, options.maxPixels)
  if pixelCount > pixelLimit:
    return (false, 0'i64, @[renderIssue(
      code = "CAP001",
      message = "Requested image " & $width & "x" & $height & " (" & $pixelCount &
                " pixels) exceeds limit of " & $pixelLimit & " pixels.",
      hint = "Reduce render dimensions so width * height <= " & $pixelLimit & ".",
      tick = tick,
    )])

  let maxPixelsByBytes = options.maxBytes div BytesPerPixel
  if pixelCount > maxPixelsByBytes:
    let reqBytes = pixelCount * BytesPerPixel
    return (false, 0'i64, @[renderIssue(
      code = "CAP001",
      message = "Requested image " & $width & "x" & $height & " requires " & $reqBytes &
                " bytes, exceeding byte budget of " & $options.maxBytes & " bytes.",
      hint = "Reduce render dimensions or increase the configured byte budget.",
      tick = tick,
    )])

  (true, pixelCount, @[])

proc prepareBoxes(
    instances: seq[Instance],
    eye64: Vec3d,
    options: RenderOptions,
    tick: Tick,
    outBoxes: var seq[PreparedBox],
    allTranslationOnly: var bool
): seq[Issue] =
  if instances.len > int(options.maxInstances):
    return @[renderIssue(
      code = "CAP001",
      message = "Instance count " & $instances.len & " exceeds supported limit of " &
                $options.maxInstances & ".",
      hint = "Reduce the number of instances or increase RenderOptions.maxInstances.",
      tick = tick,
    )]

  outBoxes.setLen(0)
  if outBoxes.len < instances.len:
    outBoxes.setLen(instances.len)
  allTranslationOnly = true

  for idx in 0 ..< instances.len:
    let inst = instances[idx]
    if not mathApi.isFinite(inst.extent) or
       inst.extent[0] <= 0.0'f32 or inst.extent[1] <= 0.0'f32 or inst.extent[2] <= 0.0'f32:
      outBoxes.setLen(0)
      return @[renderIssue(
        code = "MATH001",
        message = "Instance '" & string(inst.id) & "' has invalid extent [" &
                  $inst.extent[0] & ", " & $inst.extent[1] & ", " & $inst.extent[2] &
                  "]; extents must be finite and strictly positive.",
        hint = "Ensure all three box extent components are finite and > 0 metres.",
        subject = inst.id,
        tick = tick,
      )]

    if not mathApi.isFinite(inst.albedo):
      outBoxes.setLen(0)
      return @[renderIssue(
        code = "MATH001",
        message = "Instance '" & string(inst.id) & "' has nonfinite albedo [" &
                  $inst.albedo[0] & ", " & $inst.albedo[1] & ", " & $inst.albedo[2] & "].",
        hint = "Ensure all linear RGB albedo components are finite.",
        subject = inst.id,
        tick = tick,
      )]

    if not mathApi.isFinite(inst.toWorld):
      outBoxes.setLen(0)
      return @[renderIssue(
        code = "MATH001",
        message = "Instance '" & string(inst.id) & "' has nonfinite toWorld transform.",
        hint = "Ensure all entries of toWorld are finite float32 values.",
        subject = inst.id,
        tick = tick,
      )]

    let hx = float64(inst.extent[0]) * 0.5'f64
    let hy = float64(inst.extent[1]) * 0.5'f64
    let hz = float64(inst.extent[2]) * 0.5'f64

    var box: PreparedBox
    box.label = uint32(idx + 1)

    if isPureTranslation(inst.toWorld):
      box.isTranslationOnly = true
      let cx = float64(inst.toWorld.cols[3][0])
      let cy = float64(inst.toWorld.cols[3][1])
      let cz = float64(inst.toWorld.cols[3][2])

      box.dMin = [
        (cx - hx) - eye64[0],
        (cy - hy) - eye64[1],
        (cz - hz) - eye64[2],
      ]
      box.dMax = [
        (cx + hx) - eye64[0],
        (cy + hy) - eye64[1],
        (cz + hz) - eye64[2],
      ]
      if not isFiniteVec3d(box.dMin) or not isFiniteVec3d(box.dMax):
        outBoxes.setLen(0)
        return @[renderIssue(
          code = "MATH001",
          message = "Instance '" & string(inst.id) & "' bounds overflowed relative to camera eye.",
          hint = "Keep box centers, extents, and camera eye within finite range.",
          subject = inst.id,
          tick = tick,
        )]
      for a in 0..2:
        box.insideSlab[a] = (box.dMin[a] <= 0.0'f64 and box.dMax[a] >= 0.0'f64)

      # Precompute shaded face colors for +/-X, +/-Y, +/-Z outward normals.
      box.faceColors[0] = shadeFace64([-1.0'f64,  0.0'f64,  0.0'f64], inst.albedo)
      box.faceColors[1] = shadeFace64([ 1.0'f64,  0.0'f64,  0.0'f64], inst.albedo)
      box.faceColors[2] = shadeFace64([ 0.0'f64, -1.0'f64,  0.0'f64], inst.albedo)
      box.faceColors[3] = shadeFace64([ 0.0'f64,  1.0'f64,  0.0'f64], inst.albedo)
      box.faceColors[4] = shadeFace64([ 0.0'f64,  0.0'f64, -1.0'f64], inst.albedo)
      box.faceColors[5] = shadeFace64([ 0.0'f64,  0.0'f64,  1.0'f64], inst.albedo)
    else:
      allTranslationOnly = false
      box.isTranslationOnly = false
      let invRep = mathApi.inverse(inst.toWorld)
      if mathApi.hasErrors(invRep):
        outBoxes.setLen(0)
        return remapIssues(invRep.issues, inst.id, tick)

      let invM = invRep.value
      for c in 0..2:
        for r in 0..2:
          box.invLin[c][r] = float64(invM.cols[c][r])

      var localEye: Vec3d
      for r in 0..2:
        localEye[r] =
          box.invLin[0][r] * eye64[0] +
          box.invLin[1][r] * eye64[1] +
          box.invLin[2][r] * eye64[2] +
          float64(invM.cols[3][r])

      box.dMin = [-hx - localEye[0], -hy - localEye[1], -hz - localEye[2]]
      box.dMax = [ hx - localEye[0],  hy - localEye[1],  hz - localEye[2]]
      if not isFiniteVec3d(box.dMin) or not isFiniteVec3d(box.dMax):
        outBoxes.setLen(0)
        return @[renderIssue(
          code = "MATH001",
          message = "Instance '" & string(inst.id) & "' local bounds overflowed relative to camera eye.",
          hint = "Keep transform scale, translation, and camera eye within finite range.",
          subject = inst.id,
          tick = tick,
        )]
      for a in 0..2:
        box.insideSlab[a] = (box.dMin[a] <= 0.0'f64 and box.dMax[a] >= 0.0'f64)

      for f in 0..5:
        let nRep = mathApi.transformNormal(inst.toWorld, LocalFaceNormals[f])
        if mathApi.hasErrors(nRep):
          outBoxes.setLen(0)
          return remapIssues(nRep.issues, inst.id, tick)
        let nv = mathApi.rawVec3(nRep.value)
        box.faceColors[f] = shadeFace64([float64(nv[0]), float64(nv[1]), float64(nv[2])], inst.albedo)

    outBoxes[idx] = box

  @[]

# ---------------------------------------------------------------------------
# Public pixel ray helper
# ---------------------------------------------------------------------------

func pixelRay*(cam: Camera, width, height, i, j: int32): Report[Ray] =
  ## Generate the world-space primary ray for pixel (i, j) per SPEC §9.1.
  ## Row 0 is top of image; column 0 is left of image.
  if width <= 0'i32 or height <= 0'i32:
    return Report[Ray](issues: @[renderIssue(
      code = "CAP001",
      message = "pixelRay requires positive image dimensions (got " & $width & "x" & $height & ").",
      hint = "Provide width > 0 and height > 0.",
    )])
  if i < 0'i32 or i >= width or j < 0'i32 or j >= height:
    return Report[Ray](issues: @[renderIssue(
      code = "CAP001",
      message = "Pixel (" & $i & ", " & $j & ") is outside image bounds " & $width & "x" & $height & ".",
      hint = "Pass i in 0..<width and j in 0..<height.",
    )])

  let camRes = buildCameraFrame64(cam, width, height, Tick(-1))
  if not camRes.ok:
    return Report[Ray](issues: camRes.issues)

  let cf = camRes.frame
  let u = 2.0'f64 * (float64(i) + 0.5'f64) / float64(width) - 1.0'f64
  let v = 1.0'f64 - 2.0'f64 * (float64(j) + 0.5'f64) / float64(height)
  let ux = u * cf.halfW
  let vy = v * cf.halfH

  let rx = cf.forward[0] + cf.right[0] * ux + cf.correctedUp[0] * vy
  let ry = cf.forward[1] + cf.right[1] * ux + cf.correctedUp[1] * vy
  let rz = cf.forward[2] + cf.right[2] * ux + cf.correctedUp[2] * vy
  let invLen = 1.0'f64 / sqrt(rx * rx + ry * ry + rz * rz)

  mathApi.okReport(Ray(
    origin: cam.eye,
    direction: Direction[World]([
      float32(rx * invLen),
      float32(ry * invLen),
      float32(rz * invLen),
    ]),
  ))

# ---------------------------------------------------------------------------
# Slab intersection template (zero heap allocations, exact zero-dir handling)
# ---------------------------------------------------------------------------

template testPreparedBoxSlab(
    box: PreparedBox,
    invDx, invDy, invDz: float64,
    parX, parY, parZ: bool,
    cosTheta, near64, far64: float64,
    bestT, bestDepth: var float64,
    bestLabel: var uint32,
    bestColor: var Vec4
) =
  block boxTest:
    var tEnter = -Inf
    var tExit = Inf
    var enterFace = -1
    var exitFace = -1

    # X slab
    if parX:
      if not box.insideSlab[0]:
        break boxTest
    else:
      let t0 = box.dMin[0] * invDx
      let t1 = box.dMax[0] * invDx
      if invDx > 0.0'f64:
        tEnter = t0
        enterFace = 0
        tExit = t1
        exitFace = 1
      else:
        tEnter = t1
        enterFace = 1
        tExit = t0
        exitFace = 0

    # Y slab
    if parY:
      if not box.insideSlab[1]:
        break boxTest
    else:
      let t0 = box.dMin[1] * invDy
      let t1 = box.dMax[1] * invDy
      var tNear, tFar: float64
      var nFace, fFace: int
      if invDy > 0.0'f64:
        tNear = t0; nFace = 2
        tFar = t1; fFace = 3
      else:
        tNear = t1; nFace = 3
        tFar = t0; fFace = 2
      if tNear > tEnter:
        tEnter = tNear
        enterFace = nFace
      if tFar < tExit:
        tExit = tFar
        exitFace = fFace
      if tEnter > tExit:
        break boxTest

    # Z slab
    if parZ:
      if not box.insideSlab[2]:
        break boxTest
    else:
      let t0 = box.dMin[2] * invDz
      let t1 = box.dMax[2] * invDz
      var tNear, tFar: float64
      var nFace, fFace: int
      if invDz > 0.0'f64:
        tNear = t0; nFace = 4
        tFar = t1; fFace = 5
      else:
        tNear = t1; nFace = 5
        tFar = t0; fFace = 4
      if tNear > tEnter:
        tEnter = tNear
        enterFace = nFace
      if tFar < tExit:
        tExit = tFar
        exitFace = fFace
      if tEnter > tExit:
        break boxTest

    # Nearest positive intersection with linear view depth inside [nearM, farM].
    var hitT = 0.0'f64
    var hitDepth = 0.0'f64
    var hitFace = -1

    if tEnter > 0.0'f64 and enterFace >= 0:
      let dEnter = tEnter * cosTheta
      if dEnter >= near64 and dEnter <= far64:
        hitT = tEnter
        hitDepth = dEnter
        hitFace = enterFace
      elif dEnter < near64 and tExit > 0.0'f64 and exitFace >= 0:
        let dExit = tExit * cosTheta
        if dExit >= near64 and dExit <= far64:
          hitT = tExit
          hitDepth = dExit
          hitFace = exitFace
    elif tExit > 0.0'f64 and exitFace >= 0:
      let dExit = tExit * cosTheta
      if dExit >= near64 and dExit <= far64:
        hitT = tExit
        hitDepth = dExit
        hitFace = exitFace

    # Ascending instance index wins exact / sub-picometre ties.
    if hitFace >= 0 and hitT < bestT - TieEps:
      bestT = hitT
      bestDepth = hitDepth
      bestLabel = box.label
      bestColor = box.faceColors[hitFace]

# ---------------------------------------------------------------------------
# Core rendering entry points
# ---------------------------------------------------------------------------

proc drawInto*(
    frame: Snapshot,
    width, height: int32,
    target: var Image,
    scratch: var RenderScratch,
    options: RenderOptions = defaultRenderOptions()
): seq[Issue] =
  ## Render `frame` into a caller-owned `target` Image using reusable `scratch`.
  ## Validates dimensions, budgets, camera, and instances before mutating `target`.
  ## Zero heap allocations occur inside the per-pixel loop (and zero allocations
  ## overall when `target` and `scratch` already hold sufficient capacity).
  let dimRes = validateDimensions(width, height, options, frame.tick)
  if not dimRes.ok:
    return dimRes.issues

  let camRes = buildCameraFrame64(frame.camera, width, height, frame.tick)
  if not camRes.ok:
    return camRes.issues

  var allTranslationOnly = true
  let boxIssues = prepareBoxes(
    frame.instances,
    camRes.frame.eye,
    options,
    frame.tick,
    scratch.boxes,
    allTranslationOnly,
  )
  if boxIssues.len > 0:
    return boxIssues

  let pixelCount = int(dimRes.pixelCount)
  target.width = width
  target.height = height
  if target.rgba.len != pixelCount:
    target.rgba.setLen(pixelCount)
  if target.depthM.len != pixelCount:
    target.depthM.setLen(pixelCount)
  if target.labels.len != pixelCount:
    target.labels.setLen(pixelCount)

  let boxCount = scratch.boxes.len
  if boxCount == 0:
    for p in 0 ..< pixelCount:
      target.rgba[p] = BackgroundColor
      target.depthM[p] = 0.0'f32
      target.labels[p] = 0'u32
    return @[]

  let cf = camRes.frame
  let wInt = int(width)
  let hInt = int(height)
  let invW = 1.0'f64 / float64(width)
  let invH = 1.0'f64 / float64(height)
  let fwdX = cf.forward[0]
  let fwdY = cf.forward[1]
  let fwdZ = cf.forward[2]
  let rightX = cf.right[0]
  let rightY = cf.right[1]
  let rightZ = cf.right[2]
  let upX = cf.correctedUp[0]
  let upY = cf.correctedUp[1]
  let upZ = cf.correctedUp[2]
  let halfW = cf.halfW
  let halfH = cf.halfH
  let near64 = cf.nearM
  let far64 = cf.farM

  if allTranslationOnly:
    var pIdx = 0
    for j in 0 ..< hInt:
      let v = 1.0'f64 - (2.0'f64 * float64(j) + 1.0'f64) * invH
      let vy = v * halfH
      let rowX = fwdX + upX * vy
      let rowY = fwdY + upY * vy
      let rowZ = fwdZ + upZ * vy

      for i in 0 ..< wInt:
        let u = (2.0'f64 * float64(i) + 1.0'f64) * invW - 1.0'f64
        let ux = u * halfW
        let rx = rowX + rightX * ux
        let ry = rowY + rightY * ux
        let rz = rowZ + rightZ * ux
        let invLen = 1.0'f64 / sqrt(rx * rx + ry * ry + rz * rz)
        let dx = rx * invLen
        let dy = ry * invLen
        let dz = rz * invLen
        let cosTheta = dx * fwdX + dy * fwdY + dz * fwdZ

        let parX = abs(dx) <= ParallelDirEps
        let parY = abs(dy) <= ParallelDirEps
        let parZ = abs(dz) <= ParallelDirEps
        let invDx = if parX: 0.0'f64 else: 1.0'f64 / dx
        let invDy = if parY: 0.0'f64 else: 1.0'f64 / dy
        let invDz = if parZ: 0.0'f64 else: 1.0'f64 / dz

        var bestT = Inf
        var bestDepth = 0.0'f64
        var bestLabel = 0'u32
        var bestColor = BackgroundColor

        for bi in 0 ..< boxCount:
          testPreparedBoxSlab(
            scratch.boxes[bi],
            invDx, invDy, invDz,
            parX, parY, parZ,
            cosTheta, near64, far64,
            bestT, bestDepth, bestLabel, bestColor,
          )

        target.rgba[pIdx] = bestColor
        target.depthM[pIdx] = if bestLabel == 0'u32: 0.0'f32 else: float32(bestDepth)
        target.labels[pIdx] = bestLabel
        inc pIdx
  else:
    var pIdx = 0
    for j in 0 ..< hInt:
      let v = 1.0'f64 - (2.0'f64 * float64(j) + 1.0'f64) * invH
      let vy = v * halfH
      let rowX = fwdX + upX * vy
      let rowY = fwdY + upY * vy
      let rowZ = fwdZ + upZ * vy

      for i in 0 ..< wInt:
        let u = (2.0'f64 * float64(i) + 1.0'f64) * invW - 1.0'f64
        let ux = u * halfW
        let rx = rowX + rightX * ux
        let ry = rowY + rightY * ux
        let rz = rowZ + rightZ * ux
        let invLen = 1.0'f64 / sqrt(rx * rx + ry * ry + rz * rz)
        let dx = rx * invLen
        let dy = ry * invLen
        let dz = rz * invLen
        let cosTheta = dx * fwdX + dy * fwdY + dz * fwdZ

        let parX = abs(dx) <= ParallelDirEps
        let parY = abs(dy) <= ParallelDirEps
        let parZ = abs(dz) <= ParallelDirEps
        let invDx = if parX: 0.0'f64 else: 1.0'f64 / dx
        let invDy = if parY: 0.0'f64 else: 1.0'f64 / dy
        let invDz = if parZ: 0.0'f64 else: 1.0'f64 / dz

        var bestT = Inf
        var bestDepth = 0.0'f64
        var bestLabel = 0'u32
        var bestColor = BackgroundColor

        for bi in 0 ..< boxCount:
          if scratch.boxes[bi].isTranslationOnly:
            testPreparedBoxSlab(
              scratch.boxes[bi],
              invDx, invDy, invDz,
              parX, parY, parZ,
              cosTheta, near64, far64,
              bestT, bestDepth, bestLabel, bestColor,
            )
          else:
            let ldx = scratch.boxes[bi].invLin[0][0] * dx +
                      scratch.boxes[bi].invLin[1][0] * dy +
                      scratch.boxes[bi].invLin[2][0] * dz
            let ldy = scratch.boxes[bi].invLin[0][1] * dx +
                      scratch.boxes[bi].invLin[1][1] * dy +
                      scratch.boxes[bi].invLin[2][1] * dz
            let ldz = scratch.boxes[bi].invLin[0][2] * dx +
                      scratch.boxes[bi].invLin[1][2] * dy +
                      scratch.boxes[bi].invLin[2][2] * dz

            let lParX = abs(ldx) <= ParallelDirEps
            let lParY = abs(ldy) <= ParallelDirEps
            let lParZ = abs(ldz) <= ParallelDirEps
            let lInvDx = if lParX: 0.0'f64 else: 1.0'f64 / ldx
            let lInvDy = if lParY: 0.0'f64 else: 1.0'f64 / ldy
            let lInvDz = if lParZ: 0.0'f64 else: 1.0'f64 / ldz

            testPreparedBoxSlab(
              scratch.boxes[bi],
              lInvDx, lInvDy, lInvDz,
              lParX, lParY, lParZ,
              cosTheta, near64, far64,
              bestT, bestDepth, bestLabel, bestColor,
            )

        target.rgba[pIdx] = bestColor
        target.depthM[pIdx] = if bestLabel == 0'u32: 0.0'f32 else: float32(bestDepth)
        target.labels[pIdx] = bestLabel
        inc pIdx

  @[]

proc drawWithOptions*(
    frame: Snapshot,
    width, height: int32,
    options: RenderOptions
): Report[Image] =
  ## Render `frame` with explicit capacity/budget options, allocating a new Image.
  var img: Image
  var scratch: RenderScratch
  let issues = drawInto(frame, width, height, img, scratch, options)
  if issues.len > 0:
    return Report[Image](issues: issues)
  Report[Image](value: img, issues: @[])

proc draw*(frame: Snapshot, width, height: int32): Report[Image] =
  ## Render `frame` per SPEC §9.1 (implements `ports.Draw`).
  drawWithOptions(frame, width, height, defaultRenderOptions())
