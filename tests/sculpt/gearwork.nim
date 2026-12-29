import std/math
import sculpt/gearwork
import ../../cg/modeling_gear_crank_nim/src/gear_crank_lib
import ../../examples/breakwater/powerclock

static:
  doAssert not compiles(block:
    const bad=gearCrank(36,18,0.014,0.072,0.07)
    discard bad)

for n in [18,36]:
  let sharp=spurRim(n,0.014,0.083,0.064,0.00058)
  let mesh=spurRim(n,0.014,0.083,0.064,0.00058,bevel=0.00143)
  doAssert mesh.triangles.len>sharp.triangles.len
  var outer,lip:float32
  for p in mesh.vertices:
    let r=hypot(p.x,p.y)
    outer=max(outer,r)
    if abs(p.z)>0.03199:lip=max(lip,r)
  doAssert abs(outer-0.014*(n.float32/2+1))<1e-6
  doAssert abs(outer-lip-0.00143)<1e-6
  mesh.validate()
  doAssert mesh.triangles.len>n*40
for bore in [0'f32,0.11,Inf.float32]:
  try:
    discard spurRim(18,0.014,bore,0.064)
    doAssert false
  except ValueError:discard

# Check the actual polygon edges over a whole tooth pitch, including the
# radial roots. A crossing cannot hide between two sampled flank vertices.
type XY=array[2,float64]
func spin(p:XY,theta,x:float64):XY =
  [x+p[0]*cos(theta)-p[1]*sin(theta),p[0]*sin(theta)+p[1]*cos(theta)]
func orient(a,b,c:XY):float64 =
  (b[0]-a[0])*(c[1]-a[1])-(c[0]-a[0])*(b[1]-a[1])

let driver=spurOutline(drive.driver,drive.pitchModule,backlash=0.00058)
let idler=spurOutline(drive.follower,drive.pitchModule,backlash=0.00058)
for step in 0..80:
  let t=2*PI*step.float64/(80*drive.driver).float64
  let k=drive.crankAt(t,0,0)
  var near:seq[tuple[a,b:XY]]
  for i,p in idler:
    let a=spin(p,k.rotation,k.centre[0])
    let b=spin(idler[(i+1) mod idler.len],k.rotation,k.centre[0])
    if min(a[0],b[0])<0.267:near.add (a,b)
  doAssert near.len>0
  for i,p in driver:
    let a=spin(p,t,0)
    let b=spin(driver[(i+1) mod driver.len],t,0)
    if max(a[0],b[0])<0.237:continue
    for (c,d) in near:
      doAssert orient(a,b,c)*orient(a,b,d)>0 or orient(c,d,a)*orient(c,d,b)>0
echo "PASS meshing profiles over 81 offsets"

for side in [-1'f32,1'f32]:
  var low=Inf
  var high= -Inf
  let bearing=if side<0:PI else:0.0
  for i in 0..filmFrames*10:
    let f=i.float32/10
    let a=driveAngle(f)
    let k=pumpStroke(a,side)
    let phase=36*(a.float64-bearing)+18*(k.rotation-bearing-PI)
    doAssert abs(phase-PI)<1e-10
    doAssert abs(k.slider[0]-side.float64*0.378)<1e-8
    doAssert abs(hypot(k.slider[0]-k.pin[0],k.slider[1]-k.pin[1])-drive.rod)<1e-9
    if f>=88 and f<returnAt.float32:
      low=min(low,k.slider[1])
      high=max(high,k.slider[1])
  doAssert abs(high-low-2*drive.eccentric)<0.0001
  doAssert gateOpen(55,side)==0 and gateOpen(88,side)==1
  echo "Revealed stroke ",(high-low)*1000," mm"

doAssert workshop.plan.actionAt(Tick(insertAt*2000)).angle==bayStudy
doAssert workshop.plan.actionAt(Tick(returnAt*2000)).angle==tracking
var last= -1'i64
for i in 0..filmFrames*10:
  let t=i*200
  let source=int64(mechanismTick(Tick(t)))
  doAssert source>last
  if t<=story.release.frame*2000:doAssert source==t
  if t==story.brace.frame*2000:doAssert source==67*2000
  if t>story.brace.frame*2000 and t<story.upright.frame*2000:
    doAssert source>=67*2000 and source<129*2000 and source-last<=200
  if t>=story.upright.frame*2000 and t<story.step.frame*2000:
    doAssert source-last<=200
  if t>=story.step.frame*2000:doAssert source==t-extra*2000
  last=source
echo "PASS continuous edit and pump"

# Inspect the fitted pieces in cab space. An animated formula that isn't
# used to place the actual mesh must fail this test.
import std/strutils
import ../../examples/breakwater/[gearbox,foundry]
var firstCount=0
for frame in insertAt..<returnAt:
  var art:Sculpture
  art.pump(root(),frame.float32)
  var fixedCount,lines:int
  for part in art.pieces:
    if "/spray" notin string(part.id):inc fixedCount
  if firstCount==0:firstCount=fixedCount
  doAssert fixedCount==firstCount
  var links,pinions,shafts,doors,springs:int
  let turn=driveAngle(frame.float32)
  for piece in art.pieces:
    let path=string(piece.id)
    let m=piece.toWorld
    let centre=m.apply(localPoint(0,0,0)).rawVec3-pumpOrigin
    let side=if centre[0]<0: -1'f32 else:1'f32
    let k=pumpStroke(turn,side)
    if path.endsWith("/feed/hose"):
      # Average opposite vertices to recover the centre of each section.
      var prev:Vec3
      var run=0'f32
      for ring in 0..<piece.mesh.vertices.len div 12:
        let off=ring*12
        let p=(piece.mesh.vertices[off].rawVec3+piece.mesh.vertices[off+6].rawVec3)*0.5
        if ring>0:run+=length(p-prev)
        prev=p
      doAssert abs(run-0.571)<0.0001
      let ram=pumpStroke(turn,if prev[0]<0: -1'f32 else:1'f32)
      doAssert abs(prev[1]-ram.slider[1].float32)<1e-5
      inc lines
    if path.endsWith("/cylinder/return"):
      var lower=Inf.float32
      var upper= -Inf.float32
      for v in piece.mesh.vertices:
        let pos=m.apply(v).rawVec3-pumpOrigin
        let radius=hypot(pos[0]-centre[0],pos[2]-centre[2])
        doAssert radius>0.042 and radius<0.052
        lower=min(lower,pos[1])
        upper=max(upper,pos[1])
      # The spring seats against the moving crosshead and the fixed stop.
      doAssert abs(lower-k.slider[1].float32-0.038)<0.0005
      doAssert abs(upper-0.392)<0.0005
      inc springs
    if "/link/p" in path:
      # First link part is the structural bar, the second its inset.
      if links mod 2==0:
        let a=m.apply(localPoint(0,-0.5,0.5)).rawVec3-pumpOrigin
        let b=m.apply(localPoint(0,0.5,0.5)).rawVec3-pumpOrigin
        doAssert length(a-vec3(k.pin[0].float32,k.pin[1].float32,0.175))<0.001
        doAssert length(b-vec3(k.slider[0].float32,k.slider[1].float32,0.175))<0.001
      inc links
    if "/pinion/p" in path or "/shaft/p" in path:
      let axis=m.apply(localPoint(1,0,0)).rawVec3-pumpOrigin-centre
      # Only the spur mesh has an unscaled local X axis.
      if abs(length(axis)-1)<1e-5:
        let theta=if "/pinion/p" in path:k.rotation else:turn.float64
        doAssert length(axis-vec3(cos(theta).float32,sin(theta).float32,0))<1e-5
        if "/pinion/p" in path:inc pinions
        else:inc shafts
    if "/hatch/p" in path:
      if frame>=88:doAssert abs(centre[0])>0.63
      inc doors
  doAssert lines==2 and springs==2 and links==4 and pinions==2 and shafts==1 and doors>0
echo "PASS ",firstCount," fitted pump pieces across the full door reveal"
