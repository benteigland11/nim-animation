import std/strutils
import sculpt/[skeletaldynamics,wardroberack,cinema]
import ../../examples/outskirts/[collection,passage,principals]
from ../../examples/outskirts/ensemble import builds

const
  dye=vec3(0.23,0.15,0.09)
  plain=restyle oliveField:
    fabric suiting(dye)
  dyed=restyle plain:
    fabric suiting(vec3(0.1,0.2,0.3))
  soft=restyle plain:
    fabric suiting(dye,stretch=2.5,grip=0.5)
static:
  doAssert not compiles(block:
    const bad=shirtPiece(suiting(dye),ease=5)
    discard bad)
  doAssert not compiles(block:
    const bad=suiting(dye,grip=0)
    discard bad)
  doAssert not compiles(block:
    const bad=suiting(dye,stretch=NaN.float32)
    discard bad)

func track(t:Tick):TorsoPose =
  let w=ease(0,12000,int64(t).float32)
  TorsoPose(collar:identity[Local,Local](),stance:Stance(arms:[
    ArmPose(),ArmPose(swing:0.5*w,flexion:0.8*w)]))

const who=edrinVale
let grade=styles[who].grade
let actor=bakeBody(builds[who],grade,track,Tick(16000))
var cloth=tailoredSleeves
cloth.armSupport=true
proc fit(look:Outfit):DrapeRig =
  look.onActor(who).prepareDrape(builds,track,sleeves=cloth,grade=grade,actor=actor)
proc sleeve(f:DrapeFrame,t:Tick):Mesh =
  var art:Sculpture
  art.dressTorso(root(),f.wornCut,build=builds[who],stance=track(t).stance,drape=f)
  for part in art.pieces:
    if part.id.string.endsWith("/sleeve1"):return part.mesh
  raise newException(ValueError,"Missing sleeve")

let a=fit(plain)
let b=fit(dyed)
let c=fit(soft)
var held:seq[float32]
var relaxed:float32
for n in [0,6000,12000]:
  let t=Tick(n)
  let first=a.sampleDrape(t)
  let colour=b.sampleDrape(t)
  let fabric=c.sampleDrape(t)
  doAssert first.sleevePoints==colour.sleevePoints and first.garment==colour.garment
  let surface=first.sleeve(t)
  let other=fabric.sleeve(t)
  doAssert surface.vertices==colour.sleeve(t).vertices
  # Every seventh render course coincides with a simulated ring. The
  # identity collar lets us check the actual positions through the cuff.
  for row in 2..16:
    for col in 0..<12:
      let solver=first.sleevePoints[1][(row*3-4)*24+2*col]
      doAssert length(surface.vertices[row*7*84+col*7]-solver)<0.000002
  var peak=0'f32
  for col in countup(0,77,7):
    let x=surface.foldProfile(84,col)
    let y=other.foldProfile(84,col)
    for i in 57..89:peak=max(peak,abs(x[i]-y[i]))
  echo n," ticks, peak change in elbow relief (mm) ",peak*1000
  # A relaxed sleeve can hang almost identically. Loading the elbow
  # must produce a measurable change beyond the relaxed difference.
  if n==0:relaxed=peak
  else:doAssert peak>relaxed+0.0001
  let warp=surface.foldProfile(84,0)
  if n==6000:held=warp
  if n==12000:doAssert warp!=held
let replay=Tick(6000)
doAssert a.sampleDrape(replay).sleeve(replay).foldProfile(84,0)==held
