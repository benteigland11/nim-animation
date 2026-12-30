## Light the people in a shot, as a film crew does before every close-up. A room
## or a sky lights the set, and faces fall into shadow wherever that light misses
## them. This stands a grey ball where each head is, as effects crews do on set,
## reads its bright and dark sides, and adds only the soft light that is missing.
##
## - The key comes from the side already brighter, in the colour found there, so
##   it looks like the room's own light. A face that is well lit gets none.
## - The fill holds the dark side within `ratio` of the bright side.
## - A small light at the lens puts a glint in the eyes.
## - The lamps are real and stand just outside the frame, checked against the
##   camera all through the shot.
##
## `composeScene` does this by itself. For a silhouette, write
## `look ..., faceLight = 0`, or call `lightFaces` on any shot you build by hand.
import std/math
import ./[api, forms, studio, cinema, effects]

type
  FaceMark* = object
    at*: Vec3       ## Middle of the head, world metres.
    forward*: Vec3  ## Where the face points.
  BallReading* = object
    ## Light falling on the two sides of a face, 1 where a white card would
    ## reach full display brightness at the shot's exposure.
    bright*, dark*: float32
    side*: float32  ## 1 when the brighter side is to the person's left.
    tint*: Vec3     ## Colour of the light, brightest channel 1.
  FaceLamp* = object
    at*, subject*: Vec3
    width*, height*: float32
    glow*: Vec3
  FaceLighting* = object
    lamps*: seq[FaceLamp]
    before*: seq[BallReading]

const
  ballSize = 0.16'f32
  ballGrey = 0.5'f32
  faceKey* = 0.55'f32   ## Least light on the bright side, just under one stop below a white card.
  faceRatio* = 4'f32    ## Bright side over dark side. 2 is soft, 4 ordinary drama, 8 low key.

func luma(c: Vec3): float32 = 0.2126'f32*c[0] + 0.7152'f32*c[1] + 0.0722'f32*c[2]
func flat(v: Vec3): Vec3 =
  let f = vec3(v[0], 0, v[2])
  if length(f) > 1e-4'f32: unit(f) else: vec3(0, 0, 1)

proc ballSides(shot: Exposure; mark: FaceMark; samples: int): array[2, Vec3] =
  ## Mean exposed light on the person's right and left, from straight ahead. The
  ## renderer's linear output already carries the shot's exposure.
  let ahead = flat(mark.forward)
  var probe = shot
  probe.art.put(root(), "greyBall", ball(1, 32, 16), enamel(vec3(ballGrey, ballGrey, ballGrey), 0, 1),
    moveBy(mark.at[0], mark.at[1], mark.at[2])*stretch(ballSize, ballSize, ballSize))
  let eye = mark.at + ahead*(ballSize + 0.12'f32)
  let view = composeShot(shot.art.tick, Point[World](eye), Point[World](mark.at), degrees(70))
  probe.art.camera = view.art.camera
  probe.light.aperture = 0
  probe.light.opticalLens = default(typeof(probe.light.opticalLens))
  probe.light.extinction = vec3(0, 0, 0)
  probe.light.filterRay = nil
  probe.light.backplate = nil
  const size = 24
  let image = render(probe.art, size, size, probe.light, samples, 8, linear = true)
  var count: array[2, float32]
  for y in size div 6..<size - size div 4:
    for x in 3..<size - 3:
      # The person's left is on the right of a picture taken from the front.
      let i = ord(x >= size div 2)
      let c = image.rgba[y*size + x]
      # Single bright samples would swing the average.
      for k in 0..2: result[i][k] += min(c[k], 8'f32)/ballGrey
      count[i] += 1
  for i in 0..1: result[i] = result[i]*(1/max(1'f32, count[i]))

func reading(sides: array[2, Vec3]): BallReading =
  let left = luma(sides[1]) >= luma(sides[0])
  let sum = sides[0] + sides[1]
  let top = max(1e-6'f32, max(sum[0], max(sum[1], sum[2])))
  BallReading(bright: luma(sides[ord(left)]), dark: luma(sides[1 - ord(left)]),
    side: (if left: 1'f32 else: -1'f32), tint: sum*(1/top))

proc readFace*(shot: Exposure; mark: FaceMark; samples = 24): BallReading =
  ## What a grey ball at the head would show. Needs mesh lights.
  if not shot.light.useMeshLights:
    raise newException(ValueError, "Reading a face needs mesh lights, a sun or a sky")
  reading(shot.ballSides(mark, samples))

func lampBeside(mark: FaceMark; side, turn, rise, distance, spread: float32): FaceLamp =
  let ahead = flat(mark.forward)
  let left = vec3(ahead[2], 0, -ahead[0])
  let way = unit(ahead*cos(turn) + left*(side*sin(turn)) + vec3(0, sin(rise), 0))
  FaceLamp(at: mark.at + way*distance, subject: mark.at, width: spread*distance, height: spread*distance*0.8'f32)

proc outOfFrame(lamp: FaceLamp; lenses: openArray[Camera]): bool =
  ## Clear of every picture up to a wide 2.4 to 1 frame, with room to spare.
  for lens in lenses:
    let basis = cameraBasis(lens)
    if basis.issues.len > 0: return false
    let d = lamp.at - lens.eye.rawVec3
    let radius = 0.65'f32*max(lamp.width, lamp.height)
    let depth = dot(d, basis.value.forward.rawVec3) + radius
    if depth <= 0.02'f32: continue
    let reach = depth*tan(lens.vfovRad*0.5'f32)*1.05'f32
    if abs(dot(d, basis.value.right.rawVec3)) - radius < reach*2.4'f32 and
       abs(dot(d, basis.value.correctedUp.rawVec3)) - radius < reach: return false
  true

proc put(shot: var Exposure; lamp: FaceLamp; name: string) =
  let d = unit(lamp.subject - lamp.at)
  let site = root().child(name, moveBy(lamp.at[0], lamp.at[1], lamp.at[2])*
    yaw(radians(arctan2(d[0], d[2])))*pitch(radians(-arcsin(d[1]))))
  let card = patch(1, 1, proc(u, v: float32): Point[Local] = localPoint(u - 0.5'f32, v - 0.5'f32, 0))
  shot.art.put(site, "card", card, enamel(vec3(0, 0, 0), 0, 1, glow = lamp.glow),
    stretch(lamp.width, lamp.height, 1))

proc inFrame*(shot: Exposure; marks: openArray[FaceMark]): seq[FaceMark] =
  ## The heads this camera sees, nearest the middle of the picture first.
  let basis = cameraBasis(shot.art.camera)
  if basis.issues.len > 0: return
  let reach = tan(shot.art.camera.vfovRad*0.5'f32)
  var far: seq[float32]
  for mark in marks:
    let d = mark.at - shot.art.camera.eye.rawVec3
    let depth = dot(d, basis.value.forward.rawVec3)
    if depth < 0.2'f32: continue
    let x = dot(d, basis.value.right.rawVec3)/(depth*reach)
    let y = dot(d, basis.value.correctedUp.rawVec3)/(depth*reach)
    if abs(x) > 2'f32 or abs(y) > 1.15'f32: continue
    var i = 0
    while i < far.len and far[i] <= hypot(x, y): inc i
    far.insert(hypot(x, y), i)
    result.insert(mark, i)

proc focusOnEyes*(shot: var Exposure; marks: openArray[FaceMark]) =
  ## A camera aimed at a head focuses on its middle, which leaves the eyes and
  ## skin in front of it soft. Pull focus to the eyes, as a focus puller does.
  let basis = cameraBasis(shot.art.camera)
  if basis.issues.len > 0 or shot.light.aperture <= 0 or shot.light.focus <= 0: return
  let eye = shot.art.camera.eye.rawVec3
  let ahead = basis.value.forward.rawVec3
  let aimed = eye + ahead*shot.light.focus
  var near = 0.3'f32
  for mark in marks:
    let off = length(mark.at - aimed)
    if off >= near: continue
    # From behind or in full profile there are no eyes in front of the head.
    let eyes = mark.at + flat(mark.forward)*0.07'f32
    let depth = dot(eyes - eye, ahead)
    if depth < 0.12'f32: continue
    near = off
    shot.light.focus = depth

proc planFaceLight*(shot: Exposure; marks: openArray[FaceMark]; amount = 1'f32;
                    key = faceKey; ratio = faceRatio; lenses: openArray[Camera] = []): FaceLighting =
  ## Work out the missing light for up to three faces. Plan once for a shot and
  ## keep the lamps where they are, so the light never swims. Pass every camera
  ## position of a moving shot as `lenses`: the lamps stand outside all of them.
  if not (amount in 0'f32..1'f32 and key in 0'f32..2'f32 and ratio in 1'f32..32'f32):
    raise newException(ValueError, "Face light takes an amount in 0..1, a key in 0..2 and a ratio in 1..32")
  if amount == 0 or not shot.light.useMeshLights: return
  var views = @lenses
  views.add shot.art.camera
  let lens = shot.art.camera.eye.rawVec3
  let glow = 6'f32/max(1e-3'f32, shot.light.exposure)
  var lit = shot  # Collects the lamps, so a second face counts what the first one gave it.
  for i, mark in marks:
    if i == 3: break
    # A person seen from behind keeps the light of the room.
    if dot(flat(mark.forward), flat(lens - mark.at)) < -0.15'f32: continue
    let base = lit.ballSides(mark, 24)
    let now = base.reading
    result.before.add now
    let wanted = key*amount
    if now.bright >= wanted*0.92'f32 and now.dark*ratio*1.1'f32 >= now.bright: continue
    let b = ord(now.side > 0)
    # Half the colour of the room keeps skin from going orange or blue.
    let tint = now.tint*0.5'f32 + vec3(0.5, 0.5, 0.5)
    let even = tint*(1/luma(tint))
    # Beside the face first, then boomed over the frame, then back past the lens.
    # Further off, the card is smaller for its distance so it still clears the frame.
    block placing:
      for (far, rise, spread) in [(1.4'f32, 0.42'f32, 0.6'f32), (1.4'f32, 0.75'f32, 0.45'f32),
                                  (2.0'f32, 0.42'f32, 0.45'f32), (2.0'f32, 0.75'f32, 0.35'f32),
                                  (2.8'f32, 0.42'f32, 0.35'f32), (2.8'f32, 0.6'f32, 0.25'f32),
                                  (3.8'f32, 0.3'f32, 0.25'f32), (5.0'f32, 0.25'f32, 0.2'f32),
                                  (7.0'f32, 0.2'f32, 0.18'f32),
                                  # A wide moving shot can see every low stand.
                                  # Try a larger overhead bounce beyond the arc.
                                  (6.5'f32, 0.78'f32, 0.36'f32),
                                  (9.0'f32, 0.86'f32, 0.32'f32),
                                  (12.0'f32, 0.96'f32, 0.28'f32)]:
        for turn in [0.75'f32, 1.05, 0.45]:
          var keyLamp = mark.lampBeside(now.side, turn, rise, far, spread)
          if not keyLamp.outOfFrame(views): continue
          var fillLamp: FaceLamp
          var filled = false
          block filling:
            for (lift, size) in [(0.05'f32, 1.3'f32), (rise, 1'f32)]:
              for wide in [0.6'f32, 0.95, 1.25]:
                fillLamp = mark.lampBeside(-now.side, wide, lift, far, spread*size)
                filled = fillLamp.outOfFrame(views)
                if filled: break filling
          # Light adds up, so one trial with a red key and a green fill gives the
          # exact effect of each, walls and shadows included.
          var trial = lit
          keyLamp.glow = vec3(glow, 0, 0)
          fillLamp.glow = vec3(0, glow, 0)
          trial.put(keyLamp, "keyTrial")
          if filled: trial.put(fillLamp, "fillTrial")
          let shown = trial.ballSides(mark, 24)
          template gain(side, channel: int): float32 = max(0'f32, shown[side][channel] - base[side][channel])
          let (kb, kd, fb, fd) = (gain(b, 0), gain(1 - b, 0), gain(b, 1), gain(1 - b, 1))
          # Much less than the card gives in the open: it is behind a wall or a
          # post. Try the next place.
          if kb < 0.35'f32*6'f32*spread*spread*0.8'f32/PI.float32: continue
          let k = max(0'f32, wanted - now.bright)/kb
          let short = (now.bright + k*kb)/ratio - (now.dark + k*kd)
          let f = if filled and fd - fb/ratio > 0.05'f32: max(0'f32, short)/(fd - fb/ratio) else: 0'f32
          if k > 0:
            keyLamp.glow = even*(k*glow)
            result.lamps.add keyLamp
            lit.put(keyLamp, "key" & $i)
          if f > 0:
            fillLamp.glow = even*(f*glow)
            result.lamps.add fillLamp
            lit.put(fillLamp, "fill" & $i)
          break placing

proc addFaceLight*(shot: var Exposure; plan: FaceLighting; marks: openArray[FaceMark]) =
  ## Set the planned lamps and, unless the shot has its own, the eye light.
  for i, lamp in plan.lamps: shot.put(lamp, "faceLight" & $i)
  if marks.len == 0 or shot.light.catchlight.radius > 0 or not shot.light.useMeshLights: return
  let lens = shot.art.camera.eye.rawVec3
  var near = 1e9'f32
  for mark in marks: near = min(near, length(mark.at - lens))
  # The same glint from any distance and at any exposure.
  let power = clamp(near, 0.6'f32, 5'f32)^2*0.42'f32/max(1e-3'f32, shot.light.exposure)
  shot.eyeLight(vec3(0.97, 0.98, 1)*power, radius = metres(0.02'f32*clamp(near, 1'f32, 5'f32)))

proc lightFaces*(shot: var Exposure; marks: openArray[FaceMark]; amount = 1'f32;
                 key = faceKey; ratio = faceRatio): FaceLighting {.discardable.} =
  ## Plan and set the light in one call, for a single still.
  result = shot.planFaceLight(marks, amount, key, ratio)
  if amount > 0: shot.addFaceLight(result, marks)
