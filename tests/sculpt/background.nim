## Screened walking cues must be seekable across cuts and shutter samples.
import std/strutils
import sculpt/[background, procession, subtext]
import ../../examples/cafe/service
import ../../examples/outskirts/[principals, tovin]

block cafeProfiles:
  # Check the bound landmarks, independent of colour, lighting and hair.
  func jawWidth(actor:CastFace):float32 =
    let sides=actor.role.anatomy.side
    sides[1].jaw[0]-sides[0].jaw[0]
  func noseProjection(actor:CastFace):float32 =
    let face=actor.role.anatomy
    face.nose[2]-(face.side[0].eye[2]+face.side[1].eye[2])*0.5
  let corinFace=castList[corinDace]
  doAssert linnFace.jawWidth < corinFace.jawWidth-0.015
  doAssert linnFace.noseProjection > corinFace.noseProjection+0.004
  doAssert orenFace.jawWidth > tovinRell.jawWidth+0.015
  doAssert orenFace.jawWidth > castList[edrinVale].jawWidth+0.015
  for actor in [linnFace,orenFace]:
    doAssert actor.role.lipClearance in 0'f32..0.00205'f32

const
  rhythm = walkStyle(0.52,0.27,0.22,0.04,scale=0.94,manner=gait(proper))
  across = crossAt(worldPoint(-1,0.15,4),radians(Turn/4),2,1.25,rhythm)
  away = crossAt(worldPoint(3,-0.4,2),radians(0),1,0.84,rhythm)
static:
  doAssert not compiles(block:
    const stopped = crossAt(worldPoint(0,0,0),radians(0),1,0,rhythm)
    discard stopped)
  doAssert not compiles(block:
    const invalid = crossAt(worldPoint(0,0,0),radians(0),1,1,WalkStyle())
    discard invalid)

func rootAt(cue:Crossing,t:Tick):Vec3 =
  apply(cue.crossingAt(t).site,localPoint(0,0,0)).rawVec3

for i in [24,48,72,23,49,24]:
  let t = Tick(i*2000)
  let s = i.float32/24
  doAssert length(across.rootAt(t)-vec3(-1+1.25*(s-2),0.15,4))<1e-5
  doAssert length(away.rootAt(t)-vec3(3,-0.4,2+0.84*(s-1)))<1e-5
  let direct = rhythm.walkBeat((s-2)*1.25)
  doAssert across.crossingAt(t).step == direct

proc sample(frame:int):Sculpture =
  result.morningTraffic(Tick(frame*2000))

let first = sample(20)
let outside = sample(188)
let later = sample(24)
let again = sample(20)
doAssert first.pieces.len>0 and outside.pieces.len>0
doAssert first.pieces.len==again.pieces.len and later.pieces.len==first.pieces.len
var moved = false
for i,p in first.pieces:
  doAssert p.id.string.startsWith("/Linn/")
  doAssert p.id.string==again.pieces[i].id.string and p.toWorld==again.pieces[i].toWorld
  doAssert p.mesh.vertices==again.pieces[i].mesh.vertices
  if p.toWorld!=later.pieces[i].toWorld:moved=true
for p in outside.pieces:doAssert p.id.string.startsWith("/Oren/")
doAssert moved
for frame in [72,137,318,1332,1982]:doAssert sample(frame).pieces.len==0
doAssert sample(71).pieces.len>0 and sample(138).pieces.len>0 and sample(317).pieces.len>0
echo "PASS timed crossings, gait, partial cast, shot boundaries and repeatable seeks"
