## Programmatic hyper-realistic ground terrain engine (`sculpt/terrain`).
## Combines:
## - Compile-time `biome` macro DSL (validates ranges & synthesizes typed `BiomeSpec` builders)
## - Coupled hydraulic/thermal/sediment/puddle/wetness erosion (`modeling_terrain_erosion_nim`)
## - Eroded high-res ground mesh carrying per-vertex geomorphology `[wetness, rockExposure, flow]`
## - Seamless Fresnel refractive/reflective rainwater puddles (`IOR = 1.333`) with capillary wet halos
## - Procedural faceted 3D bedrock outcrops, water-sorted river cobbles & gravel pebbles
## - Native Embree 4 curve vegetation (clumped wild grass/sedge tufts, fallen pine needles & twigs)
## - Physical multi-stratum ground, rock, moss, water, and foliage `material` shaders.
import std/[macros, math]
import ./api, ./surface, ./groom
import ../../cg/modeling_terrain_erosion_nim/src/terrain_erosion_lib
export api, surface, terrain_erosion_lib

type
  GroundUplift* = proc(x, z: float32): float32 {.closure.}

  RockLayerSpec* = object
    count*: int
    minScale*, maxScale*: float32
    roundness*: float32       ## 0 = jagged fractured slate/scree, 1 = water-worn river cobble
    preferFlow*: float32      ## 0..1 bias toward stream channels & puddle beds
    preferSlope*: float32     ## 0..1 bias toward steep rocky banks
    embed*: float32           ## Fraction of rock height sunk into soil/mud (0.2..0.6)
    minSlope*, maxSlope*: float32

  GrassLayerSpec* = object
    clumps*: int
    bladesPerClump*: int
    minHeight*, maxHeight*: float32
    bladeRadius*: float32
    minWet*, maxWet*: float32
    maxWaterDepth*: float32
    maxSlope*: float32
    dryFraction*: float32     ## Fraction of golden-ochre dry blades inside live tufts

  LitterLayerSpec* = object
    count*: int
    minLength*, maxLength*: float32
    radius*: float32
    maxWaterDepth*: float32

  LeafLayerSpec* = object
    count*: int
    minSize*, maxSize*: float32
    maxWaterDepth*: float32

  BiomeSpec* = object
    cols*, rows*: int
    widthX*, depthZ*: float32
    originX*, originZ*: float32
    erosion*: ErosionConfig
    outcrops*: RockLayerSpec
    cobbles*: RockLayerSpec
    pebbles*: RockLayerSpec
    grass*: GrassLayerSpec
    litter*: LitterLayerSpec
    leaves*: LeafLayerSpec
    seed*: uint32

  GroundPatch* = object
    spec*: BiomeSpec
    field*: TerrainField
    mesh*: Mesh
    puddleMesh*: Mesh
    rockExposure*: seq[float32]
    hasPuddles*: bool

  GroundSample* = object
    height*, wetness*, rockExposure*, flow*, waterDepth*, slope*: float32
    normal*: Vec3

func defaultBiomeSpec*(): BiomeSpec =
  BiomeSpec(
    cols: 160,
    rows: 160,
    widthX: 10.0'f32,
    depthZ: 12.0'f32,
    originX: -5.0'f32,
    originZ: -9.0'f32,
    erosion: defaultErosionConfig(),
    outcrops: RockLayerSpec(
      count: 42, minScale: 0.14'f32, maxScale: 0.42'f32,
      roundness: 0.18'f32, preferFlow: 0.10'f32, preferSlope: 0.85'f32,
      embed: 0.48'f32, minSlope: 0.15'f32, maxSlope: 2.5'f32,
    ),
    cobbles: RockLayerSpec(
      count: 340, minScale: 0.028'f32, maxScale: 0.095'f32,
      roundness: 0.72'f32, preferFlow: 0.70'f32, preferSlope: 0.25'f32,
      embed: 0.42'f32, minSlope: 0.0'f32, maxSlope: 1.4'f32,
    ),
    pebbles: RockLayerSpec(
      count: 1800, minScale: 0.007'f32, maxScale: 0.026'f32,
      roundness: 0.62'f32, preferFlow: 0.60'f32, preferSlope: 0.30'f32,
      embed: 0.38'f32, minSlope: 0.0'f32, maxSlope: 1.6'f32,
    ),
    grass: GrassLayerSpec(
      clumps: 420, bladesPerClump: 36, minHeight: 0.065'f32, maxHeight: 0.22'f32,
      bladeRadius: 0.0022'f32, minWet: 0.08'f32, maxWet: 0.96'f32,
      maxWaterDepth: 0.008'f32, maxSlope: 0.85'f32, dryFraction: 0.20'f32,
    ),
    litter: LitterLayerSpec(
      count: 2600, minLength: 0.032'f32, maxLength: 0.105'f32,
      radius: 0.00095'f32, maxWaterDepth: 0.006'f32,
    ),
    leaves: LeafLayerSpec(
      count: 420, minSize: 0.022'f32, maxSize: 0.058'f32,
      maxWaterDepth: 0.008'f32,
    ),
    seed: 4099'u32,
  )

# ---------------------------------------------------------------------------
# Compile-Time `biome` Macro DSL
# ---------------------------------------------------------------------------
macro biome*(head: untyped, body: untyped): untyped =
  ## Declarative compile-time ground ecosystem DSL:
  ##   biome pub myGround:
  ##     grid = (180, 180)
  ##     span = (10.0, 12.0)
  ##     origin = (-5.0, -9.0)
  ##     seed = 777
  ##     erosion:
  ##       droplets = 24000
  ##       thermalIters = 18
  ##       puddleFill = 0.85
  ##     outcrops:
  ##       count = 48
  ##       scale = 0.15..0.44
  ##     cobbles:
  ##       count = 420
  ##       scale = 0.025..0.095
  ##     pebbles:
  ##       count = 2200
  ##       scale = 0.007..0.026
  ##     grass:
  ##       clumps = 480
  ##       bladesPerClump = 40
  ##       height = 0.07..0.24
  ##     litter:
  ##       count = 3000
  ##       length = 0.03..0.10
  var isPub = false
  var nameNode: NimNode
  if head.kind == nnkCommand and head.len == 2 and head[0].eqIdent("pub"):
    isPub = true
    nameNode = head[1]
  elif head.kind == nnkIdent:
    nameNode = head
  else:
    error("Expected `biome Name:` or `biome pub Name:`", head)

  if body.kind != nnkStmtList or body.len == 0:
    error("biome body must declare at least one setting or layer", body)

  var assigns = newStmtList()
  var seenSections: seq[string]
  let specId = ident("spec")

  proc checkRangeLit(n: NimNode, label: string) =
    if n.kind != nnkInfix or not n[0].eqIdent(".."):
      error(label & " must be a `min..max` range expression", n)

  proc parseRockBlock(target: NimNode, stmts: NimNode) =
    for st in stmts:
      if st.kind == nnkCommentStmt: continue
      if st.kind != nnkAsgn: error("Expected `field = value` in rock layer", st)
      let k = st[0].strVal
      let v = st[1]
      case k
      of "count":
        assigns.add quote do:
          doAssert `v` >= 0, "rock count must be >= 0"
          `target`.count = int(`v`)
      of "scale":
        checkRangeLit(v, "scale")
        let lo = v[1]; let hi = v[2]
        assigns.add quote do:
          doAssert float32(`lo`) > 0'f32 and float32(`hi`) >= float32(`lo`), "invalid rock scale range"
          `target`.minScale = float32(`lo`)
          `target`.maxScale = float32(`hi`)
      of "roundness":
        assigns.add quote do:
          `target`.roundness = clamp(float32(`v`), 0'f32, 1'f32)
      of "preferFlow":
        assigns.add quote do:
          `target`.preferFlow = clamp(float32(`v`), 0'f32, 1'f32)
      of "preferSlope":
        assigns.add quote do:
          `target`.preferSlope = clamp(float32(`v`), 0'f32, 1'f32)
      of "embed":
        assigns.add quote do:
          `target`.embed = clamp(float32(`v`), 0'f32, 0.85'f32)
      of "minSlope":
        assigns.add quote do:
          `target`.minSlope = float32(`v`)
      of "maxSlope":
        assigns.add quote do:
          `target`.maxSlope = float32(`v`)
      else:
        error("Unknown rock layer property: " & k, st[0])

  for stmt in body:
    if stmt.kind == nnkCommentStmt: continue
    if stmt.kind == nnkAsgn:
      let k = stmt[0].strVal
      if k in seenSections: error("Duplicate biome field: " & k, stmt[0])
      seenSections.add k
      let v = stmt[1]
      case k
      of "grid":
        if v.kind != nnkTupleConstr or v.len != 2: error("grid must be `(cols, rows)`", v)
        let c = v[0]; let r = v[1]
        assigns.add quote do:
          doAssert int(`c`) >= 8 and int(`r`) >= 8, "grid must be at least 8x8"
          `specId`.cols = int(`c`)
          `specId`.rows = int(`r`)
      of "span":
        if v.kind != nnkTupleConstr or v.len != 2: error("span must be `(widthX, depthZ)`", v)
        let wx = v[0]; let dz = v[1]
        assigns.add quote do:
          doAssert float32(`wx`) > 0'f32 and float32(`dz`) > 0'f32, "span must be positive"
          `specId`.widthX = float32(`wx`)
          `specId`.depthZ = float32(`dz`)
      of "origin":
        if v.kind != nnkTupleConstr or v.len != 2: error("origin must be `(originX, originZ)`", v)
        let ox = v[0]; let oz = v[1]
        assigns.add quote do:
          `specId`.originX = float32(`ox`)
          `specId`.originZ = float32(`oz`)
      of "seed":
        assigns.add quote do:
          `specId`.seed = uint32(`v`)
      else:
        error("Unknown biome field: " & k, stmt[0])
    elif stmt.kind == nnkCall and stmt.len == 2 and stmt[1].kind == nnkStmtList:
      let sec = stmt[0].strVal
      if sec in seenSections: error("Duplicate biome section: " & sec, stmt[0])
      seenSections.add sec
      case sec
      of "erosion":
        for st in stmt[1]:
          if st.kind == nnkCommentStmt: continue
          if st.kind != nnkAsgn: error("Expected `field = value` in erosion:", st)
          let k = st[0].strVal; let v = st[1]
          case k
          of "droplets":
            assigns.add quote do: `specId`.erosion.droplets = int(`v`)
          of "maxSteps":
            assigns.add quote do: `specId`.erosion.maxSteps = int(`v`)
          of "inertia":
            assigns.add quote do: `specId`.erosion.inertia = float32(`v`)
          of "capacityFactor":
            assigns.add quote do: `specId`.erosion.capacityFactor = float32(`v`)
          of "erodeRate":
            assigns.add quote do: `specId`.erosion.erodeRate = float32(`v`)
          of "depositRate":
            assigns.add quote do: `specId`.erosion.depositRate = float32(`v`)
          of "thermalIters":
            assigns.add quote do: `specId`.erosion.thermalIters = int(`v`)
          of "talusAngleDeg":
            assigns.add quote do: `specId`.erosion.talusAngleDeg = float32(`v`)
          of "puddleFill":
            assigns.add quote do: `specId`.erosion.puddleFill = float32(`v`)
          of "capillaryPasses":
            assigns.add quote do: `specId`.erosion.capillaryPasses = int(`v`)
          of "seed":
            assigns.add quote do: `specId`.erosion.seed = uint32(`v`)
          else: error("Unknown erosion property: " & k, st[0])
      of "outcrops": parseRockBlock(newDotExpr(specId, ident("outcrops")), stmt[1])
      of "cobbles": parseRockBlock(newDotExpr(specId, ident("cobbles")), stmt[1])
      of "pebbles": parseRockBlock(newDotExpr(specId, ident("pebbles")), stmt[1])
      of "grass":
        for st in stmt[1]:
          if st.kind == nnkCommentStmt: continue
          if st.kind != nnkAsgn: error("Expected `field = value` in grass:", st)
          let k = st[0].strVal; let v = st[1]
          case k
          of "clumps":
            assigns.add quote do: `specId`.grass.clumps = int(`v`)
          of "bladesPerClump":
            assigns.add quote do: `specId`.grass.bladesPerClump = int(`v`)
          of "height":
            checkRangeLit(v, "height")
            let lo = v[1]; let hi = v[2]
            assigns.add quote do:
              doAssert float32(`lo`) > 0'f32 and float32(`hi`) >= float32(`lo`), "invalid grass height range"
              `specId`.grass.minHeight = float32(`lo`)
              `specId`.grass.maxHeight = float32(`hi`)
          of "bladeRadius":
            assigns.add quote do: `specId`.grass.bladeRadius = float32(`v`)
          of "minWet":
            assigns.add quote do: `specId`.grass.minWet = float32(`v`)
          of "maxWet":
            assigns.add quote do: `specId`.grass.maxWet = float32(`v`)
          of "maxWaterDepth":
            assigns.add quote do: `specId`.grass.maxWaterDepth = float32(`v`)
          of "maxSlope":
            assigns.add quote do: `specId`.grass.maxSlope = float32(`v`)
          of "dryFraction":
            assigns.add quote do: `specId`.grass.dryFraction = clamp(float32(`v`), 0'f32, 1'f32)
          else: error("Unknown grass property: " & k, st[0])
      of "litter":
        for st in stmt[1]:
          if st.kind == nnkCommentStmt: continue
          if st.kind != nnkAsgn: error("Expected `field = value` in litter:", st)
          let k = st[0].strVal; let v = st[1]
          case k
          of "count":
            assigns.add quote do: `specId`.litter.count = int(`v`)
          of "length":
            checkRangeLit(v, "length")
            let lo = v[1]; let hi = v[2]
            assigns.add quote do:
              doAssert float32(`lo`) > 0'f32 and float32(`hi`) >= float32(`lo`), "invalid litter length range"
              `specId`.litter.minLength = float32(`lo`)
              `specId`.litter.maxLength = float32(`hi`)
          of "radius":
            assigns.add quote do: `specId`.litter.radius = float32(`v`)
          of "maxWaterDepth":
            assigns.add quote do: `specId`.litter.maxWaterDepth = float32(`v`)
          else: error("Unknown litter property: " & k, st[0])
      of "leaves":
        for st in stmt[1]:
          if st.kind == nnkCommentStmt: continue
          if st.kind != nnkAsgn: error("Expected `field = value` in leaves:", st)
          let k = st[0].strVal; let v = st[1]
          case k
          of "count":
            assigns.add quote do: `specId`.leaves.count = int(`v`)
          of "size":
            checkRangeLit(v, "size")
            let lo = v[1]; let hi = v[2]
            assigns.add quote do:
              doAssert float32(`lo`) > 0'f32 and float32(`hi`) >= float32(`lo`), "invalid leaf size range"
              `specId`.leaves.minSize = float32(`lo`)
              `specId`.leaves.maxSize = float32(`hi`)
          of "maxWaterDepth":
            assigns.add quote do: `specId`.leaves.maxWaterDepth = float32(`v`)
          else: error("Unknown leaves property: " & k, st[0])
      else:
        error("Unknown biome section: " & sec, stmt[0])
    else:
      error("Invalid biome statement", stmt)

  let procIdent = if isPub: postfix(nameNode, "*") else: nameNode
  result = quote do:
    func `procIdent`(): BiomeSpec =
      var `specId` = defaultBiomeSpec()
      `assigns`
      `specId`

# ---------------------------------------------------------------------------
# Deterministic Scatter Hash & Ground Query
# ---------------------------------------------------------------------------
func hashU(i: int, ch: uint32, seed: uint32): float32 {.inline.} =
  var h = uint32(i) * 0x9e3779b9'u32 xor (ch + 1'u32) * 0x85ebca6b'u32 xor (seed * 0xc2b2ae35'u32)
  h = (h xor (h shr 16)) * 0x7feb352d'u32
  h = (h xor (h shr 15)) * 0x846ca68b'u32
  float32((h xor (h shr 16)) shr 8) * (1.0'f32 / 16777216.0'f32)

func safeUnit(v: Vec3): Vec3 {.inline.} =
  let l = length(v)
  if l > 1e-8'f32: v * (1.0'f32 / l) else: vec3(0, 1, 0)

func sampleGround*(g: GroundPatch, wx, wz: float32): GroundSample =
  ## Exact bilinear sub-cell query of eroded elevation, surface normal, and geomorphology fields.
  let u = clamp((wx - g.spec.originX) / g.spec.widthX, 0.0'f32, 1.0'f32)
  let v = clamp((wz - g.spec.originZ) / g.spec.depthZ, 0.0'f32, 1.0'f32)
  let cols = g.field.cols
  let rows = g.field.rows
  let h = sampleField(g.field.elevation, cols, rows, u, v)
  let du = 1.0'f32 / float32(cols - 1)
  let dv = 1.0'f32 / float32(rows - 1)
  let hx0 = sampleField(g.field.elevation, cols, rows, max(0.0'f32, u - du), v)
  let hx1 = sampleField(g.field.elevation, cols, rows, min(1.0'f32, u + du), v)
  let hz0 = sampleField(g.field.elevation, cols, rows, u, max(0.0'f32, v - dv))
  let hz1 = sampleField(g.field.elevation, cols, rows, u, min(1.0'f32, v + dv))
  let dx = g.spec.widthX * (min(1.0'f32, u + du) - max(0.0'f32, u - du))
  let dz = g.spec.depthZ * (min(1.0'f32, v + dv) - max(0.0'f32, v - dv))
  let gx = (hx1 - hx0) / max(dx, 1e-5'f32)
  let gz = (hz1 - hz0) / max(dz, 1e-5'f32)
  GroundSample(
    height: h,
    wetness: sampleField(g.field.wetness, cols, rows, u, v),
    rockExposure: sampleField(g.rockExposure, cols, rows, u, v),
    flow: sampleField(g.field.flow, cols, rows, u, v),
    waterDepth: sampleField(g.field.waterDepth, cols, rows, u, v),
    slope: sqrt(gx * gx + gz * gz),
    normal: safeUnit(vec3(-gx, 1.0'f32, -gz)),
  )

# ---------------------------------------------------------------------------
# Eroded Ground Patch + Seamless Rainwater Puddle Surface Builder
# ---------------------------------------------------------------------------
proc buildGroundPatch*(spec: BiomeSpec, uplift: GroundUplift, hardnessFn: GroundUplift = nil): GroundPatch =
  ## Evaluate base relief + hardness, run coupled hydraulic/thermal/puddle erosion, and build
  ## both the geomorphology-tagged ground Mesh and the seamless Fresnel puddle water Mesh.
  let cols = spec.cols
  let rows = spec.rows
  let n = cols * rows
  let dx = spec.widthX / float32(cols - 1)
  let dz = spec.depthZ / float32(rows - 1)
  let cellSize = (dx + dz) * 0.5'f32

  var heights = newSeq[float32](n)
  var hard = newSeq[float32](n)
  for z in 0..<rows:
    let wz = spec.originZ + float32(z) * dz
    for x in 0..<cols:
      let wx = spec.originX + float32(x) * dx
      let idx = z * cols + x
      heights[idx] = uplift(wx, wz)
      hard[idx] = if hardnessFn != nil: clamp(hardnessFn(wx, wz), 0.0'f32, 1.0'f32) else: 0.0'f32

  let field = erodeTerrain(heights, cols, cellSize = cellSize, cfg = spec.erosion, hardness = hard)

  var rockExp = newSeq[float32](n)
  for i in 0..<n:
    let slopeRock = smoothstep(0.32'f32, 0.95'f32, field.slope[i])
    let talusRock = smoothstep(0.002'f32, 0.025'f32, field.talus[i])
    rockExp[i] = saturate(max(hard[i] * 0.85'f32, max(slopeRock, talusRock * 0.72'f32)))

  # Build primary ground triangle mesh with exact geomorphology `varying`:
  # [0] = capillary wetness, [1] = rock exposure, [2] = alluvial sediment/flow channel
  var mesh = Mesh(
    vertices: newSeq[Point[Local]](n),
    normals: newSeq[Normal[Local]](n),
    uv: newSeq[array[2, float32]](n),
    varying: newSeq[Vec3](n),
    triangles: newSeqOfCap[array[3, int32]]((cols - 1) * (rows - 1) * 2),
  )
  for z in 0..<rows:
    let wz = spec.originZ + float32(z) * dz
    let v = float32(z) / float32(rows - 1)
    for x in 0..<cols:
      let wx = spec.originX + float32(x) * dx
      let u = float32(x) / float32(cols - 1)
      let idx = z * cols + x
      let xl = max(0, x - 1)
      let xr = min(cols - 1, x + 1)
      let zd = max(0, z - 1)
      let zu = min(rows - 1, z + 1)
      let gx = (field.elevation[z * cols + xr] - field.elevation[z * cols + xl]) / (float32(max(1, xr - xl)) * dx)
      let gz = (field.elevation[zu * cols + x] - field.elevation[zd * cols + x]) / (float32(max(1, zu - zd)) * dz)
      mesh.vertices[idx] = localPoint(wx, field.elevation[idx], wz)
      mesh.normals[idx] = Normal[Local](safeUnit(vec3(-gx, 1.0'f32, -gz)))
      mesh.uv[idx] = [u, v]
      let sedVis = saturate(field.flow[idx] * 0.75'f32 + smoothstep(0.0005'f32, 0.015'f32, field.sediment[idx]) * 0.65'f32)
      mesh.varying[idx] = [field.wetness[idx], rockExp[idx], sedVis]

  for z in 0 ..< rows - 1:
    for x in 0 ..< cols - 1:
      let a = int32(z * cols + x)
      let b = a + 1
      let c = a + int32(cols)
      let d = c + 1
      # Outward +Y winding: (a, c, d) and (a, d, b)
      mesh.triangles.add [a, c, d]
      mesh.triangles.add [a, d, b]
  mesh.validate()

  # Extract seamless horizontal standing rainwater puddle mesh (includes 1-cell submerged rim
  # tucked gently below shoreline so water hugs the mud without stair-stepping or Z-fighting!)
  var puddleVertMap = newSeq[int32](n)
  for i in 0..<n: puddleVertMap[i] = -1
  var pMesh = Mesh()
  var hasWater = false
  const minWater = 0.0014'f32

  proc addPuddleVert(ix, iz: int, waterY: float32): int32 =
    let idx = iz * cols + ix
    if puddleVertMap[idx] >= 0: return puddleVertMap[idx]
    let wx = spec.originX + float32(ix) * dx
    let wz = spec.originZ + float32(iz) * dz
    let u = float32(ix) / float32(cols - 1)
    let v = float32(iz) / float32(rows - 1)
    let vid = int32(pMesh.vertices.len)
    pMesh.vertices.add localPoint(wx, waterY, wz)
    pMesh.normals.add Normal[Local](vec3(0, 1, 0))
    pMesh.uv.add [u, v]
    pMesh.varying.add [field.waterDepth[idx], field.flow[idx], 0'f32]
    puddleVertMap[idx] = vid
    vid

  for z in 0 ..< rows - 1:
    for x in 0 ..< cols - 1:
      let i00 = z * cols + x
      let i10 = i00 + 1
      let i01 = i00 + cols
      let i11 = i01 + 1
      let dMax = max(max(field.waterDepth[i00], field.waterDepth[i10]),
                     max(field.waterDepth[i01], field.waterDepth[i11]))
      if dMax < minWater: continue
      # Use the wettest vertex's exact water surface elevation so puddle stays level!
      var wy = -1e9'f32
      for ii in [i00, i10, i01, i11]:
        if field.waterDepth[ii] >= minWater:
          let cand = field.elevation[ii] + field.waterDepth[ii]
          if cand > wy: wy = cand
      let a = addPuddleVert(x, z, wy)
      let b = addPuddleVert(x + 1, z, wy)
      let c = addPuddleVert(x, z + 1, wy)
      let d = addPuddleVert(x + 1, z + 1, wy)
      pMesh.triangles.add [a, c, d]
      pMesh.triangles.add [a, d, b]
      hasWater = true

  if hasWater:
    pMesh.validate()

  GroundPatch(
    spec: spec,
    field: field,
    mesh: mesh,
    puddleMesh: pMesh,
    rockExposure: rockExp,
    hasPuddles: hasWater,
  )

# ---------------------------------------------------------------------------
# Procedural Faceted 3D Rocks, Outcrops, River Cobbles & Gravel Pebbles
# ---------------------------------------------------------------------------
proc buildRockTemplate(subdiv: int): tuple[verts: seq[Vec3], tris: seq[array[3, int32]]] =
  ## Subdivided icosphere base unit geometry for rock carving (up to subdiv=3 -> 1280 tris/rock).
  let t = (1.0'f32 + sqrt(5.0'f32)) * 0.5'f32
  var verts = @[
    safeUnit(vec3(-1,  t,  0)), safeUnit(vec3( 1,  t,  0)), safeUnit(vec3(-1, -t,  0)), safeUnit(vec3( 1, -t,  0)),
    safeUnit(vec3( 0, -1,  t)), safeUnit(vec3( 0,  1,  t)), safeUnit(vec3( 0, -1, -t)), safeUnit(vec3( 0,  1, -t)),
    safeUnit(vec3( t,  0, -1)), safeUnit(vec3( t,  0,  1)), safeUnit(vec3(-t,  0, -1)), safeUnit(vec3(-t,  0,  1)),
  ]
  var tris = @[
    [0'i32, 11,  5], [0,  5,  1], [0,  1,  7], [0,  7, 10], [0, 10, 11],
    [1,  5,  9], [5, 11,  4], [11, 10,  2], [10,  7,  6], [7,  1,  8],
    [3,  9,  4], [3,  4,  2], [3,  2,  6], [3,  6,  8], [3,  8,  9],
    [4,  9,  5], [2,  4, 11], [6,  2, 10], [8,  6,  7], [9,  8,  1],
  ]
  for _ in 0..<subdiv:
    var nextTris = newSeqOfCap[array[3, int32]](tris.len * 4)
    for tri in tris:
      let a = tri[0]; let b = tri[1]; let c = tri[2]
      let ab = int32(verts.len); verts.add safeUnit((verts[a] + verts[b]) * 0.5'f32)
      let bc = int32(verts.len); verts.add safeUnit((verts[b] + verts[c]) * 0.5'f32)
      let ca = int32(verts.len); verts.add safeUnit((verts[c] + verts[a]) * 0.5'f32)
      nextTris.add [a, ab, ca]
      nextTris.add [b, bc, ab]
      nextTris.add [c, ca, bc]
      nextTris.add [ab, bc, ca]
    tris = nextTris
  (verts, tris)

func sminRock(a, b, k: float32): float32 {.inline.} =
  let h = clamp(0.5'f32 + 0.5'f32 * (b - a) / max(k, 1e-4'f32), 0.0'f32, 1.0'f32)
  lerp(b, a, h) - k * h * (1.0'f32 - h)

proc scatterRocks*(g: GroundPatch, layer: RockLayerSpec, seed: uint32, detail = 1): Mesh =
  ## Batch hundreds to thousands of procedurally fractured 3D rocks/cobbles/pebbles into one
  ## Embree Mesh, seated physically into the eroded ground with per-vertex `[hueId, wetness, mossUp]`.
  if layer.count <= 0: return Mesh()
  let tmpl = buildRockTemplate(clamp(detail, 0, 3))
  let vPer = tmpl.verts.len
  let tPer = tmpl.tris.len
  var mesh = Mesh(
    vertices: newSeqOfCap[Point[Local]](layer.count * vPer),
    normals: newSeqOfCap[Normal[Local]](layer.count * vPer),
    uv: newSeqOfCap[array[2, float32]](layer.count * vPer),
    varying: newSeqOfCap[Vec3](layer.count * vPer),
    triangles: newSeqOfCap[array[3, int32]](layer.count * tPer),
  )

  var placed = 0
  let maxAttempts = layer.count * 10
  for attempt in 0..<maxAttempts:
    if placed >= layer.count: break
    # Quasi-random R2 + jitter sampling across the ground patch
    let u = (float32(attempt) * 0.75487766'f32 + hashU(attempt, 0, seed) * 0.08'f32) mod 1.0'f32
    let v = (float32(attempt) * 0.56984029'f32 + hashU(attempt, 1, seed) * 0.08'f32) mod 1.0'f32
    let wx = g.spec.originX + lerp(0.03'f32, 0.97'f32, u) * g.spec.widthX
    let wz = g.spec.originZ + lerp(0.03'f32, 0.97'f32, v) * g.spec.depthZ
    let gs = sampleGround(g, wx, wz)
    if gs.slope < layer.minSlope or gs.slope > layer.maxSlope: continue

    # Geomorphological sorting: cobbles/pebbles gather in flow channels & puddle beds;
    # outcrops anchor on steeper/harder banks!
    let flowScore = lerp(1.0'f32, 0.16'f32 + 0.84'f32 * max(gs.flow, if gs.waterDepth > 0.001'f32: 0.92'f32 else: 0.0'f32), layer.preferFlow)
    let slopeScore = lerp(1.0'f32, 0.12'f32 + 0.88'f32 * max(gs.rockExposure, smoothstep(0.18'f32, 0.85'f32, gs.slope)), layer.preferSlope)
    let acceptP = clamp(flowScore * slopeScore, 0.05'f32, 1.0'f32)
    if hashU(attempt, 2, seed) > acceptP: continue

    # Power-law natural size distribution (many small stones, few large ones!)
    let sizeT = pow(hashU(attempt, 3, seed), 2.1'f32)
    let baseR = lerp(layer.minScale, layer.maxScale, sizeT)
    let sx = baseR * lerp(0.85'f32, 1.45'f32, hashU(attempt, 4, seed))
    let sy = baseR * lerp(0.45'f32, 0.85'f32, hashU(attempt, 5, seed))
    let sz = baseR * lerp(0.78'f32, 1.35'f32, hashU(attempt, 6, seed))

    let yawA = hashU(attempt, 7, seed) * Turn
    let pitchA = (hashU(attempt, 8, seed) - 0.5'f32) * 0.45'f32
    let rollA = (hashU(attempt, 9, seed) - 0.5'f32) * 0.45'f32
    let cy = cos(yawA); let syA = sin(yawA)
    let cp = cos(pitchA); let sp = sin(pitchA)
    let cr = cos(rollA); let sr = sin(rollA)

    # 5 random geological fracture cleavage planes per stone!
    var planeN: array[5, Vec3]
    var planeD: array[5, float32]
    let cleaveStrength = lerp(0.34'f32, 0.08'f32, layer.roundness)
    for k in 0..4:
      let phi = hashU(attempt, uint32(10 + k * 2), seed) * Turn
      let ct = hashU(attempt, uint32(11 + k * 2), seed) * 2.0'f32 - 1.0'f32
      let st = sqrt(max(0.0'f32, 1.0'f32 - ct * ct))
      planeN[k] = vec3(cos(phi) * st, ct, sin(phi) * st)
      planeD[k] = lerp(0.72'f32, 0.96'f32, layer.roundness) - cleaveStrength * hashU(attempt, uint32(22 + k), seed)

    let hueId = hashU(attempt, 30, seed)
    let rockSeed = seed xor (uint32(attempt) * 2654435761'u32)
    let seatY = gs.height + sy * (0.55'f32 - layer.embed)
    let baseVert = int32(mesh.vertices.len)

    var localPts = newSeq[Vec3](vPer)
    let smoothK = lerp(0.085'f32, 0.24'f32, layer.roundness)
    for vi in 0..<vPer:
      var dir = tmpl.verts[vi]
      var r = 1.0'f32
      # Smooth-beveled geological fracture planes (eliminates harsh shadow-terminator kinks!)
      for k in 0..4:
        let dp = dot(dir, planeN[k])
        if dp > planeD[k] * 0.72'f32:
          let cut = planeD[k] / max(dp, 0.25'f32)
          r = sminRock(r, cut, smoothK)
      # Multi-octave organic granite/slate surface irregularity & bedding strata
      let n1 = fbm3(dir * 2.2'f32, 3, seed = rockSeed)
      let n2 = ridged3(dir * 3.8'f32 + vec3(n1 * 0.4'f32, 0, 0), 2, seed = rockSeed xor 0x517cc1b7'u32) - 0.5'f32
      let strata = sin(dir[1] * 9.5'f32 + n1 * 2.2'f32) * (1.0'f32 - layer.roundness) * 0.045'f32
      r *= (1.0'f32 + lerp(0.14'f32, 0.055'f32, layer.roundness) * n1 +
            lerp(0.08'f32, 0.02'f32, layer.roundness) * n2 + strata)
      var p = vec3(dir[0] * r * sx, dir[1] * r * sy, dir[2] * r * sz)
      # Apply yaw/pitch/roll orientation
      let p1 = vec3(p[0] * cr - p[1] * sr, p[0] * sr + p[1] * cr, p[2])
      let p2 = vec3(p1[0], p1[1] * cp - p1[2] * sp, p1[1] * sp + p1[2] * cp)
      let p3 = vec3(p2[0] * cy + p2[2] * syA, p2[1], -p2[0] * syA + p2[2] * cy)
      localPts[vi] = vec3(wx + p3[0], seatY + p3[1], wz + p3[2])

    # Accumulate smooth vertex normals per stone
    var vNorms = newSeq[Vec3](vPer)
    for tri in tmpl.tris:
      let p0 = localPts[tri[0]]
      let p1 = localPts[tri[1]]
      let p2 = localPts[tri[2]]
      let fn = cross(p1 - p0, p2 - p0)
      vNorms[tri[0]] = vNorms[tri[0]] + fn
      vNorms[tri[1]] = vNorms[tri[1]] + fn
      vNorms[tri[2]] = vNorms[tri[2]] + fn

    for vi in 0..<vPer:
      let wn = safeUnit(vNorms[vi])
      let wp = localPts[vi]
      # Capillary wetness climbs up the lower flanks of rocks seated in wet mud/puddles!
      let hAboveGround = wp[1] - gs.height
      let wetHeightFade = 1.0'f32 - smoothstep(max(0.008'f32, gs.waterDepth), max(0.032'f32, gs.waterDepth + 0.035'f32), hAboveGround)
      let vWet = saturate(max(if wp[1] < gs.height + gs.waterDepth + 0.004'f32 and gs.waterDepth > 0.001'f32: 1.0'f32 else: 0.0'f32,
                              gs.wetness * wetHeightFade))
      let mossMask = smoothstep(0.42'f32, 0.85'f32, wn[1]) * smoothstep(0.08'f32, 0.55'f32, gs.wetness) *
                     (if gs.waterDepth > 0.004'f32: 0.0'f32 else: 1.0'f32)
      mesh.vertices.add Point[Local](wp)
      mesh.normals.add Normal[Local](wn)
      mesh.uv.add [hueId, clamp(wn[1] * 0.5'f32 + 0.5'f32, 0'f32, 1'f32)]
      mesh.varying.add [hueId, vWet, mossMask]

    for tri in tmpl.tris:
      mesh.triangles.add [baseVert + tri[0], baseVert + tri[1], baseVert + tri[2]]
    inc placed

  if mesh.triangles.len > 0:
    mesh.validate()
  mesh

# ---------------------------------------------------------------------------
# Native Embree Curve Ground Vegetation: Clumped Wild Grass, Sedge & Litter
# ---------------------------------------------------------------------------
proc scatterGrass*(g: GroundPatch, layer: GrassLayerSpec, seed: uint32,
                   windDir = vec3(0.75'f32, 0, 0.35'f32), windAmt = 0.25'f32,
                   densityMod: GroundUplift = nil): Mesh =
  ## Grow thousands of clumped, gracefully arching wild grass & sedge blades as native
  ## Embree round linear curves rooted cleanly into damp soil banks (avoiding deep puddles/sheer rock).
  if layer.clumps <= 0 or layer.bladesPerClump <= 0: return Mesh()
  var strands = newSeqOfCap[groom.Strand](layer.clumps * layer.bladesPerClump)
  let windU = safeUnit(vec3(windDir[0], 0, windDir[2]))

  var placedClumps = 0
  let maxAttempts = layer.clumps * 14
  for attempt in 0..<maxAttempts:
    if placedClumps >= layer.clumps: break
    let u = (float32(attempt) * 0.75487766'f32 + hashU(attempt, 0, seed) * 0.07'f32) mod 1.0'f32
    let v = (float32(attempt) * 0.56984029'f32 + hashU(attempt, 1, seed) * 0.07'f32) mod 1.0'f32
    let cx = g.spec.originX + lerp(0.03'f32, 0.97'f32, u) * g.spec.widthX
    let cz = g.spec.originZ + lerp(0.03'f32, 0.97'f32, v) * g.spec.depthZ
    let gs = sampleGround(g, cx, cz)
    if gs.waterDepth > layer.maxWaterDepth or gs.slope > layer.maxSlope: continue
    if gs.wetness < layer.minWet or gs.wetness > layer.maxWet: continue
    if gs.rockExposure > 0.68'f32: continue
    let modW = if densityMod != nil: clamp(densityMod(cx, cz), 0.0'f32, 1.0'f32) else: 1.0'f32
    if modW <= 0.02'f32: continue

    # Organic ecological clustering: lush connected banks & meadows while avoiding
    # bare worn mud/gravel stream hollows (`flow > 0.68`) so wet trails & puddles breathe!
    if gs.flow > 0.72'f32 and gs.wetness > 0.78'f32: continue
    let bankPatch = fbm3(vec3(cx * 0.58'f32, 0, cz * 0.58'f32), 3, seed = seed) * 0.5'f32 + 0.5'f32
    let edgeBoost = smoothstep(0.08'f32, 0.35'f32, gs.wetness) * (1.0'f32 - smoothstep(0.68'f32, 0.96'f32, gs.wetness))
    if hashU(attempt, 2, seed) > smoothstep(0.18'f32, 0.70'f32, bankPatch + edgeBoost * 0.38'f32) * modW: continue

    let clumpR = lerp(0.045'f32, 0.145'f32, hashU(attempt, 3, seed))
    let isTurf = hashU(attempt, 9, seed) < 0.45'f32 # Mix dense low turf + taller arching sedge tussocks!
    let clumpHeightScale = if isTurf: lerp(0.42'f32, 0.76'f32, hashU(attempt, 4, seed))
                           else: lerp(0.82'f32, 1.38'f32, hashU(attempt, 4, seed))
    for b in 0..<layer.bladesPerClump:
      let bi = placedClumps * layer.bladesPerClump + b
      let ang = hashU(bi, 0, seed + 13'u32) * Turn
      let rad = sqrt(hashU(bi, 1, seed + 13'u32)) * clumpR
      let bx = cx + cos(ang) * rad
      let bz = cz + sin(ang) * rad
      let bg = sampleGround(g, bx, bz)
      if bg.waterDepth > layer.maxWaterDepth + 0.003'f32: continue

      let isDry = hashU(bi, 2, seed + 19'u32) < layer.dryFraction
      let h = lerp(layer.minHeight, layer.maxHeight, pow(hashU(bi, 3, seed + 19'u32), 1.25'f32)) * clumpHeightScale
      let droop = lerp(0.32'f32, 0.92'f32, hashU(bi, 4, seed + 19'u32)) * (if isDry: 1.25'f32 else: 1.0'f32)
      let outDir = safeUnit(vec3(cos(ang), 0, sin(ang)) * 0.75'f32 + windU * (windAmt + 0.35'f32 * hashU(bi, 5, seed + 19'u32)))

      var pts = newSeq[Vec3](5)
      let root = vec3(bx, bg.height - 0.003'f32, bz)
      pts[0] = root
      for k in 1..4:
        let f = float32(k) / 4.0'f32
        let archOut = h * droop * (0.28'f32 * f + 0.72'f32 * f * f)
        let archUp = h * (f - 0.34'f32 * droop * f * f * f)
        pts[k] = root + outDir * archOut + vec3(0, archUp, 0)

      # Encode dry vs fresh green in `exposure` (`< 0.3` = golden dry stalk, `> 0.5` = vibrant green!)
      let colorTag = if isDry: 0.12'f32 + 0.15'f32 * hashU(bi, 6, seed) else: 0.58'f32 + 0.42'f32 * hashU(bi, 6, seed)
      strands.add groom.Strand(
        points: pts,
        rRoot: layer.bladeRadius * lerp(0.75'f32, 1.35'f32, hashU(bi, 7, seed)),
        rTip: layer.bladeRadius * 0.14'f32,
        strandId: hashU(bi, 8, seed),
        exposure: colorTag,
      )
    inc placedClumps

  if strands.len == 0: return Mesh()
  buildCurveMesh(strands)

proc scatterLitter*(g: GroundPatch, layer: LitterLayerSpec, seed: uint32): Mesh =
  ## Scatter thousands of real 3D fallen pine needles, dried stems, and small twigs tangent
  ## to the eroded soil/moss surface (casting razor-sharp macro contact shadows!).
  if layer.count <= 0: return Mesh()
  var strands = newSeqOfCap[groom.Strand](layer.count)
  var placed = 0
  let maxAttempts = layer.count * 4
  for attempt in 0..<maxAttempts:
    if placed >= layer.count: break
    let u = (float32(attempt) * 0.75487766'f32 + hashU(attempt, 0, seed) * 0.08'f32) mod 1.0'f32
    let v = (float32(attempt) * 0.56984029'f32 + hashU(attempt, 1, seed) * 0.08'f32) mod 1.0'f32
    let cx = g.spec.originX + lerp(0.03'f32, 0.97'f32, u) * g.spec.widthX
    let cz = g.spec.originZ + lerp(0.03'f32, 0.97'f32, v) * g.spec.depthZ
    let gs = sampleGround(g, cx, cz)
    if gs.waterDepth > layer.maxWaterDepth or gs.slope > 1.2'f32: continue

    let isTwig = hashU(attempt, 2, seed) > 0.84'f32
    let ln = lerp(layer.minLength, layer.maxLength, hashU(attempt, 3, seed)) * (if isTwig: 1.65'f32 else: 1.0'f32)
    let ang = hashU(attempt, 4, seed) * Turn
    let dir2d = vec3(cos(ang), 0, sin(ang))
    let bend = (hashU(attempt, 5, seed) - 0.5'f32) * 0.22'f32
    let side2d = vec3(-sin(ang), 0, cos(ang))
    let rad = layer.radius * (if isTwig: 2.3'f32 else: 0.95'f32)

    var pts = newSeq[Vec3](4)
    for k in 0..3:
      let f = float32(k) / 3.0'f32 - 0.5'f32
      let off = dir2d * (f * ln) + side2d * (bend * ln * (0.25'f32 - f * f))
      let px = cx + off[0]
      let pz = cz + off[2]
      let pg = sampleGround(g, px, pz)
      let arch = (if isTwig: 0.0022'f32 else: 0.0009'f32) * (1.0'f32 - 4.0'f32 * f * f)
      pts[k] = vec3(px, pg.height + rad * 0.85'f32 + arch, pz)

    strands.add groom.Strand(
      points: pts,
      rRoot: rad,
      rTip: rad * (if isTwig: 0.65'f32 else: 0.45'f32),
      strandId: hashU(attempt, 6, seed),
      exposure: gs.wetness,
    )
    inc placed

  if strands.len == 0: return Mesh()
  buildCurveMesh(strands)

proc scatterFallenLeaves*(g: GroundPatch, layer: LeafLayerSpec, seed: uint32): Mesh =
  ## Scatter hundreds of organically curled 3D fallen autumn/forest leaves resting on damp soil,
  ## tucked beside cobbles, and clinging along wet puddle rims!
  if layer.count <= 0: return Mesh()
  # Each leaf is a 3x2 curved diamond quad patch (6 vertices, 6 triangles).
  var mesh = Mesh(
    vertices: newSeqOfCap[Point[Local]](layer.count * 6),
    normals: newSeqOfCap[Normal[Local]](layer.count * 6),
    uv: newSeqOfCap[array[2, float32]](layer.count * 6),
    varying: newSeqOfCap[Vec3](layer.count * 6),
    triangles: newSeqOfCap[array[3, int32]](layer.count * 6),
  )
  var placed = 0
  let maxAttempts = layer.count * 5
  for attempt in 0..<maxAttempts:
    if placed >= layer.count: break
    let u = (float32(attempt) * 0.75487766'f32 + hashU(attempt, 0, seed) * 0.08'f32) mod 1.0'f32
    let v = (float32(attempt) * 0.56984029'f32 + hashU(attempt, 1, seed) * 0.08'f32) mod 1.0'f32
    let cx = g.spec.originX + lerp(0.03'f32, 0.97'f32, u) * g.spec.widthX
    let cz = g.spec.originZ + lerp(0.03'f32, 0.97'f32, v) * g.spec.depthZ
    let gs = sampleGround(g, cx, cz)
    if gs.waterDepth > layer.maxWaterDepth or gs.slope > 1.15'f32: continue

    let sz = lerp(layer.minSize, layer.maxSize, hashU(attempt, 2, seed))
    let w = sz * lerp(0.42'f32, 0.68'f32, hashU(attempt, 3, seed))
    let ang = hashU(attempt, 4, seed) * Turn
    let curl = sz * lerp(0.08'f32, 0.24'f32, hashU(attempt, 5, seed))
    let hue = hashU(attempt, 6, seed)
    let fwd = vec3(cos(ang), 0, sin(ang))
    let right = vec3(-sin(ang), 0, cos(ang))

    # 6 vertices: 0=stem, 1=mid-left, 2=mid-center, 3=mid-right, 4=tip, 5=upper-mid
    let offsets = [
      (0.0'f32, -0.50'f32, curl * 0.35'f32),
      (-0.50'f32, -0.05'f32, curl),
      (0.0'f32, -0.05'f32, 0.0014'f32),
      (0.50'f32, -0.05'f32, curl),
      (0.0'f32, 0.52'f32, curl * 0.85'f32),
      (0.0'f32, 0.22'f32, curl * 0.22'f32),
    ]
    let uvs = [
      [0.5'f32, 0.0'f32], [0.0'f32, 0.45'f32], [0.5'f32, 0.45'f32],
      [1.0'f32, 0.45'f32], [0.5'f32, 1.0'f32], [0.5'f32, 0.72'f32],
    ]
    let baseV = int32(mesh.vertices.len)
    var pts: array[6, Vec3]
    for k in 0..5:
      let p2 = right * (offsets[k][0] * w) + fwd * (offsets[k][1] * sz)
      let px = cx + p2[0]
      let pz = cz + p2[2]
      let pg = sampleGround(g, px, pz)
      let floorY = max(pg.height, pg.height + pg.waterDepth)
      pts[k] = vec3(px, floorY + 0.0012'f32 + offsets[k][2], pz)
    let lTris = [
      [0'i32, 2, 1], [0, 3, 2], [1, 2, 5], [2, 3, 5], [1, 5, 4], [5, 3, 4]
    ]
    var vNorms: array[6, Vec3]
    for tri in lTris:
      let fn = cross(pts[tri[1]] - pts[tri[0]], pts[tri[2]] - pts[tri[0]])
      for id in tri: vNorms[id] = vNorms[id] + fn
    for k in 0..5:
      var wn = safeUnit(vNorms[k])
      if wn[1] < 0'f32: wn = wn * -1.0'f32
      mesh.vertices.add Point[Local](pts[k])
      mesh.normals.add Normal[Local](wn)
      mesh.uv.add uvs[k]
      mesh.varying.add [hue, gs.wetness, 0.0'f32]
    for tri in lTris:
      mesh.triangles.add [baseV + tri[0], baseV + tri[1], baseV + tri[2]]
    inc placed
  if mesh.triangles.len > 0:
    mesh.validate()
  mesh

# ---------------------------------------------------------------------------
# Physical Multi-Stratum Ground, River Stone, Water, Grass & Litter Materials
# ---------------------------------------------------------------------------
material pub forestGround:
  base:
    albedo = vec3(0.072, 0.054, 0.036)
    roughness = 0.88
    metal = 0.0
    porosity = 0.94
    coat = 0.0
    coatRoughness = 0.10
    sheen = 0.16
  field:
    let wet = saturate(varying[0])
    let rockExp = saturate(varying[1])
    let flow = saturate(varying[2])
    let nUp = saturate(normal[1])
    # Rich multi-scale real earth micro-geometry: dark humus patches, Voronoi mud clods,
    # embedded sub-cm gravel grains, rain-pitted mud cracks, and stratified dark slate!
    let macroVar = fbm3(world * 0.72'f32, 4, seed = 17'u32) * 0.5'f32 + 0.5'f32
    let midClod = fbm3(world * 5.2'f32, 3, seed = 43'u32)
    let clods = voronoi3(world * 24.0'f32, 0.88'f32, seed = 71'u32).dist
    let gravel = voronoi3(world * 68.0'f32, 0.90'f32, seed = 109'u32)
    let grit = gravel.dist
    let pebbleSpeck = (1.0'f32 - smoothstep(0.18'f32, 0.44'f32, grit)) * smoothstep(0.35'f32, 0.85'f32, gravel.cellId)
    let fineSand = valueNoise3(world * 195.0'f32, seed = 151'u32)
    # Stratified dark charcoal-slate bedrock cleavage
    let strata = ridged3(vec3(world[0] * 3.2'f32, world[1] * 11.0'f32 + midClod * 0.9'f32, world[2] * 3.2'f32), 3, seed = 89'u32)
    # Alluvial silt flow ripples
    let siltRipple = sin((world[0] * 22.0'f32 + world[2] * 9.0'f32) + 3.4'f32 * midClod) * 0.5'f32 + 0.5'f32
    # Deep forest emerald-olive velvety cushion moss (ONLY on damp banks, never pastel lime!)
    let mossNoise = fbm3(world * 2.6'f32, 4, seed = 193'u32) * 0.5'f32 + 0.5'f32
    let mossMicro = valueNoise3(world * 62.0'f32, seed = 223'u32) * 0.5'f32 + 0.5'f32
    let mossMask = smoothstep(0.48'f32, 0.72'f32, mossNoise + wet * 0.18'f32 - flow * 0.45'f32) *
                   smoothstep(0.58'f32, 0.90'f32, nUp) * (1.0'f32 - smoothstep(0.75'f32, 0.96'f32, wet))
    let dryClodMask = 1.0'f32 - flow * 0.55'f32
  surface:
    # 1. Deep rich organic chocolate humus & damp clay loam + fine dark alluvial silt + charcoal slate
    let loam = lerp(vec3(0.042, 0.030, 0.020), vec3(0.105, 0.078, 0.052), macroVar * 0.65'f32 + 0.35'f32 * clods)
    let silt = lerp(vec3(0.068, 0.056, 0.042), vec3(0.125, 0.104, 0.076), siltRipple * 0.55'f32 + 0.45'f32 * grit)
    let slate = lerp(vec3(0.048, 0.052, 0.056), vec3(0.135, 0.128, 0.118), strata * 0.65'f32 + 0.35'f32 * macroVar)
    var baseCol = lerp(loam, silt, flow * 0.70'f32)
    baseCol = lerp(baseCol, slate, rockExp * 0.88'f32)
    # Embedded miniature quartz/slate gravel grains sparkling through the dark loam!
    baseCol = lerp(baseCol, vec3(0.18, 0.165, 0.145) * (0.65'f32 + 0.5'f32 * gravel.cellId), pebbleSpeck * 0.55'f32)
    baseCol = baseCol * (0.76'f32 + 0.34'f32 * clods + 0.16'f32 * fineSand)
    # 2. Deep velvety forest moss (rich dark olive-emerald, never neon!)
    let mossCol = lerp(vec3(0.022, 0.048, 0.012), vec3(0.068, 0.102, 0.024), mossMicro * 0.62'f32 + 0.38'f32 * macroVar)
    albedo = lerp(baseCol, mossCol, mossMask * 0.88'f32)
    roughness = clamp(lerp(0.92'f32, 0.78'f32, rockExp * 0.5'f32) + 0.06'f32 * mossMask - 0.12'f32 * pebbleSpeck, 0.58'f32, 0.96'f32)
    sheen = lerp(0.12'f32, 0.68'f32, mossMask)
  relief(eps = 0.0018'f32):
    (0.0068'f32 * (clods - 0.5'f32) * dryClodMask + 0.0028'f32 * (grit - 0.5'f32) +
     0.0022'f32 * pebbleSpeck + 0.0008'f32 * fineSand + 0.0065'f32 * strata * rockExp +
     0.0022'f32 * siltRipple * flow + 0.0020'f32 * mossMicro * mossMask) * (1.0'f32 - 0.50'f32 * wet)
  layer "capillaryWet", mode = wet, mask = smoothstep(0.14'f32, 0.90'f32, wet):
    porosity = 0.95
    coatRoughness = 0.032
    poolBias = 0.0052

material pub riverStone:
  base:
    albedo = vec3(0.105, 0.102, 0.098)
    roughness = 0.74
    metal = 0.0
    porosity = 0.86
    coat = 0.0
    coatRoughness = 0.08
  field:
    let hueId = varying[0]
    let wet = saturate(varying[1])
    let mossUp = saturate(varying[2])
    let macroRock = fbm3(world * 8.5'f32, 3, seed = 29'u32) * 0.5'f32 + 0.5'f32
    let grain = fbm3(world * 42.0'f32, 3, seed = 53'u32) * 0.5'f32 + 0.5'f32
    let mineral = voronoi3(world * 115.0'f32, 0.88'f32, seed = 97'u32).dist
    let crack = smoothstep(0.76'f32, 0.95'f32, ridged3(world * 18.0'f32, 3, seed = 137'u32))
    let lichen = smoothstep(0.62'f32, 0.84'f32, fbm3(world * 24.0'f32, 3, seed = 179'u32) * 0.5'f32 + 0.5'f32) * (1.0'f32 - wet) * smoothstep(0.2'f32, 0.7'f32, normal[1])
    let mossPatch = smoothstep(0.40'f32, 0.72'f32, fbm3(world * 10.0'f32, 3, seed = 211'u32) * 0.5'f32 + 0.5'f32) * mossUp
  surface:
    # Realistic wet-earth geology: dark wet basalt, weathered charcoal slate, speckled grey granite, warm iron-stained river stone!
    let cBasalt = vec3(0.048, 0.050, 0.054)
    let cSlate = vec3(0.082, 0.088, 0.092)
    let cGranite = vec3(0.145, 0.138, 0.130)
    let cIronstone = vec3(0.165, 0.118, 0.082)
    var stone =
      if hueId < 0.30'f32: lerp(cBasalt, cSlate, hueId / 0.30'f32)
      elif hueId < 0.68'f32: lerp(cSlate, cGranite, (hueId - 0.30'f32) / 0.38'f32)
      else: lerp(cGranite, cIronstone, (hueId - 0.68'f32) / 0.32'f32)
    stone = stone * (0.64'f32 + 0.42'f32 * grain + 0.24'f32 * macroRock + 0.18'f32 * mineral)
    stone = lerp(stone, stone * 0.28'f32, crack * 0.72'f32)
    # Subtle pale sage-ochre crustose lichen spots on dry upper rock surfaces
    stone = lerp(stone, vec3(0.18, 0.20, 0.14), lichen * 0.42'f32)
    let mossCol = vec3(0.030, 0.068, 0.016) * (0.70'f32 + 0.55'f32 * grain)
    albedo = lerp(stone, mossCol, mossPatch * 0.88'f32)
    roughness = clamp(0.70'f32 + 0.20'f32 * (1.0'f32 - grain) + 0.16'f32 * mossPatch, 0.44'f32, 0.95'f32)
    sheen = 0.68'f32 * mossPatch
  relief(eps = 0.0012'f32):
    0.0042'f32 * (grain - 0.5'f32) + 0.0020'f32 * (mineral - 0.5'f32) - 0.0038'f32 * crack
  layer "wetStone", mode = wet, mask = smoothstep(0.10'f32, 0.88'f32, wet):
    porosity = 0.90
    coatRoughness = 0.025
    poolBias = 0.0030

material pub fallenLeaf:
  base:
    albedo = vec3(0.18, 0.085, 0.032)
    roughness = 0.52
    metal = 0.0
    porosity = 0.82
    coat = 0.16
    coatRoughness = 0.20
    sss = 0.22
    sssRadius = vec3(0.002'f32, 0.001'f32, 0.0005'f32)
  field:
    let hue = varying[0]
    let wet = saturate(varying[1])
    let mottle = fbm3(world * 55.0'f32, 2, seed = 419'u32) * 0.5'f32 + 0.5'f32
  surface:
    let russet = vec3(0.18, 0.068, 0.025)
    let ochre = vec3(0.24, 0.145, 0.045)
    let darkOak = vec3(0.095, 0.055, 0.028)
    let c = if hue < 0.45'f32: lerp(darkOak, russet, hue / 0.45'f32)
            else: lerp(russet, ochre, (hue - 0.45'f32) / 0.55'f32)
    albedo = c * (0.72'f32 + 0.48'f32 * mottle)
  layer "wetLeaf", mode = wet, mask = smoothstep(0.15'f32, 0.85'f32, wet):
    porosity = 0.84
    coatRoughness = 0.035
    poolBias = 0.0020

material pub puddleWater:
  base:
    albedo = vec3(0.95, 0.97, 0.96)
    roughness = 0.014
    metal = 0.0
    refract = 1.0
    ior = 1.333
  field:
    let rip1 = fbm3(world * 14.0'f32, 2, seed = 311'u32)
    let rip2 = sin(world[0] * 38.0'f32 + world[2] * 29.0'f32 + rip1 * 2.5'f32)
  relief(eps = 0.002'f32):
    0.00010'f32 * rip1 + 0.000045'f32 * rip2

material pub wildGrass:
  base:
    albedo = vec3(0.072, 0.155, 0.028)
    roughness = 0.36
    metal = 0.0
    coat = 0.18
    coatRoughness = 0.28
    sheen = 0.35
    sss = 0.58
    sssRadius = vec3(0.002'f32, 0.004'f32, 0.001'f32)
  field:
    let strandVar = varying[0]
    let along = varying[1]
    let colorTag = varying[2]
  surface:
    let isDry = 1.0'f32 - smoothstep(0.28'f32, 0.52'f32, colorTag)
    let freshRoot = vec3(0.042, 0.095, 0.018)
    let freshTip = lerp(vec3(0.095, 0.205, 0.036), vec3(0.145, 0.235, 0.048), strandVar)
    let fresh = lerp(freshRoot, freshTip, along)
    let dryBlade = lerp(vec3(0.22, 0.155, 0.068), vec3(0.36, 0.27, 0.12), strandVar * 0.6'f32 + along * 0.4'f32)
    albedo = lerp(fresh, dryBlade, isDry)
    roughness = lerp(0.34'f32, 0.56'f32, isDry)

material pub forestLitter:
  base:
    albedo = vec3(0.14, 0.082, 0.040)
    roughness = 0.58
    metal = 0.0
    coat = 0.12
    coatRoughness = 0.24
  field:
    let strandVar = varying[0]
    let wet = saturate(varying[2])
  surface:
    let pineNeedle = lerp(vec3(0.145, 0.075, 0.034), vec3(0.24, 0.145, 0.068), strandVar)
    albedo = pineNeedle * (1.0'f32 - 0.50'f32 * wet)
    roughness = clamp(lerp(0.62'f32, 0.18'f32, wet), 0.14'f32, 0.78'f32)
    coat = 0.55'f32 * wet

# ---------------------------------------------------------------------------
# Additional Procedural 3D Micro-Geometry: Gnarled Roots/Driftwood & Ferns
# ---------------------------------------------------------------------------
proc scatterBranches*(
    g: GroundPatch,
    count: int,
    minLen = 0.45'f32,
    maxLen = 1.45'f32,
    minRad = 0.012'f32,
    maxRad = 0.042'f32,
    seed = 811'u32,
    maskFn: GroundUplift = nil,
    embed = 0.35'f32,
): Mesh =
  ## Generate tapered, gnarled 3D fallen driftwood branches or exposed mossy tree roots
  ## hugging the eroded terrain with optional secondary fork twigs and per-vertex `[id, wet, moss]`.
  if count <= 0: return Mesh()
  const rings = 14
  const sides = 9
  var mesh = Mesh()
  var cosT, sinT: array[sides, float32]
  for s in 0..<sides:
    let a = Turn * float32(s) / float32(sides)
    cosT[s] = cos(a); sinT[s] = sin(a)

  proc addLimb(pts: openArray[Vec3], r0, r1, idVal: float32) =
    let m = pts.len
    if m < 2: return
    let baseV = int32(mesh.vertices.len)
    var nrm = vec3(0, 1, 0)
    for j in 0..<m:
      let vf = float32(j) / float32(m - 1)
      let tang =
        if j == 0: safeUnit(pts[1] - pts[0])
        elif j == m - 1: safeUnit(pts[m - 1] - pts[m - 2])
        else: safeUnit(pts[j + 1] - pts[j - 1])
      let proj = nrm - tang * dot(nrm, tang)
      nrm = if length(proj) > 1e-5'f32: safeUnit(proj) else: safeUnit(cross(tang, vec3(1, 0, 0)))
      let binrm = safeUnit(cross(tang, nrm))
      let rBase = lerp(r0, r1, pow(vf, 0.80'f32))
      let gs = sampleGround(g, pts[j][0], pts[j][2])
      for s in 0..<sides:
        let knot = 1.0'f32 + 0.14'f32 * fbm3(pts[j] * 14.0'f32 + vec3(cosT[s], sinT[s], vf * 4.0'f32), 2, seed = seed)
        let radDir = safeUnit(nrm * cosT[s] + binrm * sinT[s])
        let pos = pts[j] + radDir * (rBase * knot)
        let hAbove = pos[1] - gs.height
        let vWet = saturate(max(if pos[1] < gs.height + gs.waterDepth + 0.004'f32 and gs.waterDepth > 0.001'f32: 1.0'f32 else: 0.0'f32,
                                gs.wetness * (1.0'f32 - smoothstep(0.01'f32, 0.05'f32, hAbove))))
        let mossUp = smoothstep(0.35'f32, 0.85'f32, radDir[1]) * smoothstep(0.08'f32, 0.55'f32, gs.wetness)
        mesh.vertices.add Point[Local](pos)
        mesh.normals.add Normal[Local](radDir)
        mesh.uv.add [float32(s) / float32(sides), vf]
        mesh.varying.add [idVal, vWet, mossUp]
    for j in 0 ..< m - 1:
      let rowA = baseV + int32(j * sides)
      let rowB = baseV + int32((j + 1) * sides)
      for s in 0..<sides:
        let sn = (s + 1) mod sides
        mesh.triangles.add [rowA + int32(s), rowA + int32(sn), rowB + int32(sn)]
        mesh.triangles.add [rowA + int32(s), rowB + int32(sn), rowB + int32(s)]
    # Cap both ends cleanly
    let cap0 = int32(mesh.vertices.len)
    let t0 = safeUnit(pts[0] - pts[1])
    mesh.vertices.add Point[Local](pts[0] + t0 * (r0 * 0.3'f32))
    mesh.normals.add Normal[Local](t0)
    mesh.uv.add [0.5'f32, 0.0'f32]
    mesh.varying.add [idVal, 0.4'f32, 0.0'f32]
    for s in 0..<sides:
      let sn = (s + 1) mod sides
      mesh.triangles.add [baseV + int32(sn), baseV + int32(s), cap0]
    let cap1 = int32(mesh.vertices.len)
    let t1 = safeUnit(pts[m - 1] - pts[m - 2])
    mesh.vertices.add Point[Local](pts[m - 1] + t1 * (r1 * 0.5'f32))
    mesh.normals.add Normal[Local](t1)
    mesh.uv.add [0.5'f32, 1.0'f32]
    mesh.varying.add [idVal, 0.3'f32, 0.0'f32]
    let lastRow = baseV + int32((m - 1) * sides)
    for s in 0..<sides:
      let sn = (s + 1) mod sides
      mesh.triangles.add [lastRow + int32(s), lastRow + int32(sn), cap1]

  var placed = 0
  for attempt in 0 ..< count * 12:
    if placed >= count: break
    let u = (float32(attempt) * 0.75487766'f32 + hashU(attempt, 0, seed) * 0.08'f32) mod 1.0'f32
    let v = (float32(attempt) * 0.56984029'f32 + hashU(attempt, 1, seed) * 0.08'f32) mod 1.0'f32
    let sx = g.spec.originX + lerp(0.08'f32, 0.92'f32, u) * g.spec.widthX
    let sz = g.spec.originZ + lerp(0.08'f32, 0.92'f32, v) * g.spec.depthZ
    if maskFn != nil and hashU(attempt, 2, seed) > clamp(maskFn(sx, sz), 0.0'f32, 1.0'f32): continue
    let ln = lerp(minLen, maxLen, hashU(attempt, 3, seed))
    let r0 = lerp(minRad, maxRad, hashU(attempt, 4, seed))
    let r1 = r0 * lerp(0.24'f32, 0.52'f32, hashU(attempt, 5, seed))
    let ang = hashU(attempt, 6, seed) * Turn
    let bend = (hashU(attempt, 7, seed) - 0.5'f32) * 0.65'f32
    let archH = lerp(0.0'f32, 0.048'f32, hashU(attempt, 8, seed))
    let fwd = vec3(cos(ang), 0, sin(ang))
    let side = vec3(-sin(ang), 0, cos(ang))
    let idVal = hashU(attempt, 9, seed)

    var pts = newSeq[Vec3](rings)
    for j in 0..<rings:
      let f = float32(j) / float32(rings - 1)
      let fC = f - 0.5'f32
      let sway = sin(f * float32(PI) * 1.4'f32) * bend * ln * 0.25'f32
      let px = sx + fwd[0] * (fC * ln) + side[0] * sway
      let pz = sz + fwd[2] * (fC * ln) + side[2] * sway
      let gs = sampleGround(g, px, pz)
      let radAt = lerp(r0, r1, f)
      let lift = archH * sin(f * float32(PI))
      pts[j] = vec3(px, gs.height + radAt * (1.0'f32 - embed) + lift, pz)
    addLimb(pts, r0, r1, idVal)

    # Organic secondary fork branch sprouting mid-limb!
    if hashU(attempt, 10, seed) > 0.35'f32:
      let forkIdx = 5 + int(hashU(attempt, 11, seed) * 4.0'f32)
      let forkStart = pts[forkIdx]
      let forkSign = if hashU(attempt, 12, seed) > 0.5'f32: 1.0'f32 else: -1.0'f32
      let fDir = safeUnit(fwd * 0.72'f32 + side * (forkSign * 0.68'f32))
      let fLen = ln * lerp(0.26'f32, 0.44'f32, hashU(attempt, 13, seed))
      var fPts = newSeq[Vec3](7)
      for j in 0..6:
        let ff = float32(j) / 6.0'f32
        let px = forkStart[0] + fDir[0] * (ff * fLen)
        let pz = forkStart[2] + fDir[2] * (ff * fLen)
        let gs = sampleGround(g, px, pz)
        let fRad = lerp(r0 * 0.48'f32, r1 * 0.32'f32, ff)
        let baseH = lerp(forkStart[1], gs.height + fRad * 0.85'f32 + 0.025'f32 * ff, ff)
        fPts[j] = vec3(px, baseH, pz)
      addLimb(fPts, r0 * 0.48'f32, r1 * 0.28'f32, idVal)
    inc placed

  if mesh.triangles.len > 0:
    mesh.validate()
  mesh

proc scatterFerns*(
    g: GroundPatch,
    clumps: int,
    frondsPerClump = 9,
    minLen = 0.24'f32,
    maxLen = 0.48'f32,
    seed = 941'u32,
    maskFn: GroundUplift = nil,
): Mesh =
  ## Build true 3D multi-pinna sword-fern crowns radiating gracefully outward from damp forest banks.
  if clumps <= 0 or frondsPerClump <= 0: return Mesh()
  var mesh = Mesh()
  var placed = 0
  for attempt in 0 ..< clumps * 12:
    if placed >= clumps: break
    let u = (float32(attempt) * 0.75487766'f32 + hashU(attempt, 0, seed) * 0.07'f32) mod 1.0'f32
    let v = (float32(attempt) * 0.56984029'f32 + hashU(attempt, 1, seed) * 0.07'f32) mod 1.0'f32
    let cx = g.spec.originX + lerp(0.06'f32, 0.94'f32, u) * g.spec.widthX
    let cz = g.spec.originZ + lerp(0.06'f32, 0.94'f32, v) * g.spec.depthZ
    let gs = sampleGround(g, cx, cz)
    if gs.waterDepth > 0.004'f32 or gs.slope > 1.05'f32: continue
    if maskFn != nil and hashU(attempt, 2, seed) > clamp(maskFn(cx, cz), 0.0'f32, 1.0'f32): continue

    let baseYaw = hashU(attempt, 3, seed) * Turn
    let crownHue = hashU(attempt, 4, seed)
    for fi in 0..<frondsPerClump:
      let fid = placed * frondsPerClump + fi
      let ang = baseYaw + (float32(fi) / float32(frondsPerClump)) * Turn + (hashU(fid, 0, seed + 17'u32) - 0.5'f32) * 0.42'f32
      let fLen = lerp(minLen, maxLen, hashU(fid, 1, seed + 17'u32))
      let archRise = fLen * lerp(0.32'f32, 0.62'f32, hashU(fid, 2, seed + 17'u32))
      let fwd = vec3(cos(ang), 0, sin(ang))
      let right = vec3(-sin(ang), 0, cos(ang))
      let rootP = vec3(cx, gs.height - 0.004'f32, cz)

      # 13 pinna pairs along the gracefully arching rachis!
      const nPinnae = 13
      for pi in 1..nPinnae:
        let t = float32(pi) / float32(nPinnae + 1)
        let tNext = float32(pi + 1) / float32(nPinnae + 1)
        let spinePos = rootP + fwd * (fLen * t) + vec3(0, archRise * sin(t * float32(PI) * 0.82'f32) - 0.04'f32 * fLen * t * t, 0)
        let spineNext = rootP + fwd * (fLen * tNext) + vec3(0, archRise * sin(tNext * float32(PI) * 0.82'f32) - 0.04'f32 * fLen * tNext * tNext, 0)
        let fTang = safeUnit(spineNext - spinePos)
        let widthEnv = sin(pow(t, 0.65'f32) * float32(PI))
        let pinLen = fLen * 0.22'f32 * (0.22'f32 + 0.78'f32 * widthEnv)
        let pinHalfW = pinLen * 0.20'f32

        for sideSgn in [-1.0'f32, 1.0'f32]:
          let pDir = safeUnit(right * sideSgn + fTang * 0.28'f32 + vec3(0, -0.14'f32, 0))
          let pMid = spinePos + pDir * (pinLen * 0.52'f32) + vec3(0, 0.004'f32, 0)
          let pTip = spinePos + pDir * pinLen + vec3(0, -0.006'f32, 0)
          let pA = spinePos - fTang * pinHalfW
          let pB = spinePos + fTang * pinHalfW
          let pMA = pMid - fTang * (pinHalfW * 0.85'f32)
          let pMB = pMid + fTang * (pinHalfW * 0.85'f32)
          var nUp = safeUnit(cross(pDir, fTang))
          if nUp[1] < 0'f32: nUp = nUp * -1.0'f32
          let bv = int32(mesh.vertices.len)
          for pt in [pA, pB, pMA, pMB, pTip]:
            mesh.vertices.add Point[Local](pt)
            mesh.normals.add Normal[Local](nUp)
            mesh.uv.add [t, 0.5'f32]
            mesh.varying.add [crownHue, t, 0.0'f32]
          mesh.triangles.add [bv + 0, bv + 1, bv + 3]
          mesh.triangles.add [bv + 0, bv + 3, bv + 2]
          mesh.triangles.add [bv + 2, bv + 3, bv + 4]
    inc placed
  if mesh.triangles.len > 0:
    mesh.validate()
  mesh

# ---------------------------------------------------------------------------
# Sharp-Cleaved Geological Slabs / Seracs / Hexagonal Prisms & Ocean Spectrum
# ---------------------------------------------------------------------------
proc scatterSlabs*(
    g: GroundPatch,
    count = 64,
    minScale = 0.14'f32,
    maxScale = 0.55'f32,
    aspectY = 0.65'f32,
    tilt = 0.52'f32,
    sidesMin = 5,
    sidesMax = 7,
    seed = 7717'u32,
    maskFn: GroundUplift = nil,
    embed = 0.42'f32,
    chipAmp = 0.10'f32,
): Mesh =
  ## Scatter naturally chipped, weathered fractured geological slabs (serrated glacier seracs,
  ## weathered hexagonal basalt columns, or fractured slate ledges) with subdivided chipped faces
  ## so they read as authentic fractured geology — never low-poly flat CAD boxes or blobby potatoes!
  if count <= 0: return Mesh()
  var mesh = Mesh()
  var placed = 0
  let maxAttempts = count * 12
  const segH = 4
  const segW = 3
  for attempt in 0..<maxAttempts:
    if placed >= count: break
    let u = (float32(attempt) * 0.75487766'f32 + hashU(attempt, 0, seed) * 0.08'f32) mod 1.0'f32
    let v = (float32(attempt) * 0.56984029'f32 + hashU(attempt, 1, seed) * 0.08'f32) mod 1.0'f32
    let wx = g.spec.originX + lerp(0.03'f32, 0.97'f32, u) * g.spec.widthX
    let wz = g.spec.originZ + lerp(0.03'f32, 0.97'f32, v) * g.spec.depthZ
    if maskFn != nil:
      let m = clamp(maskFn(wx, wz), 0.0'f32, 1.0'f32)
      if hashU(attempt, 2, seed) > m: continue
    let gs = sampleGround(g, wx, wz)

    let sizeT = pow(hashU(attempt, 3, seed), 1.85'f32)
    let r = lerp(minScale, maxScale, sizeT)
    let h = r * aspectY * lerp(0.60'f32, 1.45'f32, hashU(attempt, 4, seed))
    let taper = lerp(0.52'f32, 0.94'f32, hashU(attempt, 5, seed))
    let shearX = (hashU(attempt, 6, seed) - 0.5'f32) * r * 0.45'f32
    let shearZ = (hashU(attempt, 7, seed) - 0.5'f32) * r * 0.45'f32
    let topSlopeX = (hashU(attempt, 8, seed) - 0.5'f32) * h * 0.54'f32
    let topSlopeZ = (hashU(attempt, 9, seed) - 0.5'f32) * h * 0.54'f32
    let nSides = clamp(sidesMin + int(hashU(attempt, 10, seed) * float32(sidesMax - sidesMin + 1)), 4, 8)

    let yaw = hashU(attempt, 11, seed) * Turn
    let pitch = (hashU(attempt, 12, seed) - 0.5'f32) * tilt
    let roll = (hashU(attempt, 13, seed) - 0.5'f32) * tilt
    let cy = cos(yaw); let sy = sin(yaw)
    let cp = cos(pitch); let sp = sin(pitch)
    let cr = cos(roll); let sr = sin(roll)
    let seatY = gs.height - h * embed
    let hueId = hashU(attempt, 14, seed)
    let slabSeed = seed xor (uint32(attempt) * 2654435761'u32)

    proc xform(p: Vec3): Vec3 =
      let p1 = vec3(p[0] * cr - p[1] * sr, p[0] * sr + p[1] * cr, p[2])
      let p2 = vec3(p1[0], p1[1] * cp - p1[2] * sp, p1[1] * sp + p1[2] * cp)
      let p3 = vec3(p2[0] * cy + p2[2] * sy, p2[1], -p2[0] * sy + p2[2] * cy)
      vec3(wx + p3[0], seatY + p3[1], wz + p3[2])

    proc chipPoint(localP: Vec3): Vec3 =
      ## Pure function of localP only so shared side/top edges displace identically (100% watertight!).
      let outDir = safeUnit(vec3(localP[0], (localP[1] - h * 0.45'f32) * 0.75'f32, localP[2]))
      let q = localP * (3.2'f32 / max(r, 0.04'f32))
      let n1 = fbm3(q, 3, seed = slabSeed)
      let n2 = ridged3(q * 1.9'f32, 2, seed = slabSeed xor 0x9e3779b9'u32) - 0.5'f32
      let strata = sin(localP[1] / max(h, 0.02'f32) * 14.0'f32 + n1 * 2.5'f32) * 0.35'f32
      let disp = (n1 * 0.65'f32 + n2 * 0.55'f32 + strata * 0.35'f32) * (r * chipAmp)
      xform(localP + outDir * disp)

    var botBase = newSeq[Vec3](nSides)
    var topBase = newSeq[Vec3](nSides)
    for k in 0..<nSides:
      let a = (float32(k) / float32(nSides)) * Turn + (hashU(attempt, uint32(20 + k), seed) - 0.5'f32) * 0.30'f32
      let rk = r * lerp(0.72'f32, 1.22'f32, hashU(attempt, uint32(30 + k), seed))
      let bx = cos(a) * rk
      let bz = sin(a) * rk
      let tx = bx * taper + shearX
      let tz = bz * taper + shearZ
      let ty = h + (tx / max(r, 1e-4'f32)) * topSlopeX + (tz / max(r, 1e-4'f32)) * topSlopeZ
      botBase[k] = vec3(bx, 0.0'f32, bz)
      topBase[k] = vec3(tx, ty, tz)

    proc emitTri(a, b, c: Vec3) =
      let fn = safeUnit(cross(b - a, c - a))
      let bv = int32(mesh.vertices.len)
      for pt in [a, b, c]:
        let above = max(0.0'f32, pt[1] - gs.height)
        let wetWick = saturate(gs.wetness * exp(-above * 6.5'f32))
        mesh.vertices.add Point[Local](pt)
        mesh.normals.add Normal[Local](fn)
        mesh.uv.add [0.5'f32, clamp(above / max(h, 0.01'f32), 0.0'f32, 1.0'f32)]
        mesh.varying.add [hueId, wetWick, saturate(fn[1])]
      mesh.triangles.add [bv, bv + 1, bv + 2]

    # Subdivided chipped side cleavage planes (100% watertight organic fractured rock/ice walls!)
    for k in 0..<nSides:
      let kn = (k + 1) mod nSides
      let b0 = botBase[k]; let b1 = botBase[kn]
      let t0 = topBase[k]; let t1 = topBase[kn]
      var grid = newSeq[Vec3]((segH + 1) * (segW + 1))
      for ih in 0..segH:
        let fh = float32(ih) / float32(segH)
        let pL = lerp(b0, t0, fh)
        let pR = lerp(b1, t1, fh)
        for iw in 0..segW:
          let fw = float32(iw) / float32(segW)
          let lp = lerp(pL, pR, fw)
          grid[ih * (segW + 1) + iw] = chipPoint(lp)
      for ih in 0..<segH:
        for iw in 0..<segW:
          let p00 = grid[ih * (segW + 1) + iw]
          let p10 = grid[ih * (segW + 1) + iw + 1]
          let p01 = grid[(ih + 1) * (segW + 1) + iw]
          let p11 = grid[(ih + 1) * (segW + 1) + iw + 1]
          emitTri(p00, p01, p11)
          emitTri(p00, p11, p10)

    # Subdivided chipped top cleavage fracture cap (2 rings + jagged center, watertight with sides!)
    var topCenterL = vec3(0, 0, 0)
    for k in 0..<nSides: topCenterL = topCenterL + topBase[k]
    topCenterL = topCenterL * (1.0'f32 / float32(nSides))
    let centerPt = chipPoint(topCenterL)
    for k in 0..<nSides:
      let kn = (k + 1) mod nSides
      let t0 = topBase[k]; let t1 = topBase[kn]
      for iw in 0..<segW:
        let f0 = float32(iw) / float32(segW)
        let f1 = float32(iw + 1) / float32(segW)
        let e0 = lerp(t0, t1, f0)
        let e1 = lerp(t0, t1, f1)
        let m0 = lerp(topCenterL, e0, 0.52'f32)
        let m1 = lerp(topCenterL, e1, 0.52'f32)
        let pe0 = chipPoint(e0)
        let pe1 = chipPoint(e1)
        let pm0 = chipPoint(m0)
        let pm1 = chipPoint(m1)
        emitTri(centerPt, pm1, pm0)
        emitTri(pm0, pm1, pe1)
        emitTri(pm0, pe1, pe0)
    inc placed

  if mesh.triangles.len > 0:
    mesh.validate()
  mesh

func sampleOceanSpectrum*(wx, wz: float32, swellScale = 1.0'f32): tuple[h, gx, gz: float32] =
  ## 10-component non-commensurate directional ocean wave spectrum (Phillips-style spread across
  ## [-58..+58] deg, wavelengths 5.5m down to 0.18m) returning exact height & analytical gradient
  ## with ZERO periodic horizontal stripes!
  const waves: array[10, array[4, float32]] = [
    # [kx, kz, amp, phase]
    [ 0.28'f32,  1.15'f32, 0.0052'f32, 0.40'f32],
    [-0.64'f32,  1.42'f32, 0.0044'f32, 1.75'f32],
    [ 0.92'f32,  1.88'f32, 0.0036'f32, 3.12'f32],
    [-1.35'f32,  2.45'f32, 0.0028'f32, 0.95'f32],
    [ 1.82'f32,  3.20'f32, 0.0022'f32, 4.41'f32],
    [-2.40'f32,  4.10'f32, 0.0017'f32, 2.28'f32],
    [ 3.15'f32,  5.60'f32, 0.0012'f32, 5.10'f32],
    [-4.30'f32,  7.40'f32, 0.00085'f32, 1.15'f32],
    [ 5.90'f32,  9.80'f32, 0.00058'f32, 3.80'f32],
    [-7.80'f32, 13.40'f32, 0.00038'f32, 0.62'f32],
  ]
  var h = 0.0'f32
  var gx = 0.0'f32
  var gz = 0.0'f32
  for w in waves:
    let kx = w[0]; let kz = w[1]; let a = w[2] * swellScale
    let ph = wx * kx + wz * kz + w[3]
    # Trochoidal peaked crest shaping (sharper crests, broader troughs like real water!)
    let s = sin(ph)
    let c = cos(ph)
    let sh = s + 0.22'f32 * (s * s - 0.5'f32)
    let dsh = c * (1.0'f32 + 0.44'f32 * s)
    h += a * sh
    gx += a * dsh * kx
    gz += a * dsh * kz
  (h, gx, gz)

func aeolianRipple*(wx, wz: float32): tuple[h, crest: float32] =
  ## Shared physical Sahara/Arrakis asymmetric aeolian wind-ripple field with organic bifurcations.
  ## Returns height offset (metres, ~1.2 cm peak) and crest sorting mask [0..1] (1 = coarse-grain crest).
  let p = vec3(wx, 0.0'f32, wz)
  let warp1 = fbm3(p * 0.28'f32, 3, seed = 47'u32)
  let warp2 = fbm3(p * 1.05'f32, 3, seed = 71'u32)
  let bifur = fbm3(vec3(wx * 0.55'f32, 0.0'f32, wz * 0.22'f32), 2, seed = 91'u32)
  let rPhase = wx * 10.5'f32 + wz * 28.0'f32 + 4.8'f32 * warp1 + 1.35'f32 * warp2 + 2.2'f32 * sin(bifur * 3.1'f32)
  let s1 = sin(rPhase + 0.52'f32 * sin(rPhase)) * 0.5'f32 + 0.5'f32
  let crest = pow(s1, 1.55'f32)
  let rPhase2 = wx * 25.0'f32 + wz * 66.0'f32 + 5.2'f32 * warp1
  let crest2 = pow(sin(rPhase2 + 0.35'f32 * sin(rPhase2)) * 0.5'f32 + 0.5'f32, 1.35'f32)
  (0.0115'f32 * crest + 0.0020'f32 * crest2, crest)

proc scatterSandGrains*(
    g: GroundPatch,
    count = 35000,
    minRad = 0.0009'f32,
    maxRad = 0.0036'f32,
    boxMinX = -4.0'f32,
    boxMaxX = 4.0'f32,
    boxMinZ = -6.0'f32,
    boxMaxZ = 2.0'f32,
    seed = 9091'u32,
    crestBias = 0.78'f32,
    airborneMaxH = 0.0'f32,
    rippleScale = 1.0'f32,
    surfaceHeightFn: GroundUplift = nil,
    maskFn: GroundUplift = nil,
): Mesh =
  ## Scatter tens of thousands of real 3D physical faceted sand/quartz/magnetite grains (8 tris/grain)
  ## concentrated along wind-sorted ripple crests or saltating mid-air in desert wind!
  ## Stores `[mineralId, sizeNorm, isAirborne]` in `varying`.
  if count <= 0: return Mesh()
  var mesh = Mesh(
    vertices: newSeqOfCap[Point[Local]](count * 6),
    normals: newSeqOfCap[Normal[Local]](count * 6),
    uv: newSeqOfCap[array[2, float32]](count * 6),
    varying: newSeqOfCap[Vec3](count * 6),
    triangles: newSeqOfCap[array[3, int32]](count * 8),
  )
  # Lightweight faceted quartz-grain octahedron (6 verts, 8 tris -> 50k grains = 400k tris!)
  const octVerts: array[6, Vec3] = [
    [ 1.0'f32,  0.0'f32,  0.0'f32],
    [-1.0'f32,  0.0'f32,  0.0'f32],
    [ 0.0'f32,  1.0'f32,  0.0'f32],
    [ 0.0'f32, -1.0'f32,  0.0'f32],
    [ 0.0'f32,  0.0'f32,  1.0'f32],
    [ 0.0'f32,  0.0'f32, -1.0'f32],
  ]
  const octTris: array[8, array[3, int32]] = [
    [0'i32, 2, 4], [4'i32, 2, 1], [1'i32, 2, 5], [5'i32, 2, 0],
    [4'i32, 3, 0], [1'i32, 3, 4], [5'i32, 3, 1], [0'i32, 3, 5],
  ]

  var placed = 0
  let maxAttempts = count * 8
  let spanX = boxMaxX - boxMinX
  let spanZ = boxMaxZ - boxMinZ
  for attempt in 0..<maxAttempts:
    if placed >= count: break
    let u = (float32(attempt) * 0.75487766'f32 + hashU(attempt, 0, seed) * 0.09'f32) mod 1.0'f32
    let v = (float32(attempt) * 0.56984029'f32 + hashU(attempt, 1, seed) * 0.09'f32) mod 1.0'f32
    let wx = boxMinX + u * spanX
    let wz = boxMinZ + v * spanZ
    if maskFn != nil:
      let m = clamp(maskFn(wx, wz), 0.0'f32, 1.0'f32)
      if hashU(attempt, 2, seed) > m: continue
    let rip = aeolianRipple(wx, wz)
    # Wind-sorting physics: coarser grains accumulate heavily along ripple crests!
    if crestBias > 0.0'f32:
      let acceptP = lerp(1.0'f32, 0.14'f32 + 0.86'f32 * smoothstep(0.18'f32, 0.88'f32, rip.crest), crestBias)
      if hashU(attempt, 3, seed) > acceptP: continue

    let baseY =
      if surfaceHeightFn != nil: surfaceHeightFn(wx, wz)
      else: sampleGround(g, wx, wz).height + rip.h * rippleScale

    # Power-law sand grain distribution (many fine quartz grains, fewer coarse crest pebbles!)
    let sizeT = pow(hashU(attempt, 4, seed), 2.3'f32)
    let rad = lerp(minRad, maxRad, sizeT) * lerp(0.75'f32, 1.25'f32, rip.crest)
    let sx = rad * lerp(0.78'f32, 1.38'f32, hashU(attempt, 5, seed))
    let sy = rad * lerp(0.55'f32, 0.92'f32, hashU(attempt, 6, seed))
    let sz = rad * lerp(0.78'f32, 1.32'f32, hashU(attempt, 7, seed))

    let yaw = hashU(attempt, 8, seed) * Turn
    let pitch = (hashU(attempt, 9, seed) - 0.5'f32) * 1.1'f32
    let cy = cos(yaw); let syA = sin(yaw)
    let cp = cos(pitch); let sp = sin(pitch)

    let airLift =
      if airborneMaxH > 0.0'f32: 0.0025'f32 + pow(hashU(attempt, 10, seed), 2.6'f32) * airborneMaxH
      else: 0.0'f32
    let seatY = baseY + airLift + (if airborneMaxH > 0.0'f32: 0.0'f32 else: sy * 0.25'f32)
    let mineralId = hashU(attempt, 11, seed)
    let isAir = if airborneMaxH > 0.0'f32: 1.0'f32 else: 0.0'f32

    let bv = int32(mesh.vertices.len)
    for vi in 0..5:
      let ov = octVerts[vi]
      let p0 = vec3(ov[0] * sx, ov[1] * sy, ov[2] * sz)
      let p1 = vec3(p0[0], p0[1] * cp - p0[2] * sp, p0[1] * sp + p0[2] * cp)
      let p2 = vec3(p1[0] * cy + p1[2] * syA, p1[1], -p1[0] * syA + p1[2] * cy)
      let n1 = vec3(ov[0], ov[1] * cp - ov[2] * sp, ov[1] * sp + ov[2] * cp)
      let n2 = safeUnit(vec3(n1[0] * cy + n1[2] * syA, n1[1], -n1[0] * syA + n1[2] * cy))
      mesh.vertices.add Point[Local](vec3(wx + p2[0], seatY + p2[1], wz + p2[2]))
      mesh.normals.add Normal[Local](n2)
      mesh.uv.add [0.5'f32, 0.5'f32]
      mesh.varying.add [mineralId, sizeT, isAir]
    for tri in octTris:
      mesh.triangles.add [bv + tri[0], bv + tri[1], bv + tri[2]]
    inc placed

  if mesh.triangles.len > 0:
    mesh.validate()
  mesh

proc scatterSaltationAt*(
    g: GroundPatch,
    count = 10000,
    timeSec = 0.0'f32,
    windVelX = 1.65'f32,
    windVelZ = -0.35'f32,
    gustFactor = 1.0'f32,
    minRad = 0.0005'f32,
    maxRad = 0.0016'f32,
    boxMinX = -4.0'f32,
    boxMaxX = 1.0'f32,
    boxMinZ = 0.2'f32,
    boxMaxZ = 3.4'f32,
    maxHopH = 0.12'f32,
    seed = 9403'u32,
    surfaceHeightFn: GroundUplift = nil,
): Mesh =
  ## Animate thousands of physical 3D windblown sand/snow particles performing parabolic ballistic
  ## saltation hops across the terrain surface! Toroidal advection inside [boxMin..boxMax] prevents
  ## empty edges or popping while each grain bounces off exact `surfaceHeightFn(wx, wz)` crests.
  if count <= 0 or gustFactor <= 0.01'f32: return Mesh()
  var mesh = Mesh(
    vertices: newSeqOfCap[Point[Local]](count * 6),
    normals: newSeqOfCap[Normal[Local]](count * 6),
    uv: newSeqOfCap[array[2, float32]](count * 6),
    varying: newSeqOfCap[Vec3](count * 6),
    triangles: newSeqOfCap[array[3, int32]](count * 8),
  )
  const octVerts: array[6, Vec3] = [
    [ 1.0'f32,  0.0'f32,  0.0'f32],
    [-1.0'f32,  0.0'f32,  0.0'f32],
    [ 0.0'f32,  1.0'f32,  0.0'f32],
    [ 0.0'f32, -1.0'f32,  0.0'f32],
    [ 0.0'f32,  0.0'f32,  1.0'f32],
    [ 0.0'f32,  0.0'f32, -1.0'f32],
  ]
  const octTris: array[8, array[3, int32]] = [
    [0'i32, 2, 4], [4'i32, 2, 1], [1'i32, 2, 5], [5'i32, 2, 0],
    [4'i32, 3, 0], [1'i32, 3, 4], [5'i32, 3, 1], [0'i32, 3, 5],
  ]

  let spanX = max(boxMaxX - boxMinX, 0.01'f32)
  let spanZ = max(boxMaxZ - boxMinZ, 0.01'f32)
  # Scale active particle count smoothly with gust intensity while preserving deterministic IDs!
  let activeCount = clamp(int(float32(count) * clamp(gustFactor, 0.0'f32, 1.0'f32)), 0, count)
  for i in 0..<activeCount:
    let u0 = hashU(i, 0, seed)
    let v0 = hashU(i, 1, seed)
    let speedMul = lerp(0.55'f32, 1.55'f32, hashU(i, 2, seed))
    let gustSpeed = lerp(0.55'f32, 1.35'f32, gustFactor)
    # Continuous toroidal horizontal drift in the wind direction
    let driftX = (u0 * spanX + timeSec * windVelX * speedMul * gustSpeed)
    let driftZ = (v0 * spanZ + timeSec * windVelZ * speedMul * gustSpeed)
    var ux = (driftX / spanX) mod 1.0'f32
    var vz = (driftZ / spanZ) mod 1.0'f32
    if ux < 0.0'f32: ux += 1.0'f32
    if vz < 0.0'f32: vz += 1.0'f32
    let wx = boxMinX + ux * spanX
    let wz = boxMinZ + vz * spanZ

    let baseY =
      if surfaceHeightFn != nil: surfaceHeightFn(wx, wz)
      else: sampleGround(g, wx, wz).height + aeolianRipple(wx, wz).h

    # Parabolic ballistic saltation hop: 4 * p * (1 - p) peaks cleanly mid-flight and touches sand at impact!
    let hopFreq = lerp(1.4'f32, 3.8'f32, hashU(i, 3, seed))
    let phase0 = hashU(i, 4, seed)
    let hopP = (phase0 + timeSec * hopFreq) mod 1.0'f32
    let parabola = 4.0'f32 * hopP * (1.0'f32 - hopP)
    let maxH = (0.004'f32 + pow(hashU(i, 5, seed), 2.2'f32) * maxHopH) * (0.35'f32 + 0.85'f32 * gustFactor)
    let seatY = baseY + 0.0018'f32 + parabola * maxH

    let sizeT = pow(hashU(i, 6, seed), 2.1'f32)
    let rad = lerp(minRad, maxRad, sizeT)
    let sx = rad * lerp(0.85'f32, 1.40'f32, hashU(i, 7, seed))
    let sy = rad * lerp(0.65'f32, 1.05'f32, hashU(i, 8, seed))
    let sz = rad * lerp(0.80'f32, 1.30'f32, hashU(i, 9, seed))

    # Tumble spin in flight
    let yaw = hashU(i, 10, seed) * Turn + timeSec * 7.5'f32 * speedMul
    let pitch = (hashU(i, 11, seed) - 0.5'f32) * 1.4'f32 + timeSec * 5.2'f32
    let cy = cos(yaw); let syA = sin(yaw)
    let cp = cos(pitch); let sp = sin(pitch)
    let mineralId = hashU(i, 12, seed)

    let bv = int32(mesh.vertices.len)
    for vi in 0..5:
      let ov = octVerts[vi]
      let p0 = vec3(ov[0] * sx, ov[1] * sy, ov[2] * sz)
      let p1 = vec3(p0[0], p0[1] * cp - p0[2] * sp, p0[1] * sp + p0[2] * cp)
      let p2 = vec3(p1[0] * cy + p1[2] * syA, p1[1], -p1[0] * syA + p1[2] * cy)
      let n1 = vec3(ov[0], ov[1] * cp - ov[2] * sp, ov[1] * sp + ov[2] * cp)
      let n2 = safeUnit(vec3(n1[0] * cy + n1[2] * syA, n1[1], -n1[0] * syA + n1[2] * cy))
      mesh.vertices.add Point[Local](vec3(wx + p2[0], seatY + p2[1], wz + p2[2]))
      mesh.normals.add Normal[Local](n2)
      mesh.uv.add [0.5'f32, 0.5'f32]
      mesh.varying.add [mineralId, sizeT, 1.0'f32]
    for tri in octTris:
      mesh.triangles.add [bv + tri[0], bv + tri[1], bv + tri[2]]

  if mesh.triangles.len > 0:
    mesh.validate()
  mesh

# ---------------------------------------------------------------------------
# Multi-Biome Physical Ground & Rock Materials (Volcanic, Desert, Alpine, Fern)
# ---------------------------------------------------------------------------
## Wet Icelandic black basalt sand + stepped hexagonal basalt shelves + vivid wool moss cushions!
material pub volcanicGround:
  base:
    albedo = vec3(0.026, 0.027, 0.030)
    roughness = 0.78
    metal = 0.0
    porosity = 0.94
    coat = 0.0
    coatRoughness = 0.04
  field:
    let wet = saturate(varying[0])
    let rockExp = saturate(varying[1])
    let nUp = saturate(normal[1])
    let hexCell = voronoi2(world[0] * 3.8'f32, world[2] * 3.8'f32, jitter = 0.28'f32, seed = 61'u32)
    let hexSeam = 1.0'f32 - smoothstep(0.02'f32, 0.075'f32, hexCell.edgeDist)
    let sandGrain = voronoi3(world * 92.0'f32, 0.88'f32, seed = 103'u32).dist
    let sparkle = smoothstep(0.80'f32, 0.95'f32, valueNoise3(world * 240.0'f32, seed = 149'u32))
    let ripple = sin(world[2] * 28.0'f32 + 2.6'f32 * fbm3(world * 3.5'f32, 2, seed = 47'u32)) * 0.5'f32 + 0.5'f32
    # Vivid Icelandic Racomitrium wool-moss pillows on upper damp basalt ledges!
    let mossField = fbm3(world * 2.2'f32, 4, seed = 211'u32) * 0.5'f32 + 0.5'f32
    let mossVelvet = valueNoise3(world * 68.0'f32, seed = 239'u32) * 0.5'f32 + 0.5'f32
    let mossMask = smoothstep(0.50'f32, 0.72'f32, mossField + rockExp * 0.22'f32 - wet * 0.45'f32) *
                   smoothstep(0.62'f32, 0.90'f32, nUp) * (1.0'f32 - smoothstep(0.55'f32, 0.85'f32, wet))
  surface:
    let blackSand = vec3(0.022, 0.023, 0.026) * (0.72'f32 + 0.42'f32 * sandGrain) + vec3(0.045, 0.045, 0.050) * sparkle
    let basalt = lerp(vec3(0.032, 0.035, 0.040), vec3(0.068, 0.072, 0.078), hexCell.cellId * 0.6'f32 + 0.4'f32 * sandGrain) * (1.0'f32 - 0.65'f32 * hexSeam)
    let woolMoss = lerp(vec3(0.045, 0.098, 0.018), vec3(0.145, 0.215, 0.036), mossVelvet * 0.65'f32 + 0.35'f32 * mossField)
    var baseCol = lerp(blackSand, basalt, rockExp * 0.88'f32)
    albedo = lerp(baseCol, woolMoss, mossMask * 0.90'f32)
    roughness = clamp(lerp(0.68'f32, 0.46'f32, sparkle) + 0.24'f32 * mossMask, 0.32'f32, 0.95'f32)
    sheen = 0.78'f32 * mossMask
  relief(eps = 0.0018'f32):
    (0.0022'f32 * (sandGrain - 0.5'f32) + 0.0016'f32 * ripple * (1.0'f32 - rockExp) -
     0.0095'f32 * hexSeam * rockExp + 0.0038'f32 * mossVelvet * mossMask) * (1.0'f32 - 0.45'f32 * wet)
  layer "volcanicWet", mode = wet, mask = smoothstep(0.10'f32, 0.85'f32, wet):
    porosity = 0.94
    coatRoughness = 0.022
    poolBias = 0.0045

## Wet charcoal/obsidian basalt rocks & cobbles with glowing Icelandic green wool-moss caps!
material pub volcanicBasaltStone:
  base:
    albedo = vec3(0.040, 0.043, 0.048)
    roughness = 0.62
    metal = 0.0
    porosity = 0.88
    coat = 0.0
    coatRoughness = 0.04
  field:
    let hueId = varying[0]
    let wet = saturate(varying[1])
    let mossUp = saturate(varying[2])
    let grain = fbm3(world * 46.0'f32, 3, seed = 73'u32) * 0.5'f32 + 0.5'f32
    let vesicles = smoothstep(0.68'f32, 0.90'f32, voronoi3(world * 120.0'f32, 0.90'f32, seed = 109'u32).dist)
    let mossPatch = smoothstep(0.35'f32, 0.68'f32, fbm3(world * 9.5'f32, 3, seed = 227'u32) * 0.5'f32 + 0.5'f32) * mossUp
  surface:
    let obsidian = vec3(0.020, 0.022, 0.026)
    let charcoal = vec3(0.052, 0.056, 0.062)
    let ironBasalt = vec3(0.072, 0.060, 0.052)
    var stone = if hueId < 0.5'f32: lerp(obsidian, charcoal, hueId * 2.0'f32)
                else: lerp(charcoal, ironBasalt, (hueId - 0.5'f32) * 2.0'f32)
    stone = stone * (0.68'f32 + 0.45'f32 * grain - 0.25'f32 * vesicles)
    let woolMoss = lerp(vec3(0.042, 0.095, 0.018), vec3(0.135, 0.205, 0.032), grain)
    albedo = lerp(stone, woolMoss, mossPatch * 0.92'f32)
    roughness = clamp(0.58'f32 + 0.26'f32 * vesicles + 0.25'f32 * mossPatch, 0.34'f32, 0.96'f32)
    sheen = 0.80'f32 * mossPatch
  relief(eps = 0.0012'f32):
    0.0038'f32 * (grain - 0.5'f32) - 0.0028'f32 * vesicles
  layer "wetBasalt", mode = wet, mask = smoothstep(0.08'f32, 0.84'f32, wet):
    porosity = 0.90
    coatRoughness = 0.020
    poolBias = 0.0025

## Sun-bleached pale silver-grey weathered driftwood & mossy forest roots with deep longitudinal grain!
material pub driftwoodBark:
  base:
    albedo = vec3(0.32, 0.29, 0.25)
    roughness = 0.86
    metal = 0.0
    porosity = 0.88
    sheen = 0.22
  field:
    let wet = saturate(varying[1])
    let mossUp = saturate(varying[2])
    let grain = ridged3(vec3(world[0] * 36.0'f32, world[1] * 18.0'f32, world[2] * 36.0'f32), 3, seed = 131'u32)
    let crack = smoothstep(0.72'f32, 0.94'f32, grain)
    let fine = fbm3(world * 85.0'f32, 2, seed = 167'u32) * 0.5'f32 + 0.5'f32
    let moss = smoothstep(0.42'f32, 0.72'f32, fbm3(world * 12.0'f32, 2, seed = 199'u32) * 0.5'f32 + 0.5'f32) * mossUp
  surface:
    let silver = lerp(vec3(0.22, 0.20, 0.175), vec3(0.42, 0.38, 0.33), fine * 0.6'f32 + 0.4'f32 * grain)
    var bark = lerp(silver, vec3(0.06, 0.05, 0.04), crack * 0.72'f32)
    albedo = lerp(bark, vec3(0.045, 0.095, 0.022), moss * 0.82'f32)
    roughness = clamp(0.84'f32 + 0.10'f32 * crack, 0.68'f32, 0.96'f32)
  relief(eps = 0.0014'f32):
    0.0045'f32 * (fine - 0.5'f32) - 0.0055'f32 * crack
  layer "wetWood", mode = wet, mask = smoothstep(0.12'f32, 0.86'f32, wet):
    porosity = 0.90
    coatRoughness = 0.045
    poolBias = 0.0020

## Sun-baked Mojave/Utah polygonal cracked alkali clay plates + wind-rippled golden red desert sand!
material pub desertPlayaGround:
  base:
    albedo = vec3(0.36, 0.24, 0.15)
    roughness = 0.86
    metal = 0.0
    sheen = 0.14
  field:
    let sandMask = saturate(varying[2])
    let rockExp = saturate(varying[1])
    # Primary & secondary polygonal Voronoi desiccation mud cracks with curled edges!
    let warp = fbm3(world * 1.4'f32, 2, seed = 31'u32) * 0.16'f32
    let p1 = voronoi2(world[0] * 3.4'f32 + warp, world[2] * 3.4'f32 - warp, jitter = 0.82'f32, seed = 43'u32)
    let p2 = voronoi2(world[0] * 9.5'f32 + warp, world[2] * 9.5'f32 + warp, jitter = 0.85'f32, seed = 89'u32)
    let crack1 = 1.0'f32 - smoothstep(0.015'f32, 0.062'f32, p1.edgeDist)
    let crack2 = (1.0'f32 - smoothstep(0.012'f32, 0.048'f32, p2.edgeDist)) * 0.55'f32
    let crack = saturate(max(crack1, crack2)) * (1.0'f32 - sandMask * 0.72'f32)
    let curlLip = smoothstep(0.04'f32, 0.16'f32, p1.edgeDist) * (1.0'f32 - smoothstep(0.16'f32, 0.36'f32, p1.edgeDist)) * (1.0'f32 - sandMask * 0.75'f32)
    # Fine aeolian wind-rippled desert sand drifting across channels & into cracks
    let windRipple = sin((world[0] * 14.0'f32 + world[2] * 32.0'f32) + 2.8'f32 * fbm3(world * 1.8'f32, 2, seed = 127'u32)) * 0.5'f32 + 0.5'f32
    let grain = valueNoise3(world * 165.0'f32, seed = 173'u32)
    let alkaliSalt = smoothstep(0.55'f32, 0.85'f32, fbm3(world * 2.2'f32, 3, seed = 211'u32) * 0.5'f32 + 0.5'f32) * (1.0'f32 - sandMask)
  surface:
    let plateTint = 0.86'f32 + 0.24'f32 * p1.cellId
    let bakedClay = lerp(vec3(0.32, 0.21, 0.135), vec3(0.48, 0.37, 0.26), alkaliSalt * 0.65'f32) * plateTint
    let redSand = lerp(vec3(0.38, 0.19, 0.095), vec3(0.46, 0.26, 0.135), windRipple * 0.6'f32 + 0.4'f32 * grain)
    let redRock = vec3(0.28, 0.125, 0.068) * (0.78'f32 + 0.35'f32 * grain)
    var col = lerp(bakedClay, redSand, sandMask * 0.85'f32)
    col = lerp(col, redRock, rockExp * 0.75'f32)
    # Deep shadowed fissure crevices filled with tiny wind-blown ochre sand dust
    col = lerp(col, vec3(0.085, 0.048, 0.026), crack * 0.82'f32)
    albedo = col * (0.90'f32 + 0.16'f32 * grain)
    roughness = clamp(lerp(0.86'f32, 0.74'f32, sandMask * 0.5'f32) + 0.10'f32 * crack, 0.66'f32, 0.96'f32)
  relief(eps = 0.0020'f32):
    -0.0135'f32 * crack + 0.0042'f32 * curlLip + 0.0038'f32 * windRipple * sandMask + 0.0012'f32 * grain

## Iron-rich red Navajo/Mojave sandstone & scree boulders with dark manganese desert varnish!
material pub desertSandstone:
  base:
    albedo = vec3(0.28, 0.135, 0.072)
    roughness = 0.76
    metal = 0.0
    coat = 0.06
    coatRoughness = 0.38
  field:
    let hueId = varying[0]
    let nUp = saturate(normal[1])
    let strata = ridged3(vec3(world[0] * 5.0'f32, world[1] * 24.0'f32, world[2] * 5.0'f32), 3, seed = 67'u32)
    let grit = fbm3(world * 52.0'f32, 3, seed = 113'u32) * 0.5'f32 + 0.5'f32
    let varnish = smoothstep(0.45'f32, 0.88'f32, nUp) * smoothstep(0.35'f32, 0.78'f32, grit)
  surface:
    let ochre = vec3(0.36, 0.195, 0.095)
    let ironRed = vec3(0.24, 0.095, 0.048)
    let paleBuff = vec3(0.42, 0.30, 0.19)
    var stone = if hueId < 0.55'f32: lerp(ironRed, ochre, hueId / 0.55'f32)
                else: lerp(ochre, paleBuff, (hueId - 0.55'f32) / 0.45'f32)
    stone = stone * (0.72'f32 + 0.40'f32 * grit + 0.22'f32 * strata)
    # Dark sun-baked manganese/iron desert varnish crust on upward rock faces!
    albedo = lerp(stone, vec3(0.065, 0.042, 0.036), varnish * 0.52'f32)
    roughness = clamp(lerp(0.84'f32, 0.42'f32, varnish * 0.7'f32), 0.35'f32, 0.94'f32)
  relief(eps = 0.0014'f32):
    0.0042'f32 * strata + 0.0018'f32 * (grit - 0.5'f32)

## Wind-sculpted sparkling alpine snowdrifts (genuine cool-blue SSS!) over frost-shattered granite scree!
material pub alpineSnowGround:
  base:
    albedo = vec3(0.82, 0.86, 0.92)
    roughness = 0.44
    metal = 0.0
    coat = 0.16
    coatRoughness = 0.22
    sss = 0.72
    sssRadius = vec3(0.012'f32, 0.022'f32, 0.042'f32) # Authentic deep icy-blue subsurface scattering!
  field:
    let snowAmt = saturate(varying[2])
    let rockExp = saturate(varying[1])
    let wet = saturate(varying[0])
    let nUp = saturate(normal[1])
    let sastrugi = fbm3(vec3(world[0] * 2.2'f32, world[1] * 4.0'f32, world[2] * 6.5'f32), 3, seed = 59'u32)
    let crystal = valueNoise3(world * 210.0'f32, seed = 139'u32)
    let glint = smoothstep(0.84'f32, 0.97'f32, valueNoise3(world * 340.0'f32, seed = 271'u32))
    let scree = voronoi3(world * 42.0'f32, 0.88'f32, seed = 97'u32).dist
    # Snow accumulates in flats/drifts & melts off steep dark windward rock!
    let snowMask = smoothstep(0.32'f32, 0.62'f32, nUp * 0.72'f32 + snowAmt * 0.58'f32 - rockExp * 0.48'f32 + sastrugi * 0.24'f32) *
                   (1.0'f32 - smoothstep(0.72'f32, 0.96'f32, wet))
  surface:
    let darkScree = lerp(vec3(0.045, 0.048, 0.054), vec3(0.115, 0.112, 0.110), scree * 0.7'f32 + 0.3'f32 * crystal)
    let freshSnow = vec3(0.86, 0.90, 0.95) * (0.94'f32 + 0.08'f32 * sastrugi) + vec3(0.25, 0.28, 0.32) * glint
    albedo = lerp(darkScree, freshSnow, snowMask)
    roughness = clamp(lerp(0.84'f32, lerp(0.42'f32, 0.08'f32, glint), snowMask), 0.08'f32, 0.94'f32)
    coat = lerp(0.04'f32, 0.24'f32 + 0.65'f32 * glint, snowMask)
    sss = 0.74'f32 * snowMask
  relief(eps = 0.0020'f32):
    lerp(0.0055'f32 * (scree - 0.5'f32), 0.0045'f32 * sastrugi + 0.0009'f32 * crystal, snowMask)

## Frost-shattered dark alpine granite boulders dusted with wind-packed snow caps on upward ledges!
material pub alpineGraniteStone:
  base:
    albedo = vec3(0.085, 0.090, 0.098)
    roughness = 0.74
    metal = 0.0
    sss = 0.0
    sssRadius = vec3(0.010'f32, 0.018'f32, 0.036'f32)
  field:
    let hueId = varying[0]
    let wet = saturate(varying[1])
    let nUp = saturate(normal[1])
    let grain = fbm3(world * 42.0'f32, 3, seed = 53'u32) * 0.5'f32 + 0.5'f32
    let crack = smoothstep(0.75'f32, 0.95'f32, ridged3(world * 19.0'f32, 3, seed = 137'u32))
    let snowCap = smoothstep(0.56'f32, 0.82'f32, nUp + (grain - 0.5'f32) * 0.35'f32) * (1.0'f32 - smoothstep(0.45'f32, 0.85'f32, wet))
  surface:
    let darkGneiss = vec3(0.052, 0.056, 0.064)
    let paleGranite = vec3(0.145, 0.148, 0.152)
    var stone = lerp(darkGneiss, paleGranite, hueId) * (0.72'f32 + 0.42'f32 * grain)
    stone = lerp(stone, stone * 0.25'f32, crack * 0.72'f32)
    let snowCol = vec3(0.86, 0.90, 0.96)
    albedo = lerp(stone, snowCol, snowCap * 0.92'f32)
    roughness = lerp(0.76'f32, 0.38'f32, snowCap)
    sss = 0.65'f32 * snowCap
    coat = lerp(0.0'f32, 0.18'f32, snowCap)
  relief(eps = 0.0012'f32):
    lerp(0.0042'f32 * (grain - 0.5'f32) - 0.0038'f32 * crack, 0.0018'f32 * (grain - 0.5'f32), snowCap)

## Frost-cured golden wheat & russet-amber alpine sedge grass poking cleanly out of snowdrifts!
material pub alpineTussock:
  base:
    albedo = vec3(0.28, 0.19, 0.075)
    roughness = 0.48
    metal = 0.0
    sss = 0.45
    sssRadius = vec3(0.003'f32, 0.002'f32, 0.001'f32)
  field:
    let strandVar = varying[0]
    let along = varying[1]
  surface:
    let rootCol = vec3(0.14, 0.09, 0.042)
    let tipCol = lerp(vec3(0.32, 0.22, 0.085), vec3(0.48, 0.36, 0.15), strandVar)
    albedo = lerp(rootCol, tipCol, along)

## Silvery-sage & sun-bleached golden desert grass tufts.
material pub desertScrub:
  base:
    albedo = vec3(0.22, 0.21, 0.14)
    roughness = 0.56
    metal = 0.0
    sss = 0.32
  field:
    let strandVar = varying[0]
    let along = varying[1]
    let colorTag = varying[2]
  surface:
    let isDry = 1.0'f32 - smoothstep(0.28'f32, 0.52'f32, colorTag)
    let sage = lerp(vec3(0.11, 0.135, 0.085), vec3(0.22, 0.24, 0.16), along * 0.7'f32 + strandVar * 0.3'f32)
    let straw = lerp(vec3(0.28, 0.20, 0.10), vec3(0.44, 0.34, 0.18), along * 0.6'f32 + strandVar * 0.4'f32)
    albedo = lerp(sage, straw, isDry)

## Deep velvety emerald Pacific Northwest sword-fern fronds with soft matte foliage finish!
material pub fernFrond:
  base:
    albedo = vec3(0.045, 0.108, 0.022)
    roughness = 0.62
    metal = 0.0
    coat = 0.03
    coatRoughness = 0.42
    sheen = 0.42
    sss = 0.48
    sssRadius = vec3(0.002'f32, 0.004'f32, 0.001'f32)
  field:
    let crownHue = varying[0]
    let along = varying[1]
    let vein = abs(sin(world[0] * 140.0'f32 + world[2] * 140.0'f32))
  surface:
    let baseEmerald = lerp(vec3(0.026, 0.068, 0.015), vec3(0.068, 0.145, 0.028), along * 0.65'f32 + crownHue * 0.35'f32)
    albedo = baseEmerald * (0.86'f32 + 0.22'f32 * vein)
    roughness = clamp(0.58'f32 + 0.16'f32 * (1.0'f32 - vein), 0.48'f32, 0.78'f32)

# ---------------------------------------------------------------------------
# Sci-Fi Planetary Geology Shaders (Arrakis, Ocean World, Ice World, Volcanic)
# ---------------------------------------------------------------------------
## Wind-sculpted Arrakis desert sand: true cellular Voronoi sub-millimeter quartz/magnetite grain mosaic,
## wind-sorted coarse ripple crests vs fine dust troughs, velvety avalanche grain-flow streaks on slip faces,
## and crisp microscopic grain domes catching grazing desert sunlight!
material pub arrakisSand:
  base:
    albedo = vec3(0.42, 0.22, 0.105)
    roughness = 0.84
    metal = 0.0
    coat = 0.0
    coatRoughness = 0.22
    sheen = 0.14
  field:
    let rockExp = saturate(varying[1])
    let slipMask = saturate(varying[2]) # 1 on velvety avalanche slip-face, 0 on rippled windward slope!
    let windRip = 1.0'f32 - slipMask
    # Exact shared asymmetric Sahara wind-ripple wave with organic bifurcations
    let warp1 = fbm3(world * 0.28'f32, 3, seed = 47'u32)
    let warp2 = fbm3(world * 1.05'f32, 3, seed = 71'u32)
    let bifur = fbm3(vec3(world[0] * 0.55'f32, 0.0'f32, world[2] * 0.22'f32), 2, seed = 91'u32)
    let rPhase = world[0] * 10.5'f32 + world[2] * 28.0'f32 + 4.8'f32 * warp1 + 1.35'f32 * warp2 + 2.2'f32 * sin(bifur * 3.1'f32)
    let s1 = sin(rPhase + 0.52'f32 * sin(rPhase)) * 0.5'f32 + 0.5'f32
    let ripple1 = pow(s1, 1.55'f32)
    let rPhase2 = world[0] * 25.0'f32 + world[2] * 66.0'f32 + 5.2'f32 * warp1
    let ripple2 = pow(sin(rPhase2 + 0.35'f32 * sin(rPhase2)) * 0.5'f32 + 0.5'f32, 1.35'f32)

    # TRUE CELLULAR 3D SAND GRAINS (2 wind-sorted physical scales: ~1.8mm coarse crest grains + ~0.7mm fine quartz!)
    let vCoarse = voronoi3(world * 540.0'f32, 0.92'f32, seed = 109'u32)
    let vFine = voronoi3(world * 1380.0'f32, 0.92'f32, seed = 211'u32)
    let coarseWeight = smoothstep(0.32'f32, 0.88'f32, ripple1) * windRip
    let grainDome = lerp(saturate(1.0'f32 - vFine.dist * 1.25'f32), saturate(1.0'f32 - vCoarse.dist * 1.25'f32), coarseWeight * 0.65'f32)
    let mineralId = lerp(vFine.cellId, vCoarse.cellId, coarseWeight * 0.65'f32)
    # Discrete real Sahara mineral mosaic per grain cell: frosted pale quartz, amber iron-oxide, dark magnetite!
    let isDarkMag = smoothstep(0.86'f32, 0.91'f32, mineralId) * (1.0'f32 - smoothstep(0.955'f32, 0.975'f32, mineralId))
    let isPaleQuartz = smoothstep(0.68'f32, 0.74'f32, mineralId) * (1.0'f32 - smoothstep(0.84'f32, 0.87'f32, mineralId))
    let isSpice = smoothstep(0.96'f32, 0.985'f32, mineralId)
    let sparkle = smoothstep(0.91'f32, 0.99'f32, valueNoise3(world * 640.0'f32, seed = 331'u32))

    # Subtle vertical gravity grain-trickle rills on the steep 32-deg shadowed avalanche slip face!
    let slipRill = fbm3(vec3(world[0] * 1.8'f32, world[1] * 2.5'f32, world[2] * 16.0'f32), 3, seed = 401'u32) * 0.5'f32 + 0.5'f32
    let macroTone = fbm3(world * 0.075'f32, 3, seed = 131'u32) * 0.5'f32 + 0.5'f32
    let strata = ridged3(vec3(world[0] * 0.65'f32, world[1] * 3.8'f32, world[2] * 0.65'f32), 4, seed = 83'u32)
  surface:
    let deepOchre = vec3(0.30, 0.145, 0.064)
    let burntGold = vec3(0.52, 0.295, 0.140)
    let litCrest = vec3(0.62, 0.385, 0.195)
    var grainCol = lerp(deepOchre, burntGold, macroTone * 0.55'f32 + 0.45'f32 * mineralId)
    grainCol = lerp(grainCol, litCrest, ripple1 * windRip * 0.48'f32)
    # Apply discrete per-grain mineral species (pale frosted quartz, dark black magnetite specks, copper spice!)
    grainCol = lerp(grainCol, vec3(0.76, 0.58, 0.40), isPaleQuartz * 0.62'f32)
    grainCol = lerp(grainCol, vec3(0.032, 0.028, 0.026), isDarkMag * 0.82'f32)
    grainCol = lerp(grainCol, vec3(0.64, 0.22, 0.055), isSpice * 0.85'f32)
    # Subtle grain-to-grain cavity micro-AO darkening between adjacent quartz spheres!
    let grainAO = 0.74'f32 + 0.34'f32 * grainDome
    var col = grainCol * grainAO * lerp(1.0'f32, 0.90'f32 + 0.18'f32 * slipRill, slipMask)
    let yardang = lerp(vec3(0.15, 0.072, 0.038), vec3(0.32, 0.155, 0.075), strata)
    col = lerp(col, yardang, rockExp * 0.90'f32)
    col = col + vec3(0.85, 0.44, 0.16) * (isSpice * sparkle * 0.85'f32) + vec3(0.36, 0.30, 0.22) * (sparkle * 0.38'f32)
    albedo = col
    roughness = clamp(lerp(0.82'f32, 0.22'f32, max(sparkle * 0.72'f32, isDarkMag * 0.45'f32)), 0.18'f32, 0.94'f32)
    metal = clamp(isDarkMag * 0.35'f32 + isSpice * 0.30'f32, 0.0'f32, 0.45'f32)
    coat = max(sparkle * 0.42'f32, isPaleQuartz * 0.18'f32)
  relief(eps = 0.00055'f32):
    lerp((0.0115'f32 * ripple1 + 0.0020'f32 * ripple2) * windRip +
         0.00085'f32 * grainDome * lerp(0.55'f32, 1.35'f32, coarseWeight) +
         0.0012'f32 * slipRill * slipMask,
         0.022'f32 * strata, rockExp)

## Physical 3D individual Sahara/Arrakis sand grains (frosted translucent quartz, amber iron-oxide,
## pale feldspar, dark black magnetite specks, and shimmering copper-cinnamon spice particles!).
material pub sandGrain:
  base:
    albedo = vec3(0.54, 0.31, 0.15)
    roughness = 0.56
    metal = 0.0
    coat = 0.28
    coatRoughness = 0.20
    sss = 0.32
    sssRadius = vec3(0.0025'f32, 0.0014'f32, 0.0006'f32)
  field:
    let mId = varying[0]
    let isAir = varying[2]
    let pit = valueNoise3(world * 1800.0'f32, seed = 557'u32)
  surface:
    # Real Sahara sand grain mineral palette!
    let amberQuartz = vec3(0.62, 0.36, 0.17)
    let ironOchre = vec3(0.42, 0.19, 0.082)
    let paleFeldspar = vec3(0.78, 0.62, 0.44)
    let magnetite = vec3(0.032, 0.030, 0.028)
    let spiceCrystal = vec3(0.68, 0.24, 0.058)
    var col =
      if mId < 0.42'f32: lerp(amberQuartz, ironOchre, mId / 0.42'f32)
      elif mId < 0.72'f32: lerp(ironOchre, amberQuartz * 1.08'f32, (mId - 0.42'f32) / 0.30'f32)
      elif mId < 0.86'f32: paleFeldspar
      elif mId < 0.955'f32: magnetite
      else: spiceCrystal
    # Airborne saltating grains catch extra warm sunlit scatter in mid-air!
    albedo = col * (0.88'f32 + 0.22'f32 * pit) * (1.0'f32 + 0.28'f32 * isAir)
    let isMag = if mId >= 0.86'f32 and mId < 0.955'f32: 1.0'f32 else: 0.0'f32
    let isSp = if mId >= 0.955'f32: 1.0'f32 else: 0.0'f32
    roughness = clamp(lerp(0.54'f32, 0.22'f32, max(isMag, isSp)), 0.18'f32, 0.80'f32)
    metal = clamp(isMag * 0.45'f32 + isSp * 0.35'f32, 0.0'f32, 0.50'f32)
    coat = lerp(0.28'f32, 0.65'f32, max(isMag, isSp))

## Physical 3D crystalline glacier hoarfrost & volcanic moraine grit particles for Mann's Planet!
material pub glacialGrit:
  base:
    albedo = vec3(0.76, 0.82, 0.88)
    roughness = 0.42
    metal = 0.0
    coat = 0.35
    coatRoughness = 0.16
    sss = 0.25
    sssRadius = vec3(0.002'f32, 0.008'f32, 0.018'f32)
  field:
    let mId = varying[0]
    let isAir = varying[2]
  surface:
    let pureSnow = vec3(0.86, 0.89, 0.92)
    let steelIce = vec3(0.32, 0.48, 0.62)
    let darkAsh = vec3(0.055, 0.060, 0.068)
    var col =
      if mId < 0.56'f32: pureSnow
      elif mId < 0.78'f32: steelIce
      else: darkAsh
    albedo = col * (1.0'f32 + 0.18'f32 * isAir)
    roughness = if mId < 0.56'f32: 0.72'f32 elif mId < 0.78'f32: 0.20'f32 else: 0.82'f32
    coat = if mId >= 0.56'f32 and mId < 0.78'f32: 0.55'f32 else: 0.02'f32

## Monumental Wadi Rum wind-fluted red-sandstone outcrops & monoliths (crisp horizontal strata & sand-dusted ledges).
material pub arrakisYardang:
  base:
    albedo = vec3(0.24, 0.115, 0.058)
    roughness = 0.86
    metal = 0.0
  field:
    let hueId = varying[0]
    let nUp = saturate(normal[1])
    let strata = ridged3(vec3(world[0] * 0.55'f32, world[1] * 3.8'f32, world[2] * 0.55'f32), 4, seed = 79'u32)
    let crack = smoothstep(0.74'f32, 0.95'f32, ridged3(world * 1.8'f32, 3, seed = 163'u32))
    let grit = fbm3(world * 14.0'f32, 3, seed = 139'u32) * 0.5'f32 + 0.5'f32
    let dustCap = smoothstep(0.56'f32, 0.88'f32, nUp) * (0.45'f32 + 0.55'f32 * grit)
  surface:
    let darkIron = vec3(0.11, 0.052, 0.030)
    let wadiRed = vec3(0.32, 0.145, 0.070)
    var stone = lerp(darkIron, wadiRed, hueId * 0.45'f32 + 0.55'f32 * strata) * (0.72'f32 + 0.42'f32 * grit)
    stone = lerp(stone, stone * 0.28'f32, crack * 0.72'f32)
    albedo = lerp(stone, vec3(0.46, 0.25, 0.12), dustCap * 0.68'f32)
    roughness = clamp(0.82'f32 + 0.10'f32 * (1.0'f32 - grit), 0.68'f32, 0.96'f32)
  relief(eps = 0.0030'f32):
    0.014'f32 * strata - 0.010'f32 * crack + 0.0022'f32 * (grit - 0.5'f32)

## Miller's Planet submerged dark Icelandic volcanic sand & wave-rippled shale bed with refracted caustics!
material pub tidalSiltBed:
  base:
    albedo = vec3(0.042, 0.046, 0.050)
    roughness = 0.24
    metal = 0.0
    porosity = 0.94
    coat = 0.45
    coatRoughness = 0.04
  field:
    let wet = saturate(varying[0])
    let warp = fbm3(world * 1.4'f32, 3, seed = 53'u32)
    let sandWave = sin(world[2] * 18.0'f32 + world[0] * 6.5'f32 + 3.4'f32 * warp) * 0.5'f32 + 0.5'f32
    let grit = valueNoise3(world * 140.0'f32, seed = 127'u32)
    let c1 = ridged3(vec3(world[0] * 3.6'f32, 0.4'f32, world[2] * 3.6'f32), 2, seed = 233'u32)
    let c2 = ridged3(vec3(world[0] * 5.1'f32 + 1.3'f32, 0.8'f32, world[2] * 4.4'f32 - 0.7'f32), 2, seed = 317'u32)
    let caustic = pow(saturate(c1 * c2), 3.2'f32) * smoothstep(0.45'f32, 0.95'f32, wet)
  surface:
    let darkSilt = lerp(vec3(0.025, 0.028, 0.032), vec3(0.068, 0.072, 0.076), sandWave * 0.60'f32 + 0.40'f32 * grit)
    albedo = darkSilt + vec3(0.14, 0.16, 0.18) * (caustic * 0.75'f32)
    roughness = clamp(lerp(0.68'f32, 0.14'f32, wet), 0.10'f32, 0.76'f32)
  relief(eps = 0.0022'f32):
    0.0042'f32 * sandWave + 0.0009'f32 * grit
  layer "tidalWet", mode = wet, mask = smoothstep(0.08'f32, 0.75'f32, wet):
    porosity = 0.92
    coatRoughness = 0.020
    poolBias = 0.0040

## Windswept shallow ocean surface (IOR = 1.333) with non-periodic crossed multi-directional capillary chop!
material pub shallowOceanWater:
  base:
    albedo = vec3(0.92, 0.96, 0.98)
    roughness = 0.008
    metal = 0.0
    refract = 1.0
    ior = 1.333
  field:
    let turb = fbm3(vec3(world[0] * 1.4'f32, 0.0'f32, world[2] * 1.8'f32), 3, seed = 389'u32)
    # 4 non-orthogonal crossed wind-capillary wavelet trains (ZERO horizontal scanline bands!)
    let w1 = sin(world[0] * 7.2'f32 + world[2] * 16.4'f32 + turb * 2.4'f32)
    let w2 = sin(-world[0] * 11.8'f32 + world[2] * 21.5'f32 + turb * 3.1'f32)
    let w3 = sin(world[0] * 23.0'f32 + world[2] * 37.0'f32 - turb * 2.8'f32)
    let w4 = sin(-world[0] * 34.0'f32 + world[2] * 48.0'f32 + turb * 3.6'f32)
  relief(eps = 0.0020'f32):
    0.00042'f32 * w1 + 0.00034'f32 * w2 + 0.00018'f32 * w3 + 0.00011'f32 * w4

## Mann's Planet (Svinafellsjokull glacier): dry wind-scoured snowdrifts, volcanic ash moraine bands,
## and exposed cold steel-blue fractured glacial ice (zero cartoon neon-cyan waxiness!).
material pub glacialIceGround:
  base:
    albedo = vec3(0.76, 0.80, 0.84)
    roughness = 0.74
    metal = 0.0
    coat = 0.0
    coatRoughness = 0.16
    sss = 0.24
    sssRadius = vec3(0.004'f32, 0.018'f32, 0.044'f32) # Subtle realistic cold glacial depth, zero neon glow!
  field:
    let rockExp = saturate(varying[1])
    let drift = saturate(varying[2])
    let nUp = saturate(normal[1])
    let crevasse = smoothstep(0.74'f32, 0.94'f32, ridged3(world * 2.8'f32, 3, seed = 107'u32))
    let sastrugi = fbm3(vec3(world[0] * 1.4'f32, world[1] * 3.2'f32, world[2] * 4.2'f32), 4, seed = 157'u32)
    let frost = valueNoise3(world * 210.0'f32, seed = 229'u32)
    # Authentic Icelandic glacier volcanic-ash moraine grit bands blown into hollows & strata!
    let ashStrata = smoothstep(0.56'f32, 0.86'f32,
                      fbm3(vec3(world[0] * 1.6'f32, world[1] * 8.5'f32, world[2] * 1.6'f32), 4, seed = 349'u32) * 0.5'f32 + 0.5'f32) *
                    (0.35'f32 + 0.65'f32 * rockExp)
    let snowMask = smoothstep(0.28'f32, 0.66'f32, nUp * 0.60'f32 + drift * 0.42'f32 - rockExp * 0.62'f32 + sastrugi * 0.26'f32) * (1.0'f32 - crevasse * 0.90'f32)
  surface:
    # Realistic glacial steel-blue-grey ice (NOT cartoon electric cyan!)
    let steelIce = lerp(vec3(0.14, 0.26, 0.38), vec3(0.34, 0.48, 0.60), 0.5'f32 + 0.5'f32 * sastrugi)
    let deepCrack = vec3(0.035, 0.09, 0.16)
    var iceCol = lerp(steelIce, deepCrack, crevasse * 0.88'f32)
    let drySnow = vec3(0.80, 0.83, 0.86) * (0.92'f32 + 0.10'f32 * frost)
    var col = lerp(iceCol, drySnow, snowMask)
    # Dark slate volcanic moraine ash streaks embedded in the glacier!
    let moraineAsh = vec3(0.095, 0.102, 0.112) * (0.75'f32 + 0.45'f32 * frost)
    albedo = lerp(col, moraineAsh, ashStrata * 0.58'f32)
    roughness = clamp(lerp(0.24'f32, 0.82'f32, snowMask) + 0.12'f32 * ashStrata, 0.18'f32, 0.94'f32)
    coat = lerp(0.38'f32, 0.0'f32, snowMask) * (1.0'f32 - ashStrata * 0.85'f32)
    coatRoughness = lerp(0.12'f32, 0.35'f32, snowMask)
  relief(eps = 0.0020'f32):
    lerp(-0.014'f32 * crevasse + 0.0052'f32 * sastrugi, 0.0058'f32 * sastrugi + 0.0018'f32 * frost, snowMask)

## Sharp fractured Svinafellsjokull glacier serac slabs: muted cold steel-blue ice, internal white
## cleavage veins, wind-packed matte snow caps & volcanic ash grit strata (zero neon ice-cube look!).
material pub glacialIceShard:
  base:
    albedo = vec3(0.42, 0.50, 0.56)
    roughness = 0.34
    metal = 0.0
    coat = 0.26
    coatRoughness = 0.14
    sss = 0.24
    sssRadius = vec3(0.004'f32, 0.018'f32, 0.042'f32)
  field:
    let hueId = varying[0]
    let nUp = saturate(normal[1])
    let facet = ridged3(world * 14.0'f32, 3, seed = 173'u32)
    let fracture = smoothstep(0.68'f32, 0.92'f32, ridged3(world * 26.0'f32, 3, seed = 191'u32))
    let ashBand = smoothstep(0.56'f32, 0.84'f32,
                    fbm3(vec3(world[0] * 2.2'f32, world[1] * 12.0'f32, world[2] * 2.2'f32), 4, seed = 373'u32) * 0.5'f32 + 0.5'f32)
    let frost = fbm3(world * 48.0'f32, 3, seed = 241'u32) * 0.5'f32 + 0.5'f32
    let snowTop = smoothstep(0.46'f32, 0.78'f32, nUp + (frost - 0.5'f32) * 0.34'f32)
  surface:
    let deepIce = lerp(vec3(0.18, 0.28, 0.36), vec3(0.42, 0.52, 0.60), hueId * 0.45'f32 + 0.55'f32 * facet)
    var ice = lerp(deepIce, vec3(0.72, 0.77, 0.82), fracture * 0.58'f32) # Internal frozen white cleavage veins
    ice = lerp(ice, vec3(0.095, 0.102, 0.112), ashBand * 0.64'f32)       # Authentic Icelandic volcanic ash bedding!
    albedo = lerp(ice, vec3(0.82, 0.85, 0.88), snowTop * 0.92'f32)
    roughness = lerp(0.32'f32 + 0.20'f32 * fracture + 0.32'f32 * ashBand, 0.84'f32, snowTop)
    coat = lerp(0.28'f32 * (1.0'f32 - ashBand * 0.85'f32), 0.0'f32, snowTop)
  relief(eps = 0.0014'f32):
    0.0052'f32 * facet + 0.0028'f32 * fracture + 0.0016'f32 * (frost - 0.5'f32)

## LV-426 / Prometheus storm-soaked volcanic ash & razor-jointed hexagonal black basalt columns!
material pub alienBasaltGround:
  base:
    albedo = vec3(0.028, 0.030, 0.034)
    roughness = 0.68
    metal = 0.0
    porosity = 0.95
    coat = 0.0
    coatRoughness = 0.03
  field:
    let wet = saturate(varying[0])
    let rockExp = saturate(varying[1])
    let hex = voronoi2(world[0] * 2.15'f32, world[2] * 2.15'f32, jitter = 0.16'f32, seed = 426'u32)
    let hexGap = 1.0'f32 - smoothstep(0.012'f32, 0.052'f32, hex.edgeDist)
    let ash = fbm3(world * 10.0'f32, 4, seed = 149'u32) * 0.5'f32 + 0.5'f32
    let microSilt = fbm3(world * 42.0'f32, 3, seed = 211'u32) * 0.5'f32 + 0.5'f32
    # Pale sulfur-ochre mineral crust precipitating along the capillary shoreline band!
    let sulfurBand = smoothstep(0.26'f32, 0.52'f32, wet) * (1.0'f32 - smoothstep(0.62'f32, 0.90'f32, wet)) *
                     smoothstep(0.46'f32, 0.78'f32, fbm3(world * 4.2'f32, 3, seed = 293'u32) * 0.5'f32 + 0.5'f32)
  surface:
    let wetAsh = vec3(0.022, 0.024, 0.028) * (0.76'f32 + 0.38'f32 * ash + 0.16'f32 * microSilt)
    let basaltSlab = lerp(vec3(0.030, 0.033, 0.038), vec3(0.068, 0.072, 0.078), hex.cellId * 0.65'f32 + 0.35'f32 * ash) * (1.0'f32 - 0.82'f32 * hexGap)
    var col = lerp(wetAsh, basaltSlab, rockExp * 0.90'f32)
    col = lerp(col, vec3(0.24, 0.21, 0.095), sulfurBand * 0.66'f32)
    albedo = col
    roughness = clamp(lerp(0.72'f32, 0.48'f32, rockExp) + 0.16'f32 * sulfurBand, 0.30'f32, 0.92'f32)
  relief(eps = 0.0018'f32):
    (0.0018'f32 * (microSilt - 0.5'f32) - 0.015'f32 * hexGap * rockExp + 0.0016'f32 * sulfurBand) * (1.0'f32 - 0.45'f32 * wet)
  layer "stormWet", mode = wet, mask = smoothstep(0.10'f32, 0.85'f32, wet):
    porosity = 0.95
    coatRoughness = 0.018
    poolBias = 0.0045

## Wet fractured alien obsidian/basalt columnar monoliths with crisp vertical cleavage & sulfur crevices.
material pub alienBasaltRock:
  base:
    albedo = vec3(0.036, 0.039, 0.045)
    roughness = 0.48
    metal = 0.0
    porosity = 0.92
  field:
    let hueId = varying[0]
    let wet = saturate(varying[1])
    let grain = fbm3(world * 36.0'f32, 3, seed = 83'u32) * 0.5'f32 + 0.5'f32
    let crack = smoothstep(0.74'f32, 0.94'f32, ridged3(world * 14.0'f32, 3, seed = 167'u32))
    let sulfurDust = smoothstep(0.58'f32, 0.84'f32, fbm3(world * 10.0'f32, 3, seed = 257'u32) * 0.5'f32 + 0.5'f32) *
                     smoothstep(0.20'f32, 0.72'f32, wet) * (1.0'f32 - smoothstep(0.75'f32, 0.96'f32, wet))
  surface:
    let stone = lerp(vec3(0.020, 0.023, 0.028), vec3(0.064, 0.068, 0.074), hueId) * (0.74'f32 + 0.38'f32 * grain)
    var col = lerp(stone, stone * 0.22'f32, crack * 0.78'f32)
    albedo = lerp(col, vec3(0.22, 0.19, 0.088), sulfurDust * 0.52'f32)
    roughness = clamp(0.46'f32 + 0.24'f32 * (1.0'f32 - grain), 0.24'f32, 0.88'f32)
  relief(eps = 0.0014'f32):
    0.0028'f32 * (grain - 0.5'f32) - 0.0046'f32 * crack
  layer "wetObsidian", mode = wet, mask = smoothstep(0.08'f32, 0.84'f32, wet):
    porosity = 0.92
    coatRoughness = 0.016
    poolBias = 0.0022

# ---------------------------------------------------------------------------
# High-Level One-Call Ground Terrain Assembly
# ---------------------------------------------------------------------------
proc addGroundTerrain*(
    art: var Sculpture,
    parent: Mount,
    name: string,
    patch: GroundPatch,
    groundFinish: Finish = forestGround(),
    stoneFinish: Finish = riverStone(),
    waterFinish: Finish = puddleWater(),
    grassFinish: Finish = wildGrass(),
    litterFinish: Finish = forestLitter(),
    leafFinish: Finish = fallenLeaf(),
    grassMask: GroundUplift = nil,
) =
  ## Assemble the complete multi-layer ground ecosystem (eroded soil/bedrock + Fresnel puddles +
  ## high-res fractured outcrops + water-sorted cobbles + gravel pebbles + curled fallen leaves +
  ## clumped grass/turf + fallen pine needles & twigs).
  let m = parent.child(name, identity[Local, Local]())
  art.put(m, "soil", patch.mesh, groundFinish)
  if patch.hasPuddles and patch.puddleMesh.triangles.len > 0:
    art.put(m, "puddles", patch.puddleMesh, waterFinish)

  let outcrops = scatterRocks(patch, patch.spec.outcrops, patch.spec.seed + 101'u32, detail = 3)
  if outcrops.triangles.len > 0:
    art.put(m, "outcrops", outcrops, stoneFinish)

  let cobbles = scatterRocks(patch, patch.spec.cobbles, patch.spec.seed + 211'u32, detail = 2)
  if cobbles.triangles.len > 0:
    art.put(m, "cobbles", cobbles, stoneFinish)

  let pebbles = scatterRocks(patch, patch.spec.pebbles, patch.spec.seed + 307'u32, detail = 1)
  if pebbles.triangles.len > 0:
    art.put(m, "pebbles", pebbles, stoneFinish)

  let leaves = scatterFallenLeaves(patch, patch.spec.leaves, patch.spec.seed + 373'u32)
  if leaves.triangles.len > 0:
    art.put(m, "leaves", leaves, leafFinish)

  let grass = scatterGrass(patch, patch.spec.grass, patch.spec.seed + 419'u32, densityMod = grassMask)
  if grass.curveSegments.len > 0:
    art.put(m, "grass", grass, grassFinish)

  let litter = scatterLitter(patch, patch.spec.litter, patch.spec.seed + 523'u32)
  if litter.curveSegments.len > 0:
    art.put(m, "litter", litter, litterFinish)

# ---------------------------------------------------------------------------
# Eroded Geological Massif / Desert Inselberg Mesh Builder
# ---------------------------------------------------------------------------
proc buildErodedMassifMesh*(
    originX, originZ, widthX, depthZ: float32,
    cols, rows: int,
    upliftFn: GroundUplift,
    hardnessFn: GroundUplift = nil,
    droplets = 26000,
    maxSteps = 56,
    thermalIters = 22,
    talusAngleDeg = 35.0'f32,
    rockSlopeLo = 0.38'f32,
    rockSlopeHi = 0.88'f32,
    strataStepM = 0.0'f32,
    strataStrength = 0.0'f32,
    brushRadius = 2,
    seed = 6421'u32,
): Mesh =
  ## Runs coupled hydraulic gully erosion & angle-of-repose thermal talus slumping
  ## (`terrain_erosion_lib.erodeTerrain`) over a macro geological uplift heightfield
  ## and emits a continuous validated `Mesh` carrying per-vertex geomorphology in `varying`:
  ##   `varying[0]` = deposited sand/alluvial sediment + thermal talus apron `[0..1]`
  ##   `varying[1]` = fractured exposed cliff bedrock mask `[0..1]`
  ##   `varying[2]` = branching wadi/canyon drainage flow channel `[0..1]`
  let nc = max(16, cols)
  let nr = max(16, rows)
  let dx = widthX / float32(nc - 1)
  let dz = depthZ / float32(nr - 1)
  let cellSz = 0.5'f32 * (dx + dz)

  var h0 = newSeq[float32](nc * nr)
  var hard: seq[float32]
  if hardnessFn != nil:
    hard = newSeq[float32](nc * nr)
  for r in 0..<nr:
    let wz = originZ + float32(r) * dz
    for c in 0..<nc:
      let wx = originX + float32(c) * dx
      let idx = r * nc + c
      h0[idx] = upliftFn(wx, wz)
      if hardnessFn != nil:
        hard[idx] = clamp(hardnessFn(wx, wz), 0.05'f32, 0.98'f32)

  var cfg = defaultErosionConfig()
  cfg.droplets = droplets
  cfg.maxSteps = maxSteps
  cfg.inertia = 0.24'f32
  cfg.capacityFactor = 5.2'f32
  cfg.minSlope = 0.008'f32
  cfg.erodeRate = 0.34'f32
  cfg.depositRate = 0.36'f32
  cfg.evaporateRate = 0.018'f32
  cfg.brushRadius = clamp(brushRadius, 1, 4)
  cfg.thermalIters = thermalIters
  cfg.talusAngleDeg = talusAngleDeg
  cfg.thermalRate = 0.24'f32
  cfg.puddleFill = 0.0'f32
  cfg.capillaryPasses = 0
  cfg.seed = seed

  var tf = erodeTerrain(h0, nc, cellSz, cfg, hard)

  # Optional post-erosion sedimentary sandstone strata bench crispening on steep exposed bedrock
  if strataStepM > 0.25'f32 and strataStrength > 0.001'f32:
    var terraced = tf.elevation
    for r in 0..<nr:
      let wz = originZ + float32(r) * dz
      let rPrev = max(0, r - 1)
      let rNext = min(nr - 1, r + 1)
      for c in 0..<nc:
        let wx = originX + float32(c) * dx
        let cPrev = max(0, c - 1)
        let cNext = min(nc - 1, c + 1)
        let idx = r * nc + c
        let dhdx = (tf.elevation[r * nc + cNext] - tf.elevation[r * nc + cPrev]) / max(1e-4'f32, float32(cNext - cPrev) * dx)
        let dhdz = (tf.elevation[rNext * nc + c] - tf.elevation[rPrev * nc + c]) / max(1e-4'f32, float32(rNext - rPrev) * dz)
        let slopeMag = hypot(dhdx, dhdz)
        let cliffMask = smoothstep(rockSlopeLo * 1.05'f32, rockSlopeHi * 1.15'f32, slopeMag)
        if cliffMask > 0.01'f32:
          let h = tf.elevation[idx]
          let dip = wx * 0.022'f32 - wz * 0.014'f32 +
                    fbm3(vec3(wx * 0.018'f32, 0.0'f32, wz * 0.018'f32), 2, seed = seed + 91'u32) * 1.8'f32
          let hs = (h + dip) / strataStepM
          let frac = hs - floor(hs)
          let stepped = (floor(hs) + smoothstep(0.18'f32, 0.72'f32, frac)) * strataStepM - dip
          terraced[idx] = lerp(h, stepped, cliffMask * clamp(strataStrength, 0.0'f32, 0.85'f32))
    tf.elevation = terraced
  result = Mesh(
    vertices: newSeq[Point[Local]](nc * nr),
    normals: newSeq[Normal[Local]](nc * nr),
    uv: newSeq[array[2, float32]](nc * nr),
    varying: newSeq[Vec3](nc * nr),
    triangles: newSeqOfCap[array[3, int32]]((nc - 1) * (nr - 1) * 2),
  )

  for r in 0..<nr:
    let wz = originZ + float32(r) * dz
    let rPrev = max(0, r - 1)
    let rNext = min(nr - 1, r + 1)
    for c in 0..<nc:
      let wx = originX + float32(c) * dx
      let cPrev = max(0, c - 1)
      let cNext = min(nc - 1, c + 1)
      let idx = r * nc + c
      let h = tf.elevation[idx]
      let dhdx = (tf.elevation[r * nc + cNext] - tf.elevation[r * nc + cPrev]) / max(1e-4'f32, float32(cNext - cPrev) * dx)
      let dhdz = (tf.elevation[rNext * nc + c] - tf.elevation[rPrev * nc + c]) / max(1e-4'f32, float32(rNext - rPrev) * dz)
      let nrm = unit(vec3(-dhdx, 1.0'f32, -dhdz))
      let slopeMag = hypot(dhdx, dhdz)

      let sedTalus = clamp(tf.sediment[idx] * 0.45'f32 + tf.talus[idx] * 0.32'f32, 0.0'f32, 1.0'f32)
      let rockSlope = smoothstep(rockSlopeLo, rockSlopeHi, slopeMag)
      let rockExp = clamp(rockSlope * (1.0'f32 - sedTalus * 0.55'f32), 0.0'f32, 1.0'f32)
      let flowCh = clamp(tf.flow[idx], 0.0'f32, 1.0'f32)

      result.vertices[idx] = localPoint(wx, h, wz)
      result.normals[idx] = Normal[Local](nrm)
      result.uv[idx] = [float32(c) / float32(nc - 1), float32(r) / float32(nr - 1)]
      result.varying[idx] = vec3(sedTalus, rockExp, flowCh)

  for r in 0..<(nr - 1):
    for c in 0..<(nc - 1):
      let a = int32(r * nc + c)
      let b = a + 1
      let d = int32((r + 1) * nc + c)
      let e = d + 1
      result.triangles.add [a, d, b]
      result.triangles.add [b, d, e]
  result.validate()

# ---------------------------------------------------------------------------
# Curvilinear Crest-Aligned Dune Erg Mesh Builder (Zero Sawtooth Terminators!)
# ---------------------------------------------------------------------------
type
  DuneCrestCurve* = proc(z: float32): float32 {.closure.}
  DuneFieldSample* = proc(x, z: float32): tuple[h, slipMask: float32] {.closure.}

proc buildCrestAlignedDuneMesh*(
    crestXFn: DuneCrestCurve,
    sampleFn: DuneFieldSample,
    halfSpanX: float32,
    minZ, maxZ, heroZ: float32,
    cols, rows: int,
    crestFocus = 0.78'f32,
    zFocus = 0.65'f32,
): Mesh =
  ## Builds a unified curvilinear dune erg mesh whose center column tracks the winding
  ## razorback `crestXFn(z)` curve with non-uniform cubic vertex concentration near the
  ## crest and near `heroZ`. Eliminates diagonal quad-slicing sawtooth shadow terminators
  ## along knife-edge dune crests while spanning hundreds of metres in one seamless sheet.
  ## Stores exact leeward `slipMask` in `varying[2]` (`0` windward rippled, `1` smooth slip face).
  let nc = max(17, if cols mod 2 == 0: cols + 1 else: cols)
  let nr = max(17, rows)
  let cf = clamp(crestFocus, 0.0'f32, 0.92'f32)
  let zf = clamp(zFocus, 0.0'f32, 0.88'f32)

  result = Mesh(
    vertices: newSeq[Point[Local]](nc * nr),
    normals: newSeq[Normal[Local]](nc * nr),
    uv: newSeq[array[2, float32]](nc * nr),
    varying: newSeq[Vec3](nc * nr),
    triangles: newSeqOfCap[array[3, int32]]((nc - 1) * (nr - 1) * 2),
  )

  var zVals = newSeq[float32](nr)
  let tHero = clamp((heroZ - minZ) / max(1e-4'f32, maxZ - minZ), 0.05'f32, 0.95'f32)
  for r in 0..<nr:
    let v = float32(r) / float32(nr - 1)
    if v <= tHero:
      let s = (v - tHero) / tHero
      let mapped = s * (1.0'f32 - zf) + s * s * s * zf
      zVals[r] = heroZ + mapped * (heroZ - minZ)
    else:
      let s = (v - tHero) / (1.0'f32 - tHero)
      let mapped = s * (1.0'f32 - zf) + s * s * s * zf
      zVals[r] = heroZ + mapped * (maxZ - heroZ)

  var xs = newSeq[float32](nc * nr)
  var hs = newSeq[float32](nc * nr)
  var slips = newSeq[float32](nc * nr)

  for r in 0..<nr:
    let wz = zVals[r]
    let cx = crestXFn(wz)
    for c in 0..<nc:
      let u = (float32(c) / float32(nc - 1)) * 2.0'f32 - 1.0'f32
      let offX = halfSpanX * (u * (1.0'f32 - cf) + u * u * u * cf)
      let wx = cx + offX
      let idx = r * nc + c
      let s = sampleFn(wx, wz)
      xs[idx] = wx
      hs[idx] = s.h
      slips[idx] = s.slipMask

  for r in 0..<nr:
    let wz = zVals[r]
    let r0 = max(0, r - 1)
    let r1 = min(nr - 1, r + 1)
    for c in 0..<nc:
      let c0 = max(0, c - 1)
      let c1 = min(nc - 1, c + 1)
      let idx = r * nc + c
      let tu = vec3(xs[r * nc + c1] - xs[r * nc + c0],
                    hs[r * nc + c1] - hs[r * nc + c0],
                    0.0'f32)
      let tv = vec3(xs[r1 * nc + c] - xs[r0 * nc + c],
                    hs[r1 * nc + c] - hs[r0 * nc + c],
                    zVals[r1] - zVals[r0])
      var n = cross(tv, tu)
      if n[1] < 0.0'f32: n = -n
      let nLen = length(n)
      let nrm = if nLen > 1e-6'f32: n * (1.0'f32 / nLen) else: vec3(0.0'f32, 1.0'f32, 0.0'f32)
      result.vertices[idx] = localPoint(xs[idx], hs[idx], wz)
      result.normals[idx] = Normal[Local](nrm)
      result.uv[idx] = [float32(c) / float32(nc - 1), float32(r) / float32(nr - 1)]
      result.varying[idx] = vec3(0.0'f32, 0.0'f32, slips[idx])

  for r in 0..<(nr - 1):
    for c in 0..<(nc - 1):
      let a = int32(r * nc + c)
      let b = a + 1
      let d = int32((r + 1) * nc + c)
      let e = d + 1
      result.triangles.add [a, d, b]
      result.triangles.add [b, d, e]
  result.validate()

# ---------------------------------------------------------------------------
# Sharp-Faceted Planar Fractured Sandstone Slab / Scree Clast Builder
# ---------------------------------------------------------------------------
proc buildFracturedRockSlabMesh*(
    sizeX, sizeY, sizeZ: float32,
    strataSteps = 4,
    cutPlanes = 6,
    rings = 20,
    slices = 28,
    seed = 7717'u32,
): Mesh =
  ## Builds a sharp-faceted angular sedimentary sandstone slab or scree boulder by
  ## intersecting a layered ellipsoid with deterministic planar cleavage cuts and
  ## horizontal bedding-shelf undercuts (avoids blobby sinusoidal CG rock potatoes).
  ## Pre-populates `varying = [0, 0.94, 0]` for rock shaders that blend sand onto flat tops.
  let nr = max(8, rings)
  let ns = max(10, slices)
  var s = if seed == 0'u32: 0x9e3779b9'u32 else: seed
  proc nextF(): float32 =
    s = s xor (s shl 13); s = s xor (s shr 17); s = s xor (s shl 5)
    float32(s shr 8) * (1.0'f32 / 16777216.0'f32)

  # Deterministic tectonic fracture planes (mix of steep vertical cleavage & tilted cap cuts)
  var planeN: seq[Vec3]
  var planeD: seq[float32]
  let nCuts = clamp(cutPlanes, 2, 12)
  for k in 0..<nCuts:
    let az = nextF() * 2.0'f32 * float32(PI)
    let tilt = if k == 0: 0.92'f32 # flat-ish tilted sedimentary caprock plane
               elif k == 1: -0.95'f32 # flat base
               else: (nextF() - 0.5'f32) * 0.55'f32 # steep fracture walls
    let ch = sqrt(max(0.01'f32, 1.0'f32 - tilt * tilt))
    planeN.add unit(vec3(cos(az) * ch, tilt, sin(az) * ch))
    planeD.add (0.58'f32 + 0.24'f32 * nextF())

  let vCount = (nr + 1) * (ns + 1)
  result = Mesh(
    vertices: newSeq[Point[Local]](vCount),
    normals: newSeq[Normal[Local]](vCount),
    uv: newSeq[array[2, float32]](vCount),
    varying: newSeq[Vec3](vCount),
    triangles: newSeqOfCap[array[3, int32]](nr * ns * 2),
  )

  let sSteps = max(1, strataSteps)
  for r in 0..nr:
    let v = float32(r) / float32(nr)
    let phi = v * float32(PI)
    let sp = sin(phi)
    let cp = cos(phi)
    for c in 0..ns:
      let u = float32(c) / float32(ns)
      let th = u * 2.0'f32 * float32(PI)
      var p = vec3(sp * cos(th), cp, sp * sin(th))

      # Apply crisp planar fracture cuts in normalized unit rock space
      for k in 0..<nCuts:
        let proj = dot(p, planeN[k])
        if proj > planeD[k]:
          p = p - planeN[k] * ((proj - planeD[k]) * 0.94'f32)

      # Horizontal sedimentary bedding ledges (subtle undercut overhang shelves!)
      let yNorm = p[1] * 0.5'f32 + 0.5'f32
      let shelf = sin(yNorm * float32(sSteps) * 2.0'f32 * float32(PI) + fbm3(p * 1.8'f32, 2, seed = seed + 31'u32) * 1.4'f32)
      let shelfScale = 1.0'f32 + 0.075'f32 * shelf * (1.0'f32 - abs(p[1]))
      let microChip = fbm3(p * 3.8'f32, 3, seed = seed + 73'u32) * 0.055'f32

      let wx = p[0] * sizeX * 0.5'f32 * (shelfScale + microChip)
      let wy = p[1] * sizeY * 0.5'f32 * (1.0'f32 + microChip * 0.6'f32)
      let wz = p[2] * sizeZ * 0.5'f32 * (shelfScale + microChip)
      let idx = r * (ns + 1) + c
      result.vertices[idx] = localPoint(wx, wy, wz)
      result.uv[idx] = [u, v]
      result.varying[idx] = vec3(0.0'f32, 0.95'f32, 0.0'f32)

  var nAcc = newSeq[Vec3](vCount)
  for r in 0..<nr:
    for c in 0..<ns:
      let a = int32(r * (ns + 1) + c)
      let b = a + 1
      let d = int32((r + 1) * (ns + 1) + c)
      let e = d + 1
      let pa = result.vertices[a].rawVec3
      let pb = result.vertices[b].rawVec3
      let pd = result.vertices[d].rawVec3
      let pe = result.vertices[e].rawVec3
      if r > 0:
        result.triangles.add [a, d, b]
        let fn = cross(pd - pa, pb - pa)
        nAcc[a] = nAcc[a] + fn; nAcc[d] = nAcc[d] + fn; nAcc[b] = nAcc[b] + fn
      if r < nr - 1:
        result.triangles.add [b, d, e]
        let fn = cross(pd - pb, pe - pb)
        nAcc[b] = nAcc[b] + fn; nAcc[d] = nAcc[d] + fn; nAcc[e] = nAcc[e] + fn

  for i in 0..<vCount:
    let l = length(nAcc[i])
    let nrm = if l > 1e-6'f32: nAcc[i] * (1.0'f32 / l) else: vec3(0.0'f32, 1.0'f32, 0.0'f32)
    result.normals[i] = Normal[Local](nrm)
  result.validate()

# ---------------------------------------------------------------------------
# Reusable Subsurface Sand / Ground Disturbance & Moving Wake Engine
# (Worm-Sign, Burrowing Creatures, Landslide Waves, Shock Trenches)
# ---------------------------------------------------------------------------
type
  SubsurfaceWake* = object
    startX*, startZ*: float32
    endX*, endZ*: float32
    durationSec*: float32     ## Time to travel from start -> end
    swayAmp*: float32         ## Sinusoidal lateral S-curve weave amplitude (metres)
    swayCycles*: float32      ## Number of lateral weave waves along full path
    headRadius*: float32      ## Width of the surging bow-wave dome (metres)
    heaveHeight*: float32     ## Peak vertical ground heave at the moving bow wave (metres)
    troughDepth*: float32     ## Depth of the collapsed V-trench behind the head (metres)
    bermHeight*: float32      ## Height of twin raised displaced sand shoulders flanking the trench (metres)
    wakeLength*: float32      ## Trailing wake length behind the moving head (metres)
    fractureAmp*: float32     ## Jagged dry-crust clod & shear-ripple displacement amplitude (metres)
    plumeHeight*: float32     ## Peak vertical height of the billowing dust rooster-tail (metres)
    seed*: uint32

func wakePointAt*(w: SubsurfaceWake, u: float32): tuple[x, z, tx, tz, nx, nz: float32] {.inline, raises: [].} =
  ## Evaluates position `(x, z)`, unit forward tangent `(tx, tz)`, and unit right normal `(nx, nz)`
  ## along the curvilinear disturbance trajectory at normalized arc parameter `u in [0..1+]`.
  let dx = w.endX - w.startX
  let dz = w.endZ - w.startZ
  let pathLen = max(1e-3'f32, hypot(dx, dz))
  let fx = dx / pathLen
  let fz = dz / pathLen
  let rx = -fz
  let rz = fx
  let phase = u * w.swayCycles * 2.0'f32 * float32(PI)
  let sway = sin(phase) * w.swayAmp
  let dSwayDu = cos(phase) * w.swayCycles * 2.0'f32 * float32(PI) * w.swayAmp
  let px = w.startX + dx * u + rx * sway
  let pz = w.startZ + dz * u + rz * sway
  let dux = dx + rx * dSwayDu
  let duz = dz + rz * dSwayDu
  let tLen = max(1e-4'f32, hypot(dux, duz))
  let tx = dux / tLen
  let tz = duz / tLen
  (px, pz, tx, tz, -tz, tx)

func wakeHeadState*(w: SubsurfaceWake, timeSec: float32): tuple[u, x, z, tx, tz, nx, nz, pathLen: float32] {.inline, raises: [].} =
  ## Current head progress `u` and world-space bow-wave pose at `timeSec`.
  let u = clamp(timeSec / max(1e-3'f32, w.durationSec), 0.0'f32, 1.05'f32)
  let pt = wakePointAt(w, u)
  let pathLen = max(1e-3'f32, hypot(w.endX - w.startX, w.endZ - w.startZ))
  (u, pt.x, pt.z, pt.tx, pt.tz, pt.nx, pt.nz, pathLen)

func sampleSubsurfaceWake*(
    w: SubsurfaceWake, x, z, timeSec: float32
): tuple[dh, churnMask, headMask, wakeMask: float32] {.inline, raises: [].} =
  ## Evaluates live 3D ground heave, collapsed trailing V-trench, twin displaced sand berms,
  ## and jagged crust-fracture shear ripples at `(x, z)` at `timeSec`.
  ## Returns:
  ##   `dh`        = signed vertical elevation displacement (metres)
  ##   `churnMask` = `[0..1]` disrupted dry-sand churn mask (shatters smooth wind ripples in shader!)
  ##   `headMask`  = `[0..1]` surging bow-wave dome intensity
  ##   `wakeMask`  = `[0..1]` active trailing wake corridor mask
  let dx = w.endX - w.startX
  let dz = w.endZ - w.startZ
  let pathLen = max(1e-3'f32, hypot(dx, dz))
  let fx = dx / pathLen
  let fz = dz / pathLen
  let rx = -fz
  let rz = fx

  # Project query `(x, z)` onto centerline parameter `uProj`
  let relX = x - w.startX
  let relZ = z - w.startZ
  let sProj = relX * fx + relZ * fz
  let uProj = sProj / pathLen
  let headS = clamp(timeSec / max(1e-3'f32, w.durationSec), 0.0'f32, 1.05'f32) * pathLen
  let sAhead = sProj - headS # > 0 ahead of bow wave, < 0 behind in wake trench!

  # Fast bounding rejection far ahead or behind the disturbance
  let rHead = max(0.5'f32, w.headRadius)
  if sAhead > rHead * 3.2'f32 or -sAhead > w.wakeLength + rHead * 3.0'f32:
    return (0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32)

  # Signed perpendicular distance from the curved S-wave spine at `uProj`
  let sway = sin(uProj * w.swayCycles * 2.0'f32 * float32(PI)) * w.swayAmp
  let lat = (relX * rx + relZ * rz) - sway
  let absLat = abs(lat)
  let maxHalfW = rHead * 3.8'f32
  if absLat > maxHalfW:
    return (0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32)

  # Smooth macro-scale crust undulation (well below grid Nyquist so zero individual triangles snap to shadow!)
  let crustN = fbm3(vec3(x * 0.10'f32, 0.0'f32, z * 0.10'f32), 2, seed = w.seed)
  let clodN  = fbm3(vec3(x * 0.16'f32, timeSec * 0.08'f32, z * 0.16'f32), 2, seed = w.seed + 41'u32) * 0.5'f32 + 0.5'f32

  # 1. Surging Bow-Wave Dome (asymmetric steep front prow, surging crest, falling into collapsed wake!)
  let frontNorm = if sAhead >= 0.0'f32: sAhead / (rHead * 1.20'f32) else: -sAhead / (rHead * 2.35'f32)
  let latNorm = absLat / (rHead * (1.18'f32 + 0.14'f32 * crustN))
  let headEnv = exp(-(frontNorm * frontNorm * 1.20'f32 + latNorm * latNorm * 1.05'f32))
  # Secondary compression bow-ripple just ahead of the prow (sand buckling before rupture!)
  let bowRipple = sin(sAhead * (2.4'f32 / rHead)) * exp(-pow((sAhead - rHead * 0.90'f32) / (rHead * 0.90'f32), 2.0'f32)) *
                  exp(-latNorm * latNorm * 0.9'f32) * 0.18'f32 * w.heaveHeight
  let bowHeave = headEnv * w.heaveHeight * (0.90'f32 + 0.20'f32 * clodN) + bowRipple

  # 2. Trailing Collapsed V-Trench + Twin Raised Displaced Sand Berm Shoulders behind the head!
  let behind = -sAhead
  var wakeDh = 0.0'f32
  var wakeM = 0.0'f32
  if behind > -rHead * 0.35'f32:
    let startFade = smoothstep(-rHead * 0.35'f32, rHead * 1.15'f32, behind)
    let tailFade = 1.0'f32 - smoothstep(w.wakeLength * 0.55'f32, w.wakeLength, behind)
    let startClip = smoothstep(-rHead * 0.5'f32, rHead * 1.2'f32, sProj) # Don't carve behind start point
    let wakeProfile = startFade * tailFade * startClip
    if wakeProfile > 0.001'f32:
      # Wake widens slightly as displaced sand slumps outward
      let wSpread = rHead * (1.05'f32 + 0.24'f32 * clamp(behind / max(1.0'f32, w.wakeLength), 0.0'f32, 1.0'f32))
      let trough = -w.troughDepth * exp(-pow(absLat / (wSpread * 0.78'f32), 2.0'f32))
      # Twin displaced sand-berm shoulders pushed outward on left & right of the trench
      let bermCenter = wSpread * 1.22'f32
      let berm = w.bermHeight * exp(-pow((absLat - bermCenter) / (wSpread * 0.62'f32), 2.0'f32)) *
                 (0.86'f32 + 0.26'f32 * clodN)
      let shearFrac = w.fractureAmp * (clodN - 0.5'f32) * exp(-pow(absLat / (wSpread * 1.55'f32), 2.0'f32))
      wakeDh = (trough + berm + shearFrac) * wakeProfile
      wakeM = wakeProfile * exp(-pow(absLat / (wSpread * 1.65'f32), 2.0'f32))

  let churn = clamp(headEnv * 1.25'f32 + wakeM * 1.15'f32, 0.0'f32, 1.0'f32)
  (bowHeave + wakeDh, churn, clamp(headEnv, 0.0'f32, 1.0'f32), clamp(wakeM, 0.0'f32, 1.0'f32))

func sampleWakePlumeDensity*(
    w: SubsurfaceWake, p: Vec3, baseY, timeSec: float32, windVel: Vec3
): float32 {.inline, raises: [].} =
  ## Evaluates turbulent 3D billowing dust & sand rooster-tail density above the moving
  ## disturbance head and trailing wake — designed to drive `atmosphere.modulation` with `sunScatter`!
  let above = p[1] - baseY
  if above < 0.55'f32 or above > w.plumeHeight * 1.65'f32:
    return 0.0'f32

  let dx = w.endX - w.startX
  let dz = w.endZ - w.startZ
  let pathLen = max(1e-3'f32, hypot(dx, dz))
  let fx = dx / pathLen
  let fz = dz / pathLen
  let rx = -fz
  let rz = fx

  let relX = p[0] - w.startX
  let relZ = p[2] - w.startZ
  let sProj = relX * fx + relZ * fz
  let headS = clamp(timeSec / max(1e-3'f32, w.durationSec), 0.0'f32, 1.05'f32) * pathLen
  let behind = headS - sProj
  if behind < -w.headRadius * 2.2'f32 or behind > w.wakeLength * 0.92'f32:
    return 0.0'f32

  # Wind advects higher dust clouds downwind as they rise (`drift = windVel * ageFactor`)
  let ageFactor = clamp(behind / max(1.0'f32, pathLen / max(0.5'f32, w.durationSec)), 0.0'f32, 4.0'f32)
  let windOffX = windVel[0] * (0.28'f32 * ageFactor + 0.14'f32 * max(0.0'f32, above))
  let windOffZ = windVel[2] * (0.28'f32 * ageFactor + 0.14'f32 * max(0.0'f32, above))
  let uProj = sProj / pathLen
  let sway = sin(uProj * w.swayCycles * 2.0'f32 * float32(PI)) * w.swayAmp
  let lat = ((p[0] - windOffX - w.startX) * rx + (p[2] - windOffZ - w.startZ) * rz) - sway

  let frontEnv = smoothstep(-w.headRadius * 1.6'f32, w.headRadius * 0.6'f32, behind)
  let backEnv = 1.0'f32 - smoothstep(w.wakeLength * 0.15'f32, w.wakeLength * 0.88'f32, behind)
  let startClip = smoothstep(-w.headRadius * 0.5'f32, w.headRadius * 1.0'f32, sProj)

  # Plume billows higher just behind the head (`rooster-tail`!), starts cleanly above deformed ground (zero voxel bleed!)
  let peakH = w.plumeHeight * (0.45'f32 + 0.65'f32 * exp(-pow((behind - w.headRadius * 1.4'f32) / (w.headRadius * 4.5'f32), 2.0'f32)))
  let hNorm = max(0.0'f32, above - 0.65'f32) / max(1.0'f32, peakH)
  let vEnv = exp(-hNorm * hNorm * 1.80'f32) * smoothstep(0.55'f32, 2.35'f32, above)

  let spreadW = w.headRadius * (1.35'f32 + 0.42'f32 * hNorm + 0.025'f32 * max(0.0'f32, behind))
  let latEnv = exp(-pow(lat / max(0.5'f32, spreadW), 2.0'f32) * 1.15'f32)

  let env = frontEnv * backEnv * startClip * vEnv * latEnv
  if env <= 0.002'f32: return 0.0'f32

  # Billowing cauliflower curl turbulence rising & advecting with the disturbance!
  let turbPos = vec3(p[0] - windOffX * 0.7'f32, p[1] - timeSec * 2.6'f32, p[2] - windOffZ * 0.7'f32)
  let n1 = fbm3(turbPos * 0.14'f32, 3, seed = w.seed + 131'u32) * 0.5'f32 + 0.5'f32
  let n2 = fbm3(turbPos * 0.38'f32, 2, seed = w.seed + 179'u32) * 0.5'f32 + 0.5'f32
  let billow = smoothstep(0.18'f32, 0.84'f32, n1 * 0.68'f32 + n2 * 0.32'f32)
  env * billow

proc deformGridMeshWithWake*(
    baseMesh: Mesh, cols, rows: int,
    wake: SubsurfaceWake, timeSec: float32
): Mesh =
  ## Fast per-frame live deformation of a structured `(cols × rows)` terrain mesh by a moving
  ## `SubsurfaceWake`. Displaces vertices in-place on a copy, writes `churnMask` into `varying[0]`
  ## (preserving `varying[2]` slip-face masks!), and recomputes exact normals on deformed cells.
  let vCount = baseMesh.vertices.len
  doAssert vCount == cols * rows, "Expected structured cols*rows mesh"
  result = Mesh(
    vertices: baseMesh.vertices,
    normals: baseMesh.normals,
    uv: baseMesh.uv,
    varying: baseMesh.varying,
    triangles: baseMesh.triangles,
  )
  var touched = newSeq[bool](vCount)
  for i in 0..<vCount:
    let p = result.vertices[i].rawVec3
    let ws = sampleSubsurfaceWake(wake, p[0], p[2], timeSec)
    if abs(ws.dh) > 1e-4'f32 or ws.churnMask > 1e-3'f32:
      result.vertices[i] = localPoint(p[0], p[1] + ws.dh, p[2])
      var v = result.varying[i]
      v[0] = max(v[0], ws.churnMask)
      v[1] = max(v[1], ws.headMask)
      result.varying[i] = v
      touched[i] = true

  # Recompute exact curvilinear normals around all touched cells (1-ring halo for smooth shading!)
  for r in 0..<rows:
    let r0 = max(0, r - 1)
    let r1 = min(rows - 1, r + 1)
    for c in 0..<cols:
      let idx = r * cols + c
      let c0 = max(0, c - 1)
      let c1 = min(cols - 1, c + 1)
      if not (touched[idx] or touched[r * cols + c0] or touched[r * cols + c1] or
              touched[r0 * cols + c] or touched[r1 * cols + c]):
        continue
      let tu = result.vertices[r * cols + c1].rawVec3 - result.vertices[r * cols + c0].rawVec3
      let tv = result.vertices[r1 * cols + c].rawVec3 - result.vertices[r0 * cols + c].rawVec3
      var n = cross(tv, tu)
      if n[1] < 0.0'f32: n = -n
      let l = length(n)
      let nrm = if l > 1e-6'f32: n * (1.0'f32 / l) else: vec3(0.0'f32, 1.0'f32, 0.0'f32)
      result.normals[idx] = Normal[Local](nrm)

proc buildWakeEjectaMesh*(
    wake: SubsurfaceWake,
    baseGroundFn: GroundUplift,
    timeSec: float32,
    windVel: Vec3,
    count = 3200,
    minRad = 0.014'f32,
    maxRad = 0.075'f32,
    seed = 9187'u32,
): Mesh =
  ## Builds live 3D ballistic airborne sand clods & avalanche spray droplets erupting continuously
  ## from the surging bow-wave crest and flanks of a `SubsurfaceWake` under gravity (`9.81 m/s^2`).
  result = Mesh()
  if count <= 0: return
  let head = wakeHeadState(wake, timeSec)
  var s = if seed == 0'u32: 0x9e3779b9'u32 else: seed
  proc nextF(): float32 =
    s = s xor (s shl 13); s = s xor (s shr 17); s = s xor (s shl 5)
    float32(s shr 8) * (1.0'f32 / 16777216.0'f32)

  # Compact faceted octahedron clod template (8 tris per clod -> crisp specular & shadow catch!)
  const octV = [
    vec3( 0,  1,  0), vec3( 1,  0,  0), vec3( 0,  0,  1),
    vec3(-1,  0,  0), vec3( 0,  0, -1), vec3( 0, -1,  0)
  ]
  const octT = [
    [0'i32, 2, 1], [0'i32, 3, 2], [0'i32, 4, 3], [0'i32, 1, 4],
    [5'i32, 1, 2], [5'i32, 2, 3], [5'i32, 3, 4], [5'i32, 4, 1]
  ]

  result.vertices = newSeqOfCap[Point[Local]](count * 6)
  result.normals = newSeqOfCap[Normal[Local]](count * 6)
  result.uv = newSeqOfCap[array[2, float32]](count * 6)
  result.varying = newSeqOfCap[Vec3](count * 6)
  result.triangles = newSeqOfCap[array[3, int32]](count * 8)

  for i in 0..<count:
    # Continuous looping emission lifecycle `age in [0..life]` so spray erupts smoothly frame-to-frame!
    let life = 0.55'f32 + nextF() * 0.95'f32
    let phase = nextF()
    let age = ((timeSec / life) + phase) mod 1.0'f32 * life
    let launchTime = timeSec - age
    if launchTime < -0.15'f32: continue

    # Launch point along the moving head / front shoulders at `launchTime`
    let uLaunch = clamp(launchTime / max(1e-3'f32, wake.durationSec), 0.0'f32, 1.05'f32)
    let lagU = nextF() * nextF() * (wake.headRadius * 2.8'f32 / head.pathLen)
    let pt = wakePointAt(wake, max(0.0'f32, uLaunch - lagU))
    let sideSign = if nextF() < 0.5'f32: -1.0'f32 else: 1.0'f32
    let latOff = sideSign * (0.15'f32 + nextF() * 1.15'f32) * wake.headRadius
    let sx = pt.x + pt.nx * latOff
    let sz = pt.z + pt.nz * latOff
    let ws0 = sampleSubsurfaceWake(wake, sx, sz, max(0.0'f32, launchTime))
    let sy = baseGroundFn(sx, sz) + ws0.dh + 0.12'f32

    # Low-hugging granular sand-avalanche fountain velocity + wind advection
    let vy0 = (1.6'f32 + nextF() * 2.9'f32) * clamp(wake.heaveHeight * 0.35'f32, 0.65'f32, 1.55'f32)
    let vLat = sideSign * (1.2'f32 + nextF() * 3.0'f32)
    let vFwd = (0.4'f32 + nextF() * 2.6'f32)
    let px = sx + (pt.nx * vLat + pt.tx * vFwd + windVel[0] * 0.55'f32) * age
    let pz = sz + (pt.nz * vLat + pt.tz * vFwd + windVel[2] * 0.55'f32) * age
    let py = sy + vy0 * age - 0.5'f32 * 9.81'f32 * age * age

    let curGround = baseGroundFn(px, pz)
    if py < curGround - 0.25'f32: continue

    let rad = minRad + (maxRad - minRad) * pow(nextF(), 2.2'f32)
    let sxR = rad * (0.75'f32 + 0.65'f32 * nextF())
    let syR = rad * (0.55'f32 + 0.55'f32 * nextF())
    let szR = rad * (0.75'f32 + 0.65'f32 * nextF())
    let baseIdx = int32(result.vertices.len)
    for k in 0..<6:
      let ov = octV[k]
      result.vertices.add localPoint(px + ov[0] * sxR, py + ov[1] * syR, pz + ov[2] * szR)
      result.normals.add Normal[Local](ov)
      result.uv.add [0.5'f32, 0.5'f32]
      # High churnMask = 1.0 so flying dry-sand clumps match churned subsurface ochre sand!
      result.varying.add vec3(1.0'f32, 0.5'f32, 0.0'f32)
    for tri in octT:
      result.triangles.add [baseIdx + tri[0], baseIdx + tri[1], baseIdx + tri[2]]
  if result.triangles.len > 0:
    result.validate()
