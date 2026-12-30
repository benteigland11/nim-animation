## Candle flame, breath, wax and the light the camera cannot see.
## Build with -d:sculptDevelopment -d:animWithGl and pass a GPU model for the picture checks.
import std/math
import sculpt/[candle, forms, studio]

# A breath arrives late, spreads and weakens.
let puff = breath(1, 0.8, 6, vec3(0, 0, 0), vec3(0, 0, 2))
let near = [puff].airAt(vec3(0, 0, 0.03), 1.3)
let far = [puff].airAt(vec3(0, 0, 0.25), 1.3)
doAssert near[2] > 2*far[2] and far[2] > 0.3
doAssert length([puff].airAt(vec3(0, 0, 0.25), 1.03)) == 0
doAssert length([puff].airAt(vec3(0, 0, -0.2), 1.3)) == 0
doAssert length([puff].airAt(vec3(0.03, 0, 0.03), 1.3)) < 0.1*near[2]
doAssert length([puff].airAt(vec3(0.03, 0, 0.25), 1.3)) > 0.2*far[2]
echo "PASS breath travels, widens and slows"

# It blows the flame out once, and the wick relights on cue.
let wick = vec3(0, 0, 0.25)
let take = flameTake(wick, 4, [puff], relight = [3'f32], seed = 2)
doAssert take.outs.len == 1 and take.outs[0] > 1.05 and take.outs[0] < 1.7
doAssert take.lights.len == 1 and abs(take.lights[0]-3) < 0.05
doAssert take.at(0.5).power > 0.8 and take.at(2).power < 0.01 and take.at(3.6).power > 0.8
doAssert take.at(1.9).heat > 0.2
doAssert flameTake(wick, 2, [breath(1, 0.8, 1, vec3(0, 0, 0), vec3(0, 0, 1))]).outs.len == 0
var smoky, sparky: int
for f in take.frames:
  if f.smoke[0].amount > 0: inc smoky
  sparky = max(sparky, f.sparks.len)
doAssert smoky > 20 and sparky > 2
doAssert flameTake(wick, 4, [puff], relight = [3'f32], seed = 2).at(1.4).centre == take.at(1.4).centre
echo "PASS blown out at ", take.outs[0], " s, smokes, sparks and relights"

for t in [0.5'f32, 1.8, 2.98, 3.02]:
  let s = take.flameSamples(t)
  doAssert s.len == 4+s[0][0].int+s[0][1].int+(s[0][1].int+3) div 4+2*s[0][2].int

# The light is there only while something burns.
func named(art: Sculpture, name: string): int =
  for p in art.pieces:
    if p.id.string == "/" & name or p.id.string == name: inc result
var lit, dark: Sculpture
lit.addFlameLight("f", take, 0.5)
dark.addFlameLight("f", take, 2)
doAssert lit.pieces.len == 1 and lit.pieces[0].finish.unseen
doAssert dark.pieces.len == 1 and not dark.pieces[0].finish.unseen # The ember.
var refused = 0
for bad in [enamel(vec3(1, 1, 1)), enamel(vec3(0, 0, 0), glow = vec3(1, 1, 1)).coated(0.5)]:
  try: discard bad.unseenLight
  except ValueError: inc refused
doAssert refused == 2
echo "PASS light, ember and shader values follow the flame"

# Wax shares its mesh until something moves.
let wax = newWaxRun(waxSpec(around = 32, along = 48)).waxTake(6, [(2.0, 0.0, 6e-9)], proc(t: float32): float32 = 1)
doAssert wax.at(0.5) == wax.at(1.5) and wax.at(2.5) != wax.at(1.5) and wax.at(2.5) != wax.at(2.6)
wax.at(3).validate()
echo "PASS wax replay"

when defined(animWithGl) and defined(sculptDevelopment):
  import std/os
  import sculpt/[cinema, render_device]
  if paramCount() > 0:
    let gpu = openRenderer(RenderDevice.gpu, paramStr(1))
    let cfg = take(96, 32, 2, height = 72).usingRenderer(gpu)
    let floor = blockMesh(vec3(2, 0.02, 2))
    proc room(kind: int): Composition = (proc(t: Tick): Exposure =
      result = composeShot(t, worldPoint(0, 0.5, 1.2), worldPoint(0, 0.1, 0))
      result.light = meshLights(1)
      result.art.put(root(), "floor", floor, enamel(vec3(0.6, 0.6, 0.6), 0, 0.8), moveBy(0, -0.01, 0))
      let glow = enamel(vec3(0, 0, 0), 0, 0.5, glow = vec3(20, 20, 20))
      if kind > 0: result.art.put(root(), "lamp", ball(0.08, 16, 10), (if kind == 2: glow.unseenLight else: glow), moveBy(0, 0.25, 0)))
    proc seen(k: int): auto = room(k).expose(0, cfg).image
    let none = seen(0)
    let plain = seen(1)
    let hidden = seen(2)
    # Same light on the floor, but only the plain lamp shows itself.
    var lampPixels, wrong: int
    var a, b: float
    for i, label in plain.labels:
      if label == 2:
        inc lampPixels
        if hidden.labels[i] == 2: inc wrong
      elif label == 1 and hidden.labels[i] == 1:
        a += plain.rgba[i][0].float
        b += hidden.rgba[i][0].float
    doAssert lampPixels > 40 and wrong == 0
    doAssert a > 0 and abs(b/a-1) < 0.04
    var black = 0.0
    for i in 0..<none.labels.len: black += none.rgba[i][0].float
    doAssert black < 0.2*b
    echo "PASS unseen light matches a plain lamp on the floor within ", abs(b/a-1)*100, "%, hidden on ", lampPixels, " pixels"
