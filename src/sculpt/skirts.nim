## A closed skirt pattern graded on the actor, independent of the top.
import std/[math,macros]
import ./[wardroberack,human,dynamics]
from ../../cg/modeling_garment_pattern_nim/src/garment_pattern_lib import generateSkirtGrid, Vec3f
import ../../cg/universal_named_directives_nim/src/named_directives_lib
export wardroberack

type
  SkirtPrint* {.pure.}=enum solid, check, dot
  SkirtPattern* = object
    length,spread,depth:float32
    folds:int
    cloth:Swatch
    print:SkirtPrint
  DayLook* = object
    top*:Outfit
    bottom*:SkirtPattern
  SkirtTake* = ref object
    sim:Simulation
    cloth:Fabric
    travel:MotionIntent
    pattern:SkirtPattern

func skirtPattern*(drop,flare:float32,cloth:Swatch,pleats=0,depth=0'f32,
                   print=SkirtPrint.solid):SkirtPattern =
  ## All dimensions in mm. Flare measures added radius at the free edge.
  if not (drop in 440'f32..790'f32 and flare in 45'f32..210'f32 and
      ((pleats==0 and depth==0) or (pleats in 4..16 and depth in 2'f32..20'f32))):
    raise newException(ValueError,"Invalid skirt length, flare or pleat dimensions")
  SkirtPattern(length:0.001*drop,spread:0.001*flare,cloth:cloth,
    folds:pleats,depth:0.001*depth,print:print)

macro skirt*(body:untyped):untyped =
  let recipe=directiveCall(bindSym"skirtPattern",body,["drop","flare","cloth"],["pleats","depth","print"])
  result=quote do:
    block:
      const checked=`recipe`
      checked

func skirtWith*(base:Outfit,pattern:SkirtPattern):DayLook =
  if base.outerGarment.cut!=pullover or pattern.length<=0:
    raise newException(ValueError,"Choose a closed knit top and a skirt pattern")
  DayLook(top:base,bottom:pattern)

func dayDress*(base:Outfit,pattern:SkirtPattern):DayLook =
  ## Cut the bodice and the skirt in the same cloth.
  base.changePieces(fabric=pattern.cloth).skirtWith(pattern)

const
  cols=64
  rows=24
  interval=800
  planes=16
  axes=block:
    var d:array[planes,Vec3]
    for i in 0..<planes:
      let a=Turn*i.float32/planes
      d[i]=vec3(sin(a),0,cos(a))
    d

type
  Section=array[planes,float32]
  Hull=array[66,Section]

func envelope(body:LowerBody):Hull =
  # Convex horizontal sections span the gap between the legs. Adjacent
  # 20 mm slices overlap so a triangle crossing a slice stays covered.
  var samples:Hull
  for row in samples.mitems:
    for x in row.mitems:x= -10
  for point in body.surface.vertices:
    let q=point.rawVec3
    let j=clamp(round(q[1]*50).int,0,samples.high)
    for i,d in axes:samples[j][i]=max(samples[j][i],dot(d,q))
  for j in 0..result.high:
    for i in 0..<planes:
      result[j][i]=max(samples[j][i],max(samples[max(0,j-1)][i],samples[min(samples.high,j+1)][i]))

func around(h:Hull,y:float32,axis:Vec3):Vec3 =
  let f=clamp(y*50,0'f32,h.high.float32-0.001)
  let j=f.int
  var row:Section
  for i,x in row.mpairs:x=h[j][i]+(h[j+1][i]-h[j][i])*(f-j.float32)
  let centre=vec3((row[4]-row[12])*0.5,y,(row[0]-row[8])*0.5)
  var radius=1'f32
  for i,d in axes:
    let scale=dot(axis,d)
    if scale>0.0001:radius=min(radius,(row[i]-dot(d,centre))/scale)
  centre+axis*max(0.035'f32,radius)

func waist(points:seq[Point[Local]],u:float32):Vec3 =
  let x=u*drapeCols
  let i=x.int mod drapeCols
  lerp(points[waistRow*drapeCols+i],points[waistRow*drapeCols+(i+1) mod drapeCols],x-x.int.float32).rawVec3

proc draft(p:SkirtPattern,frame:TorsoSection):Mesh =
  var belt,normals:array[cols,garment_pattern_lib.Vec3f]
  for i in 0..<cols:
    let a= -Turn*i.float32/cols
    normals[i]=[sin(a),0'f32,cos(a)]
    belt[i]=[sin(a)*(frame.hipBreadth*0.5'f32+0.010'f32),0'f32,cos(a)*(frame.seatDepth*0.5'f32+0.018'f32)]
  # Use the pattern generator only at rest. Weld its duplicate UV column
  # before computing stretch and bend links across the centre front.
  let grid=generateSkirtGrid(belt,normals,p.length,p.spread,p.folds,p.depth,0,0,rows)
  patch(cols,rows,proc(u,v:float32):Point[Local]=
    let i=round(u*cols).int
    let q=grid.vertices[round(v*rows).int*(cols+1)+i]
    let taper=1-ease(0,0.16,-q[1])
    localPoint(q[0]*(1-0.22*taper),q[1],q[2]*(1-0.18*taper)),true)

proc sewSkirt*(h:HumanTake,p:SkirtPattern,sceneInertia=false):SkirtTake =
  ## For turning choreography, simulate in a non-rotating frame. Divide out
  ## the constant actor scale so the pattern and clearances stay in metres.
  func space(t:Tick):Pose =
    let scale=h.style.stageScale
    stretch(1/scale,1/scale,1/scale)*h.motion(t).placement
  if h==nil or p.length<=0 or h.last.int64 mod interval!=0:
    raise newException(ValueError,"Expected a skirt pattern and a complete walk")
  let rest=p.draft(h.body.torsoSection(Tick(0)))
  var frames:seq[seq[Point[Local]]]
  var initial:seq[Point[Local]]
  var limits:seq[Metres]
  for n in 0..h.last.int64 div interval:
    let t=Tick(n*interval)
    let frame=h.body.torsoSection(t)
    let body=lowerBody(h.motion(t),frame,h.legs.sampleLegs(t))
    let hull=body.envelope
    var surface=newSeq[Point[Local]](rest.vertices.len)
    for i in 0..<cols:
      let u=i.float32/cols
      let belt=waist(frame.body,u)
      let cross=belt-waist(frame.body,u+0.5)
      let axis=unit(vec3(cross[0],0,cross[2]))
      for j in 0..rows:
        let k=j*cols+i
        let drop=p.length*j.float32/rows
        let support=hull.around(belt[1]-drop,axis)
        let f=ease(0,0.095,drop)
        surface[k]=Point[Local]((belt+axis*0.009-vec3(0,drop,0))*(1-f)+support*f)
    if n==0:
      for k,q in surface:
        let v=(k div cols).float32/rows
        let radial=rest.vertices[k].rawVec3
        let outward=unit(vec3(radial[0],0,radial[2]))
        initial.add Point[Local](q.rawVec3+outward*(0.010+p.spread*v*v*ease(0.19,0.52,p.length*v)))
        limits.add metres(0.032+0.285*v*v)
    if sceneInertia:
      let mount=space(t)
      for q in surface.mitems:q=apply(mount,q)
      if n==0:
        for q in initial.mitems:q=apply(mount,q)
    frames.add move(surface)
  func cursor(t:Tick):tuple[a,b:int,f:float32] =
    let tick=clamp(t.int64,0'i64,int64(frames.high*interval))
    let a=int(tick div interval)
    (a,min(frames.high,a+1),float32(tick mod interval)/interval)
  func contact(t:Tick):seq[Point[Local]] =
    let (a,b,f)=cursor(t)
    result=frames[a]
    if f>0:
      for i,q in result.mpairs:q=lerp(q,frames[b][i],f)
  func anchor(i:int):PathFn =
    result=func(t:Tick):Point[Local]=
      let (a,b,f)=cursor(t)
      lerp(frames[a][i],frames[b][i],f)
  let yarn=p.cloth.fabricResponse
  var system:System
  let cloth=system.fabric(rest,mass=0.52*p.length*yarn.weight,
    stretch=0.00001*yarn.stretch,flex=0.006*yarn.flex)
  for i in 0..<cols:system.pin(cloth.node(i),anchor(i))
  system.drapeOver(cloth,contact,initial,clearance=metres(0.010),
    friction=0.29*yarn.grip,travelMap=limits)
  # The neutral palm and knuckles move the fabric. The final articulated
  # hand can then yield at its wrist against the settled folds.
  func palm(left:bool,reach:float32):PathFn =
    result=func(t:Tick):Point[Local]=
      let tick=Tick(clamp(t.int64,0'i64,h.last.int64))
      let pose=h.motion(tick).swingingWrist(h.body.handAnchors(tick),left)
      let centre=apply(pose,localPoint(0,reach,0))
      if sceneInertia:apply(space(tick),centre) else:centre
  for left in [false,true]:
    system.sphereCollider(palm(left,0.033),metres(0.031))
    system.sphereCollider(palm(left,0.083),metres(0.030))
  result=SkirtTake(pattern:p,cloth:cloth,sim:system.simulate(
    settings(stepTicks=200,iterations=8,damping=(if sceneInertia:3.6'f32 else:9'f32),airDensity=0),start=Tick(-9600)))
  if sceneInertia:result.travel=h.motion

func gingham(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let warp=ease(-0.24,0.24,cos(Turn*24*p.u))
  let weft=ease(-0.24,0.24,cos(Turn*13*p.v))
  s.dye=s.dye+(vec3(0.84,0.78,0.61)-s.dye)*(0.33*(warp+weft)+0.19*warp*weft)

func spotted(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let y=p.v*15
  let x=p.u*(28+2*floor(y))+0.5*floor(y)
  let dx=x-floor(x)-0.5
  let dy=y-floor(y)-0.5
  s.dye=s.dye+(vec3(0.82,0.68,0.48)-s.dye)*ease(0.032,0.008,dx*dx+dy*dy)

proc addSkirt*(art:var Sculpture,site:Mount,take:SkirtTake,frame:DrapeFrame,t:Tick):Mesh =
  let solved=take.cloth.meshAt(take.sim.sample(t))
  if take.travel!=nil:
    let mount=take.travel(t).placement
    let s=length(apply(mount,localOffset(1,0,0)).rawVec3)
    let local=inverse(mount).value*stretch(s,s,s)
    for p in solved.vertices.mitems:p=apply(local,p)
  let base=coatCloth(pullover,take.pattern.cloth)
  let finish=case take.pattern.print
    of SkirtPrint.solid:base
    of SkirtPrint.check:base.coated(shader=gingham)
    of SkirtPrint.dot:base.coated(shader=spotted)
  proc at(u,v:float32):Point[Local]=
    let x=u*cols
    let i=x.int mod cols
    let y=min(v*rows,rows.float32-0.0001)
    let j=y.int
    template ring(r:int):Vec3 =
      lerp(solved.vertices[r*cols+i],solved.vertices[r*cols+(i+1) mod cols],x-x.int.float32).rawVec3
    let f=y-j.float32
    let pt=ring(j)*(1-f)+ring(j+1)*f
    Point[Local](pt+(waist(frame.garment,u)-ring(0))*(1-ease(0,2.5,y)))
  let shell=patch(cols*2,rows*2,at,true)
  result=shell
  art.put(site,"skirt",shell,finish)
  let binding=enamel(base.base*0.65,0,0.82)
  proc band(u,v:float32):Point[Local]=
    let q=at(u,v*0.032/take.pattern.length).rawVec3
    let axis=unit(q-at((u+0.5) mod 1'f32,v*0.032/take.pattern.length).rawVec3)
    Point[Local](q+axis*(0.002+0.002*sin(PI.float32*v))+vec3(0,0.010*(1-v),0))
  art.put(site,"skirtBand",patch(128,6,band,true),binding)
  # A narrow turned edge keeps the silhouette readable from below.
  art.put(site,"skirtHem",patch(128,4,proc(u,v:float32):Point[Local]=
    let height=1-0.006*v/take.pattern.length
    let q=at(u,height).rawVec3
    let inside=at((u+0.5) mod 1'f32,height).rawVec3
    Point[Local](q+unit(q-inside)*(0.0005+0.0007*sin(v*PI.float32))),true),binding)
