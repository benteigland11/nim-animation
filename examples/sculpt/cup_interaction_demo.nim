## Cup & Tumbler Live 3D Slosh + Safe Grip Affordance Proof Demo.
##
## Builds a hot glazed stoneware coffee mug (`ceramicMugSpec`) and a clear bistro
## water tumbler (`tumblerSpec`), runs a realistic 3D pick-up -> walk/accelerate ->
## tilt -> set-down trajectory, records live 3D inertial slosh via `recordContainerSlosh`,
## solves safe grips via `selectGripSocket` + `solveSocketGrip`, emits 48 kHz foley cues,
## and renders two proof frames:
##   - build/cup_slosh_demo/rest.png   (at rest, calm capillary meniscus)
##   - build/cup_slosh_demo/slosh.png  (mid-acceleration + heave + tilt slosh)

import std/[os, math, json, strformat]
import sculpt/[api, forms, director, cinema, foley, prop_affordance]

# ---------------------------------------------------------------------------
# Minimal Pure-Nim Lossless PNG Writer (uncompressed DEFLATE, zero external deps)
# ---------------------------------------------------------------------------

proc crc32(data: openArray[byte]): uint32 =
  var crc = 0xFFFF_FFFF'u32
  for b in data:
    crc = crc xor uint32(b)
    for _ in 0..<8:
      if (crc and 1'u32) != 0'u32:
        crc = (crc shr 1) xor 0xEDB8_8320'u32
      else:
        crc = crc shr 1
  crc xor 0xFFFF_FFFF'u32

proc adler32(data: openArray[byte]): uint32 =
  var s1 = 1'u32
  var s2 = 0'u32
  for b in data:
    s1 = (s1 + uint32(b)) mod 65521'u32
    s2 = (s2 + s1) mod 65521'u32
  (s2 shl 16) or s1

proc appendBE32(buf: var seq[byte], v: uint32) =
  buf.add byte((v shr 24) and 0xFF'u32)
  buf.add byte((v shr 16) and 0xFF'u32)
  buf.add byte((v shr 8) and 0xFF'u32)
  buf.add byte(v and 0xFF'u32)

proc appendChunk(buf: var seq[byte], tag: string, payload: openArray[byte]) =
  buf.appendBE32(uint32(payload.len))
  var crcInput = newSeqOfCap[byte](4 + payload.len)
  for ch in tag:
    crcInput.add byte(ch)
  for b in payload:
    crcInput.add b
  for b in crcInput:
    buf.add b
  buf.appendBE32(crc32(crcInput))

proc linearToSrgbByte(v: float32): byte =
  let c = clamp(v, 0'f32, 1'f32)
  let s = if c <= 0.0031308'f32: 12.92'f32 * c else: 1.055'f32 * pow(c, 1.0'f32 / 2.4'f32) - 0.055'f32
  byte(clamp(int(round(s * 255.0'f32)), 0, 255))

proc saveImagePng(img: Image, path: string) =
  let w = int(img.width)
  let h = int(img.height)
  let stride = 1 + w * 3
  var raw = newSeq[byte](h * stride)
  for y in 0..<h:
    let rowOff = y * stride
    raw[rowOff] = 0'u8 # PNG filter type 0 (None)
    for x in 0..<w:
      let px = img.rgba[y * w + x]
      let pOff = rowOff + 1 + x * 3
      raw[pOff + 0] = linearToSrgbByte(px[0])
      raw[pOff + 1] = linearToSrgbByte(px[1])
      raw[pOff + 2] = linearToSrgbByte(px[2])

  # Wrap raw scanlines in zlib stored blocks (max 65535 bytes per block)
  var zbuf = newSeqOfCap[byte](raw.len + (raw.len div 65535 + 1) * 5 + 6)
  zbuf.add 0x78'u8
  zbuf.add 0x01'u8
  var pos = 0
  while pos < raw.len:
    let chunkLen = min(65535, raw.len - pos)
    let isLast = (pos + chunkLen >= raw.len)
    zbuf.add (if isLast: 0x01'u8 else: 0x00'u8)
    let len16 = uint16(chunkLen)
    let nlen16 = not len16
    zbuf.add byte(len16 and 0xFF'u16)
    zbuf.add byte((len16 shr 8) and 0xFF'u16)
    zbuf.add byte(nlen16 and 0xFF'u16)
    zbuf.add byte((nlen16 shr 8) and 0xFF'u16)
    for i in 0..<chunkLen:
      zbuf.add raw[pos + i]
    pos += chunkLen
  zbuf.appendBE32(adler32(raw))

  var png = newSeqOfCap[byte](zbuf.len + 64)
  for b in [0x89'u8, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]:
    png.add b
  var ihdr = newSeqOfCap[byte](13)
  ihdr.appendBE32(uint32(w))
  ihdr.appendBE32(uint32(h))
  ihdr.add 8'u8 # bit depth
  ihdr.add 2'u8 # RGB color type
  ihdr.add 0'u8 # compression
  ihdr.add 0'u8 # filter
  ihdr.add 0'u8 # interlace
  png.appendChunk("IHDR", ihdr)
  png.appendChunk("IDAT", zbuf)
  png.appendChunk("IEND", [])

  let f = open(path, fmWrite)
  defer: f.close()
  discard f.writeBuffer(addr png[0], png.len)

# ---------------------------------------------------------------------------
# Demo Scene & Trajectories
# ---------------------------------------------------------------------------

proc studioSky(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  let up = clamp(ray.rawVec3[1], 0'f32, 1'f32)
  let warmLow = vec3(0.76, 0.70, 0.62)
  let coolHigh = vec3(0.42, 0.50, 0.62)
  warmLow * (1'f32 - up) + coolHigh * up

proc smooth5(u: float32): float32 =
  let x = clamp(u, 0'f32, 1'f32)
  x * x * x * (10.0'f32 + x * (6.0'f32 * x - 15.0'f32))

proc main() =
  let outDir = "build/cup_slosh_demo"
  createDir(outDir)

  # 1. Define vessels from a single parametric source of truth
  let coffeeFinish = enamel(
    vec3(0.065, 0.024, 0.008),
    metal = 0.0'f32, roughness = 0.06'f32,
    coat = 0.92'f32, coatRoughness = 0.025'f32, ior = 1.34'f32
  )
  let waterFinish = enamel(
    vec3(0.60, 0.84, 0.95),
    metal = 0.0'f32, roughness = 0.02'f32,
    coat = 0.55'f32, coatRoughness = 0.02'f32,
    refract = 0.86'f32, ior = 1.333'f32
  )
  let mug = ceramicMugSpec(
    height = 0.095'f32, baseR = 0.036'f32, rimR = 0.044'f32,
    fillFraction = 0.76'f32, hot = true,
    liquidFinish = coffeeFinish, foleyTag = "coffee"
  )
  let tumbler = tumblerSpec(
    height = 0.088'f32, baseR = 0.026'f32, rimR = 0.036'f32,
    fillFraction = 0.74'f32,
    liquidFinish = waterFinish, foleyTag = "water"
  )

  # 2. Pick-up -> brisk walk/accelerate + vertical heave -> tilt -> set-down over 3.5 s
  let duration = Tick(48000 * 3 + 24000) # 3.5 s

  let mugPoseAt = proc(t: Tick): Pose {.closure.} =
    let s = float32(int64(t)) / 48000.0'f32
    let baseX = -0.095'f32
    let baseZ = 0.00'f32
    var dx = 0'f32
    var dy = 0'f32
    var dz = 0'f32
    var rollAng = 0'f32
    var pitchAng = 0'f32
    if s > 0.30'f32 and s < 3.10'f32:
      # Brisk café pickup -> quick carry acceleration & sudden stop (peak ~4.5 m/s^2) -> tilt -> set-down
      let lift = smooth5((s - 0.30'f32) / 0.35'f32) * (1.0'f32 - smooth5((s - 2.75'f32) / 0.35'f32))
      let walkU = clamp((s - 0.55'f32) / 1.10'f32, 0'f32, 1'f32)
      let carryStep = smooth5(walkU)
      dx = 0.52'f32 * carryStep
      dz = -0.24'f32 * carryStep
      dy = 0.060'f32 * lift + 0.016'f32 * lift * sin(s * 16.0'f32)
      # Slight carry tilt that accentuates the slosh wave without cancelling it
      let tiltU = clamp((s - 0.70'f32) / 0.90'f32, 0'f32, 1'f32)
      rollAng = 0.14'f32 * sin(tiltU * float32(PI)) * lift
      pitchAng = -0.10'f32 * sin(tiltU * float32(PI)) * lift
    moveBy(baseX + dx, dy, baseZ + dz) * yaw(radians(0.24'f32)) * roll(radians(rollAng)) * pitch(radians(pitchAng))

  let tumblerPoseAt = proc(t: Tick): Pose {.closure.} =
    let s = float32(int64(t)) / 48000.0'f32
    let baseX = 0.095'f32
    let baseZ = 0.012'f32
    var dx = 0'f32
    var dy = 0'f32
    var dz = 0'f32
    var rollAng = 0'f32
    if s > 0.30'f32 and s < 3.10'f32:
      let lift = smooth5((s - 0.30'f32) / 0.35'f32) * (1.0'f32 - smooth5((s - 2.75'f32) / 0.35'f32))
      let walkU = clamp((s - 0.55'f32) / 1.10'f32, 0'f32, 1'f32)
      let carryStep = smooth5(walkU)
      dx = 0.52'f32 * carryStep
      dz = -0.24'f32 * carryStep
      dy = 0.052'f32 * lift + 0.014'f32 * lift * cos(s * 16.0'f32)
      let tiltU = clamp((s - 0.70'f32) / 0.90'f32, 0'f32, 1'f32)
      rollAng = -0.12'f32 * sin(tiltU * float32(PI)) * lift
    moveBy(baseX + dx, dy, baseZ + dz) * roll(radians(rollAng))

  # 3. Record live 3D slosh tracks for both vessels
  let mugSloshTrack = recordContainerSlosh(mug, mugPoseAt, duration, stepTicks = 480)
  let tumblerSloshTrack = recordContainerSlosh(tumbler, tumblerPoseAt, duration, stepTicks = 480)

  # Find peak mid-acceleration slosh slope tick (around 0.6..2.0 s)
  var peakTick = Tick(48000)
  var peakSlopeSum = -1'f32
  for k in 60..210:
    let t = Tick(int64(k) * 480)
    let sm = sloshAt(mugSloshTrack, t)
    let st = sloshAt(tumblerSloshTrack, t)
    let score = hypot(sm.slopeX, sm.slopeZ) + hypot(st.slopeX, st.slopeZ)
    if score > peakSlopeSum:
      peakSlopeSum = score
      peakTick = t

  # 4. Solve safe grips for both vessels at rest
  let mugGrip = solveSocketGrip(mug, mugPoseAt(Tick(0)), hsRight)
  let tumblerGrip = solveSocketGrip(tumbler, tumblerPoseAt(Tick(0)), hsLeft)
  echo fmt"Hot mug grip: socket='{mugGrip.socket.name}' kind={mugGrip.socket.kind} clearance={mugGrip.fingerClearanceM*1000:.1f}mm"
  echo fmt"Water tumbler grip: socket='{tumblerGrip.socket.name}' kind={tumblerGrip.socket.kind} clearance={tumblerGrip.fingerClearanceM*1000:.1f}mm"

  # 5. Emit 48 kHz foley cues for both vessels
  let mic = listener(worldPoint(0.0, 0.22, 0.42), worldPoint(0.0, 0.06, 0.0))
  var stage = soundStage(duration)
  addSloshFoley(stage, mug, mugSloshTrack, mugPoseAt, mic)
  addSloshFoley(stage, tumbler, tumblerSloshTrack, tumblerPoseAt, mic)
  let cues = cueSheet(stage)
  writeFile(outDir / "foley_cues.json", cues.pretty() & "\n")
  let nImpacts = cues["impacts"].len
  let nControls = cues["controls"].len
  echo fmt"Foley cues: {nImpacts} discrete impacts, {nControls} control tracks -> {outDir}/foley_cues.json"

  # 6. Render proof frames (rest vs peak mid-acceleration slosh)
  let tableFinish = enamel(vec3(0.24, 0.14, 0.08), metal = 0.0'f32, roughness = 0.42'f32, coat = 0.25'f32, coatRoughness = 0.22'f32)
  let ceramicFinish = enamel(vec3(0.84, 0.78, 0.70), metal = 0.0'f32, roughness = 0.22'f32, coat = 0.65'f32, coatRoughness = 0.12'f32)
  let handleFinish = enamel(vec3(0.79, 0.72, 0.64), metal = 0.0'f32, roughness = 0.26'f32, coat = 0.55'f32, coatRoughness = 0.14'f32)
  let glassFinish = enamel(vec3(0.93, 0.97, 0.99), metal = 0.0'f32, roughness = 0.025'f32, refract = 0.94'f32, ior = 1.52'f32)
  let gripMarker = enamel(vec3(0.85, 0.36, 0.12), metal = 0.2'f32, roughness = 0.35'f32)
  let tableMesh = boxPropMesh(vec3(0'f32, -0.02'f32, 0'f32), vec3(1.6'f32, 0.04'f32, 1.2'f32))
  let markerBall = ball(0.0055'f32, sides = 16, slices = 10)

  proc renderProof(t: Tick, outStem: string) =
    let sm = sloshAt(mugSloshTrack, t)
    let st = sloshAt(tumblerSloshTrack, t)
    let mPose = mugPoseAt(t)
    let tPose = tumblerPoseAt(t)
    let centerX = 0.5'f32 * (mPose.translationPart[0] + tPose.translationPart[0])
    let centerY = 0.5'f32 * (mPose.translationPart[1] + tPose.translationPart[1]) + 0.055'f32
    let centerZ = 0.5'f32 * (mPose.translationPart[2] + tPose.translationPart[2])

    proc shot(sampleTick: Tick): Exposure =
      # Elevated 3/4 macro camera looking down into both open vessel rims with comfortable handle margin
      result = composeShot(
        sampleTick,
        worldPoint(centerX - 0.015'f32, centerY + 0.235'f32, centerZ + 0.345'f32),
        worldPoint(centerX - 0.015'f32, centerY - 0.005'f32, centerZ),
        fov = degrees(35'f32)
      )
      result.light.illuminate(
        sunlight(worldDirection(0.58, 0.72, 0.42), vec3(4.8, 4.4, 3.9), degrees(5'f32)),
        studioSky,
        bounces = 3
      )
      result.light.film = fmAgX
      result.art.put(root(), "table", tableMesh, tableFinish)
      result.art.emitProp(root(), mug, mPose, ceramicFinish, slosh = sm, handleFinish = handleFinish)
      result.art.emitProp(root(), tumbler, tPose, glassFinish, slosh = st)
      # Visual pin at the solved palm anchor on the mug handle (showing safe handle grip)
      let g = solveSocketGrip(mug, mPose, hsRight)
      result.art.put(root(), "mug_grip_anchor", markerBall, gripMarker, moveBy(g.palmPoint[0], g.palmPoint[1], g.palmPoint[2]))

    let cfg = take(width = 720, height = 480, samples = 36, workers = 8, slices = 1)
    let frameNum = int(int64(t) * 24 div 48000)
    let rendered = expose(shot, frameNum, cfg)
    saveImagePng(rendered.image, outStem & ".png")
    echo fmt"Rendered {outStem}.png (t={float32(int64(t))/48000.0:.2f}s, mugSlope=({sm.slopeX:.2f},{sm.slopeZ:.2f}), glassSlope=({st.slopeX:.2f},{st.slopeZ:.2f}), {rendered.faces} tris)"

  renderProof(Tick(0), outDir / "rest")
  renderProof(peakTick, outDir / "slosh")

when isMainModule:
  main()
