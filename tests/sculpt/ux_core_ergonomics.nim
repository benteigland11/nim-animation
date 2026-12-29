## Comprehensive regression tests for Wave 1A Core Ergonomics & Shader Builder.
import std/[math, os, strutils, tables, unittest]
import ../../src/output/api as outputApi
import ../../src/media/png as pngDec
import ../../src/sculpt/[api, forms, studio, effects, subdiv, surface, gpu_trace, rigid, foley, finalrender]

dualSurface varyingParamsDual:
  let sx = varyingX * param0 + param1
  let sy = varyingY * param2 + param3
  red = clamp(sx, 0.0, 1.0)
  green = clamp(sy, 0.0, 1.0)
  blue = clamp(varyingZ, 0.0, 1.0)
  roughness = 0.25

dualSurface classicDual:
  red = clamp(u, 0.0, 1.0)
  green = clamp(v, 0.0, 1.0)
  blue = 0.5

proc testEnvWithSafeUnit(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  discard eye
  discard tick
  let d = safeUnit(ray.rawVec3, vec3(0, 1, 0))
  let z = safeUnit(vec3(0, 0, 0), vec3(0, 0, 1))
  let sd = safeDirection(vec3(0, 0, 0), worldDirection(1, 0, 0))
  vec3(max(0'f32, d[1]), z[2], sd.rawVec3[0])

proc testDensityWithSafeUnit(p: Point[World], tick: Tick): float32 {.nimcall, gcsafe, raises: [].} =
  discard tick
  let d = safeUnit(p.rawVec3, vec3(0, 1, 0))
  max(0'f32, d[1])

suite "Wave 1A Core Ergonomics & Shader Builder":
  test "1. Tick comparison and arithmetic operators":
    let a = Tick(1000)
    let b = Tick(2500)
    check a == Tick(1000)
    check a != b
    check a < b
    check a <= b
    check a <= Tick(1000)
    check b > a
    check b >= a
    check (a + b) == Tick(3500)
    check (b - a) == Tick(1500)
    check (-a) == Tick(-1000)

    proc shotA(t: Tick): Exposure =
      composeShot(t, worldPoint(0, 0, 2), worldPoint(0, 0, 0))
    let ed = edit(shotA, Beat(name: "second", tick: Tick(48000)).cut(shotA))
    check cameraAt(ed, Tick(0)).tick == Tick(0)
    check cameraAt(ed, Tick(48000)).tick == Tick(48000)
    check cameraAt(ed, Tick(0)).tick < cameraAt(ed, Tick(48000)).tick

  test "2. Non-raising safeUnit, safeDirection, constTime, makeSun, hasMist":
    let u = safeUnit(vec3(3, 4, 0))
    check abs(u[0] - 0.6'f32) < 1e-5'f32 and abs(u[1] - 0.8'f32) < 1e-5'f32
    check safeUnit(vec3(0, 0, 0)) == vec3(0, 1, 0)
    check safeUnit(vec3(0, 0, 0), vec3(1, 0, 0)) == vec3(1, 0, 0)
    check safeUnit(vec3(NaN, 1, 0), vec3(0, 0, 1)) == vec3(0, 0, 1)
    check safeUnit(vec3(Inf, 0, 0), vec3(0, 1, 0)) == vec3(0, 1, 0)

    let sd = safeDirection(vec3(0, 0, 0), worldDirection(0, 0, 1))
    check sd.rawVec3 == vec3(0, 0, 1)
    let sd2 = safeDirection(vec3(0, 5, 0))
    check abs(sd2.rawVec3[1] - 1'f32) < 1e-5'f32

    # Compile-checked inside Environment and VolumeDensityFn ({.nimcall, gcsafe, raises: [].})
    let envFn: Environment = testEnvWithSafeUnit
    let envOut = envFn(worldPoint(0, 0, 0), worldDirection(0, 1, 0), Tick(0))
    check abs(envOut[0] - 1'f32) < 1e-5'f32 and abs(envOut[1] - 1'f32) < 1e-5'f32 and abs(envOut[2] - 1'f32) < 1e-5'f32
    let densFn: VolumeDensityFn = testDensityWithSafeUnit
    check abs(densFn(worldPoint(0, 3, 0), Tick(0)) - 1'f32) < 1e-5'f32
    check abs(densFn(worldPoint(0, 0, 0), Tick(0)) - 1'f32) < 1e-5'f32

    # constTime helper for freeze-frame expose
    let tm: TimeMap = constTime(Tick(24000))
    check tm(Tick(0)) == Tick(24000)
    check tm(Tick(96000)) == Tick(24000)
    proc simpleShot(t: Tick): Exposure =
      result = composeShot(t, worldPoint(0, 0, 2), worldPoint(0, 0, 0))
      result.light.environment = testEnvWithSafeUnit
    let frozen = simpleShot.expose(10, take(width = 16, samples = 1, workers = 1, height = 12),
                                   timeMap = constTime(Tick(12345)))
    check frozen.tick == Tick(12345)

    # makeSun and hasMist
    let s1 = makeSun(vec3(1, 2, 1), vec3(4, 3.8, 3.2))
    let s2 = sunlight(worldDirection(1, 2, 1), vec3(4, 3.8, 3.2), degrees(0.53))
    check length(s1.axis - s2.axis) < 1e-6'f32
    check abs(s1.solidAngle - s2.solidAngle) < 1e-6'f32
    check length(s1.energy - s2.energy) < 1e-5'f32

    var emptyAir: Atmosphere
    check not emptyAir.hasMist
    let misty = mist(worldPoint(-1, -1, -1), worldPoint(1, 1, 1), 0.1'f32, vec3(0.2, 0.2, 0.2),
                     resolution = [4, 4, 4], step = metres(0.5))
    check misty.hasMist

  test "3. Native savePng in output/api, sculpt/api, and effects (RenderedFrame)":
    let tmpDir = getTempDir() / "nim_anim_ux_1a_png_test"
    createDir(tmpDir)
    defer: removeDir(tmpDir)

    var img = Image(
      width: 4'i32,
      height: 2'i32,
      rgba: @[
        vec4(0.0, 0.0, 0.0, 1.0), vec4(1.0, 0.0, 0.0, 1.0),
        vec4(0.0, 1.0, 0.0, 1.0), vec4(0.0, 0.0, 1.0, 1.0),
        vec4(0.5, 0.25, 0.125, 1.0), vec4(1.0, 1.0, 1.0, 1.0),
        vec4(0.2, 0.4, 0.6, 0.5), vec4(0.8, 0.6, 0.4, 0.25),
      ],
    )
    let p1 = tmpDir / "out1.png"
    let p2 = tmpDir / "out2.png"
    let pRgba = tmpDir / "out_rgba.png"
    check outputApi.savePng(img, p1).len == 0
    check api.savePng(p2, img).len == 0
    check outputApi.savePngRgba(img, pRgba).len == 0

    let bytes1 = readFile(p1)
    let bytes2 = readFile(p2)
    check bytes1 == bytes2
    check bytes1.len > 45
    let raw1 = cast[seq[byte]](bytes1)
    check raw1[0..7] == @[137'u8, 80, 78, 71, 13, 10, 26, 10]

    let dec = pngDec.decodePngBytes(raw1)
    check dec.issues.len == 0
    check dec.value.width == 4 and dec.value.height == 2 and dec.value.channels == 3
    for i in 0 ..< 8:
      check dec.value.pixels[i * 3 + 0] == outputApi.linearToSrgbByte(img.rgba[i][0])
      check dec.value.pixels[i * 3 + 1] == outputApi.linearToSrgbByte(img.rgba[i][1])
      check dec.value.pixels[i * 3 + 2] == outputApi.linearToSrgbByte(img.rgba[i][2])

    let decRgba = pngDec.decodePngBytes(cast[seq[byte]](readFile(pRgba)))
    check decRgba.issues.len == 0
    check decRgba.value.channels == 4
    check decRgba.value.pixels[6 * 4 + 3] == 128'u8

    # RenderedFrame savePng overload in sculpt/effects
    proc frameShot(t: Tick): Exposure =
      result = composeShot(t, worldPoint(0, 0, 2), worldPoint(0, 0, 0))
      result.light.environment = testEnvWithSafeUnit
    let rf = frameShot.expose(0, take(width = 8, samples = 1, workers = 1, height = 6))
    let pFrame = tmpDir / "frame.png"
    rf.savePng(pFrame)
    let decF = pngDec.decodePngBytes(cast[seq[byte]](readFile(pFrame)))
    check decF.issues.len == 0
    check decF.value.width == 8 and decF.value.height == 6

  test "4. subdiv.mirrorCageX negates varying.x on mirrored vertices":
    var half: ControlCage
    let v0 = half.addVertex(vec3(0.0, 0.5, 0.0), [0.5'f32, 0.0], vec3(0.0, 0.5, 0.0))
    let v1 = half.addVertex(vec3(0.4, 0.5, 0.0), [1.0'f32, 0.0], vec3(0.4, 0.5, 0.0))
    let v2 = half.addVertex(vec3(0.4, 0.5, 0.6), [1.0'f32, 1.0], vec3(0.4, 0.5, 0.6))
    let v3 = half.addVertex(vec3(0.0, 0.5, 0.6), [0.5'f32, 1.0], vec3(0.0, 0.5, 0.6))
    half.addQuad(v0, v1, v2, v3)

    let full = mirrorCageX(half)
    check full.vertices.len == 6
    check full.varying.len == 6
    for i in 0 ..< full.vertices.len:
      check length(full.varying[i] - full.vertices[i]) < 1e-6'f32

    # Subdividing preserves symmetric signed varying.x across X=0
    let mesh = full.toMesh(levels = 2)
    var hasNegX, hasPosX = false
    for i in 0 ..< mesh.vertices.len:
      check length(mesh.varying[i] - mesh.vertices[i].rawVec3) < 1e-5'f32
      if mesh.varying[i][0] < -0.1'f32: hasNegX = true
      if mesh.varying[i][0] > 0.1'f32: hasPosX = true
    check hasNegX and hasPosX

    # Opt-out preserves unsigned mask varying[0]
    let unmirroredVar = mirrorCageX(half, mirrorVaryingX = false)
    check abs(unmirroredVar.varying[4][0] - 0.4'f32) < 1e-6'f32

  test "5. dualSurface GPU varying + typed params + backward compatibility":
    static:
      doAssert varyingParamsDual.readsVarying
      doAssert varyingParamsDual.independentOfUV
      doAssert not classicDual.readsVarying
      doAssert not classicDual.independentOfUV

    let glsl = varyingParamsDual.glsl()
    check "varyingP.x" in glsl
    check "varyingP.y" in glsl
    check "varyingP.z" in glsl
    check "medium.params.x" in glsl
    check "medium.params.y" in glsl
    check "medium.params.z" in glsl
    check "medium.params.w" in glsl

    # Host evaluation uses p.varying and p.params directly
    var resp = SurfaceResponse()
    varyingParamsDual.host(
      ShadingPoint(varying: vec3(0.4, 0.5, 0.75), params: [0.5'f32, 0.1'f32, 0.6'f32, 0.2'f32]),
      resp,
    )
    check abs(resp.dye[0] - 0.30'f32) < 1e-5'f32
    check abs(resp.dye[1] - 0.50'f32) < 1e-5'f32
    check abs(resp.dye[2] - 0.75'f32) < 1e-5'f32
    check abs(resp.roughness - 0.25'f32) < 1e-5'f32

    # End-to-end CPU render + BVH packing verifies Finish.params & grazing.w=4.0
    var sc = composeShot(Tick(0), worldPoint(0, 0, 2), worldPoint(0, 0, 0), degrees(40))
    sc.light = meshLights(0)
    let card = patch(1, 1, proc(u, v: float32): Point[Local] = localPoint(u - 0.5, v - 0.5, 0))
    card.varying = @[
      vec3(0.6, 0.4, 0.8), vec3(0.6, 0.4, 0.8),
      vec3(0.6, 0.4, 0.8), vec3(0.6, 0.4, 0.8),
    ]
    let matVary = enamel(vec3(0, 0, 0), metal = 0, roughness = 0.5).withSurface(
      varyingParamsDual, [0.5'f32, 0.15'f32, 0.5'f32, 0.2'f32]
    )
    let matClassic = enamel(vec3(0, 0, 0), metal = 0, roughness = 0.5).withSurface(classicDual)
    sc.art.put(root(), "varyCard", card, matVary)
    sc.art.put(root(), "classicCard", patch(1, 1, proc(u, v: float32): Point[Local] = localPoint(u + 2.0, v - 0.5, 0)), matClassic)

    var guides: Guides
    discard render(sc.art, 16, 16, sc.light, spp = 1, workers = 1, linear = true, guides = addr guides)
    let center = guides.albedo[8 * 16 + 8]
    # Expected: r = 0.6*0.5 + 0.15 = 0.45, g = 0.4*0.5 + 0.20 = 0.40, b = 0.80
    check abs(center[0] - 0.45'f32) < 1e-4'f32
    check abs(center[1] - 0.40'f32) < 1e-4'f32
    check abs(center[2] - 0.80'f32) < 1e-4'f32

    let bvh = buildSahBvh(sc.art, 16)
    check bvh.mats[0].params == [0.5'f32, 0.15'f32, 0.5'f32, 0.2'f32]
    check bvh.mats[0].grazing[3] == 4.0'f32
    check bvh.mats[1].grazing[3] == 0.0'f32

    # withParams helper
    let matP = enamel(vec3(0.2, 0.3, 0.4)).withParams(1.0, -2.0, 3.5, 4.25)
    check matP.params == [1.0'f32, -2.0'f32, 3.5'f32, 4.25'f32]

  test "6. API consistency: durationTicks, Finish.albedo alias, foley cue helpers, renderGpuSurvey overwrite":
    # rigid.durationTicks
    const plan = rigidPlan(Tick(96000), sc):
      sc.rigidBox("floor", vec3(0, -0.5, 0), vec3(4, 1, 4))
      sc.rigidBall("ball", vec3(0, 1, 0), 0.2, 1.0)
    check plan.durationTicks == Tick(96000)

    # Finish.albedo getter/setter alias
    var fin = enamel(vec3(0.2, 0.4, 0.6))
    check fin.albedo == vec3(0.2, 0.4, 0.6)
    fin.albedo = vec3(0.8, 0.1, 0.3)
    check fin.base == vec3(0.8, 0.1, 0.3)
    check fin.albedo == vec3(0.8, 0.1, 0.3)

    # Typed foley cue helpers
    var st = soundStage(Tick(48000))
    let mic = listener(worldPoint(0, 0, 1), worldPoint(0, 0, 0))
    st.impact("latch", Tick(1200), 0.45'f32, mic, worldPoint(1, 0, 1))
    st.impact("thud", Tick(2400), 0.90'f32, mic, worldPoint(0, 0, 1))
    st.control("motor", Tick(0), 0.1'f32, mic, worldPoint(0, 0, 1))
    st.control("motor", Tick(24000), 0.8'f32, mic, worldPoint(2, 0, 1))
    let sheet = st.cueSheet()

    let impStage = st.cueImpacts()
    let impSheet = sheet.cueImpacts()
    check impStage.len == 2 and impSheet.len == 2
    check impStage[0].id == "latch" and impStage[0].tick == Tick(1200)
    check abs(impStage[0].impulse - 0.45'f32) < 1e-5'f32
    check impSheet[1].id == "thud" and impSheet[1].tick == Tick(2400)

    check st.cueControlTracks() == @["motor"]
    check sheet.cueControlTracks() == @["motor"]
    let motorSamples = st.cueControls("motor")
    check motorSamples.len == 2
    check motorSamples[0].tick == Tick(0) and abs(motorSamples[0].level - 0.1'f32) < 1e-5'f32
    check motorSamples[1].tick == Tick(24000) and abs(motorSamples[1].pan - 1.0'f32) < 1e-5'f32
    check sheet.cueControls("motor").len == 2
    check st.cueControls("nonexistent").len == 0
    check sheet.cueControls("nonexistent").len == 0
    check st.cueControls()["motor"].len == 2
    check sheet.cueControls()["motor"].len == 2

    # renderGpuSurvey cleanly resets existing outDir when overwrite=true (default),
    # and only rejects when overwrite=false.
    let surveyDir = getTempDir() / "nim_anim_ux_1a_survey_test"
    createDir(surveyDir / "01")
    writeFile(surveyDir / "01" / "stale.txt", "stale")
    defer: removeDir(surveyDir)

    let dummyView: Composition = proc(t: Tick): Exposure =
      composeShot(t, worldPoint(0, 0, 2), worldPoint(0, 0, 0))
    let preset = take(width = 16, samples = 1, workers = 1, height = 12).finalRender
    var rejectedNoOverwrite = false
    try:
      discard @[dummyView].renderGpuSurvey(surveyDir, 0, "none", preset, overwrite = false)
    except ValueError:
      rejectedNoOverwrite = true
    check rejectedNoOverwrite

    # With default overwrite=true, existing dir is NOT rejected as ValueError and stale subdir is cleaned
    var hitCapOrGpuErr = false
    var hitDirValueErr = false
    try:
      discard @[dummyView].renderGpuSurvey(surveyDir, 0, "nonexistent-gpu-device", preset)
    except IOError:
      hitCapOrGpuErr = true
    except ValueError:
      hitDirValueErr = true
    check not hitDirValueErr
    check hitCapOrGpuErr
    check not dirExists(surveyDir / "01")
