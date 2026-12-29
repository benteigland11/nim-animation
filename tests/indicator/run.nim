## Standalone acceptance tests for Ticket J (src/indicator).
## Compiles and runs in BOTH:
##   - Core mode (no -d:animWithGl): zero GL/EGL linkage, CPU path passes all tests,
##     useGl=true returns CAP001 with no silent CPU fallback.
##   - Full mode (-d:animWithGl): runs on BOTH software GL (LIBGL_ALWAYS_SOFTWARE=1)
##     and physical hardware GL (LIBGL_ALWAYS_SOFTWARE=0), verifying CPU vs GL masks,
##     cold vs warm latency including transfers, and zero GL resource leaks.

import std/[algorithm, math]
when defined(animWithGl):
  import std/[os, strutils]
import ../../contracts/v1
import ../../src/author/api as authorApi
import ../../src/clock/api as clockApi
import ../../src/planner/api as plannerApi
import ../../src/sampler/api as samplerApi
import ../../src/reference/api as refApi
import ../../src/inspection/api as inspApi
import ../../src/math/api as mathApi
import ../../src/indicator/api as indApi

proc mustResolve(shotRep: Report[Shot]): Plan =
  doAssert shotRep.issues.len == 0, "shot build failed: " & $shotRep.issues
  let planRep = plannerApi.resolve(shotRep.value)
  doAssert planRep.issues.len == 0, "plan resolve failed: " & $planRep.issues
  planRep.value

proc mustSample(plan: Plan, frameIdx: int64): Snapshot =
  let tRep = clockApi.tickAt(frameIdx, plan.shot.rate)
  doAssert tRep.issues.len == 0
  let sRep = samplerApi.sample(plan, tRep.value)
  doAssert sRep.issues.len == 0, "sample failed at frame " & $frameIdx & ": " & $sRep.issues
  sRep.value

proc mustDraw(frame: Snapshot, width, height: int32): Image =
  let r = refApi.draw(frame, width, height)
  doAssert r.issues.len == 0, "draw failed: " & $r.issues
  r.value

proc imagesBitEqual(a, b: Image): bool =
  if a.width != b.width or a.height != b.height:
    return false
  if a.rgba.len != b.rgba.len or a.depthM.len != b.depthM.len or a.labels.len != b.labels.len:
    return false
  for i in 0 ..< a.rgba.len:
    for c in 0 .. 3:
      if cast[uint32](a.rgba[i][c]) != cast[uint32](b.rgba[i][c]):
        return false
  for i in 0 ..< a.depthM.len:
    if cast[uint32](a.depthM[i]) != cast[uint32](b.depthM[i]):
      return false
  for i in 0 ..< a.labels.len:
    if a.labels[i] != b.labels[i]:
      return false
  true

proc countColorMatches(img: Image, target: Vec4): int =
  for px in img.rgba:
    if cast[uint32](px[0]) == cast[uint32](target[0]) and
       cast[uint32](px[1]) == cast[uint32](target[1]) and
       cast[uint32](px[2]) == cast[uint32](target[2]) and
       cast[uint32](px[3]) == cast[uint32](target[3]):
      inc result

proc findHeadLabel(frame: Snapshot): uint32 =
  for i, inst in frame.instances:
    if string(inst.id) == "head":
      return uint32(i + 1)
  doAssert false, "head instance missing"

proc testImmutabilityAndCoreGlCap(plan: Plan) =
  let frame = mustSample(plan, 114)
  let base = mustDraw(frame, 640, 360)
  let baseSnapshot = Image(
    width: base.width,
    height: base.height,
    rgba: base.rgba,
    depthM: base.depthM,
    labels: base.labels
  )

  # Exact SWARM.md J helper signature compile check.
  let helperCheck: proc(frame: Snapshot, base: Image, plan: Plan, useGl: bool): Report[Image] {.nimcall.} =
    indApi.composite

  let cpuRep = helperCheck(frame, base, plan, false)
  doAssert cpuRep.issues.len == 0, "CPU composite failed: " & $cpuRep.issues
  doAssert imagesBitEqual(base, baseSnapshot), "base image was mutated by composite!"
  doAssert not imagesBitEqual(base, cpuRep.value), "indicator should visibly modify head +Z face"

  # Semantic label preserved as head, finite depth, and passes Q's inspect!
  let headLbl = findHeadLabel(frame)
  var diffCount = 0
  for i in 0 ..< base.rgba.len:
    if base.rgba[i] != cpuRep.value.rgba[i]:
      inc diffCount
      doAssert cpuRep.value.labels[i] == headLbl, "indicator pixel lost semantic label 'head'"
      let d = cpuRep.value.depthM[i]
      doAssert classify(d) notin {fcNan, fcInf, fcNegInf} and d > 0.0'f32
  doAssert diffCount > 0

  let inspIssues = inspApi.inspect(frame, cpuRep.value)
  doAssert inspIssues.len == 0, "Q inspect rejected composited frame: " & $inspIssues

  when not defined(animWithGl):
    # Core build MUST return CAP001 for useGl=true — never silently fall back to CPU!
    let glCapRep = helperCheck(frame, base, plan, true)
    doAssert glCapRep.issues.len == 1
    doAssert glCapRep.issues[0].code == "CAP001"
    doAssert imagesBitEqual(base, baseSnapshot)

    let cmpCapRep = indApi.compareCpuVsGlMask(frame, base, plan)
    doAssert cmpCapRep.issues.len == 1
    doAssert cmpCapRep.issues[0].code == "CAP001"
    echo "CORE CAP001 check: useGl=true and compareCpuVsGlMask cleanly rejected with CAP001 (no silent CPU fallback)"

proc testBaselineTransitionsAndPulse(plan: Plan) =
  # Open before lock (frame 41) -> Locked (42, 46, 53, 59, 114, 189) -> Open at release (190).
  let f41 = mustSample(plan, 41)
  let r41 = indApi.compositeDetailed(f41, mustDraw(f41, 640, 360), plan, defaultIndicatorOptions(false))
  doAssert r41.issues.len == 0
  doAssert not r41.value.metrics.state.locked
  doAssert abs(r41.value.metrics.state.radiusM - 0.037'f64) < 1e-12
  doAssert r41.value.metrics.diskPixels > 0 and r41.value.metrics.bezelPixels > 0
  doAssert countColorMatches(r41.value.image, OpenDiskColor) == int(r41.value.metrics.diskPixels)
  doAssert countColorMatches(r41.value.image, LockedDiskColor) == 0
  doAssert r41.value.metrics.bboxPixels < 2000, "dispatch should be tightly bounded to projected indicator region"

  let f42 = mustSample(plan, 42)
  let r42 = indApi.compositeDetailed(f42, mustDraw(f42, 640, 360), plan, defaultIndicatorOptions(false))
  doAssert r42.issues.len == 0
  doAssert r42.value.metrics.state.locked
  doAssert abs(r42.value.metrics.state.secondsSinceLock) < 1e-12
  doAssert abs(r42.value.metrics.state.radiusM - 0.046'f64) < 1e-12
  doAssert countColorMatches(r42.value.image, LockedDiskColor) == int(r42.value.metrics.diskPixels)
  doAssert countColorMatches(r42.value.image, OpenDiskColor) == 0

  # Verify pulse radius expands near peak (frame 46, t=4/30s -> sin(16pi/30)≈0.9945, r≈0.05495)
  # and contracts near trough (frame 53, t=11/30s -> sin(44pi/30)≈-0.9945, r≈0.03705) at 1280x720.
  let f46 = mustSample(plan, 46)
  let r46 = indApi.compositeDetailed(f46, mustDraw(f46, 1280, 720), plan, defaultIndicatorOptions(false))
  doAssert r46.issues.len == 0 and r46.value.metrics.state.locked
  doAssert r46.value.metrics.state.radiusM > 0.054'f64

  let f53 = mustSample(plan, 53)
  let r53 = indApi.compositeDetailed(f53, mustDraw(f53, 1280, 720), plan, defaultIndicatorOptions(false))
  doAssert r53.issues.len == 0 and r53.value.metrics.state.locked
  doAssert r53.value.metrics.state.radiusM < 0.038'f64
  doAssert r46.value.metrics.diskPixels > r53.value.metrics.diskPixels,
    "expected pulse peak diskPixels (" & $r46.value.metrics.diskPixels &
    ") > trough diskPixels (" & $r53.value.metrics.diskPixels & ")"

  # Frame 189 (last locked frame) -> Frame 190 (exact physical release switches back to open).
  let f189 = mustSample(plan, 189)
  let r189 = indApi.compositeDetailed(f189, mustDraw(f189, 640, 360), plan, defaultIndicatorOptions(false))
  doAssert r189.issues.len == 0 and r189.value.metrics.state.locked
  doAssert countColorMatches(r189.value.image, LockedDiskColor) > 0

  let f190 = mustSample(plan, 190)
  let r190 = indApi.compositeDetailed(f190, mustDraw(f190, 640, 360), plan, defaultIndicatorOptions(false))
  doAssert r190.issues.len == 0 and not r190.value.metrics.state.locked
  doAssert abs(r190.value.metrics.state.radiusM - 0.037'f64) < 1e-12
  doAssert countColorMatches(r190.value.image, OpenDiskColor) > 0
  doAssert countColorMatches(r190.value.image, LockedDiskColor) == 0

  echo "BASELINE transitions OK: f41=open(", r41.value.metrics.diskPixels, "px) -> f42=locked(",
       r42.value.metrics.diskPixels, "px); 720p pulse peak f46=", r46.value.metrics.diskPixels,
       "px vs trough f53=", r53.value.metrics.diskPixels, "px; f189=locked -> f190=open"

proc testEditAAndEditB() =
  # Edit A: contact=42 -> lock shifts to frame 48, release shifts to frame 196!
  let planA = mustResolve(authorApi.buildTransfer(contactFrame = 42))

  let f47 = mustSample(planA, 47)
  let r47 = indApi.compositeDetailed(f47, mustDraw(f47, 640, 360), planA, defaultIndicatorOptions(false))
  doAssert r47.issues.len == 0 and not r47.value.metrics.state.locked
  doAssert countColorMatches(r47.value.image, OpenDiskColor) > 0
  doAssert countColorMatches(r47.value.image, LockedDiskColor) == 0

  let f48 = mustSample(planA, 48)
  let r48 = indApi.compositeDetailed(f48, mustDraw(f48, 640, 360), planA, defaultIndicatorOptions(false))
  doAssert r48.issues.len == 0 and r48.value.metrics.state.locked
  doAssert countColorMatches(r48.value.image, LockedDiskColor) > 0

  let f195 = mustSample(planA, 195)
  let r195 = indApi.compositeDetailed(f195, mustDraw(f195, 640, 360), planA, defaultIndicatorOptions(false))
  doAssert r195.issues.len == 0 and r195.value.metrics.state.locked
  doAssert countColorMatches(r195.value.image, LockedDiskColor) > 0

  let f196 = mustSample(planA, 196)
  let r196 = indApi.compositeDetailed(f196, mustDraw(f196, 640, 360), planA, defaultIndicatorOptions(false))
  doAssert r196.issues.len == 0 and not r196.value.metrics.state.locked
  doAssert countColorMatches(r196.value.image, OpenDiskColor) > 0
  doAssert countColorMatches(r196.value.image, LockedDiskColor) == 0

  # Edit B: contact=42, lift pinned to start+44 -> planner detects secondary BIND001,
  # and Q's transferAssertions prioritizes TIME003 (frame 44 vs lock at 48) before compositing!
  let shotBRep = authorApi.buildTransfer(contactFrame = 42, pinLiftAtStartFrame = 44)
  doAssert shotBRep.issues.len == 0
  let planBRep = plannerApi.resolve(shotBRep.value)
  doAssert planBRep.issues.len >= 1 and planBRep.issues[0].code == "BIND001"
  var cueShot = shotBRep.value
  cueShot.bindings = @[]
  cueShot.tracks = @[]
  let cuePlanRep = plannerApi.resolve(cueShot)
  doAssert cuePlanRep.issues.len == 0
  let editBPlanForQ = Plan(shot: shotBRep.value, cues: cuePlanRep.value.cues)
  let qIssues = inspApi.transferAssertions(editBPlanForQ)
  doAssert qIssues.len >= 1 and qIssues[0].code == "TIME003",
    "expected TIME003 for Edit B before compositing, got: " & $qIssues

  # Repair Edit B (lift = locked + 2 -> identical to Edit A) and verify lock/release transitions!
  let repairedPlan = mustResolve(authorApi.buildTransfer(contactFrame = 42))
  doAssert inspApi.transferAssertions(repairedPlan).len == 0
  let fRep48 = mustSample(repairedPlan, 48)
  let rRep48 = indApi.compositeDetailed(fRep48, mustDraw(fRep48, 640, 360), repairedPlan, defaultIndicatorOptions(false))
  doAssert rRep48.issues.len == 0 and rRep48.value.metrics.state.locked

  echo "EDIT A & B OK: Edit A f47=open -> f48=locked, f195=locked -> f196=open; Edit B blocked with TIME003"

proc testOcclusion(plan: Plan) =
  # Place a small foreground occluder box close in front of the +X half of the indicator at frame 114
  # (head center at (0, 1.7, 0), indicator at (0, 1.7, 0.232); camera at (4, 3.3, 7) has small +X parallax at z=0.26).
  var frame = mustSample(plan, 114)
  let occluder = Instance(
    id: Id("occluder"),
    toWorld: mathApi.translation[Local, World](mathApi.worldDirection(0.055'f32, 1.70'f32, 0.26'f32)),
    extent: [0.07'f32, 0.25'f32, 0.02'f32],
    albedo: [0.8'f32, 0.1'f32, 0.7'f32]
  )
  frame.instances.add(occluder)
  frame.instances.sort(proc(a, b: Instance): int = cmp(string(a.id), string(b.id)))

  var occLabel = 0'u32
  for i, inst in frame.instances:
    if string(inst.id) == "occluder":
      occLabel = uint32(i + 1)
  doAssert occLabel > 0'u32

  let base = mustDraw(frame, 1280, 720)
  let rep = indApi.compositeDetailed(frame, base, plan, defaultIndicatorOptions(false))
  doAssert rep.issues.len == 0
  doAssert rep.value.metrics.occludedPixels > 0, "expected partial occlusion by foreground box"
  doAssert rep.value.metrics.diskPixels > 0, "expected unoccluded portion of indicator to remain visible"

  # Every pixel belonging to the foreground occluder MUST remain completely untouched!
  var occPixelCount = 0
  for i in 0 ..< base.labels.len:
    if base.labels[i] == occLabel:
      inc occPixelCount
      doAssert rep.value.image.labels[i] == occLabel
      doAssert cast[uint32](rep.value.image.depthM[i]) == cast[uint32](base.depthM[i])
      for c in 0 .. 3:
        doAssert cast[uint32](rep.value.image.rgba[i][c]) == cast[uint32](base.rgba[i][c])
  doAssert occPixelCount > 0
  echo "OCCLUSION OK: occludedPixels=", rep.value.metrics.occludedPixels,
       " visibleDiskPixels=", rep.value.metrics.diskPixels,
       " untouchedOccluderPixels=", occPixelCount

proc testOffscreenAndEdgeOn(plan: Plan) =
  # 1. Offscreen test: move head outside camera frustum.
  var offFrame = mustSample(plan, 114)
  for i in 0 ..< offFrame.instances.len:
    if string(offFrame.instances[i].id) == "head":
      offFrame.instances[i].toWorld =
        mathApi.translation[Local, World](mathApi.worldDirection(50.0'f32, 50.0'f32, 0.0'f32))
  let offBase = mustDraw(offFrame, 640, 360)
  let offRep = indApi.compositeDetailed(offFrame, offBase, plan, defaultIndicatorOptions(false))
  doAssert offRep.issues.len == 0
  doAssert offRep.value.metrics.dispatchedPixels == 0'i32
  doAssert not offRep.value.metrics.visible
  doAssert imagesBitEqual(offBase, offRep.value.image)

  # 2. Back-facing test: camera on the -Z side looking toward +Z (back of head).
  var backFrame = mustSample(plan, 114)
  let backCamRep = mathApi.makeCamera(
    eye = mathApi.worldPoint(0.0'f32, 1.7'f32, -3.0'f32),
    target = mathApi.worldPoint(0.0'f32, 1.7'f32, 0.0'f32),
    up = mathApi.worldDirection(0.0'f32, 1.0'f32, 0.0'f32),
    vfov = mathApi.radians(0.62'f32),
    nearM = mathApi.metres(0.1'f32),
    farM = mathApi.metres(40.0'f32)
  )
  doAssert backCamRep.issues.len == 0
  backFrame.camera = backCamRep.value
  let backBase = mustDraw(backFrame, 640, 360)
  let backRep = indApi.compositeDetailed(backFrame, backBase, plan, defaultIndicatorOptions(false))
  doAssert backRep.issues.len == 0
  doAssert backRep.value.metrics.dispatchedPixels == 0'i32
  doAssert not backRep.value.metrics.visible
  doAssert imagesBitEqual(backBase, backRep.value.image)

  # 3. Edge-on test: camera lies directly in the z = 0.232 indicator plane.
  var edgeFrame = mustSample(plan, 114)
  let edgeCamRep = mathApi.makeCamera(
    eye = mathApi.worldPoint(3.0'f32, 1.7'f32, 0.232'f32),
    target = mathApi.worldPoint(0.0'f32, 1.7'f32, 0.232'f32),
    up = mathApi.worldDirection(0.0'f32, 1.0'f32, 0.0'f32),
    vfov = mathApi.radians(0.62'f32),
    nearM = mathApi.metres(0.1'f32),
    farM = mathApi.metres(40.0'f32)
  )
  doAssert edgeCamRep.issues.len == 0
  edgeFrame.camera = edgeCamRep.value
  let edgeBase = mustDraw(edgeFrame, 640, 360)
  let edgeRep = indApi.compositeDetailed(edgeFrame, edgeBase, plan, defaultIndicatorOptions(false))
  doAssert edgeRep.issues.len == 0
  doAssert edgeRep.value.metrics.dispatchedPixels == 0'i32
  doAssert not edgeRep.value.metrics.visible
  doAssert imagesBitEqual(edgeBase, edgeRep.value.image)

  echo "OFFSCREEN / BACK-FACING / EDGE-ON OK: 0 dispatched pixels, output bitwise identical to base"

when defined(animWithGl):
  proc testCpuVsGlComparison(plan: Plan, preferHw: bool) =
    const keyframes = [41'i64, 42'i64, 46'i64, 59'i64, 114'i64, 189'i64, 190'i64]
    var totalAmbiguous = 0'i32
    var worstDelta = 0.0'f64

    for fIdx in keyframes:
      let frame = mustSample(plan, fIdx)
      let base = mustDraw(frame, 640, 360)

      let cmpRep = indApi.compareCpuVsGlMask(frame, base, plan, preferHardware = preferHw)
      doAssert cmpRep.issues.len == 0, "CPU vs GL mismatch at frame " & $fIdx & ": " & $cmpRep.issues
      let c = cmpRep.value
      doAssert c.candidateCount > 0'i32
      doAssert c.mismatches == 0'i32
      doAssert c.liveGlResources == 0'i32
      totalAmbiguous += c.ambiguousEdgeSamples
      if c.maxAbsDelta > worstDelta:
        worstDelta = c.maxAbsDelta

      # Also verify full GL compositeDetailed + Q inspection passes cleanly.
      let glRep = indApi.compositeDetailed(
        frame, base, plan,
        defaultIndicatorOptions(useGl = true, preferHardware = preferHw)
      )
      doAssert glRep.issues.len == 0, "GL composite failed at frame " & $fIdx & ": " & $glRep.issues
      doAssert glRep.value.metrics.liveGlResources == 0'i32
      let qIssues = inspApi.inspect(frame, glRep.value.image)
      doAssert qIssues.len == 0, "Q inspect failed on GL composited frame " & $fIdx & ": " & $qIssues

      if fIdx == 114:
        echo "GL 640x360 f114 (mode=", c.deviceMode, ", renderer='", c.deviceRenderer, "'): ",
             "candidates=", c.candidateCount, " diskCpu=", c.diskPixelsCpu,
             " diskGl=", c.diskPixelsGl, " ambiguousEdge=", c.ambiguousEdgeSamples,
             " maxAbsDelta=", c.maxAbsDelta,
             " cpuMs=", formatFloat(c.cpuMs, ffDecimal, 3),
             " glColdMs=", formatFloat(c.glColdMs, ffDecimal, 3),
             " glWarmMs=", formatFloat(c.glWarmMs, ffDecimal, 3),
             " liveGL=", c.liveGlResources

    # High-resolution 1280x720 CPU vs GL comparison at frame 114.
    let f114 = mustSample(plan, 114)
    let base720 = mustDraw(f114, 1280, 720)
    let cmp720Rep = indApi.compareCpuVsGlMask(f114, base720, plan, preferHardware = preferHw)
    doAssert cmp720Rep.issues.len == 0, "720p CPU vs GL failed: " & $cmp720Rep.issues
    let c720 = cmp720Rep.value
    doAssert c720.mismatches == 0'i32 and c720.liveGlResources == 0'i32
    echo "GL 1280x720 f114 (mode=", c720.deviceMode, "): candidates=", c720.candidateCount,
         " diskCpu=", c720.diskPixelsCpu, " diskGl=", c720.diskPixelsGl,
         " ambiguousEdge=", c720.ambiguousEdgeSamples, " maxAbsDelta=", c720.maxAbsDelta,
         " cpuMs=", formatFloat(c720.cpuMs, ffDecimal, 3),
         " glColdMs=", formatFloat(c720.glColdMs, ffDecimal, 3),
         " glWarmMs=", formatFloat(c720.glWarmMs, ffDecimal, 3),
         " liveGL=", c720.liveGlResources

    # Verify GL offscreen returns 0 dispatched pixels with 0 leaks.
    var offFrame = mustSample(plan, 114)
    for i in 0 ..< offFrame.instances.len:
      if string(offFrame.instances[i].id) == "head":
        offFrame.instances[i].toWorld =
          mathApi.translation[Local, World](mathApi.worldDirection(50.0'f32, 50.0'f32, 0.0'f32))
    let offBase = mustDraw(offFrame, 640, 360)
    let offGl = indApi.compositeDetailed(
      offFrame, offBase, plan,
      defaultIndicatorOptions(useGl = true, preferHardware = preferHw)
    )
    doAssert offGl.issues.len == 0
    doAssert offGl.value.metrics.dispatchedPixels == 0'i32
    doAssert offGl.value.metrics.liveGlResources == 0'i32
    doAssert imagesBitEqual(offBase, offGl.value.image)

    echo "GL KEYFRAME SUITE OK: 7 baseline 640x360 frames + 1280x720 + offscreen; totalAmbiguousEdge=",
         totalAmbiguous, " worstDelta=", worstDelta

proc main() =
  let basePlan = mustResolve(authorApi.buildShot())
  testImmutabilityAndCoreGlCap(basePlan)
  testBaselineTransitionsAndPulse(basePlan)
  testEditAAndEditB()
  testOcclusion(basePlan)
  testOffscreenAndEdgeOn(basePlan)

  when defined(animWithGl):
    let preferHw = getEnv("LIBGL_ALWAYS_SOFTWARE", "") != "1"
    testCpuVsGlComparison(basePlan, preferHw)
    echo "PASS indicator tests [FULL GL, preferHardware=", preferHw,
         ", LIBGL_ALWAYS_SOFTWARE='", getEnv("LIBGL_ALWAYS_SOFTWARE", ""), "']"
  else:
    echo "PASS indicator tests [CORE CPU-ONLY]"

main()
