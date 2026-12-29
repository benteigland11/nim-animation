## Both the locker doors and the cab grille use the same guide.
import std/math
import sculpt/[tambour,clearance,api]
import ../../examples/breakwater/appliance

static:
  doAssert not compiles(block:
    const impossible=tambour(12,1.9,0.20,0.01,0.004)
    discard impossible)
  doAssert not compiles(block:
    const interference=tambour(12,1.0,0.18,0.03,0.001)
    discard interference)
  doAssert not compiles(block:
    const flat=tambour(0,1.0,0.18,0.02,0.001)
    discard flat)

proc check(bank:Tambour) =
  let stock=blockMesh()
  var smallest=Inf.float32
  for step in 0..160:
    var scene:Sculpture
    let u=step.float32/160
    var hulls:seq[ClearanceHull]
    for i in 0..<bank.count:
      let p=bank.slatAt(i,u)
      let c=p.translationPart
      let travel=(i.float32+0.5)*bank.spacing+u*bank.height
      if travel<=bank.height:
        doAssert abs(c[1]-travel)<1e-5 and c[2]==0
      else:
        doAssert abs(length(c-vec3(0,bank.height,-bank.radius))-bank.radius)<1e-5
      scene.put(root(),"slat" & $i,stock,paint,p*stretch(1.92,bank.slatHeight,bank.gauge))
      let next=scene.pieces[^1].clearanceHull
      for other in hulls:smallest=min(smallest,clearanceBound(other,next))
      hulls.add next
  doAssert smallest>0.0001
  echo "PASS straight run, turn and full wrap. Minimum stock gap ",smallest*1000," mm"

check(curtain)
check(blind)

static:
  doAssert not compiles(block:
    const bad=stackGuide(8,0.08,0.02,0.01)
    discard bad)
  doAssert not compiles(block:
    const bad=glazing.stackAt(1,0.8,0.2)
    discard bad)
  doAssert not compiles(block:
    const bad=glazing.stackAt(glazing.count,1,1)
    discard bad)

block:
  let stock=blockMesh()
  var minimum=Inf.float32
  for tick in 0..200:
    var scene:Sculpture
    var hulls:seq[ClearanceHull]
    let u=tick.float32/100
    for i in 0..<glazing.count:
      let pose=glazing.stackAt(i,min(u,1'f32),max(u-1,0'f32))
      let c=pose.translationPart
      if tick==0:
        doAssert abs(c[1]+(i.float32+0.5)*glazing.spacing)<1e-6 and c[2]==0
      if tick==200:
        doAssert abs(c[1]+glazing.spacing/2)<1e-6 and c[2]==i.float32*glazing.pitch
      scene.put(root(),"light" & $i,stock,paint,
                pose*stretch(1.044,glazing.slatHeight,glazing.gauge))
      let shape=scene.pieces[^1].clearanceHull
      for other in hulls:minimum=min(minimum,clearanceBound(other,shape))
      hulls.add shape
  doAssert minimum>0.0019
  echo "PASS separate then lift. Minimum lane gap ",minimum*1000," mm"
