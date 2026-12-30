## Deterministic linear-light studio with direct lighting and optional path transport.
import std/[math, atomics]
import ./api, ./trace, ./atmosphere, ./volumes, ./caustics, ./openair, ./rows
from ./hit_program import hitBody
import ../mesh/pbr as pbr
import ../../cg/modeling_sobol_sampler_nim/src/sobol_sampler_lib as sobolQmc
import ../../cg/modeling_optical_lens_nim/src/optical_lens_lib as opticalLensLib
export api, atmosphere, volumes, caustics, openair, sobolQmc
export opticalLensLib except Vec3f

type
  Environment* = SkyDome
  Sun* = object
    axis*, tangent*, bitangent*, energy*: Vec3
    oneMinusCos*, solidAngle*: float32
  Guides* = object
    ## Linear primary attributes, integrated over the same pupil as the image.
    albedo*, normal*: seq[Vec3]
  EmitterTriangle = object
    p, edgeU, edgeV, normal: Vec3
    piece: int
    endWeight, density, invArea: float64
    shut: bool  ## Part of a closed unseen lamp, whose far side its near side covers.
  FilmEmulsion* = enum
    fmAcesLegacy
    fmAgX
    fmAgXPunchy
  CameraFilter* = proc(eye: Point[World], ray: Direction[World], distance: Metres,
                       time: Tick, rgb: var Vec3) {.nimcall, gcsafe, raises: [].}
  CameraPlate* = ref object
    width,height:int
    pixels:seq[Vec3]
  Studio* = object
    backplate*: CameraPlate  ## CPU camera backdrop. Environment still lights secondary rays.
    filterRay*: CameraFilter  ## Optical elements on the primary path, before exposure.
    catchlight*: tuple[position,intensity:Vec3,radius:float32]
    contactRange*: float32  ## Radius in metres for local skylight occlusion. Zero disables it.
    keySpread*: float32  ## Angular width in direction space. Zero preserves the studio default.
    stratifyLens*: bool  ## Reserve the central ray for picking only.
    detailDiscs*: seq[tuple[x,y,radius:float32]] ## Sensor coordinates, in half gate heights.
    samplePupilOnce*: bool  ## At one sample, use the thin-lens ray for colour and picking.
    roughnessAttenuation*: bool  ## Reduce mirror highlights on rough finishes in studio lighting.
    spectral*: bool  ## Enable 4-lane hero-wavelength spectral path transport (Gate P1).
    sunKelvin*: float32  ## Optional Planckian temperature for solar disc in spectral mode.
    film*: FilmEmulsion  ## Display transform (fmAcesLegacy default; fmAgX / fmAgXPunchy for filmic roll-off).
    halation*: float32  ## Optical red-orange film base halation strength around bright HDR highlights.
    grain*: float32  ## Photon-shot-coupled film grain amplitude (0 disables).
    opticalLens*: OpticalPrescription  ## Multi-element physical lens (empty = thin lens).
    sensorHeightMm*: float32  ## Physical film gate height in mm when opticalLens is active (default 24mm).
    volumes*: VolumeStack  ## Unbiased null-scattering heterogeneous multiple-scattering volumes.
    causticCasters*: seq[RefractiveCaster]  ## Smooth refractive domes/spheres for autodiff SMS caustics.
    air*: Atmosphere
    useMeshLights*: bool
    diffuseBounces*: int
    environment*: Environment
    airSamples*: seq[Vec4]  ## Per-frame values for a `cameraAir` shader, read there with `airSample(i)`. GPU only.
    openAir*: OpenAir  ## Clouds and distance haze over `environment`. Zero leaves it unchanged.
    sun*: Sun
    bounceSky*: bool  ## Escaping paths sample the environment. Requires at least one bounce.
    shadeReflections*: bool  ## Evaluate procedural pigments on secondary hits.
    extinction*: Vec3  ## Beer-Lambert coefficients per metre, scattering toward environment.
    hazeStart*: float32
    maxLayers*: int  ## 0 selects default of 12
    horizon*, zenith*, key*, rim*, fill*: Vec3
    keyDir*, rimDir*: Vec3
    bulb*, power*: Vec3
    exposure*, aperture*, focus*, bloom*, vignette*: float32
    apertureAspect*: float32  ## Horizontal-to-vertical thin-lens pupil ratio (0 or 1.0 = circular; 0.5 = 2x anamorphic tall oval bokeh).
    gradeActive*: bool  ## True to apply native linear ASC CDL + contrast + saturation before bloom/film.
    gradeLift*, gradeGamma*, gradeGain*: Vec3  ## ASC CDL lift/gamma/gain (neutral defaults when gradeActive=false).
    gradeContrast*, gradeSaturation*, gradeBloomThreshold*: float32  ## 18%-grey contrast, Rec.709 sat, HDR bloom threshold (<=0 -> 0.95).
  PrimaryMaterial* = object
    ## std430 lanes generated from this type in gpu_trace. One sample per sensor
    ## pixel, used only for a matching hit on an older callback material.
    dyeRough*,normalPiece*,emissionMetal*:Vec4
    coatSheenSss*,deepF0*,shallowSun*,shareOpacity*:Vec4
  ShadowKind = enum
    skOpaque
    skRefract
    skConstTrans
    skDynamic
  Work = object
    primary:ptr seq[PrimaryMaterial]
    grid: ptr LightGrid
    guides: ptr Guides
    sources: ptr seq[EmitterTriangle]
    readings: ptr seq[LightReading]
    shadowKinds: ptr seq[ShadowKind]
    shadowTrans: ptr seq[float32]
    plainValid: ptr seq[bool]
    nextRow: ptr Atomic[int]
    allOpaqueShadow: bool
    world: ptr WorldMesh
    scene: ptr Sculpture
    image: ptr Image
    sky: Studio
    eye, forward, right, up: Vec3
    scale: float32
    row, stride, spp: int
    salt: uint32
    failed: bool
    detail: array[192,char]  # Copy only text, never an exception across threads.

func cameraPlate*(width,height:int,pixels:sink seq[Vec3]):CameraPlate =
  ## Screen-aligned, top row first, in linear light before film and exposure.
  ## Finish focus and tracking on the source before binding it to a shot.
  if width notin 1..16384 or height notin 1..16384 or width*height>16777216 or
      pixels.len!=width*height:
    raise newException(ValueError,"Bad backplate dimensions")
  for c in pixels:
    if not isFinite(c) or min(c[0],min(c[1],c[2]))<0:
      raise newException(ValueError,"Expected nonnegative finite backplate radiance")
  CameraPlate(width:width,height:height,pixels:pixels)

proc skyAt*(s: Studio, eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.inline, gcsafe, raises: [].} =
  ## What a ray that leaves the set sees, apart from the sun's disc.
  if s.openAir.active: s.openAir.skyThrough(s.environment, eye, ray, tick)
  else: s.environment(eye, ray, tick)

func atelier*(): Studio =
  Studio(horizon: vec3(0.022, 0.071, 0.1), zenith: vec3(0.001, 0.004, 0.012),
    key: vec3(2.6, 2.25, 1.85), rim: vec3(0.65, 1.6, 2.1), fill: vec3(0.32, 0.45, 0.61),
    keyDir: unit(vec3(-0.55, 0.76, 0.46)), rimDir: unit(vec3(0.54, 0.52, -0.86)),
    exposure: 1, aperture: 0.015, apertureAspect: 1.0'f32, bloom: 0.1, vignette: 0.44)

func airSun*(s: Studio): tuple[toward, energy: Vec3] =
  ## The sun that lights mist and dust. A scene with a real sun uses that one, so
  ## shafts line up with the shadows. The painted studio key is for scenes without.
  let real = s.sun.solidAngle > 0 and s.sun.energy != default(Vec3)
  if real and (s.key == default(Vec3) or (s.useMeshLights and not defined(sculptPristine))):
    (s.sun.axis, s.sun.energy)
  else: (s.keyDir, s.key)

func had(a, b: Vec3): Vec3 {.inline.} =
  [a[0]*b[0], a[1]*b[1], a[2]*b[2]]
func mix(a, b: Vec3, t: float32): Vec3 {.inline.} = a+(b-a)*t
func sat(x: float32): float32 {.inline.} = clamp(x, 0'f32, 1'f32)
func sq(x: float32): float32 {.inline.} = x*x
func white(x: float32): Vec3 {.inline.} = [x, x, x]
func lobe(cosine, spread: float32): float32 {.inline.} =
  let a = 1 + (1-min(1'f32, cosine))/spread
  1'f32/(a*a)
func softbox(s: Studio, r: Vec3, rough: float32): Vec3 =
  let w = 0.002'f32 + sq(rough)*0.12'f32
  let a = lobe(dot(r, s.keyDir), w+0.028'f32)
  let b = lobe(dot(r, s.rimDir), w+0.017'f32)
  let strip = lobe(1-sq(r[0]+0.83'f32)*2-sq(r[1]-0.27'f32)*0.1'f32, w+0.003'f32)
  let edge = lobe(1-sq(r[1]-0.05'f32)*2, w+0.002'f32)
  let env = s.fill*(0.14'f32+0.7'f32*sat(r[1]))
  env + (s.key*(a*4.5'f32+strip*0.85'f32) + s.rim*(b*6'f32+edge*0.45'f32))*(1-rough*0.65'f32)

func rand(seed: var uint32): float32 {.inline.} =
  seed = seed xor (seed shl 13)
  seed = seed xor (seed shr 17)
  seed = seed xor (seed shl 5)
  float32(seed shr 8)*(1'f32/16777216)

proc baseResponse*(m: Finish, n: Vec3, ndv, u, v: float32, tick: Tick): SurfaceResponse {.inline.} =
  ## Same finish defaults for traced samples and GPU vertex baking.
  var dye = mix(m.base, m.grazing, m.sheen*(1-ndv*ndv))
  var emission = m.glow
  if m.pigment != nil: m.pigment(u, v, tick, dye, emission)
  result = SurfaceResponse(
    dye: dye,
    emission: emission,
    opacity: 1-m.transmission,
    roughness: m.roughness,
    metal: m.metal,
    coat: m.coat,
    coatRoughness: m.coatRoughness,
    sheen: m.sheen,
    sunScatter: m.sunScatter,
    sss: m.sss,
    sssRadius: m.sssRadius,
    refract: m.refract,
    ior: (if m.ior >= 1'f32: m.ior else: 1.5'f32),
    abbe: m.abbe,
    filmThicknessNm: m.filmThicknessNm,
    filmIor: (if m.filmIor >= 1'f32: m.filmIor else: 1.38'f32),
    melanin: m.melanin,
    hemoglobin: m.hemoglobin,
    oxygenSat: (if m.oxygenSat > 0'f32: m.oxygenSat else: 0.75'f32),
    emitterKelvin: m.emitterKelvin,
    emitterDischarge: m.emitterDischarge,
    normal: Normal[World](n),
  )

func finishIsPlainValid(m: Finish): bool =
  let op = 1'f32 - m.transmission
  let ior = if m.ior >= 1'f32: m.ior else: 1.5'f32
  (op >= 0 and op <= 1) and
  (m.roughness >= 0 and m.roughness <= 1) and
  (m.metal >= 0 and m.metal <= 1) and
  (m.coat >= 0 and m.coat <= 1) and
  (m.coatRoughness >= 0 and m.coatRoughness <= 1) and
  (m.sunScatter >= 0 and m.sunScatter <= 1) and
  (m.sheen >= 0 and m.sheen <= 1) and
  (m.sss >= 0 and m.sss <= 1) and
  (m.refract >= 0 and m.refract <= 1) and
  isFinite(ior) and ior >= 1'f32 and
  isFinite(m.base) and isFinite(m.grazing) and isFinite(m.glow) and isFinite(m.sssRadius) and
  min(m.base[0], min(m.base[1], m.base[2])) >= 0 and
  min(m.grazing[0], min(m.grazing[1], m.grazing[2])) >= 0 and
  min(m.glow[0], min(m.glow[1], m.glow[2])) >= 0 and
  min(m.sssRadius[0], min(m.sssRadius[1], m.sssRadius[2])) >= 0

proc response(w: ptr Work, h: Hit, dir: Vec3, ndv: float32, skipRelief = false): SurfaceResponse =
  let m = w.scene.pieces[h.piece].finish
  let n = h.normal
  var surface = m.baseResponse(n, ndv, h.u, h.v, w.scene.tick)
  let hasShader = m.shader != nil or m.dermis != nil
  if hasShader:
    let inv = w.world.invPose[h.piece]
    let worldPt = Point[World](h.pos)
    # Borrow for this one sample. No shared reference counts in workers.
    template fit:untyped=w.scene.pieces[h.piece].anatomy
    let context = ShadingPoint(neckDye:m.neckDye,
      light:w.readings[][h.piece],
      anatomy:(if fit==nil:nil else:addr fit[]),
      position: worldPt, varying: h.varying, strain: h.strain,
      metric: h.metricAt(w.scene.pieces[h.piece].mesh),
      local: apply(inv, worldPt),
      normal: Normal[World](n),
      view: Direction[World](dir * -1'f32),
      worldToLocal: inv,
      pixelSpan:2*w.scale*abs(dot(h.pos-w.eye,w.forward))/float32(w.image.height),
      backFace:not h.frontFace,
      skipRelief:skipRelief,
      params: m.params,
      u: h.u, v: h.v, facing: ndv, tick: w.scene.tick,
    )
    if m.shader != nil: m.shader(context, surface)
    if m.dermis != nil: m.dermis(context, surface)
  var sn: Vec3
  if hasShader or m.pigment != nil or not w.plainValid[][h.piece]:
    if not (surface.opacity >= 0 and surface.opacity <= 1) or
       not (surface.roughness >= 0 and surface.roughness <= 1) or
       not (surface.metal >= 0 and surface.metal <= 1) or
       not (surface.coat >= 0 and surface.coat <= 1) or
       not (surface.coatRoughness >= 0 and surface.coatRoughness <= 1) or
       not (surface.sunScatter >= 0 and surface.sunScatter <= 1) or
       not (surface.sheen >= 0 and surface.sheen <= 1) or
       not (surface.sss >= 0 and surface.sss <= 1) or
       not (surface.refract >= 0 and surface.refract <= 1) or
       not isFinite(surface.ior) or surface.ior < 1'f32 or
       not isFinite(surface.dye) or not isFinite(surface.emission) or
       not isFinite(surface.sssRadius) or
       not isFinite(surface.shallowRadius) or
       not isFinite(surface.shallowShare) or
       min(surface.dye[0], min(surface.dye[1], surface.dye[2])) < 0 or
       min(surface.emission[0], min(surface.emission[1], surface.emission[2])) < 0 or
       min(surface.sssRadius[0], min(surface.sssRadius[1], surface.sssRadius[2])) < 0:
      raise newException(ValueError, "Invalid shader output")
    for k in 0..2:
      if surface.shallowShare[k] notin 0'f32..1'f32 or surface.shallowRadius[k]<0 or
          (surface.shallowShare[k]>0 and (surface.shallowRadius[k]<=0 or surface.sssRadius[k]<=0)):
        raise newException(ValueError,"Invalid scattering profile")
    sn = surface.normal.rawVec3
    let snLen = length(sn)
    if not isFinite(sn) or snLen < 1e-6'f32:
      raise newException(ValueError, "Invalid shader normal")
    sn = sn * (1'f32 / snLen)
  else:
    sn = n
  # Keep micro-relief normals safely inside the geometric and view-facing hemisphere.
  let gn = h.geomNormal
  if dot(sn, gn) < 0.08'f32:
    sn = unit(sn + gn * (0.08'f32 - dot(sn, gn)))
  let view = dir * -1'f32
  let snv = dot(sn, view)
  if snv < 0.002'f32:
    sn = unit(sn + view * (0.002'f32 - snv))
  when not defined(sculptPristine):
    # Past the edge of a crest the smoothed normal faces away. Bend it to the surface,
    # or its mirror ray goes into the ground and leaves a black line.
    let gv = dot(gn, view)
    let nv = dot(sn, view)
    if surface.refract <= 0 and gv > 1e-4'f32 and nv < 0.5'f32 * gv:
      sn = unit(sn + gn * (0.5'f32 - nv / gv))
  surface.normal = Normal[World](sn)
  surface

include ./transport
# The core build also exports complete GLSL for offline validation.
const cornealBody* = hitBody(cornealWeight)
include ./spectral_transport

func makeSun*(dir: Vec3, energy: Vec3, diameterDeg = 0.53'f32): Sun =
  ## Build a distant solar disc from a raw direction vector, irradiance energy,
  ## and apparent angular diameter in degrees (default 0.53 deg = Earth's sun).
  sunlight(Direction[World](dir), energy, degrees(diameterDeg))

func hasMist*(a: Atmosphere): bool {.inline.} =
  ## True when `a` has a bounded mist grid configured (ergonomic alias for `bounded`).
  a.bounded

func packMaterial*(surface:SurfaceResponse,piece:int):PrimaryMaterial =
  ## Shared std430 response for centre samples and GPU vertex interpolation.
  let lobes=makeBsdf(surface)
  template lane(rgb,w:untyped):Vec4=[rgb[0],rgb[1],rgb[2],float32(w)]
  let n=surface.normal.rawVec3
  let c=surface.dye
  let e=surface.emission
  result=PrimaryMaterial(dyeRough:[c[0],c[1],c[2],surface.roughness],
    normalPiece:[n[0],n[1],n[2],float32(piece+1)],
    emissionMetal:[e[0],e[1],e[2],surface.metal],
    coatSheenSss:[surface.coat,surface.coatRoughness,surface.sheen,float32(lobes.sss)],
    deepF0:lane(surface.sssRadius,lobes.dielectricF0),
    shallowSun:lane(surface.shallowRadius,surface.sunScatter),
    shareOpacity:lane(surface.shallowShare,surface.opacity))

proc radiance(w: ptr Work, h: Hit, dir: Vec3, seed: var uint32, opacity: var float32): Vec3 =
  let gn = h.normal
  let gndv = sat(-dot(dir, gn))
  template sky: untyped = w.sky
  let surface = w.response(h, dir, gndv)
  let dye = surface.dye
  let emission = surface.emission
  opacity = surface.opacity
  if opacity == 0: return default(Vec3)
  let n = surface.normal.rawVec3
  let ndv = sat(-dot(dir, n))
  let rough = surface.roughness
  let metal = surface.metal
  let reflection = dir+n*(2*ndv)
  let origin = h.pos+h.geomNormal*0.00032'f32
  let edge = sq(1-ndv)
  let f0 = mix(white(0.045), dye, metal)
  let fresnel = mix(f0, white(1), edge*edge*(1-ndv))
  var direct = sky.fill*(0.22'f32+0.13'f32*n[1])
  var spec = softbox(sky, reflection, rough)
  var coatSpec = if surface.coat > 0: softbox(sky, reflection, surface.coatRoughness) else: default(Vec3)
  let bounce = w.world.trace(origin, reflection, 0.00035, 80)
  if bounce.piece >= 0:
    let other = w.scene.pieces[bounce.piece].finish
    let light = sat(dot(bounce.normal, sky.keyDir))
    let reflectedSurface = if sky.shadeReflections:
                             w.response(bounce, reflection, sat(-dot(reflection, bounce.normal)))
                           else:
                             SurfaceResponse(dye: other.base, emission: other.glow, opacity: 1,
                               roughness: other.roughness, metal: other.metal,
                               coat: other.coat, coatRoughness: other.coatRoughness,
                               normal: Normal[World](bounce.normal))
    let reflected = reflectedSurface.emission +
      had(reflectedSurface.dye, sky.fill*0.4'f32+sky.key*(light*0.23'f32))
    spec = mix(spec, reflected, (0.94'f32-0.25'f32*rough)*reflectedSurface.opacity)
    if surface.coat > 0:
      coatSpec = mix(coatSpec, reflected, (0.96'f32-0.25'f32*surface.coatRoughness)*reflectedSurface.opacity)
    let visibility = 0.55'f32+0.45'f32*sat(bounce.dist*2)
    direct = direct*(if reflectedSurface.opacity == 1: visibility else:
      1-(1-visibility)*reflectedSurface.opacity)
  if sky.contactRange > 0:
    # Cosine-weighted ambient visibility. Fade the occluder out with distance.
    let azimuth = Turn*rand(seed)
    let y = 2*rand(seed)-1
    let r = sqrt(max(0'f32,1-y*y))
    let trial = n+vec3(cos(azimuth)*r,y,sin(azimuth)*r)
    let far = sky.contactRange
    if dot(trial,trial)>0.000001 and far>0.00035:
      let cover = w.world.traceShadow(origin,unit(trial),0.00035,far)
      if cover.piece >= 0: direct = direct*(0.12'f32+0.88'f32*ease(0,far,cover.dist))
  if sky.roughnessAttenuation:
    spec = spec*(1-0.93'f32*rough*rough)
  for k in 0..1:
    let axis = if k == 0: sky.keyDir else: sky.rimDir
    let intensity = if k == 0: sky.key else: sky.rim
    let nl = dot(n, axis)
    if nl > 0:
      let jitter = vec3(rand(seed)-0.5'f32, rand(seed)-0.5'f32, rand(seed)-0.5'f32)*(if k == 0 and sky.keySpread > 0: sky.keySpread else: 0.085'f32)
      let visible = if w.world.blocked(origin, axis+jitter, 80): 0.045'f32 else: 1'f32
      direct = direct+intensity*(nl*visible)
  if sky.power != vec3(0, 0, 0):
    let v = sky.bulb-h.pos
    let d2 = dot(v, v)
    if d2 > 0.095'f32:
      let invDist = 1'f32/sqrt(d2)
      let facing = abs(dot(v, n))*invDist
      direct = direct + sky.power*((0.15'f32+facing)/(0.28'f32+d2))
  let diffuse = had(dye, direct)*(0.9'f32-0.78'f32*metal)
  var baseRgb = diffuse + had(spec, fresnel)
  if surface.coat > 0:
    let fc = 0.04'f32 + 0.96'f32*edge*edge*(1-ndv)
    baseRgb = baseRgb*(1 - surface.coat*fc) + coatSpec*(surface.coat*fc)
  result = baseRgb + emission
  if surface.cornealF0>0 and sky.catchlight.radius>0:
    result=result+w.catchlightAt(h,dir * -1'f32,surface)
  if sky.air.lit:
    result = result + w.localLight(h, n, dir * -1'f32, makeBsdf(surface))

proc paintRows(w: ptr Work) =
  let width = w.image.width.int
  let height = w.image.height.int
  let ratio = width.float32 / height.float32
  template sky: untyped = w.sky
  let camera = w.scene.camera
  let focal = if sky.focus > 0: sky.focus else: length(camera.eye-camera.target)
  let invFocal = 1'f32 / focal
  # Dust that hides a tower at three hundred metres hides the edge of the sun.
  let sunShare = when defined(sculptPristine): 1'f32 else: 1-clamp((sky.extinction[1]-0.006'f32)/0.008'f32,0'f32,1'f32)
  let useMultiLens = sky.opticalLens.surfaces.len > 0 and sky.opticalLens.focalLengthMm > 0'f32
  let gateH = if sky.sensorHeightMm > 0'f32: sky.sensorHeightMm else: 24.0'f32
  let sensorZ = if useMultiLens: sensorZForFocus(sky.opticalLens, focal * 1000.0'f32) else: 0'f32
  let rearPupilR = if useMultiLens: sky.opticalLens.surfaces[^1].apertureRadiusMm else: 0'f32
  let disk = (sky.stratifyLens and w.spp > 1 and sky.aperture > 0) or (useMultiLens and w.spp > 1)
  let limit = if sky.maxLayers == 0: 12 else: sky.maxLayers
  while true:
    let y = w.nextRow[].fetchAdd(1, moRelaxed)
    if y >= height: break
    let v = 1'f32 - (2'f32 * y.float32 + 1'f32) / height.float32
    if w.primary != nil:
      let dy = v
      var x0 = 0
      while x0 < width:
        let lanes = min(8, width - x0)
        var o8, d8: array[8, Vec3]
        var near8, far8: array[8, float32]
        var valid8: array[8, cint]
        for k in 0..<lanes:
          let x = x0 + k
          let dx = (float32(2*x+1) / width.float32 - 1'f32) * ratio
          let d = unit(w.forward + (w.right * dx + w.up * dy) * w.scale)
          let z = dot(d, w.forward)
          o8[k] = w.eye
          d8[k] = d
          near8[k] = camera.nearM / z
          far8[k] = camera.farM / z
          valid8[k] = -1'i32
        let hits8 = w.world.trace8(o8, d8, near8, far8, valid8)
        for k in 0..<lanes:
          let hit = hits8[k]
          if hit.piece >= 0:
            let m = w.scene.pieces[hit.piece].finish
            if m.program.glsl == nil and (m.shader != nil or m.pigment != nil or m.dermis != nil):
              let surface = w.response(hit, d8[k], sat(-dot(hit.normal, d8[k])))
              w.primary[][y*width + x0 + k] = surface.packMaterial(hit.piece)
        x0 += 8
      continue

    var x0 = 0
    while x0 < width:
      let lanes = min(8, width - x0)
      var seeds, qmcSx, qmcSy: array[8, uint32]
      var uArr, falloffArr, spinArr, offsetArr, invArr: array[8, float32]
      var bgArr, sums, albedos, normals: array[8, Vec3]
      var refineArr: array[8, bool]
      var raysArr, validLens: array[8, int]
      var maxSamples = 0
      for k in 0..<lanes:
        let x = x0 + k
        let i = y * width + x
        seeds[k] = (uint32(i) + 1'u32 + w.salt) * 2654435761'u32
        let u = (2'f32 * x.float32 + 1'f32) / width.float32 - 1'f32
        uArr[k] = u
        bgArr[k] = mix(sky.zenith, sky.horizon, sat(0.61'f32 - 0.53'f32*v + 0.15'f32*u))
        falloffArr[k] = 1'f32 - sky.vignette * sat(0.58'f32 * (u*u + v*v))
        qmcSx[k] = pixelScrambleSeed(uint32(x), uint32(y), 0'u32, w.salt)
        qmcSy[k] = pixelScrambleSeed(uint32(x), uint32(y), 1'u32, w.salt)
        # Refine marked subjects before tracing. The budget never depends on
        # which material a random ray happened to hit. Overlaps cost only once.
        var refine = false
        if w.spp == 1 and not useMultiLens:
          for disc in sky.detailDiscs:
            if sq(u*ratio - disc.x) + sq(v - disc.y) <= sq(disc.radius):
              refine = true
              break
        refineArr[k] = refine
        let rays = if refine: 4 else: w.spp
        raysArr[k] = rays
        invArr[k] = 1'f32 / rays.float32
        spinArr[k] = if disk: rand(seeds[k]) else: 0'f32
        offsetArr[k] = if disk: rand(seeds[k]) else: 0'f32
        let total = rays + ord(disk)
        if total > maxSamples: maxSamples = total

      for sample in 0..<maxSamples:
        var o8, d8: array[8, Vec3]
        var near8, far8, z8, lensTrans8: array[8, float32]
        var valid8: array[8, cint]
        for k in 0..<lanes:
          if sample >= raysArr[k] + ord(disk): continue
          let refine = refineArr[k]
          let u = uArr[k]
          let jx = if refine: 0.5'f32*float32(sample mod 2)-0.25'f32 elif sample == 0: 0'f32 else: sobolSample(uint32(sample), 0, qmcSx[k]) - 0.5'f32
          let jy = if refine: 0.5'f32*float32(sample div 2)-0.25'f32 elif sample == 0: 0'f32 else: sobolSample(uint32(sample), 1, qmcSy[k]) - 0.5'f32
          var eye = w.eye
          var d: Vec3
          var lensTrans = 1.0'f32
          if useMultiLens and sample > 0:
            let sxMm = -(u * ratio + jx * 2.0'f32 / height.float32) * (gateH * 0.5'f32)
            let syMm = -(v + jy * 2.0'f32 / height.float32) * (gateH * 0.5'f32)
            let pr = rearPupilR * sqrt(rand(seeds[k]))
            let pa = Turn * rand(seeds[k])
            let pxMm = pr * cos(pa)
            let pyMm = pr * sin(pa)
            let lamNm = if sky.spectral: 380.0'f32 + rand(seeds[k]) * 400.0'f32 else: 587.56'f32
            let lRay = traceFromSensor(sky.opticalLens, [sxMm, syMm, sensorZ],
                                       [pxMm - sxMm, pyMm - syMm, -sensorZ], lamNm)
            if not lRay.valid:
              # Physically clipped by mechanical barrel or diaphragm blade (cat's-eye vignetting!)
              inc validLens[k]
              continue
            # Boost by rear-pupil vs stop-area ratio so natural exposure matches thin lens
            let stopR = max(1.0'f32, sky.opticalLens.stopRadiusMm)
            lensTrans = lRay.weight * min(4.0'f32, (rearPupilR * rearPupilR) / (stopR * stopR))
            let oM = lRay.originMm * 0.001'f32
            eye = w.eye + w.right * oM[0] + w.up * oM[1] + w.forward * oM[2]
            d = unit(w.right * lRay.dir[0] + w.up * lRay.dir[1] + w.forward * lRay.dir[2])
          else:
            # Rotate an equal-area spiral per pixel, independently of the shader RNG.
            let radius = if w.spp==1 and sky.samplePupilOnce and not useMultiLens:
                           sky.aperture*sqrt(rand(seeds[k]))
                         elif sample == 0: 0'f32
                         elif disk: sky.aperture*sqrt((sample.float32-1+offsetArr[k])*invArr[k])
                         else: sky.aperture*sqrt(rand(seeds[k]))
            let angle = if disk: Turn*(spinArr[k]+0.381966011'f32*sample.float32) else: Turn*rand(seeds[k])
            let px = if sky.apertureAspect > 0.0'f32 and sky.apertureAspect != 1.0'f32:
                       cos(angle) * sky.apertureAspect
                     else:
                       cos(angle)
            let lens = (w.right*px+w.up*sin(angle))*radius
            eye = w.eye+lens
            let dx = u*ratio+jx*2/height.float32
            let dy = v+jy*2/height.float32
            d = unit(w.forward+(w.right*dx+w.up*dy)*w.scale-lens*invFocal)
          let z = dot(d, w.forward)
          if z <= 1e-5'f32: continue
          o8[k] = eye
          d8[k] = d
          z8[k] = z
          near8[k] = camera.nearM / z
          far8[k] = camera.farM / z
          lensTrans8[k] = lensTrans
          valid8[k] = -1'i32

        let hits8 = w.world.trace8(o8, d8, near8, far8, valid8)
        for k in 0..<lanes:
          if valid8[k] == 0: continue
          let x = x0 + k
          let i = y * width + x
          let eye = o8[k]
          let d = d8[k]
          let z = z8[k]
          let farDist = far8[k]
          var first = farDist
          let backdrop = if sky.environment == nil: bgArr[k]
                         else: sky.skyAt(Point[World](eye), Direction[World](d), w.scene.tick)
          var near = near8[k]
          var weight = 1'f32
          var color: Vec3
          for layer in 0..<limit:
            let h = if layer == 0: hits8[k] else: w.world.trace(eye, d, near, farDist)
            if layer == 0 and h.piece >= 0: first = h.dist
            let segFar = if h.piece < 0: farDist else: h.dist
            if sky.volumes.len > 0:
              let volSeg = integrateVolumeStack(sky.volumes, w.world, eye, d, near, segFar,
                                                w.scene.tick, sky.sun.axis, sky.sun.energy,
                                                backdrop * 0.08'f32, seeds[k])
              color = color + volSeg.radiance * weight
              weight *= volSeg.transmittance
              if weight < 0.0001'f32: break
            if w.grid[].occupied:
              let segment = w.grid[].integrate(eye,d,near,segFar)
              color = color + segment.radiance*weight
              weight *= segment.transmission
            if h.piece == -1: break
            var opacity: float32
            var rgb: Vec3
            if sky.useMeshLights:
              let surface = w.response(h,d,sat(-dot(h.normal,d)))
              opacity = surface.opacity
              var reflection:Vec3
              if surface.cornealF0>0 and sky.catchlight.radius>0:
                reflection=w.catchlightAt(h,d * -1'f32,surface)
              if w.guides != nil and not (disk and sample == 0):
                let f = weight*opacity
                for channel in 0..2:
                  # Supply the deterministic reflection edge to the denoiser.
                  let r=reflection[channel]
                  albedos[k][channel] += sat((surface.dye[channel]+r)/(1+r))*f
                  normals[k][channel] += surface.normal.rawVec3[channel]*f
              rgb = if sky.spectral: transportSpectral(w,h,d,seeds[k],surface)
                    else: transport(w,h,d,seeds[k],surface)
              rgb=rgb+reflection
            else:
              rgb = radiance(w,h,d,seeds[k],opacity)
            if sample == 0 and opacity > 0 and w.image.labels[i] == 0:
              w.image.labels[i] = uint32(h.piece+1)
              w.image.depthM[i] = h.dist*z
            if sky.openAir.hazy:
              rgb = sky.openAir.hazed(rgb, sky.environment, Point[World](eye), d, h.dist, sky.hazeStart, w.scene.tick)
            elif sky.extinction != default(Vec3):
              let path = max(0'f32, h.dist-sky.hazeStart)
              for ch in 0..2:
                rgb[ch] = backdrop[ch]+(rgb[ch]-backdrop[ch])*exp(-sky.extinction[ch]*path)
            color = color + rgb*(opacity*weight)
            weight *= 1-opacity
            if weight < 0.0001: break
            near = h.dist + max(0.000002'f32, h.dist*0.000001'f32)
            if near >= farDist: break
          if weight > 0:
            let behind = if sky.backplate == nil: backdrop+sky.sun.disc(d)*sunShare
                         elif sky.backplate.width == width: sky.backplate.pixels[i]
                         else: sky.backplate.pixels[(y div 2)*sky.backplate.width + x div 2]
            color = color + behind*weight
          if disk and sample == 0: continue
          if sky.filterRay != nil:
            sky.filterRay(Point[World](eye),Direction[World](d),metres(first),w.scene.tick,color)
            if not isFinite(color) or min(color[0],min(color[1],color[2])) < 0:
              raise newException(ValueError,"Invalid camera filter response")
          sums[k] = sums[k] + color * lensTrans8[k]
          inc validLens[k]

      for k in 0..<lanes:
        let i = y * width + x0 + k
        let rgb = sums[k] * (invArr[k] * falloffArr[k] * sky.exposure)
        if w.guides != nil:
          w.guides.albedo[i] = albedos[k] * invArr[k]
          w.guides.normal[i] = normals[k] * invArr[k]
        w.image.rgba[i] = [rgb[0], rgb[1], rgb[2], 1'f32]
      x0 += 8

proc paint(w: ptr Work) {.thread.} =
  try:
    paintRows(w)
  except ValueError as problem:
    w.failed = true
    for i in 0..<min(w.detail.high,problem.msg.len):w.detail[i]=problem.msg[i]

const
  glowReach* = when defined(sculptPristine): 2 else: 3  ## Glow filter half width, in blur radii.
  glowLimit* = when defined(sculptPristine): Inf.float32 else: 400'f32
    ## Brightest light that feeds the glow. The sun's disc is hundreds of times
    ## past it, enough to turn any filter's faint edge into a visible square.

func glowTaps*(radius: int): array[8*glowReach+1, float32] =
  ## Half of one glow blur, normalized. The GPU's finisher bakes in the same numbers.
  var norm = 0'f32
  for k in 0..glowReach*radius:
    result[k] = exp(-0.5'f32*sq(float32(k)/float32(radius)))
    when glowReach > 2: result[k] -= exp(-0.5'f32*sq(float32(glowReach)))  # Fade out fully.
    norm += result[k]*(if k == 0: 1'f32 else: 2'f32)
  for k in 0..glowReach*radius: result[k] /= norm

proc develop*(image: var Image, bloom: float32, film = fmAcesLegacy,
              halation = 0'f32, grain = 0'f32, grainSeed = 0'u32,
              gradeActive = false,
              gradeLift = default(Vec3),
              gradeGamma = vec3(1'f32, 1'f32, 1'f32),
              gradeGain = vec3(1'f32, 1'f32, 1'f32),
              gradeContrast = 1'f32,
              gradeSaturation = 1'f32,
              bloomThreshold = 0.95'f32) =
  ## Wide multi-scale glow + optional native linear color grade, optical red-orange film
  ## halation, display transform (AgX or legacy ACES), and photon-shot-coupled grain. Precedes sRGB export.
  let w = image.width.int
  let h = image.height.int
  if w <= 0 or h <= 0 or w*h != image.rgba.len or not isFinite(bloom) or bloom < 0 or
     not isFinite(halation) or halation < 0 or not isFinite(grain) or grain < 0 or
     not isFinite(bloomThreshold) or bloomThreshold < 0:
    raise newException(ValueError, "Invalid HDR image, bloom, halation or grain")
  let pixels = cast[ptr UncheckedArray[Vec4]](addr image.rgba[0])
  if gradeActive:
    if not isFinite(gradeLift) or not isFinite(gradeGamma) or not isFinite(gradeGain) or
       not isFinite(gradeContrast) or not isFinite(gradeSaturation):
      raise newException(ValueError, "Nonfinite native color grade parameter")
    let gContrast = if gradeContrast > 0'f32: gradeContrast else: 1'f32
    let gSat = if gradeSaturation >= 0'f32: gradeSaturation else: 1'f32
    let invG = [
      1'f32 / max((if gradeGamma[0] > 0'f32: gradeGamma[0] else: 1'f32), 0.05'f32),
      1'f32 / max((if gradeGamma[1] > 0'f32: gradeGamma[1] else: 1'f32), 0.05'f32),
      1'f32 / max((if gradeGamma[2] > 0'f32: gradeGamma[2] else: 1'f32), 0.05'f32),
    ]
    let doInvG = invG != [1'f32, 1'f32, 1'f32]
    let doContrast = gContrast != 1'f32
    let doSat = gSat != 1'f32
    acrossRows(h, proc(first, past: int) {.gcsafe, raises: [ValueError].} =
      for i in first*w..<past*w:
        template c: untyped = pixels[i]
        for k in 0..2:
          if not isFinite(c[k]): raise newException(ValueError, "Nonfinite radiance")
          var v = max(0'f32, max(0'f32, c[k]) * gradeGain[k] + gradeLift[k])
          if doInvG and v > 0'f32: v = pow(v, invG[k])
          if doContrast and v > 0'f32: v = 0.18'f32 * pow(v * (1'f32 / 0.18'f32), gContrast)
          c[k] = v
        if doSat:
          let lum = 0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]
          for k in 0..2:
            c[k] = max(0'f32, lum + gSat * (c[k] - lum)))
  let glowThresh = if bloomThreshold > 0'f32: bloomThreshold else: 0.95'f32
  let a = (w+3) div 4
  let b = (h+3) div 4
  if bloom > 0'f32 or halation > 0'f32:
    var light = newSeq[Vec3](a*b)
    var tmp = newSeq[Vec3](a*b)
    for i, c in image.rgba:
      let j = (i div w div 4)*a + (i mod w div 4)
      for k in 0..2: light[j][k] += min(max(c[k]-glowThresh, 0'f32), glowLimit)/16
    for radius in [1, 3, 8]:
      # Dense, normalized taps avoid a visible checkerboard around bright points.
      let taps = glowTaps(radius)
      for pass in 0..1:
        for y in 0..<b:
          for x in 0..<a:
            var acc: Vec3
            for k in -glowReach*radius..glowReach*radius:
              let xx = if pass == 0: clamp(x+k, 0, a-1) else: x
              let yy = if pass == 1: clamp(y+k, 0, b-1) else: y
              acc = acc+light[yy*a+xx]*taps[abs(k)]
            tmp[y*a+x] = acc
        swap(tmp, light)
      let halScale = if radius == 3: halation * 0.55'f32
                     elif radius == 8: halation * 0.45'f32
                     else: 0'f32
      let shine = addr light
      acrossRows(h, proc(first, past: int) {.gcsafe, raises: [ValueError].} =
        template light: untyped = shine[]
        for i in first*w..<past*w:
          template c: untyped = pixels[i]
          let px = i mod w
          let py = i div w
          let x = px div 4
          let y = py div 4
          let tx = float32(px mod 4)*0.25'f32
          let ty = float32(py mod 4)*0.25'f32
          let x1 = min(a-1, x+1)
          let y1 = min(b-1, y+1)
          let glow = mix(mix(light[y*a+x], light[y*a+x1], tx), mix(light[y1*a+x], light[y1*a+x1], tx), ty)
          if bloom > 0'f32:
            for k in 0..2: c[k] += glow[k]*bloom
          if halScale > 0'f32:
            # Physical film-base halation scatters warm red-orange primarily into the dark halo
            # adjacent to overexposed highlights (attenuated inside the bright core so white cores stay pure).
            let coreLum = 0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]
            let haloMask = 1.0'f32 / (1.0'f32 + coreLum * 0.65'f32)
            let lum = (0.2126'f32 * glow[0] + 0.7152'f32 * glow[1] + 0.0722'f32 * glow[2]) * haloMask
            c[0] += lum * halScale * 1.00'f32
            c[1] += lum * halScale * 0.28'f32
            c[2] += lum * halScale * 0.05'f32)
  acrossRows(h, proc(first, past: int) {.gcsafe, raises: [ValueError].} =
    for i in first*w..<past*w:
      template c: untyped = pixels[i]
      for k in 0..2:
        if not isFinite(c[k]): raise newException(ValueError, "Nonfinite radiance")
      let mapped =
        case film
        of fmAcesLegacy:
          legacyAcesTonemap([c[0], c[1], c[2]])
        of fmAgX:
          agxTonemap([c[0], c[1], c[2]], contrast = 1.28'f32, saturation = 1.28'f32, exposureScale = 1.48'f32)
        of fmAgXPunchy:
          agxTonemap([c[0], c[1], c[2]], contrast = 1.36'f32, saturation = 1.35'f32, exposureScale = 1.56'f32)
      if grain > 0'f32:
        var gSeed = (uint32(i) + 1'u32) * 747796405'u32 xor (grainSeed * 2891336453'u32 + 0x9e3779b9'u32)
        let gNorm = (rand(gSeed) + rand(gSeed) - 1.0'f32) # triangular zero-mean in [-1, 1]
        let lum = clamp(0.2126'f32 * mapped[0] + 0.7152'f32 * mapped[1] + 0.0722'f32 * mapped[2], 0'f32, 1'f32)
        let amp = grain * sqrt(max(0'f32, lum * (1'f32 - lum))) * 2.0'f32
        for k in 0..2:
          c[k] = sat(mapped[k] + gNorm * amp)
      else:
        for k in 0..2: c[k] = mapped[k])

proc lightAt(scene:Sculpture,sky:Studio,world:ptr WorldMesh,
             lights:openArray[EmitterTriangle],meter:LightMeter):LightReading =
  ## A deterministic incident-light estimate shared by every point on a
  ## metered piece. Scene units, independent of camera, exposure and film.
  let origin=meter.position.rawVec3
  let aim=unit(meter.forward.rawVec3)
  result.valid=true
  template sample(direction:Vec3,energy:float32) =
    block:
      let ray=direction
      let weight=max(0'f32,dot(aim,ray))*max(0'f32,energy)
      result.level+=weight
      result.moment=result.moment+ray*weight
  if sky.useMeshLights:
    if sky.sun.solidAngle>0 and (world==nil or not world.blocked(origin,sky.sun.axis,1e20)):
      # sunlight converts plane irradiance to an integral over the disc.
      # Undo that conversion before using its centre as a single direction.
      let projected=1'f32-0.5'f32*sky.sun.oneMinusCos
      sample(sky.sun.axis,float32(emitterLuminance(sky.sun.energy))*projected)
    # Three symmetric quadrature points per triangle. Clamp close sources
    # to the projected hemisphere. Occlusion here treats glass as opaque.
    for light in lights:
      let area=float32(1/light.invArea)
      for uv in [(1'f32,1'f32),(4'f32,1'f32),(1'f32,4'f32)]:
        let delta=light.p-origin+(light.edgeU*uv[0]+light.edgeV*uv[1])*(1'f32/6)
        let dist=length(delta)
        if dist<=0.001:continue
        let toward=delta*(1'f32/dist)
        if dot(aim,toward)<=0 or (world!=nil and world.blocked(origin,toward,dist-0.0005)):continue
        let omega=min(PI.float32,area*abs(dot(toward,light.normal))/(dist*dist))
        sample(toward,float32(light.density)*omega/3)
    if sky.bounceSky:
      # Broad ambient return, approximated by the radiance along the axis.
      let ambient=sky.skyAt(meter.position,Direction[World](aim),scene.tick)
      result.level+=max(0'f32,PI.float32*float32(emitterLuminance(ambient)))
  else:
    sample(sky.keyDir,float32(emitterLuminance(sky.key)))
    sample(sky.rimDir,float32(emitterLuminance(sky.rim)))
    result.level+=max(0'f32,float32(emitterLuminance(sky.fill)))
  # Without a world the lamps count unshadowed, like the panels above.
  if world!=nil or not defined(sculptPristine):
    for lamp in sky.air.illumination(world,Hit(pos:origin,geomNormal:aim)):
      sample(lamp.direction,float32(emitterLuminance(lamp.radiance)))
  if result.level>0:result.moment=result.moment*(1'f32/result.level)

proc unshadowedReading*(scene:Sculpture,sky:Studio,meter:LightMeter):LightReading =
  ## Preview metering without building a second CPU acceleration structure.
  lightAt(scene,sky,nil,emitters(scene),meter)

proc renderSensor(scene: var Sculpture, width, height: int, sky: Studio, spp = 4, workers = 12,
             linear = false, salt = 0'u32, guides: ptr Guides = nil, allowHalfPlate = false,
             primary:ptr seq[PrimaryMaterial] = nil): Image =
  if width < 1 or height < 1 or width > 16384 or height > 16384 or
      width*height > 16777216 or spp notin 1..1024 or workers notin 1..64:
    raise newException(ValueError, "Render budget exceeded or invalid dimensions")
  # A 2x capture accepts either a full sensor plate or a delivery-size plate.
  if sky.backplate != nil and (sky.backplate.width != width or sky.backplate.height != height) and
      not (allowHalfPlate and sky.backplate.width*2 == width and sky.backplate.height*2 == height):
    raise newException(ValueError,"Match the backplate to the camera gate")
  if sky.diffuseBounces notin 0..8: raise newException(ValueError, "Expected 0..8 diffuse bounces")
  if (sky.sun.solidAngle > 0 or sky.bounceSky or guides != nil) and not sky.useMeshLights:
    raise newException(ValueError,"Sun, sky transport and guides require meshLights")
  if sky.bounceSky and (sky.environment == nil or sky.diffuseBounces < 1):
    raise newException(ValueError,"Sky transport requires an environment and one or more bounces")
  if guides != nil:
    guides.albedo.setLen(width*height)
    guides.normal.setLen(width*height)
  if sky.maxLayers notin 0..64: raise newException(ValueError, "Expected up to 64 layers")
  for k in [sky.extinction[0], sky.extinction[1], sky.extinction[2], sky.contactRange, sky.keySpread, sky.hazeStart, sky.aperture, sky.apertureAspect, sky.focus, sky.exposure, sky.bloom, sky.vignette, sky.gradeBloomThreshold]:
    if not isFinite(k) or k < 0: raise newException(ValueError, "Invalid lens or exposure")
  if sky.gradeActive:
    if not isFinite(sky.gradeLift) or not isFinite(sky.gradeGamma) or not isFinite(sky.gradeGain) or
       not isFinite(sky.gradeContrast) or not isFinite(sky.gradeSaturation) or
       min(sky.gradeGain[0], min(sky.gradeGain[1], sky.gradeGain[2])) < 0'f32:
      raise newException(ValueError, "Invalid studio color grade")
  for c in [sky.zenith, sky.horizon, sky.key, sky.fill, sky.rim, sky.bulb, sky.power, sky.keyDir, sky.rimDir]:
    if not isFinite(c): raise newException(ValueError, "Nonfinite studio parameter")
  if sky.vignette > 1 or scene.camera.nearM <= 0 or scene.camera.farM <= scene.camera.nearM or
      scene.camera.vfovRad <= 0 or scene.camera.vfovRad >= Turn/2:
    raise newException(ValueError, "Invalid camera or vignette")
  let basis = cameraBasis(scene.camera)
  if basis.issues.len > 0: raise newException(ValueError, basis.issues[0].message)
  var world = if scene.pieces.len == 0 and (sky.air.bounded or sky.environment != nil or sky.backplate != nil): WorldMesh() else: buildAuto(scene)
  defer: world.close()
  result = Image(width:width.int32,height:height.int32)
  if primary!=nil:
    primary[]=newSeq[PrimaryMaterial](width*height)
  else:
    result.rgba.setLen(width*height)
    result.depthM.setLen(width*height)
    result.labels.setLen(width*height)
  var grid = sky.air.bake(addr world, scene.tick)
  let airLight = when defined(sculptPristine): (toward: sky.keyDir, energy: sky.key) else: sky.airSun
  if grid.occupied and sky.air.sunScatter > 0 and airLight.energy != default(Vec3):
    let sunScale = sky.air.sunScatter * sky.air.albedo * (0.25'f32 / float32(PI))
    grid.lightFromSun(Direction[World](airLight.toward), airLight.energy * sunScale, addr world)
  var lights: seq[EmitterTriangle]
  if sky.useMeshLights: lights = emitters(scene)
  var readings=newSeq[LightReading](scene.pieces.len)
  for index,piece in scene.pieces:
    if piece.meter.forward.rawVec3!=default(Vec3):
      readings[index]=lightAt(scene,sky,addr world,lights,piece.meter)
  var shadowKinds = newSeq[ShadowKind](scene.pieces.len)
  var shadowTrans = newSeq[float32](scene.pieces.len)
  var plainValid = newSeq[bool](scene.pieces.len)
  var allOpaqueShadow = true
  for index, piece in scene.pieces:
    let m = piece.finish
    plainValid[index] = m.shader == nil and m.dermis == nil and m.pigment == nil and finishIsPlainValid(m)
    let dynamicOpacity = m.dermis != nil or (m.shader != nil and (m.program.glsl == nil or m.program.writesOpacity))
    if m.unseen:
      shadowKinds[index] = skDynamic
      allOpaqueShadow = false
    elif dynamicOpacity:
      shadowKinds[index] = skDynamic
      allOpaqueShadow = false
    elif m.refract > 0'f32 and m.transmission == 0'f32:
      shadowKinds[index] = skRefract
      let ior = if m.ior >= 1'f32: m.ior else: 1.5'f32
      let r0 = (ior - 1'f32) / (ior + 1'f32)
      shadowTrans[index] = m.refract * (1'f32 - r0 * r0)
      allOpaqueShadow = false
    elif m.transmission > 0'f32:
      shadowKinds[index] = skConstTrans
      shadowTrans[index] = m.transmission
      allOpaqueShadow = false
    else:
      shadowKinds[index] = skOpaque
  var nextRow: Atomic[int]
  nextRow.store(0, moRelaxed)
  var work = newSeq[Work](workers)
  var pool = newSeq[Thread[ptr Work]](workers)
  for i in 0..<workers:
    work[i] = Work(primary:primary,grid: addr grid, guides: guides, readings:addr readings,
      shadowKinds: addr shadowKinds, shadowTrans: addr shadowTrans, plainValid: addr plainValid,
      nextRow: addr nextRow, allOpaqueShadow: allOpaqueShadow,
      sources: addr lights, world: addr world, scene: addr scene, image: addr result, sky: sky,
      eye: scene.camera.eye.rawVec3, forward: basis.value.forward.rawVec3,
      up: basis.value.correctedUp.rawVec3, right: basis.value.right.rawVec3,
      scale: tan(scene.camera.vfovRad*0.5'f32), salt: salt, row: i, stride: workers, spp: spp)
  var active = 0
  try:
    for i in 0..<workers:
      createThread(pool[i], paint, addr work[i])
      inc active
  finally:
    for i in 0..<active: joinThread(pool[i])
  for worker in work:
    if worker.failed:
      var reason="Render failed at tick " & $int64(scene.tick) & " in worker " & $worker.row & ": "
      for c in worker.detail:
        if c=='\0':break
        reason.add c
      raise newException(ValueError,reason)
  if primary==nil and not linear:
    result.develop(sky.bloom, film = sky.film, halation = sky.halation,
                   grain = sky.grain, grainSeed = uint32(scene.tick),
                   gradeActive = sky.gradeActive, gradeLift = sky.gradeLift,
                   gradeGamma = sky.gradeGamma, gradeGain = sky.gradeGain,
                   gradeContrast = sky.gradeContrast, gradeSaturation = sky.gradeSaturation,
                   bloomThreshold = (if sky.gradeBloomThreshold > 0'f32: sky.gradeBloomThreshold else: 0.95'f32))


proc render*(scene:var Sculpture,width,height:int,sky:Studio,spp=4,workers=12,
             linear=false,salt=0'u32,guides:ptr Guides=nil,allowHalfPlate=false):Image =
  renderSensor(scene,width,height,sky,spp,workers,linear,salt,guides,allowHalfPlate)

proc primaryMaterials*(scene:var Sculpture,width,height:int,sky:Studio,workers=12):seq[PrimaryMaterial] =
  ## One centre ray per pixel for CPU callbacks. Skip transport and film.
  discard renderSensor(scene,width,height,sky,1,workers,true,allowHalfPlate=true,primary=addr result)
