## 5-row SPEC §11 incremental cache invalidation matrix & cold-vs-warm verifier.
## Pure Nim stdlib, zero GL deps, zero mutable globals.
import std/[math, tables]
import ../../contracts/v1
import ./sha256
import ./store

const
  MatrixSchemaVersion* = 1'i32
  GenMeshDigest* = "gen_mesh_v1"
  GenMaterialDigest* = "gen_material_v1"
  GenCameraDigest* = "gen_camera_v1"
  GenShaderDigest* = "gen_shader_v1"
  GenCuesDigest* = "gen_cues_v1"
  GenPosesDigest* = "gen_poses_v1"
  GenFramesDigest* = "gen_frames_v1"
  GenDeviceBinDigest* = "gen_device_binary_v1"

type
  PipelineScene* = object
    rate*: Rate
    frames*: int32
    contactFrame*: int64
    cameraEye*: Vec3
    cameraTarget*: Vec3
    cargoAlbedo*: Vec3
    fieldExpr*: string
    driverVersion*: string
    meshAssetSha*: string
    seed*: uint64
    compilerVersion*: string
    numericProfile*: string

  ArtifactRecord* = object
    name*: string
    cacheKey*: string
    payloadSha256*: string
    payload*: seq[byte]
    lookupKind*: CacheLookupKind

  PipelineRunResult* = object
    artifacts*: Table[string, ArtifactRecord]
    recomputed*: seq[string]
    reused*: seq[string]
    corruptRecovered*: seq[string]

  InvalidationRowResult* = object
    changeName*: string
    recomputed*: seq[string]
    reused*: seq[string]
    bitwiseMatchesCold*: bool
    expectedRecomputed*: seq[string]
    expectedReused*: seq[string]
    passed*: bool

  InvalidationMatrixReport* = object
    rows*: seq[InvalidationRowResult]
    corruptionDetected*: bool
    corruptionRecoveredBitwise*: bool

proc defaultPipelineScene*(): PipelineScene =
  PipelineScene(
    rate: Rate(num: 30, den: 1),
    frames: 240'i32,
    contactFrame: 36'i64,
    cameraEye: [4'f32, 3.3'f32, 7'f32],
    cameraTarget: [0'f32, 1'f32, 0'f32],
    cargoAlbedo: [0.9'f32, 0.3'f32, 0.04'f32],
    fieldExpr: "(x-2*t)^2 + y^2 + z^2 - (1+0.5*t)^2",
    driverVersion: "Mesa 26.3.2 (radeonsi)",
    meshAssetSha: sha256Hex("transfer_boxes_mesh_v1"),
    seed: 1337'u64,
    compilerVersion: NimVersion,
    numericProfile: "ieee754-f32-f64-ref",
  )

proc toBytes(s: string): seq[byte] =
  result = newSeq[byte](s.len)
  for i in 0 ..< s.len:
    result[i] = byte(s[i])

proc fetchOrCompute(
    store: CacheStore,
    name: string,
    keyInp: CacheKeyInput,
    computeFn: proc(): seq[byte],
    res: var PipelineRunResult,
    issues: var seq[Issue],
): ArtifactRecord =
  let keyRep = computeCacheKey(keyInp)
  for iss in keyRep.issues:
    issues.add(iss)
    if iss.severity == Severity.error:
      return
  let key = keyRep.value

  let look = store.get(key)
  for iss in look.issues:
    issues.add(iss)

  case look.kind
  of ckHit:
    res.reused.add(name)
    result = ArtifactRecord(
      name: name,
      cacheKey: key,
      payloadSha256: look.payloadSha256,
      payload: look.payload,
      lookupKind: ckHit,
    )
  of ckMiss, ckCorrupt:
    if look.kind == ckCorrupt:
      res.corruptRecovered.add(name)
    res.recomputed.add(name)
    let payload = computeFn()
    let putIssues = store.put(key, payload)
    for iss in putIssues:
      issues.add(iss)
    result = ArtifactRecord(
      name: name,
      cacheKey: key,
      payloadSha256: sha256Hex(payload),
      payload: payload,
      lookupKind: look.kind,
    )
  res.artifacts[name] = result

proc runPipeline*(scene: PipelineScene, store: CacheStore): Report[PipelineRunResult] =
  ## Evaluates all 8 pipeline artifacts through the content-addressed cache:
  ## mesh, material, camera, shader (target-independent), cues, poses, frames, deviceBinary.
  var runRes = PipelineRunResult(
    artifacts: initTable[string, ArtifactRecord](),
    recomputed: @[],
    reused: @[],
    corruptRecovered: @[],
  )
  var issues: seq[Issue] = @[]

  # 1. mesh (static geometry)
  let meshRec = fetchOrCompute(
    store,
    "mesh",
    CacheKeyInput(
      schemaVersion: MatrixSchemaVersion,
      generatorDigest: sha256Hex(GenMeshDigest),
      dependencyDigests: @[],
      canonicalInputs: @[paramString("asset", "transfer_boxes")],
      seed: scene.seed,
      compilerVersion: scene.compilerVersion,
      numericProfile: scene.numericProfile,
      targetFeatures: @["aabb-v1"],
      sourceAssetDigests: @[SourceAssetDigest(logicalName: "boxes.mesh", sha256: scene.meshAssetSha)],
    ),
    proc(): seq[byte] = toBytes("MESH|" & scene.meshAssetSha),
    runRes,
    issues,
  )

  # 2. material (albedo / material params)
  let matRec = fetchOrCompute(
    store,
    "material",
    CacheKeyInput(
      schemaVersion: MatrixSchemaVersion,
      generatorDigest: sha256Hex(GenMaterialDigest),
      dependencyDigests: @[],
      canonicalInputs: @[
        paramFloat("cargo.r", float64(scene.cargoAlbedo[0])),
        paramFloat("cargo.g", float64(scene.cargoAlbedo[1])),
        paramFloat("cargo.b", float64(scene.cargoAlbedo[2])),
      ],
      seed: scene.seed,
      compilerVersion: scene.compilerVersion,
      numericProfile: scene.numericProfile,
      targetFeatures: @["direct-light-v1"],
      sourceAssetDigests: @[],
    ),
    proc(): seq[byte] =
      toBytes("MAT|" & $scene.cargoAlbedo[0] & "," & $scene.cargoAlbedo[1] & "," & $scene.cargoAlbedo[2]),
    runRes,
    issues,
  )

  # 3. camera (view & projection)
  let camRec = fetchOrCompute(
    store,
    "camera",
    CacheKeyInput(
      schemaVersion: MatrixSchemaVersion,
      generatorDigest: sha256Hex(GenCameraDigest),
      dependencyDigests: @[],
      canonicalInputs: @[
        paramFloat("eye.x", float64(scene.cameraEye[0])),
        paramFloat("eye.y", float64(scene.cameraEye[1])),
        paramFloat("eye.z", float64(scene.cameraEye[2])),
        paramFloat("tgt.x", float64(scene.cameraTarget[0])),
        paramFloat("tgt.y", float64(scene.cameraTarget[1])),
        paramFloat("tgt.z", float64(scene.cameraTarget[2])),
      ],
      seed: scene.seed,
      compilerVersion: scene.compilerVersion,
      numericProfile: scene.numericProfile,
      targetFeatures: @["ndc-gl"],
      sourceAssetDigests: @[],
    ),
    proc(): seq[byte] =
      toBytes("CAM|" & $scene.cameraEye[0] & "," & $scene.cameraEye[1] & "," & $scene.cameraEye[2] &
              "->" & $scene.cameraTarget[0] & "," & $scene.cameraTarget[1] & "," & $scene.cameraTarget[2]),
    runRes,
    issues,
  )

  # 4. shader (target-independent field graph & derivative IR)
  let shaderRec = fetchOrCompute(
    store,
    "shader",
    CacheKeyInput(
      schemaVersion: MatrixSchemaVersion,
      generatorDigest: sha256Hex(GenShaderDigest),
      dependencyDigests: @[],
      canonicalInputs: @[paramString("field.expr", scene.fieldExpr)],
      seed: scene.seed,
      compilerVersion: scene.compilerVersion,
      numericProfile: scene.numericProfile,
      targetFeatures: @["target-independent-dag"],
      sourceAssetDigests: @[],
    ),
    proc(): seq[byte] = toBytes("SHADER_IR|" & sha256Hex(scene.fieldExpr)),
    runRes,
    issues,
  )

  # 5. cues (timing dependency graph)
  let cuesRec = fetchOrCompute(
    store,
    "cues",
    CacheKeyInput(
      schemaVersion: MatrixSchemaVersion,
      generatorDigest: sha256Hex(GenCuesDigest),
      dependencyDigests: @[],
      canonicalInputs: @[
        paramRate("rate", scene.rate),
        paramInt("frames", int64(scene.frames)),
        paramInt("contactFrame", scene.contactFrame),
      ],
      seed: scene.seed,
      compilerVersion: scene.compilerVersion,
      numericProfile: scene.numericProfile,
      targetFeatures: @["ticks-48000"],
      sourceAssetDigests: @[],
    ),
    proc(): seq[byte] =
      let locked = scene.contactFrame + 6
      let lift = locked + 2
      let park = lift + 182
      toBytes("CUES|" & $scene.contactFrame & "|" & $locked & "|" & $lift & "|" & $park),
    runRes,
    issues,
  )

  # 6. poses (sampled world transforms depending on cues)
  let posesRec = fetchOrCompute(
    store,
    "poses",
    CacheKeyInput(
      schemaVersion: MatrixSchemaVersion,
      generatorDigest: sha256Hex(GenPosesDigest),
      dependencyDigests: @[cuesRec.payloadSha256],
      canonicalInputs: @[paramInt("frames", int64(scene.frames))],
      seed: scene.seed,
      compilerVersion: scene.compilerVersion,
      numericProfile: scene.numericProfile,
      targetFeatures: @["cubic-smoothstep"],
      sourceAssetDigests: @[],
    ),
    proc(): seq[byte] =
      var acc = "POSES|" & cuesRec.payloadSha256
      for f in [0'i64, scene.contactFrame, scene.contactFrame + 6, 114'i64, 239'i64]:
        let u = clamp(float64(f) / float64(max(1'i32, scene.frames)), 0.0, 1.0)
        let s = u * u * (3.0 - 2.0 * u)
        acc.add("|" & $f & ":" & $int64(round(s * 1_000_000.0)))
      toBytes(acc),
    runRes,
    issues,
  )

  # 7. frames (CPU direct-light frames depending on mesh, material, camera, shader, poses)
  discard fetchOrCompute(
    store,
    "frames",
    CacheKeyInput(
      schemaVersion: MatrixSchemaVersion,
      generatorDigest: sha256Hex(GenFramesDigest),
      dependencyDigests: @[
        meshRec.payloadSha256,
        matRec.payloadSha256,
        camRec.payloadSha256,
        shaderRec.payloadSha256,
        posesRec.payloadSha256,
      ],
      canonicalInputs: @[paramInt("w", 640), paramInt("h", 360)],
      seed: scene.seed,
      compilerVersion: scene.compilerVersion,
      numericProfile: scene.numericProfile,
      targetFeatures: @["direct-light-ref"],
      sourceAssetDigests: @[],
    ),
    proc(): seq[byte] =
      toBytes(
        "FRAMES|" & meshRec.payloadSha256[0..7] & "|" & matRec.payloadSha256[0..7] &
        "|" & camRec.payloadSha256[0..7] & "|" & shaderRec.payloadSha256[0..7] &
        "|" & posesRec.payloadSha256[0..7]
      ),
    runRes,
    issues,
  )

  # 8. deviceBinary (GPU compiled binary depending on target-independent shader + device driver)
  discard fetchOrCompute(
    store,
    "deviceBinary",
    CacheKeyInput(
      schemaVersion: MatrixSchemaVersion,
      generatorDigest: sha256Hex(GenDeviceBinDigest),
      dependencyDigests: @[shaderRec.payloadSha256],
      canonicalInputs: @[paramString("driver", scene.driverVersion)],
      seed: scene.seed,
      compilerVersion: scene.compilerVersion,
      numericProfile: scene.numericProfile,
      targetFeatures: @["glsl-430-compute"],
      sourceAssetDigests: @[],
    ),
    proc(): seq[byte] =
      toBytes("DEVBIN|" & shaderRec.payloadSha256[0..15] & "|" & sha256Hex(scene.driverVersion)[0..15]),
    runRes,
    issues,
  )

  result.issues = issues
  for iss in issues:
    if iss.severity == Severity.error:
      return
  result.value = runRes

proc payloadsBitwiseEqual(a, b: PipelineRunResult): bool =
  if a.artifacts.len != b.artifacts.len:
    return false
  for k, va in a.artifacts:
    if not b.artifacts.hasKey(k):
      return false
    let vb = b.artifacts[k]
    if va.payloadSha256 != vb.payloadSha256 or va.payload != vb.payload:
      return false
  true

proc hasAll(actual, expected: seq[string]): bool =
  for item in expected:
    if item notin actual:
      return false
  true

proc runInvalidationMatrix*(cacheDir: string): Report[InvalidationMatrixReport] =
  ## Executes all 5 rows of the SPEC §11 invalidation matrix against a warm disk cache,
  ## verifies every expected recompute/reuse set, compares each warm run bitwise against
  ## a cache-disabled cold run, and verifies corruption detection + clean recovery.
  let warmStore = initCacheStore(cacheDir, enabled = true)
  let coldStore = initCacheStore(cacheDir, enabled = false)
  let baseScene = defaultPipelineScene()

  # Warm up baseline
  let warmBase = runPipeline(baseScene, warmStore)
  for iss in warmBase.issues:
    if iss.severity == Severity.error:
      result.issues = warmBase.issues
      return

  let coldBase = runPipeline(baseScene, coldStore)
  for iss in coldBase.issues:
    if iss.severity == Severity.error:
      result.issues = coldBase.issues
      return
  if not payloadsBitwiseEqual(warmBase.value, coldBase.value):
    result.issues.add(
      Issue(
        code: "NUM001",
        message: "Warm baseline pipeline outputs differ from cold cache-disabled run.",
        hint: "Ensure cache payloads serialize deterministically.",
        stage: "bake",
        severity: Severity.error,
        subject: Id(""),
        source: Span(path: "", line: 0, column: 0),
        tick: Tick(-1),
      )
    )
    return

  type MutationSpec = object
    name: string
    scene: PipelineScene
    expRecompute: seq[string]
    expReuse: seq[string]

  var sDelay = baseScene
  sDelay.contactFrame = 42'i64

  var sCam = baseScene
  sCam.cameraEye = [5'f32, 3.8'f32, 8'f32]

  var sColor = baseScene
  sColor.cargoAlbedo = [0.1'f32, 0.8'f32, 0.2'f32]

  var sField = baseScene
  sField.fieldExpr = "x^2 + y^2 - 1.0"

  var sDriver = baseScene
  sDriver.driverVersion = "Mesa 26.4.0 (radeonsi)"

  let specs = @[
    MutationSpec(
      name: "Delay contact",
      scene: sDelay,
      expRecompute: @["cues", "poses", "frames"],
      expReuse: @["mesh", "material", "camera", "shader", "deviceBinary"],
    ),
    MutationSpec(
      name: "Move camera",
      scene: sCam,
      expRecompute: @["camera", "frames"],
      expReuse: @["mesh", "material", "cues", "poses", "shader", "deviceBinary"],
    ),
    MutationSpec(
      name: "Recolor crate",
      scene: sColor,
      expRecompute: @["material", "frames"],
      expReuse: @["mesh", "cues", "poses", "camera", "shader", "deviceBinary"],
    ),
    MutationSpec(
      name: "Change field expression",
      scene: sField,
      expRecompute: @["shader", "frames", "deviceBinary"],
      expReuse: @["mesh", "material", "cues", "poses", "camera"],
    ),
    MutationSpec(
      name: "Change device driver",
      scene: sDriver,
      expRecompute: @["deviceBinary"],
      expReuse: @["shader", "mesh", "material", "cues", "poses", "camera", "frames"],
    ),
  ]

  var rows = newSeqOfCap[InvalidationRowResult](specs.len)
  for sp in specs:
    # Always test mutation starting from a warm baseline cache
    let warmRun = runPipeline(sp.scene, warmStore)
    for iss in warmRun.issues:
      if iss.severity == Severity.error:
        result.issues = warmRun.issues
        return
    let coldRun = runPipeline(sp.scene, coldStore)
    for iss in coldRun.issues:
      if iss.severity == Severity.error:
        result.issues = coldRun.issues
        return

    let bwEq = payloadsBitwiseEqual(warmRun.value, coldRun.value)
    let okRecomp = hasAll(warmRun.value.recomputed, sp.expRecompute) and
                   warmRun.value.recomputed.len == sp.expRecompute.len
    let okReuse = hasAll(warmRun.value.reused, sp.expReuse) and
                  warmRun.value.reused.len == sp.expReuse.len

    rows.add(
      InvalidationRowResult(
        changeName: sp.name,
        recomputed: warmRun.value.recomputed,
        reused: warmRun.value.reused,
        bitwiseMatchesCold: bwEq,
        expectedRecomputed: sp.expRecompute,
        expectedReused: sp.expReuse,
        passed: bwEq and okRecomp and okReuse,
      )
    )

  # Corrupt one cached baseline entry (`cues`) and verify detection + clean recovery
  let cuesKey = warmBase.value.artifacts["cues"].cacheKey
  let cuesPath = warmStore.entryPath(cuesKey)
  var rawBytes = readFile(cuesPath)
  if rawBytes.len > CacheHeaderSize:
    let lastIdx = rawBytes.len - 1
    rawBytes[lastIdx] = char(ord(rawBytes[lastIdx]) xor 0xFF)
    writeFile(cuesPath, rawBytes)

  let recoverRun = runPipeline(baseScene, warmStore)
  let corruptDetected = "cues" in recoverRun.value.corruptRecovered and
                        "cues" in recoverRun.value.recomputed
  let recoverBitwise = payloadsBitwiseEqual(recoverRun.value, coldBase.value)

  # Next run after recovery must hit cleanly on all 8 artifacts
  let postRecoverRun = runPipeline(baseScene, warmStore)
  let cleanAfterRecovery = postRecoverRun.value.recomputed.len == 0 and
                           postRecoverRun.value.reused.len == 8 and
                           payloadsBitwiseEqual(postRecoverRun.value, coldBase.value)

  result.value = InvalidationMatrixReport(
    rows: rows,
    corruptionDetected: corruptDetected,
    corruptionRecoveredBitwise: recoverBitwise and cleanAfterRecovery,
  )
