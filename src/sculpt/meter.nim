## Reflected-light spot meter. Select named props or assemblies with the same
## slash-separated paths used for picking. Measurements never change exposure.
import std/[algorithm, math, strutils]
import ./director

type Reading* = object
  target*: string
  pixels*, clipped*: int
  p10*, median*, p90*, peakChannel*: float32

func stopsTo*(r: Reading, target = 0.18'f32): float32 =
  ## Relative gain in stops to place the median at the requested linear value.
  if r.pixels == 0 or r.median <= 0 or target <= 0 or not isFinite(target):
    raise newException(ValueError, "Exposure needs a visible, illuminated subject and positive target")
  float32(log2(target.float64 / r.median.float64))

proc meter*(shot: Composition, frame: int, settings: Take,
            targets: openArray[string], ceiling: float32): seq[Reading] =
  ## Use the middle shutter's center-ray labels but the full integrated exposure.
  ## "/" includes sky. Unknown paths are errors. Off-camera objects have zero pixels.
  if targets.len == 0 or ceiling <= 0 or not isFinite(ceiling):
    raise newException(ValueError, "Expected targets and a positive sensor ceiling")
  let picture = expose(shot,frame,settings,linearOutput=true)
  for target in targets:
    let whole = target == "/"
    let child = target & "/"
    var selected = newSeq[bool](picture.names.len+1)
    selected[0] = whole
    var found = whole
    for i,name in picture.names:
      if whole or string(name) == target or string(name).startsWith(child):
        selected[i+1] = true
        found = true
    if not found: raise newException(ValueError, "Unknown metering target " & target)
    var reading = Reading(target: target)
    var levels: seq[float32]
    for i,c in picture.image.rgba:
      if not selected[picture.image.labels[i]]: continue
      let peak = max(c[0],max(c[1],c[2]))
      reading.peakChannel = max(reading.peakChannel,peak)
      if peak >= ceiling: inc reading.clipped
      levels.add(0.2126'f32*c[0]+0.7152'f32*c[1]+0.0722'f32*c[2])
    reading.pixels = levels.len
    if levels.len > 0:
      levels.sort()
      let n = levels.high
      reading.p10 = levels[n div 10]
      reading.median = levels[n div 2]*0.5'f32 + levels[(n+1) div 2]*0.5'f32
      reading.p90 = levels[(n*9+9) div 10]
    result.add reading
