## Fit Breakwater and the GT to one fight skeleton each. The standing machines
## are measured once. After that every plate rides the carry of its own bone.
import std/[math,strutils]
from ../transformers/cast_strength import Machine, physicalModel
import sculpt/[compose,brawl,auto_body]
from sculpt/roadwreck import Bearer
import ../ford_gt/race_gt
from ../ford_gt/circuit import rigTime
from ../ford_gt/coachwork import lacquer
from ../ford_gt/forge import scaleMail
import ../breakwater/[blocking,armor,powerclock]
export brawl

const
  fighterStrength* = [physicalModel(Machine.heavyFighter),physicalModel(Machine.quickFighter)]
  fighterMass* = [fighterStrength[0].kg.float32,fighterStrength[1].kg.float32]
  gtScale* = 1.55'f32   ## Fighting size. The car grows from 1.19 while it unfolds.
  roadScale* = 1.19'f32
  gtStand = 9.6'f32     ## The GT's settled portrait at the end of Corner Exit.
  heavyFrame = 250'f32

type
  Heavy* = object
    rest:Deployment
    bones*:Skeleton
    severed*:set[RigSide] ## Legs that have come off at the knee.
    origin:Vec3
  Quick* = object
    take:RigidTake
    ground:GroundedRigPlan
    soled:GroundedRigPlan ## The same, but its soles carry it whenever they are lowest.
    rest:seq[Pose]
    trays:array[2,Pose]
    bones*:Skeleton
    origin:Vec3
  Drive* = object
    ## The GT before and during its unfolding: beat drives the baked rig.
    beat*,travel*,scale*,live*:float32
    steer*:float32 ## Front wheels, degrees, left positive.
    car*:Pose
    soles*:bool ## Goes from its tyres to its soles by whichever is lower. The study's own
                ## handover is by the clock, and drops the body 0.4 m when run backwards.

func shift(v:Vec3):Pose=moveBy(v[0],v[1],v[2])

proc heavy*(take:RigidTake):Heavy =
  let t=Tick(int64(heavyFrame*2000))
  result.rest=take.deploy(t)
  for side in RigSide:result.rest.sides[side].contactKit=true
  let p=result.rest
  template at(q:Pose,x,y,z:float32):Vec3=(p.body*q).point(vec3(x,y,z))
  let feet=(at(p.sides[port].foot,0,0,0)+at(p.sides[starboard].foot,0,0,0))*0.5
  result.origin=vec3(feet[0],0,feet[2])
  let o=result.origin
  var b=Skeleton(waist:p.body.point(vec3(0,0.1,0))-o,neck:at(p.helmet,0,-0.55,-0.05)-o,
    toe:1.1,knuckle:0.52,armGive:0.10)
  for side in RigSide:
    let l=p.sides[side]
    b.hip[side]=at(l.thigh,0,0,0.81)-o
    b.knee[side]=at(l.thigh,0,0,-0.81)-o
    b.ankle[side]=at(l.shin,0,0,-0.77)-o
    b.shoulder[side]=at(l.arm,0,0,0.65)-o
    b.elbow[side]=at(l.fore,0,0,0.58)-o
    b.wrist[side]=at(l.fist,0,0,0)-o
  result.bones=b

proc emit*(a:var Sculpture,h:Heavy,c:Carry,rattle=0'f32,palm=0'f32) =
  ## Rattle kicks the vents and shutters back a few frames after a blow.
  ## Palm opens the starboard hand.
  var p=h.rest
  let home=shift(vec3(0,0,0)-h.origin)*h.rest.body
  p.body=c.pelvis*home
  let into=p.body.invert
  template ride(bone,part:Pose):Pose=into*bone*home*part
  p.cab=ride(c.chest,h.rest.cab)
  p.helmet=ride(c.head,h.rest.helmet)
  for side in RigSide:
    let l=h.rest.sides[side]
    var m=l
    m.arm=ride(c.arm[side],l.arm)
    m.fore=ride(c.fore[side],l.fore)
    m.fist=ride(c.hand[side],l.fist)
    m.thigh=ride(c.thigh[side],l.thigh)
    m.shin=ride(c.shin[side],l.shin)
    m.foot=ride(c.foot[side],l.foot)
    m.wheels[0]=ride(c.chest,l.wheels[0])
    m.wheels[1]=ride(c.thigh[side],l.wheels[1])
    m.wheels[2]=ride(c.shin[side],l.wheels[2])
    m.severed=side in h.severed
    p.sides[side]=m
  let f=heavyFrame-clamp(rattle,0'f32,1'f32)*9
  a.dress(p,f,rigFrame(Tick(int64(heavyFrame*2000))),216-33*palm)

proc carries(c:Carry,name:string):Pose =
  let side=if name[^1]=='R':starboard else:port
  case name
  of "chassis":c.pelvis
  of "torso","chest","wing.L","wing.R":c.chest
  of "leg.L","leg.R":c.shin[side]
  of "boot.L","boot.R":c.foot[side]
  of "arm.L","arm.R":c.arm[side]
  else:c.fore[side]

proc quick*(take:RigidTake):Quick =
  result.take=take
  result.ground=apexGrounding()
  result.ground.setApproach(proc(t:Tick):Vec3=vec3(0,0,0))
  result.ground.weightEvents.setLen(0)
  result.soled=result.ground
  for s in result.soled.supports.mitems:s.activeFrom=Tick(0)
  var rest:seq[Pose]
  var trays:array[2,Pose]
  var scrap:Sculpture
  scrap.emitRunner(root(),take,result.ground,rigTime(gtStand),autoGlassFinish(),gtStand,true,
    launchRig=false,direct=proc(poses:var seq[Pose],t:var array[2,Pose],crown:var Pose)=
      rest=poses
      trays=t)
  result.rest=rest
  result.trays=trays
  template part(name:string,x,y,z:float32):Vec3=rest[apexRig.partIndex(name)].point(vec3(x,y,z))
  let feet=(part("boot.L",0,0,0)+part("boot.R",0,0,0))*0.5
  let o=vec3(feet[0],0,feet[2])
  result.origin=o
  template scaled(v:Vec3):Vec3=(v-o)*gtScale
  var b=Skeleton(waist:scaled(part("chassis",0,0,0)),neck:scaled(part("torso",0,-0.1,0.44)),
    toe:0.62,knuckle:0.24*gtScale,legGive:0.55,armGive:0.42)
  for side in RigSide:
    let s=side.outward
    let tag=if side==port:".L" else:".R"
    b.hip[side]=scaled(part("chassis",0.24*s,0,0.03))
    b.knee[side]=scaled(part("leg" & tag,0,-0.12,0.29))
    b.ankle[side]=scaled(part("boot" & tag,0,0,0))
    b.shoulder[side]=scaled(part("torso",0.43*s,-0.11,0.33))
    b.elbow[side]=scaled((part("arm" & tag,0,0,-0.36)+part("forearm" & tag,0,0,0.28))*0.5)
    b.wrist[side]=scaled(part("forearm" & tag,0,0,-0.31))
  result.bones=b

# The GT's red kit becomes pearl blue so the two machines read apart.
let
  oldLacquer=lacquer.base
  oldScale=scaleMail.base
const
  blueCoat* = "#1D5C9E"

proc repaint(a:var Sculpture,first:int) =
  for i in first..<a.pieces.len:
    let c=a.pieces[i].finish.base
    if length(c-oldLacquer)<1e-4 or length(c-oldScale)<1e-4:
      a.pieces[i].finish.base=hexColor("#174B86")

proc emit*(a:var Sculpture,q:Quick,c:Carry,d:Drive) =
  let first=a.pieces.len
  let k=d.scale
  func small(p:Pose):Pose =
    # Express a world carry inside the scaled site.
    shift(p.translationPart*(1/k))*shift(vec3(0,0,0)-p.translationPart)*p
  let home=shift(vec3(0,0,0)-q.origin)
  let car=small(d.car)
  let live=clamp(d.live,0'f32,1'f32)
  proc direct(poses:var seq[Pose],trays:var array[2,Pose],crown:var Pose) =
    for i,part in apexRig.parts:
      let baked=car*poses[i]
      poses[i]=if live<=0:baked
               else:baked.settle(small(c.carries(part.name))*home*q.rest[i],live)
    for i,side in [port,starboard]:
      trays[i]=(car*trays[i]).settle(small(c.foot[side])*home*q.trays[i],live)
    let torso=apexRig.partIndex("torso")
    let seat=small(c.chest)*home*q.rest[torso]
    let nod=seat.invert*small(c.head)*home*q.rest[torso]
    crown=moveBy(0,0,0).settle(nod,live)
  let site=root().child("apex",stretch(k,k,k))
  a.emitRunner(site,q.take,(if d.soles:q.soled else:q.ground),rigTime(d.beat),autoGlassFinish(),d.beat,true,
    d.travel/k,d.steer*Turn/360,launchRig=d.live<=0,direct=direct,coat=blueCoat)
  a.repaint(first)

proc still(b:Skeleton):Carry =
  ## The standing machine, untouched.
  let e=moveBy(0,0,0)
  result.pelvis=e
  result.chest=e
  result.head=e
  for side in RigSide:
    result.thigh[side]=e
    result.shin[side]=e
    result.foot[side]=e
    result.arm[side]=e
    result.fore[side]=e
    result.hand[side]=e

proc shell(a:Sculpture,tags:varargs[string]):seq[Vec3] =
  var cloud:seq[Vec3]
  for tag in tags:
    let had=cloud.len
    for p in a.pieces:
      if string(p.id).contains(tag):
        for v in p.mesh.vertices:cloud.add p.toWorld.apply(v).rawVec3
    if cloud.len==had:raise newException(ValueError,"No armour named " & tag)
  cloud.outerPoints

proc fitShells*(h:var Heavy,q:var Quick) =
  ## Measure what hangs on each shin so a kneel rests on it.
  var a,b:Sculpture
  a.emit(h,h.bones.still)
  b.emit(q,q.bones.still,Drive(beat:gtStand,scale:gtScale,live:1,car:moveBy(0,0,0)))
  for side in RigSide:
    h.bones.shell[side]=a.shell("/rescue/" & $side & "/wheel2/","/rescue/" & $side & "/shin/","/rescue/" & $side & "/locker2/")
    q.bones.shell[side]=b.shell(if side==port:"/leg.L_body/" else:"/leg.R_body/")

proc bears*(id:string):Bearer =
  ## What each piece of either machine moves with when it meets the road, and how deep a hole
  ## it may press. His legs and hands give before his body does. The small one is light, and
  ## its panels are only passing: they ride over.
  let p=id.split('/')
  if p.len<4:return
  if p[1]=="rescue":
    # He goes down on the front of his cab.
    result=Bearer(part:"bw",pit:(if p[2]=="cab":"cab" else:p[2] & "/" & p[3]),dig:(if p[2]=="cab":0.55 else:0.30))
    if p[2] in ["port","starboard"]:
      # The bare numbers are the plates round his knee. They go with the shin.
      if p[3] in ["shin","boot","wheel2","locker2"] or p[3].startsWith("p"):
        result=Bearer(part:"bw.shin." & p[2],on:"bw",pit:"bw.shin." & p[2],dig:0.22)
      elif p[3] in ["claw","grip"]:
        result=Bearer(part:"bw.hand." & p[2],on:"bw",pit:"bw.hand." & p[2],dig:0.30)
    elif p[2]=="pilot":result=Bearer(part:"bw.head",on:"bw",pit:"bw.head",dig:0.25)
    elif p[2].startsWith("deck"):result=Bearer(part:"bw." & p[2],on:"bw",pit:"",dig:0)
  elif p[1]=="apex":
    result=Bearer(part:"gt",on:"")
    let side=if ".L" in p[3]:".L" else:".R"
    if p[3].startsWith("leg.") or p[3].startsWith("boot.") or p[3].startsWith("ankle_"):
      result=Bearer(part:"gt.leg" & side,on:"gt")
    elif p[3].startsWith("arm.") or p[3].startsWith("forearm."):result=Bearer(part:"gt.arm" & side,on:"gt")
    elif p.len>4 and p[4].startsWith("brace"):result=Bearer(part:"gt." & p[4],on:"gt")
