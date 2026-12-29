## Audit the actual metal on both sides of the grille through a lock cycle.
import std/[strutils,math]
import sculpt/socketrail
import ../../examples/breakwater/[hoist,gearbox,foundry]

static:
  doAssert not compiles(block:
    const premature=pinnedSlide(0.2,0.08,0.01,seconds(0),seconds(2),
      seconds(1),seconds(3),seconds(4),seconds(5))
    discard premature)
  doAssert not compiles(block:
    const jam=pinnedSlide(0.2,0.08,0.01,seconds(0),seconds(1),
      seconds(2),seconds(4),seconds(3),seconds(5))
    discard jam)
  doAssert not compiles(block:
    const snug=pinnedSlide(0.2,0.08,0,seconds(0),seconds(1),
      seconds(2),seconds(3),seconds(4),seconds(5))
    discard snug)

var moves,seats,unlocks:int
for i in (insertAt*10)..(returnAt*10):
  let f=i.float32/10
  for side in RigSide:
    let old=hoistAt(side,f-0.1)
    let sample=hoistAt(side,f)
    doAssert sample.travel>=old.travel
    if sample.travel>0 and sample.travel<pitchY:
      inc moves
      doAssert abs(sample.withdrawal-pinTravel)<1e-6
    if sample.withdrawal==0 and old.withdrawal>0:inc seats
    if sample.withdrawal>=pinTravel and old.withdrawal<pinTravel:inc unlocks
doAssert moves>380 and seats==2 and unlocks==2

var minGap=high(float32)
for frame in insertAt..<returnAt:
  var art:Sculpture
  art.liftBay(root(),frame.float32)
  var eyes,pins,rods:int
  for part in art.pieces:
    let id=string(part.id)
    let xf=part.toWorld
    let centre=xf.apply(localPoint(0,0,0)).rawVec3-pumpOrigin
    let state=hoistAt(if centre[0]<0:port else:starboard,frame.float32)
    let dy=state.travel
    if id.endsWith("/bush"):
      inc eyes
      let at=lockY+dy-(if "/eye1/" in id:pitchY else:0'f32)
      doAssert abs(centre[1]-at)<1e-5
      doAssert abs(centre[2]-axisZ)<1e-5
      var bore=high(float32)
      for v in part.mesh.vertices:
        let p=xf.apply(v).rawVec3-pumpOrigin
        bore=min(bore,hypot(p[1]-at,p[2]-axisZ))
      doAssert abs(bore-boreRadius)<1e-5
    if id.endsWith("/bolt/shank") or id.endsWith("/bolt/face"):
      if id.endsWith("/shank"):inc pins
      var tip=high(float32)
      for v in part.mesh.vertices:
        let p=xf.apply(v).rawVec3-pumpOrigin
        tip=min(tip,abs(p[0]))
        doAssert hypot(p[1]-lockY,p[2]-axisZ)<=pinRadius+1e-5
      if id.endsWith("/shank"):
        doAssert abs(tip-pinTip-state.withdrawal)<1e-5
      if dy>0 and dy<pitchY:
        minGap=min(minGap,tip-eyeEdge)
      elif state.withdrawal==0:
        doAssert tip<eyeEdge-0.09
    if "/yoke/rod" in id:
      inc rods
      let foot=centre[1]-0.295/2
      doAssert foot > -0.296 and foot < -0.009
      doAssert abs(centre[1]+0.1975-lockY-dy)<1e-5
    doAssert "/pinion/" notin id and "/shaft/" notin id
  doAssert eyes==4 and pins==2 and rods==2
doAssert minGap>0.044 and minGap<freeGap
echo "PASS two releases, one lift, two seats. Moving pin clearance ",minGap*1000," mm"
