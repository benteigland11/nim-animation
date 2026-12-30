## Make a machine stand out from what is behind it. Dark metal in fog, dust or dusk turns
## into a flat cut-out: its edge is as dark as its middle and nothing shows its shape.
## Crews put a large soft light high behind the subject, in a colour the air does not
## have, and a weaker one on the camera's side. Metal shows its shape by what it
## reflects, so the lights are wide panels and not points. They stay with the subject,
## as they would on the truck that drives beside a car, and the camera sees through them.
##
## `standOut` sets the lights and measures them against the air behind, so a brighter
## storm gets brighter lights. `readStandout` says from a picture whether it worked.
import std/[math, algorithm, strformat, strutils]
import ./[api, forms, studio, cinema, effects]

type
  Subject* = object
    at*: Vec3        ## The middle of the machine, world metres.
    size*: float32   ## Its longest side, metres.
  StandoutReading* = object
    outline*: float32  ## Stops between the machine's edge and what is right behind it, at the median.
    lost*: float32     ## Part of the outline within a third of a stop of what is behind it, 0 to 1.
    form*: float32     ## Stops from its dark tenth to its bright tenth. Under 2 it is a cut-out.
    share*: float32    ## Part of the picture it fills.

func luma(c: Vec3): float32 = 0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]

func panel(at, target: Vec3; wide, tall: float32): Pose =
  let d = unit(target - at)
  moveBy(at[0], at[1], at[2]) * yaw(radians(arctan2(d[0], d[2]))) * pitch(radians(-arcsin(d[1]))) * stretch(wide, tall, 1)

proc standOut*(shot: var Exposure; subject: Subject; eye: Vec3; parts: string; spill = 0.08'f32; side = 1'f32;
               rim = 1.5'f32; key = -0.5'f32; rimColour = vec3(0.62, 0.80, 1.0); keyColour = vec3(1.0, 0.86, 0.70); high = 40'f32) =
  ## Light one machine for a lens at `eye`. `rim` and `key` are stops above the air
  ## behind it, read on a mid grey surface facing the light. `side` 1 puts the rim light
  ## at the right of the picture and -1 at the left. Call it for each frame with the
  ## machine's place at that time, after putting the machine in the scene. `parts` is how
  ## the names of its pieces start, as in "/robot/". Everything else gets `spill` of the
  ## light, so the ground does not go pale. `rim` 0.5 is quiet, 2.5 is a night scene.
  let own = shot.art.piecesOf(parts)
  if not (subject.size in 0.1'f32..100'f32 and isFinite(subject.at) and isFinite(eye) and rim in -6'f32..6'f32 and key in -8'f32..4'f32 and high in 0'f32..85'f32):
    raise newException(ValueError, "A subject needs a size of 0.1 to 100 metres, a rim of -6 to 6 stops and a key of -8 to 4")
  if not shot.light.useMeshLights: raise newException(ValueError, "standOut needs mesh lights, a sun or a sky")
  let toward = subject.at - eye
  let flat = vec3(toward[0], 0, toward[2])
  if length(flat) < 1e-3'f32: return  # Looking straight down, nothing is behind it but ground.
  let ahead = unit(flat)
  let right = vec3(-ahead[2], 0, ahead[0])
  let behind = max(1e-4'f32, luma(shot.light.skyAt(Point[World](eye), Direction[World](unit(vec3(ahead[0], 0.06, ahead[2]))), shot.art.tick)))
  template hang(part: string; way: Vec3; far, wide, tall, stops: float32; colour: Vec3) =
   block:
    let at = subject.at + unit(way) * (far * subject.size)
    # What a grey card facing the panel sends back is grey/pi of the light that lands on it.
    let spread = wide * tall / (far * far)
    let glow = behind * pow(2'f32, stops) * float32(PI) / (0.18'f32 * spread)
    shot.art.put(root().child("standout" & part & parts.multiReplace(("/", "_")), panel(at, subject.at, wide * subject.size, tall * subject.size)), "panel",
      patch(1, 1, proc(u, v: float32): Point[Local] = localPoint(u - 0.5'f32, v - 0.5'f32, 0)),
      enamel(vec3(0, 0, 0), 0, 1, glow = colour * (glow / luma(colour))).unseenLight.lightOnly(own, spill))
  let lift = tan(high * float32(PI) / 180)
  hang("Rim", ahead * 0.80'f32 + right * (0.60'f32 * side) + vec3(0, lift, 0), 1.7, 2.6, 1.3, rim, rimColour)
  hang("Key", ahead * -0.55'f32 - right * (0.83'f32 * side) + vec3(0, 0.55, 0), 1.9, 2.2, 1.5, key, keyColour)

proc readStandout*(image: Image; mine: proc(label: uint32): bool; reach = 3): StandoutReading =
  ## Read a linear picture. `mine` says which labels are the machine: a piece's label is
  ## its place in the scene plus one. `reach` is how many pixels from the edge to look.
  let (w, h) = (int(image.width), int(image.height))
  if w * h == 0 or image.labels.len != w * h or image.rgba.len != w * h: raise newException(ValueError, "The picture needs its labels")
  var inside = newSeq[bool](w * h)
  var tones: seq[float32]
  template tone(i: int): float32 = log2(max(1e-5'f32, luma(vec3(image.rgba[i][0], image.rgba[i][1], image.rgba[i][2]))))
  for i in 0..<w * h:
    inside[i] = mine(image.labels[i])
    if inside[i]: tones.add tone(i)
  if tones.len < 50: return
  var steps: seq[float32]
  for y in 0..<h:
    for x in 0..<w:
      if not inside[y * w + x]: continue
      for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)]:
        if x + dx notin 0..<w or y + dy notin 0..<h or inside[(y + dy) * w + x + dx]: continue
        let (ox, oy) = (x + dx * reach, y + dy * reach)
        if ox notin 0..<w or oy notin 0..<h or inside[oy * w + ox]: continue
        # The pixel on the edge itself is half of each.
        let (ix, iy) = (x - dx, y - dy)
        if ix notin 0..<w or iy notin 0..<h or not inside[iy * w + ix]: continue
        steps.add abs(tone(iy * w + ix) - tone(oy * w + ox))
  sort tones
  result.share = tones.len.float32 / float32(w * h)
  result.form = tones[tones.len * 9 div 10] - tones[tones.len div 10]
  if steps.len > 0:
    sort steps
    result.outline = steps[steps.len div 2]
    var near = 0
    for s in steps:
      if s < 1 / 3'f32: inc near
    result.lost = near.float32 / steps.len.float32

func notes*(r: StandoutReading): seq[string] =
  ## What to change, in plain words. Empty when it reads.
  if r.share == 0: return @["it is not in the picture"]
  if r.form < 2: result.add "a cut-out: only " & formatFloat(r.form, ffDecimal, 1) & " stops inside it. Add a key or a rim light"
  if r.lost > 0.3: result.add $int(100 * r.lost) & "% of its outline is lost in what is behind it. Raise the rim light or put it against something lighter"

func `$`*(r: StandoutReading): string =
  &"outline {r.outline:.1f} stops, {100 * r.lost:.0f}% lost, form {r.form:.1f} stops, {100 * r.share:.1f}% of the picture"
