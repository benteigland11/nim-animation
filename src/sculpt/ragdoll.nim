## Fighters with weight. Author where a machine wants its body to be, then let a
## simulation decide what it gets: muscles have limited torque, blows trade
## momentum, a hard hit loosens every joint and nothing springs back.
##
## FightPlan a take here, run it once through build/rigid/ragdoll, then read a `Carry`
## at any time. Plates, cameras, sparks, road damage and sound share that take.
import std/[math,json,jsonutils,tables,algorithm,os,osproc]
import ./compose
import ./[brawl,quickread,spread]
from ./vehicle_shell import matrixToQuat
from ../mesh/rig import quatToAffine,quatFromAxisAngle,slerp
import ../../physics/ragdoll_protocol
export ragdoll_protocol.FightPlan,ragdoll_protocol.Tone,ragdoll_protocol.Touch,ragdoll_protocol.Snap,ragdoll_protocol.Gouge,ragdoll_protocol.Reflexes

type
  Limb* = enum
    ## Every simulated body of one machine.
    pelvisBody="pelvis",chestBody="chest",headBody="head",
    thighL="thigh.L",thighR="thigh.R",shinL="shin.L",shinR="shin.R",footL="foot.L",footR="foot.R",
    armL="arm.L",armR="arm.R",foreL="fore.L",foreR="fore.R"
  Hull* = object
    centre*,size*:Vec3
    turn*:Pose         ## Rotation only. Long axis along the bone.
  Build* = object
    ## One machine: its joints, armour hulls, tonnage and strength.
    name*:string
    bones*:Skeleton
    hulls*:array[Limb,Hull]
    share*:array[Limb,float32] ## Kilograms of the total.
    mass*,height*:float32
    ankleTorque*:float32  ## Nm per foot. Zero retains the generic muscle limit.
    strength*:float32  ## 1 is a fit human at this size. Machines are 1.5 to 3.
    wears*:Table[string,Limb] ## Which body carries each dressed piece, by piece id.
  Motion* = proc(t:float32):Carry {.closure.}
  Dresser* = proc(a:var Sculpture,c:Carry) {.closure.}
  RagdollTake* = ref object
    plan*:FightPlan
    take:FightTake
    index:Table[string,int]
    homes:seq[tuple[pose,inverse:Pose]]

func shiftTo(p:Vec3):Pose=moveBy(p[0],p[1],p[2])
func turnOnly(p:Pose):Pose=shiftTo(-p.translationPart)*p
func basis(u,n:Vec3):Pose =
  ## Rotation whose X is u and whose Y is n made square to it.
  let x=unit(u)
  let y=unit(n-x*dot(n,x))
  let z=cross(x,y)
  fromColumns[Local,Local]([x[0],x[1],x[2],0'f32],[y[0],y[1],y[2],0'f32],[z[0],z[1],z[2],0'f32],[0'f32,0,0,1])
func turned(axis:Vec3,a:float32):Pose=quatToAffine[Local,Local](quatFromAxisAngle(unit(axis),a.float64).value)
func placement(centre:Vec3,turn:Pose):Placement =
  let q=matrixToQuat(turn)
  template raw(x:untyped):untyped=(when compiles(x.value):x.value else:x)
  Placement(p:centre,q:[raw(q).x.float32,raw(q).y.float32,raw(q).z.float32,raw(q).w.float32])
func pose(p:Placement):Pose =
  let (x,y,z,w)=(p.q[0],p.q[1],p.q[2],p.q[3])
  fromColumns[Local,Local]([1-2*(y*y+z*z),2*(x*y+w*z),2*(x*z-w*y),0'f32],[2*(x*y-w*z),1-2*(x*x+z*z),2*(y*z+w*x),0'f32],
    [2*(x*z+w*y),2*(y*z-w*x),1-2*(x*x+y*y),0'f32],[p.p[0],p.p[1],p.p[2],1'f32])

func side(l:Limb):RigSide=(if ord(l) mod 2==ord(thighL) mod 2:port else:starboard)
func parent*(l:Limb):Limb =
  case l
  of pelvisBody:pelvisBody
  of chestBody,thighL,thighR:pelvisBody
  of headBody,armL,armR:chestBody
  else:Limb(ord(l)-2)
func pivot*(b:Skeleton,l:Limb):Vec3 =
  ## Where a body hangs from its parent, standing.
  case l
  of pelvisBody,chestBody:b.waist
  of headBody:b.neck
  of thighL,thighR:b.hip[l.side]
  of shinL,shinR:b.knee[l.side]
  of footL,footR:b.ankle[l.side]
  of armL,armR:b.shoulder[l.side]
  of foreL,foreR:b.elbow[l.side]
func tip(b:Skeleton,l:Limb):Vec3 =
  case l
  of thighL,thighR:b.knee[l.side]
  of shinL,shinR:b.ankle[l.side]
  of armL,armR:b.elbow[l.side]
  of foreL,foreR:b.wrist[l.side]
  else:b.pivot(l)
proc put(c:var Carry,l:Limb,p:Pose) =
  case l
  of pelvisBody:c.pelvis=p
  of chestBody:c.chest=p
  of headBody:c.head=p
  of thighL,thighR:c.thigh[l.side]=p
  of shinL,shinR:c.shin[l.side]=p
  of footL,footR:c.foot[l.side]=p
  of armL,armR:c.arm[l.side]=p
  of foreL,foreR:
    c.fore[l.side]=p
    c.hand[l.side]=p
func carryOf*(c:Carry,l:Limb):Pose =
  ## The rigid move of one body from standing.
  case l
  of pelvisBody:c.pelvis
  of chestBody:c.chest
  of headBody:c.head
  of thighL,thighR:c.thigh[l.side]
  of shinL,shinR:c.shin[l.side]
  of footL,footR:c.foot[l.side]
  of armL,armR:c.arm[l.side]
  of foreL,foreR:c.fore[l.side]

func standing*():Carry =
  ## The untouched standing machine.
  let e=moveBy(0,0,0)
  result=Carry(pelvis:e,chest:e,head:e)
  for s in RigSide:
    result.thigh[s]=e
    result.shin[s]=e
    result.foot[s]=e
    result.arm[s]=e
    result.fore[s]=e
    result.hand[s]=e

proc buildFighter*(name:string,bones:Skeleton,dress:Dresser,mass,height:float32,strength=2'f32,
                   snug=0.9'f32,ankleTorque=0'f32):Build =
  ## Measure the dressed machine. Each bone is nudged alone to learn which plates it
  ## carries, then those plates become its solid hull and its share of the tonnage.
  if not (ankleTorque>=0 and ankleTorque<Inf):raise newException(ValueError,"Invalid ankle torque")
  result=Build(name:name,bones:bones,mass:mass,height:height,strength:strength,ankleTorque:ankleTorque)
  result.bones.legGive=0
  result.bones.armGive=0
  var rest:Sculpture
  rest.dress(standing())
  var volume=0'f32
  type Worn=tuple[ids:seq[string],lo,hi:Vec3,bare:bool]
  proc turnOf(l:Limb):Pose =
    let long=bones.tip(l)-bones.pivot(l)
    if length(long)<1e-3:moveBy(0,0,0) else:basis(long,vec3(0,0,1))
  # Every limb is measured by itself, so they are measured side by side.
  let measured=spread(Limb.high.ord+1,proc(at:int):Worn =
    let l=Limb(at)
    var c=standing()
    c.put(l,moveBy(0,64,0))
    var moved:Sculpture
    moved.dress(c)
    if moved.pieces.len!=rest.pieces.len:raise newException(ValueError,"Dressing must not depend on the pose")
    let into=l.turnOf.invert
    var axes:array[3,seq[float32]]
    for i,p in moved.pieces:
      let shift=p.toWorld.translationPart-rest.pieces[i].toWorld.translationPart
      if shift[1]<60:continue
      result.ids.add rest.pieces[i].id.string
      # Weigh by area, so a wheel's fine mesh does not outvote a slab.
      for tri in rest.pieces[i].mesh.triangles:
        var q:array[3,Vec3]
        for k in 0..2:q[k]=rest.pieces[i].toWorld.apply(rest.pieces[i].mesh.vertices[tri[k]]).rawVec3
        let area=length(cross(q[1]-q[0],q[2]-q[0]))
        let mid=into.aim((q[0]+q[1]+q[2])*(1/3))
        for n in 0..<clamp(int(area*60),1,24):
          for k in 0..2:axes[k].add mid[k]
    result.bare=axes[0].len<8
    if not result.bare:
      for k in 0..2:
        axes[k].sort
        result.lo[k]=axes[k][int(axes[k].high.float32*0.06)]
        result.hi[k]=axes[k][int(axes[k].high.float32*0.94)])
  for l in Limb:
    let long=bones.tip(l)-bones.pivot(l)
    let turn=l.turnOf
    let into=turn.invert
    var (lo,hi)=(measured[l.ord].lo,measured[l.ord].hi)
    for id in measured[l.ord].ids:result.wears[id]=l
    if measured[l.ord].bare:
      # A bare strut. Give it a bar along the bone.
      if length(long)<1e-3:raise newException(ValueError,name & " wears nothing on its " & $l)
      let r=length(long)*0.16'f32
      let a=into.aim(bones.pivot(l))
      lo=a-vec3(0,r,r)
      hi=a+vec3(length(long),r,r)
    var h=Hull(turn:turn)
    for k in 0..2:h.size[k]=max(0.12'f32,(hi[k]-lo[k])*snug)
    if l in {footL,footR}: # Soles must stand where the sculpted ones do.
      h.size[1]=hi[1]-lo[1]
      lo[1]=0
      hi[1]=max(hi[1],0.2)
      h.size[1]=hi[1]
    h.centre=turn.aim((lo+hi)*0.5)
    result.hulls[l]=h
    result.share[l]=h.size[0]*h.size[1]*h.size[2]
    volume+=result.share[l]
  for l in Limb:
    # Light toys on heavy arms make joints soft. Keep every body a fair share.
    result.share[l]=max(result.share[l]/volume,0.022)
  # Armour volume alone says a coachbuilt back outweighs everything. Lean on anatomy.
  const anatomy:array[Limb,float32]=[0.17'f32,0.28,0.04,0.085,0.085,0.055,0.055,0.03,0.03,0.045,0.045,0.04,0.04]
  for l in Limb:result.share[l]=0.25'f32*result.share[l]+0.75'f32*anatomy[l]
  let total=sum(result.share)
  for l in Limb:result.share[l]*=mass/total

func jointed*(b:Build,c:Carry):array[Limb,Pose] =
  ## A posed carry rebuilt on real pins: knees and elbows bend about one axis and
  ## every bone starts exactly at its parent's end.
  let k=b.bones
  result[pelvisBody]=c.pelvis
  for l in Limb:
    if l==pelvisBody:continue
    let up=result[l.parent]
    let at=up.point(k.pivot(l))
    var r=c.carryOf(l).turnOnly
    if l in {thighL,thighR,armL,armR}:
      let leg=l in {thighL,thighR}
      let lower=Limb(ord(l)+2)
      let u0=k.tip(l)-k.pivot(l)
      let v0=k.tip(lower)-k.pivot(lower)
      let pin=vec3((if leg:1'f32 else: -1'f32),0,0)
      let u=r.aim(u0)
      let v=c.carryOf(lower).aim(v0)
      # A straight limb has no plane of its own. Take the parent's.
      let plane=cross(unit(u),unit(v))
      let n=plane+r.aim(pin)*(0.12'f32*exp(-dot(plane,plane)*40)+0.002'f32)
      r=basis(u,n)*basis(u0,pin).invert
    elif l in {shinL,shinR,foreL,foreR}:
      let upper=l.parent
      let pin=vec3((if l in {shinL,shinR}:1'f32 else: -1'f32),0,0)
      let u0=k.tip(upper)-k.pivot(upper)
      let axis=unit(pin-unit(u0)*dot(pin,unit(u0)))
      let v0=k.tip(l)-k.pivot(l)
      let v=up.turnOnly.invert.aim(r.aim(v0))
      let flat0=v0-axis*dot(v0,axis)
      let flat=v-axis*dot(v,axis)
      r=up.turnOnly*turned(axis,arctan2(dot(cross(flat0,flat),axis),dot(flat0,flat)))
    result[l]=shiftTo(at)*r*shiftTo(-k.pivot(l))

func asSolved*(b:Build,c:Carry):Carry =
  ## An authored pose as the solver will take it up: joints closed, limbs their real
  ## length. Show authored motion through this and the handover has no seam.
  let q=b.jointed(c)
  for l in Limb:result.put(l,q[l])

proc bodyAt*(r:RagdollTake,name:string,t:float32):Pose
func seconds*(r:RagdollTake):float32=r.plan.seconds

func ragdollPlan*(seconds:float32,hz=960,rows=120,friction=0.75'f32):FightPlan =
  ## One take. Time zero is the start of the take.
  FightPlan(hz:hz,every:hz div rows,seconds:seconds,friction:friction)

func id*(b:Build,l:Limb):string=b.name & "." & $l

proc pin(b:Skeleton,l:Limb):Vec3 =
  let u=unit(b.tip(l.parent)-b.pivot(l.parent))
  let p=vec3((if l in {shinL,shinR}:1'f32 else: -1'f32),0,0)
  unit(p-u*dot(p,u))

proc enlist*(p:var FightPlan,b:Build,wants:Motion,tones:openArray[Tone],hz=60,
             drift=vec3(0,0,0),grip=1.15'f32,armour=0.27'f32,reflex=Reflexes(slack:0.13,floor:0.12,recover:0.55),
             after:RagdollTake=nil,since=0'f32) =
  ## Add a machine. `wants` is the authored pose it strives for. It starts in the
  ## first pose at that pose's own speed plus `drift`. Tension 0 is a wreck, 1 is
  ## flat out. Stance is how much planted feet may steer the body to its mark.
  ## Grip is for the soles. Armour slides like steel, about 0.45 against asphalt.
  ## Give an earlier take as `after` to carry on from its exact state at time `since`.
  let first=b.jointed(wants(0))
  let next=b.jointed(wants(1/240))
  let machine=b.mass*gravity*b.height*b.strength
  let slow=sqrt(1.75'f32/b.height) # Big limbs swing slowly.
  for l in Limb:
    let h=b.hulls[l]
    let at=first[l].point(h.centre)
    let turn=next[l].turnOnly*first[l].turnOnly.invert
    let q=placement(vec3(0,0,0),turn).q
    let flip=if q[3]<0: -1'f32 else:1'f32
    p.masses.add Mass(name:b.id(l),actor:b.name,shape:block3,home:placement(h.centre,h.turn),
      at:placement(at,first[l].turnOnly*h.turn),size:h.size,mass:b.share[l],
      friction:(if l in {footL,footR}:grip else:armour),
      velocity:(next[l].point(h.centre)-at)*240'f32+drift,
      spin:vec3(q[0],q[1],q[2])*(480*flip))
    if after!=nil:
      const h=1'f32/120
      let (p0,p1)=(after.bodyAt(b.id(l),since-h),after.bodyAt(b.id(l),since))
      let q=placement(vec3(0,0,0),p1.turnOnly*p0.turnOnly.invert).q
      let flip=if q[3]<0: -1'f32 else:1'f32
      p.masses[^1].at=placement(p1.translationPart,p1.turnOnly)
      p.masses[^1].velocity=(p1.translationPart-p0.translationPart)*(1/h)+drift
      p.masses[^1].spin=vec3(q[0],q[1],q[2])*(2*flip/h)
    if l==pelvisBody:continue
    var j=Link(support:b.id(l.parent),load:b.id(l),point:b.bones.pivot(l),kind:socket)
    let along=b.bones.tip(l)-b.bones.pivot(l)
    j.axis=if length(along)<1e-3:vec3(0,1,0) else:unit(along)
    template stop(s,t,strong,quick:float32) =
      j.swing=s
      j.twist=t
      j.torque=strong*machine
      j.speed=quick*slow
    case l
    of chestBody:stop(62,52,0.21,420)
    of headBody:stop(48,62,0.035,520)
    of thighL,thighR:stop(118,55,0.20,720)
    of armL,armR:stop(156,110,0.085,1150)
    of footL,footR:
      stop(48,30,0.12,600)
      if b.ankleTorque>0:j.torque=min(j.torque,b.ankleTorque)
    else:
      j.kind=hinge
      j.axis=b.bones.pin(l)
      j.lower= -4
      j.upper=if l in {shinL,shinR}:138 else:142
      j.torque=machine*(if l in {shinL,shinR}:0.18 else:0.06)
      j.speed=slow*(if l in {shinL,shinR}:900 else:1300)
    j.rate=22*slow
    p.links.add j
  var a=Actor(name:b.name,root:b.id(pelvisBody),reflex:reflex,tones: @tones,feet: @[b.id(footL),b.id(footR)])
  for l in Limb:a.bodies.add b.id(l)
  for i in 0..int(p.seconds*hz.float32)+1:
    let t=i.float32/hz.float32
    let now=b.jointed(wants(t))
    var k=Aim(t:t)
    for l in Limb:k.pose.add placement(now[l].point(b.hulls[l].centre),now[l].turnOnly*b.hulls[l].turn)
    a.aims.add k
  p.actors.add a

proc prop*(p:var FightPlan,name:string,centre,size:Vec3,mass=0'f32,yaw=0'f32,friction=0.6'f32,
           velocity=vec3(0,0,0)) =
  ## A block in the way. Zero mass never moves.
  let at=placement(centre,spin(0,yaw,0))
  p.masses.add Mass(name:name,shape:block3,home:at,at:at,size:size,mass:mass,friction:friction,velocity:velocity)

proc resume*(p:var FightPlan,name:string,after:RagdollTake,since=1e9'f32) =
  ## Leave a prop where an earlier take ended, at rest, or as it moved at `since`.
  let t=min(since,after.seconds)
  let q=after.bodyAt(name,t)
  let i=p.massIndex(name)
  p.masses[i].at=placement(q.translationPart,q.turnOnly)
  if since<1e8:p.masses[i].velocity=(q.translationPart-after.bodyAt(name,t-1'f32/120).translationPart)*120

proc bolted*(p:var FightPlan,name,to:string,centre,size:Vec3,mass,hold:float32) =
  ## A plate in the standing machine's space that shears off past `hold` newtons.
  let host=p.masses[p.massIndex(to)]
  let go=host.at.pose*host.home.pose.invert
  let at=go.point(centre)
  p.masses.add Mass(name:name,actor:host.actor,shape:block3,home:placement(centre,moveBy(0,0,0)),
    at:placement(at,go.turnOnly),size:size,mass:mass,friction:0.5,
    velocity:Vec3(host.velocity)+cross(Vec3(host.spin),at-Vec3(host.at.p)),spin:host.spin)
  p.links.add Link(kind:bolt,support:to,load:name,point:centre,axis:vec3(0,1,0),hold:hold)

proc frail*(p:var FightPlan,b:Build,limb:Limb,hold:float32) =
  ## Let a joint tear. Past `hold` newtons the limb comes off with everything below
  ## it, goes its own way, and stops holding its owner up. Weigh it against what the
  ## joint carries anyway: a running machine loads a knee with several times its weight.
  let i=p.massIndex(b.id(limb))
  for l in p.links.mitems:
    if l.kind!=bolt and l.load==p.masses[i].name:
      l.hold=hold
      return
  raise newException(ValueError,"Nothing holds " & b.id(limb))

func palm*(b:Build,side:RigSide):Vec3 =
  ## Striking face, or the middle of a closed hand, standing.
  let w=b.bones.wrist[side]
  w+unit(w-b.bones.elbow[side])*b.bones.knuckle

proc punch*(p:var FightPlan,b:Build,side:RigSide,start,stop:float32,target:string,spot:Vec3,
            speed:float32,force=0'f32) =
  ## Drive a fist at a point on another body (its standing space), or at a world
  ## point when target is empty. Force defaults to what the arm can carry.
  let l=if side==port:foreL else:foreR
  p.reaches.add ragdoll_protocol.Reach(hand:b.id(l),brace:b.id(chestBody),target:target,palm:b.palm(side),spot:spot,
    start:start,stop:stop,speed:speed,force:(if force>0:force else:b.mass*gravity*0.5*b.strength))

proc grab*(p:var FightPlan,b:Build,side:RigSide,start,release:float32,target:string,spot:Vec3,
           within=0.9'f32,speed=11'f32,hold=0'f32) =
  ## Reach until the palm is close, then hold on until release or until the load
  ## tears it open.
  let l=if side==port:foreL else:foreR
  p.reaches.add ragdoll_protocol.Reach(hand:b.id(l),brace:b.id(chestBody),target:target,palm:b.palm(side),spot:spot,
    start:start,stop:release,speed:speed,force:b.mass*gravity*0.5*b.strength,grip:within,
    hold:(if hold>0:hold else:b.mass*gravity*4*b.strength),release:release)

proc cling*(p:var FightPlan,b:Build,side:RigSide,start,release:float32,target:string,spot:Vec3,
            within=0.9'f32,speed=9'f32,hold=0'f32) =
  ## A boot that clamps on like a hand, driven by the leg. For riding on a bigger
  ## machine's back with a fist free, or bracing a climb.
  let l=if side==port:footL else:footR
  let sole=vec3(b.bones.ankle[side][0],0.05,b.bones.ankle[side][2])
  p.reaches.add ragdoll_protocol.Reach(hand:b.id(l),brace:b.id(pelvisBody),target:target,palm:sole,spot:spot,
    start:start,stop:release,speed:speed,force:b.mass*gravity*0.5*b.strength,grip:within,
    hold:(if hold>0:hold else:b.mass*gravity*4*b.strength),release:release)

proc thrust*(p:var FightPlan,b:Build,start,stop:float32,dv:Vec3,feet=false) =
  ## Engines, wheels or a leap: speed gained by the whole machine over a window.
  p.thrusts.add Thrust(actor:b.name,start:start,stop:stop,dv:dv,feet:feet)

proc street*(p:var FightPlan,lo,hi:array[2,float32],yields=0.035'f32,deepest=0.5'f32,cell=0.45'f32) =
  ## Pavement that gives way. Yields is how many metres a sole sinks under 200 kN.
  ## Bodies dig themselves in, plough trenches and lose their energy to the road.
  p.ground=Terrain(x:lo[0],z:lo[1],cell:cell,nx:int((hi[0]-lo[0])/cell)+1,nz:int((hi[1]-lo[1])/cell)+1,
    yields:yields,deepest:deepest)
  p.ground.heights=newSeq[float32](p.ground.nx*p.ground.nz)

proc save*(p:FightPlan,path:string) =
  p.check
  writeFile(path,$toJson(p))

proc readTake(p:FightPlan,text,plan,take:string):RagdollTake =
  result=RagdollTake(plan:p,take:take.quickRead(FightTake))
  if result.take.version!=ragdollVersion or result.take.revision!=revision or
      result.take.plan!=fingerprint(text) or result.take.rows.len!=p.rowsOf*p.masses.len*7:
    raise newException(ValueError,take & " was not baked from " & plan)
  for i,m in p.masses:
    result.index[m.name]=i
    let h=m.home.pose
    result.homes.add (h,h.invert)

proc readTake*(plan,take:string):RagdollTake =
  ## Refuses a take that was not baked from this exact plan.
  readTake(plan.quickRead(FightPlan),readFile(plan),plan,take)

proc bake*(p:FightPlan,path:string,baker="build/rigid/ragdoll",keep=false):RagdollTake =
  ## Simulate a plan beside `path` and read it back. An unchanged plan is not run again.
  ## A fight is chaotic: armour half a millimetre thicker lands different blows. With
  ## `keep`, read the take that is there even if the plan has moved on, so sound and
  ## late passes match pictures already rendered from it.
  p.check
  let (plan,take)=(path & ".plan.json",path & ".take.json")
  if keep:
    if not (fileExists(plan) and fileExists(take)):raise newException(IOError,"No take to keep at " & path)
    return readTake(plan,take)
  let text = $toJson(p)
  if not (fileExists(plan) and fileExists(take) and readFile(plan)==text):
    writeFile(plan,text)
    let (said,code)=execCmdEx(quoteShellCommand([baker,plan,take]))
    if code!=0:raise newException(IOError,"The simulation failed. " & said & "\nBuild it with physics/build.sh")
  readTake(p,text,plan,take)

func touches*(r:RagdollTake):lent seq[Touch]=r.take.touches
func gouges*(r:RagdollTake):lent seq[Gouge]=r.take.gouges
func snaps*(r:RagdollTake):lent seq[Snap]=r.take.snaps
func nameOf*(r:RagdollTake,i:int):string=(if i<0:"ground" else:r.plan.masses[i].name)
func massOf*(p:FightPlan,name:string):int=p.massIndex(name)
func weightOf*(r:RagdollTake,i:int):float32=(if i<0:0'f32 else:r.plan.masses[i].mass) ## Kilograms. 0 is fixed.
func timeOf*(r:RagdollTake,t:Touch):float32=(t.row.float32+0.5)*r.plan.every.float32/r.plan.hz.float32

proc bodyAt*(r:RagdollTake,name:string,t:float32):Pose =
  ## World pose of a body's centre.
  let i=r.index[name]
  let last=r.plan.rowsOf-1
  let s=clamp(t*r.plan.hz.float32/r.plan.every.float32,0'f32,last.float32)
  let k=min(int(s),last-1)
  let u=s-k.float32
  template row(n:int):Placement =
    let o=(n*r.plan.masses.len+i)*7
    Placement(p:[r.take.rows[o],r.take.rows[o+1],r.take.rows[o+2]],
      q:[r.take.rows[o+3],r.take.rows[o+4],r.take.rows[o+5],r.take.rows[o+6]])
  let a=row(k)
  var b=row(k+1)
  var d=0'f32
  for n in 0..3:d+=a.q[n]*b.q[n]
  if d<0:
    for x in b.q.mitems:x= -x
  # Rows are 120 a second, so a normalised blend is an arc.
  var m=Placement(p:Vec3(a.p)+(Vec3(b.p)-Vec3(a.p))*u)
  var size=0'f32
  for n in 0..3:
    m.q[n]=a.q[n]+(b.q[n]-a.q[n])*u
    size+=m.q[n]*m.q[n]
  for x in m.q.mitems:x/=sqrt(size)
  m.pose

proc rideAt*(r:RagdollTake,name:string,t:float32):Pose =
  ## The move from standing. Multiply any part that belongs to this body.
  r.bodyAt(name,t)*r.homes[r.index[name]].inverse

proc carryAt*(r:RagdollTake,b:Build,t:float32):Carry =
  for l in Limb:
    result.put(l,r.rideAt(b.id(l),t))

proc centreAt*(r:RagdollTake,b:Build,t:float32):Vec3 =
  ## Centre of mass.
  for l in Limb:result=result+r.bodyAt(b.id(l),t).translationPart*(b.share[l]/b.mass)

proc speedAt*(r:RagdollTake,b:Build,t:float32):Vec3 =
  let h=1'f32/60
  (r.centreAt(b,t+h)-r.centreAt(b,t-h))*(0.5/h)

func tornAt*(r:RagdollTake,b:Build,limb:Limb):float32 =
  ## When a frail joint gave way. Never is 1e9.
  result=1e9
  for s in r.take.snaps:
    if s.what=="shear " & b.id(limb):return s.t

proc later*(r:RagdollTake,start:float32):RagdollTake =
  ## The same take from `start` on, rounded to a saved row. Splices two takes at a cut:
  ## re-simulate only the opening, and everything after it stays as it was.
  let n=r.plan.masses.len*7
  let first=int(start*r.plan.hz.float32/r.plan.every.float32+0.5)
  if first<0 or first>=r.plan.rowsOf-1:raise newException(ValueError,"A take cannot start outside itself")
  let gone=first.float32*r.plan.every.float32/r.plan.hz.float32
  result=RagdollTake(plan:r.plan,take:r.take,index:r.index,homes:r.homes)
  result.plan.seconds=r.plan.seconds-gone
  result.take.rows=r.take.rows[first*n..^1]
  template since(kept,all:untyped) =
    kept.setLen 0
    for c in all:
      if c.row>=first:
        kept.add c
        kept[^1].row-=first
  since(result.take.touches,r.take.touches)
  since(result.take.gouges,r.take.gouges)
  result.take.snaps.setLen 0
  for s in r.take.snaps:
    if s.t>=gone:result.take.snaps.add Snap(t:s.t-gone,what:s.what)
  result.plan.reaches.setLen 0
  for q in r.plan.reaches:
    if q.stop>gone:
      result.plan.reaches.add q
      result.plan.reaches[^1].start=max(0'f32,q.start-gone)
      result.plan.reaches[^1].stop-=gone

proc nearest*(r:RagdollTake):seq[tuple[hand,target:string,start,at,gap:float32]] =
  ## How close every punch and grab came, and when. A fist that never lands or a
  ## hand that never closes shows here as a wide gap, before anyone looks at a picture.
  for q in r.plan.reaches:
    var best=(hand:q.hand,target:q.target,start:q.start,at:q.start,gap:1e9'f32)
    var t=q.start
    while t<=min(q.stop,r.seconds):
      let palm=r.rideAt(q.hand,t).point(Vec3(q.palm))
      let spot=if q.target=="":Vec3(q.spot) else:r.rideAt(q.target,t).point(Vec3(q.spot))
      let d=length(palm-spot)
      if d<best.gap:(best.at,best.gap)=(t,d)
      t+=1'f32/60
    result.add best
