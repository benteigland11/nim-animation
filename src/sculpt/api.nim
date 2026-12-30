## Composition layer above standard Nim. No renderer dependency.
import std/[macros, sets, strutils, math]
import ./forms, ./facialfit
when defined(sculptGpuDeform):
  when not defined(sculptRayQuery):
    {.error:"GPU deformation requires the Sculpt ray-query development build".}
  import ./strand_pose
import ../../cg/modeling_spectral_optics_nim/src/spectral_optics_lib as spectralOptics
from ./dynamics import Simulation, ParticleFrame, SimulationReport, sample, report
from ../output/api import savePng, savePngRgba
export forms, savePng, savePngRgba
export spectralOptics except Vec3f

type
  Pigment* = proc(u, v: float32, tick: Tick, dye, emission: var Vec3) {.nimcall, gcsafe, raises: [].}
  LightMeter* = object
    position*:Point[World]
    forward*:Direction[World]  ## Zero disables this piece's incident-light probe.
  LightReading* = object
    valid*:bool
    level*:float32
    moment*:Vec3  ## Mean direction toward sources, weighted by incident light.
  ShadingPoint* = object
    neckDye*:Vec3  ## Shared linear skin tone at an exposed head and torso join.
    light*:LightReading
    anatomy*:ptr FaceAnatomy  ## Borrowed from the piece during shader evaluation.
    position*: Point[World]
    varying*: Vec3
    strain*: Vec3
    metric*:StrainMetric  ## Rest-space change of squared length. Zero at rest.
    local*: Point[Local]
    normal*: Normal[World]
    view*: Direction[World]
    worldToLocal*: Affine[World, Local]
    u*, v*, facing*: float32
    pixelSpan*:float32  ## Width in metres at camera depth, perpendicular to optical axis.
    deferGrain*:bool    ## Store the skin mask for a later, per-ray evaluation.
    backFace*:bool      ## True on the reverse side of a two-sided sheet.
    skipRelief*:bool    ## True on rough indirect bounces where micro-normal relief is imperceptible.
    params*: array[4, float32] ## Copied from Finish.params during shader evaluation.
    tick*: Tick
  SurfaceResponse* = object
    dye*, emission*: Vec3
    opacity*: float32
    roughness*, metal*: float32
    coat*, coatRoughness*: float32
    sheen*: float32
    sunScatter*: float32  ## Fraction of direct solar response routed through a thin sheet.
    sss*: float32
    sssRadius*: Vec3
    shallowRadius*: Vec3  ## Optional second random-walk mean free path, metres.
    shallowShare*: Vec3   ## RGB fractions of existing subsurface energy, zero by default.
    refract*, ior*: float32
    specularFromIor*: bool  ## Derive base dielectric reflectance from ior in path lighting.
    skinGrain*:float32  ## Positive on exposed skin, negative on vermilion.
    cornealF0*: float32  ## Normal reflectance for a linked eye light, zero on other materials.
    abbe*: float32
    filmThicknessNm*, filmIor*: float32
    melanin*, hemoglobin*, oxygenSat*: float32
    emitterKelvin*: float32
    emitterDischarge*: bool
    params*: array[4, float32]  ## Custom float parameters forwarded to CPU & GPU dualSurface shaders (param0..param3).
    normal*: Normal[World]
  Shader* = proc(p: ShadingPoint, response: var SurfaceResponse) {.nimcall, gcsafe, raises: [].}
  SurfaceProgram* = object
    ## A paired callback and shader source. No runtime registry or GL linkage.
    host*: Shader
    independentOfUV*: bool  ## Compiler-proven for procedural surfaces in object or world space.
    readsVarying*: bool     ## Compiler-proven when the dual surface reads varyingX/varyingY/varyingZ.
    writesOpacity*: bool    ## Compiler-proven when the dual surface assigns `opacity`.
    writesTissue*: bool     ## Compiler-proven when the dual surface assigns `sss` or scattering radii.
    glsl*: proc():string {.nimcall,gcsafe,raises:[],noSideEffect.}
  Finish* = object
    shader*: Shader
    stationaryShader*: Shader  ## Valid only while the checked material callback is unchanged.
    program*: SurfaceProgram
    hitProgram*: SurfaceProgram  ## Optional typed per-hit lowering for the streaming renderer.
    neckDye*:Vec3  ## Zero for an independent face or body material.
    dermis*: Shader  ## Optional fitted skin response after the identity material.
    transmission*: float32
    unseen*: bool  ## A light the camera looks straight through. See `unseenLight`.
    lightsFrom*, lightsTo*: int32  ## The pieces an unseen light is for. See `lightOnly`.
    spill*: float32  ## What everything else gets of it, 0 to 1.
    sunScatter*: float32
    pigment*: Pigment
    base*, grazing*, glow*: Vec3
    metal*, roughness*, sheen*: float32
    coat*, coatRoughness*: float32
    sss*: float32
    sssRadius*: Vec3
    refract*, ior*: float32
    abbe*: float32
    filmThicknessNm*, filmIor*: float32
    melanin*, hemoglobin*, oxygenSat*: float32
    emitterKelvin*: float32
    emitterDischarge*: bool
    params*: array[4, float32]  ## Custom float parameters forwarded to CPU & GPU dualSurface shaders (param0..param3).
  Piece* = object
    when defined(sculptGpuDeform):
      strands*:StrandPose
      support*:Mesh
    meter*:LightMeter
    anatomy*:ref FaceAnatomy
    id*: Id
    source*: Span
    toWorld*: Affine[Local, World]
    mesh*: Mesh
    finish*: Finish
  Sculpture* = object
    stillFaces*:bool  ## Disable automatic facial activity for calibration and exact pose studies.
    camera*: Camera
    tick*: Tick
    pieces*: seq[Piece]
    dynamics*: seq[SimulationReport]
    names: HashSet[string]
    checked: HashSet[pointer]
  StaticSet* = ref object
    pieces:seq[Piece]
  Mount* = object
    path: string
    pose: Affine[Local, World]

proc solve*(art: var Sculpture, name: string, sim: Simulation): ParticleFrame =
  ## Record physical diagnostics alongside the same tick used for geometry.
  if name.len == 0 or sim == nil: raise newException(ValueError, "Expected a named simulation")
  for previous in art.dynamics:
    if name == previous.name: raise newException(ValueError, "Duplicate simulation " & name)
  result = sim.sample(art.tick)
  art.dynamics.add sim.report(name, result)

func enamel*(base: Vec3, metal = 0.4'f32, roughness = 0.3'f32,
             grazing = vec3(0, 0, 0), sheen = 0'f32, glow = vec3(0, 0, 0),
             pigment: Pigment = nil, coat = 0'f32, coatRoughness = 0.06'f32,
             sss = 0'f32, sssRadius = vec3(0, 0, 0),
             refract = 0'f32, ior = 1.5'f32,
             abbe = 0'f32, filmThicknessNm = 0'f32, filmIor = 1.38'f32,
             melanin = 0'f32, hemoglobin = 0'f32, oxygenSat = 0.75'f32,
             emitterKelvin = 0'f32, emitterDischarge = false,
             params = [0'f32, 0'f32, 0'f32, 0'f32]): Finish =
  for c in [base, grazing, glow, sssRadius]:
    if not isFinite(c) or min(c[0], min(c[1], c[2])) < 0:
      raise newException(ValueError, "Color or radius must be finite and nonnegative")
  for k in [metal, roughness, sheen, coat, coatRoughness, sss, refract, melanin, hemoglobin, oxygenSat]:
    if not (k >= 0 and k <= 1): raise newException(ValueError, "Material value outside 0..1")
  if not isFinite(ior) or ior < 1'f32 or not isFinite(filmIor) or filmIor < 1'f32:
    raise newException(ValueError, "Index of refraction must be finite and >= 1")
  for k in [abbe, filmThicknessNm, emitterKelvin]:
    if not isFinite(k) or k < 0'f32:
      raise newException(ValueError, "Optical spectral parameter must be finite and >= 0")
  for k in params:
    if not isFinite(k):
      raise newException(ValueError, "Material parameter must be finite")
  Finish(pigment: pigment, base: base, metal: metal, roughness: roughness, grazing: grazing,
      sheen: sheen, glow: glow, coat: coat, coatRoughness: coatRoughness,
      sss: sss, sssRadius: sssRadius, refract: refract, ior: ior,
      abbe: abbe, filmThicknessNm: filmThicknessNm, filmIor: filmIor,
      melanin: melanin, hemoglobin: hemoglobin, oxygenSat: oxygenSat,
      emitterKelvin: emitterKelvin, emitterDischarge: emitterDischarge,
      params: params)

func albedo*(f: Finish): Vec3 {.inline.} =
  ## Linear RGB albedo getter alias forwarding to `Finish.base`.
  f.base

func `albedo=`*(f: var Finish, c: Vec3) {.inline.} =
  ## Linear RGB albedo setter alias forwarding to `Finish.base`.
  f.base = c

func withParams*(base: Finish, params: array[4, float32]): Finish =
  ## Attach up to 4 custom finite float32 parameters for CPU/GPU `dualSurface` shaders.
  for k in params:
    if not isFinite(k):
      raise newException(ValueError, "Material parameter must be finite")
  result = base
  result.params = params

func withParams*(base: Finish, p0 = 0'f32, p1 = 0'f32, p2 = 0'f32, p3 = 0'f32): Finish =
  ## Attach up to 4 custom finite float32 parameters (`param0..param3`) to a `Finish`.
  base.withParams([p0, p1, p2, p3])

func backlit*(base: Finish, share: float32): Finish =
  ## Thin, two-sided material. Divert a share of direct sun from front
  ## reflection to dyed diffuse transmission. No change to alpha coverage.
  if not (share >= 0 and share <= 1):
    raise newException(ValueError, "Solar scattering fraction must be in [0,1]")
  result = base
  result.sunScatter = share

func coated*(base: Finish, opacity = 1'f32, shader: Shader = nil): Finish =
  ## Straight-through layered coverage. A shader may override per hit.
  if not (opacity >= 0 and opacity <= 1): raise newException(ValueError, "Invalid opacity")
  result = base
  result.transmission = 1-opacity
  result.shader = shader
  result.stationaryShader = nil
  result.program = SurfaceProgram()
  result.hitProgram = SurfaceProgram()

func unseenLight*(base: Finish): Finish =
  ## An area light that lights the set and shows in reflections, while the
  ## camera and shadows pass straight through it. Use it where something else
  ## draws the source, such as a flame.
  if base.glow == default(Vec3) or base.shader != nil or base.pigment != nil or
     base.dermis != nil or base.program.glsl != nil or base.refract > 0 or base.transmission > 0:
    raise newException(ValueError, "An unseen light needs a plain glowing finish")
  result = base
  result.unseen = true

func piecesOf*(scene: Sculpture; prefix: string): Slice[int32] =
  ## The pieces whose names start with `prefix`, for `lightOnly`. They have to lie
  ## together in the scene, as everything put on one mount does.
  result = 0'i32 .. -1'i32
  for i, p in scene.pieces:
    if string(p.id).len < prefix.len or string(p.id)[0..<prefix.len] != prefix: continue
    if result.b < result.a: result = int32(i)..int32(i)
    elif result.b == int32(i) - 1: result.b = int32(i)
    else: raise newException(ValueError, "Pieces of " & prefix & " are apart, with " & string(scene.pieces[i - 1].id) & " between them")
  if result.b < result.a: raise newException(ValueError, "No piece starts with " & prefix)

func lightOnly*(light: Finish; pieces: Slice[int32]; spill = 0'f32): Finish =
  ## Light linking, as effects studios call it: an unseen light that shines on some
  ## pieces and gives everything else only `spill` of itself. A light made for a
  ## character then leaves the ground and the set as they were. Add no pieces before
  ## those named here afterwards, because they are known by their place in the scene.
  if not light.unseen: raise newException(ValueError, "Only an unseen light can be linked. Make it with unseenLight first")
  if pieces.a < 0 or pieces.b < pieces.a or not (spill in 0'f32..1'f32):
    raise newException(ValueError, "A linked light needs a run of pieces and a spill of 0 to 1")
  result = light
  result.lightsFrom = pieces.a
  result.lightsTo = pieces.b + 1
  result.spill = spill

func reaches*(light: Finish; piece: int): float32 {.inline.} =
  ## The part of a light that a piece gets, 1 for a light that was not linked.
  if light.lightsTo <= light.lightsFrom or (piece >= light.lightsFrom and piece < light.lightsTo): 1'f32 else: light.spill

func phase*(tick: Tick, period: Tick): float32 =
  let p = int64(period)
  if p <= 0: raise newException(ValueError, "Period must be positive")
  let r = int64(tick) mod p
  (if r < 0: r+p else: r).float32 / p.float32

func ease*(a, b, t: float32): float32 =
  if a == b: return float32(t >= a)
  let u = clamp((t-a)/(b-a), 0'f32, 1'f32)
  u*u*(3-2*u)

func root*(): Mount = Mount(pose: identity[Local, World]())
proc mount*(snap: Snapshot, id: string): Mount =
  for instance in snap.instances:
    if string(instance.id) == id:
      return Mount(path: id, pose: instance.toWorld)
  raise newException(ValueError, "No snapshot instance " & id)

func child*(parent: Mount, name: string, pose: Pose): Mount =
  if name.len == 0 or '/' in name or not isFinite(pose):
    raise newException(ValueError, "Invalid group or pose " & name)
  Mount(path: parent.path & "/" & name, pose: compose(parent.pose, pose))

func worldPoint*(site: Mount, mark: Point[Local]): Point[World] =
  ## Resolve a mounted mark, for example the source of a moving sound.
  apply(site.pose,mark)

func localize*(site: Mount, target: Point[World]): Point[Local] =
  ## Convert a world-space mark to this mount, including all parent motion.
  let inv = inverse(site.pose)
  if inv.issues.len > 0: raise newException(ValueError, "Singular transform " & site.path)
  apply(inv.value, target)

proc put*(scene: var Sculpture, parent: Mount, name: string, mesh: Mesh,
          finish: Finish, pose: Pose = identity[Local, Local](), source = Span()) =
  let node = child(parent, name, pose)
  if node.path in scene.names: raise newException(ValueError, "Duplicate part " & node.path)
  if inverse(node.pose).issues.len > 0: raise newException(ValueError, "Singular transform " & node.path)
  if not mesh.kept and cast[pointer](mesh) notin scene.checked:
    mesh.validate()
    scene.checked.incl cast[pointer](mesh)
  scene.names.incl node.path
  scene.pieces.add Piece(id: Id(node.path), source: source, toWorld: node.pose, mesh: mesh,
      finish: finish)

proc buildSet*(build:proc(art:var Sculpture) {.nimcall.}):StaticSet =
  ## Build fixed world geometry once, outside the exposure callback. Meshes
  ## are shared read-only. Keep changing meshes and simulation clocks live.
  var staged:Sculpture
  build(staged)
  if staged.dynamics.len!=0:
    raise newException(ValueError,"A static set cannot own a live simulation")
  new result
  result.pieces=move(staged.pieces)

template staticSet*(art,body:untyped):StaticSet =
  ## A named assembly with no captured frame state.
  buildSet(proc(art:var Sculpture) {.nimcall.} = body)

proc placeSet*(scene:var Sculpture,setting:StaticSet) =
  ## Preserve insertion order, IDs, transforms and source locations. Check all
  ## names first so an accidental duplicate leaves the scene unchanged.
  if setting==nil:raise newException(ValueError,"Expected a constructed set")
  for p in setting.pieces:
    if p.id.string in scene.names:raise newException(ValueError,"Duplicate part " & p.id.string)
  for p in setting.pieces:
    scene.names.incl p.id.string
    scene.pieces.add p

proc repeatCount(n: int): int =
  if n < 1 or n > 65536: raise newException(ValueError, "Repetition count outside 1..65536")
  n

proc expand(tree, scene, parent: NimNode): NimNode {.compileTime.} =
  result = newStmtList()
  var names = initHashSet[string]()
  for node in tree:
    if node.kind notin {nnkCall, nnkCommand} or node.len < 2 or node[0].kind != nnkIdent:
      error("Expected part, group, radial or repeatAlong", node)
    let kind = node[0].strVal
    let name = node[1]
    if name.kind == nnkStrLit and names.containsOrIncl(name.strVal):
      error("Duplicate sibling " & name.strVal, node)
    let branch = genSym(nskLet, "mount")
    case kind
    of "part":
      if node.len notin [4, 5]: error("part name, mesh, finish [, pose]", node)
      let loc = node.lineInfoObj
      let span = newLit(Span(path: loc.filename.replace('\\', '/').split('/')[^1],
        line: loc.line.int32, column: int32(loc.column+1)))
      let pose = if node.len == 5: node[4] else: quote do: identity[Local, Local]()
      let shape = node[2]
      let material = node[3]
      result.add quote do:
        try:
          put(`scene`, `parent`, `name`, `shape`, `material`, `pose`, `span`)
        except ValueError as issue:
          raise newException(ValueError, `span`.path & "(" & $ `span`.line & "): " & issue.msg)
    of "group":
      if node.len != 4 or node[^1].kind != nnkStmtList: error("group name, pose: ...", node)
      let pose = node[2]
      let body = expand(node[^1], scene, branch)
      result.add quote do:
        block:
          let `branch` = child(`parent`, `name`, `pose`)
          `body`
    of "radial", "repeatAlong":
      let n = if kind == "radial": 5 else: 6
      if node.len != n or node[3].kind != nnkIdent or node[^1].kind != nnkStmtList:
        error("Use radial name, count, i: ... or repeatAlong name, count, i, pose: ...", node)
      let count = node[2]
      let index = node[3]
      let limit = genSym(nskLet, "instances")
      let body = expand(node[^1], scene, branch)
      let pose = if kind == "repeatAlong": node[4] else: quote do:
        yaw(radians(Turn * float32(`index`)/float32(`limit`)))
      result.add quote do:
        block:
          let `limit` = repeatCount(`count`)
          for `index` in 0..<`limit`:
            let `branch` = child(`parent`, `name` & "[" & $ `index` & "]", `pose`)
            `body`
    else: error("Unknown assembly directive " & kind, node)

macro assembly*(scene: var Sculpture, origin: Mount, body: untyped): untyped =
  ## Build a named hierarchy. Everything in an argument is ordinary Nim.
  let parent = genSym(nskLet, "root")
  let code = expand(body, scene, parent)
  result = quote do:
    block:
      let `parent` = `origin`
      `code`
