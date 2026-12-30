## Offline: hulls, pins, plans and the take reader. With build/rigid/ragdoll present
## it also bakes, and measures that heavy bodies stand, collide and never bounce.
import std/[math,json,jsonutils,os,tempfiles,strutils]
import sculpt/[compose,forms,brawl,ragdoll,wreckage,roadwreck]
import ../../physics/ragdoll_protocol except Reach

func bones():Skeleton =
  result=Skeleton(waist:vec3(0,3,0),neck:vec3(0,5.6,0),toe:0.8,knuckle:0.6)
  for s in RigSide:
    let x=s.outward
    result.hip[s]=vec3(x*0.6,3,0)
    result.knee[s]=vec3(x*0.8,1.7,0.2)
    result.ankle[s]=vec3(x*0.9,0.4,0)
    result.shoulder[s]=vec3(x*1.4,5,0)
    result.elbow[s]=vec3(x*1.6,3.9,-0.1)
    result.wrist[s]=vec3(x*1.7,2.7,0.2)

let skin=enamel(vec3(0.4,0.1,0.1),0.2,0.4)
let brick=blockMesh()
proc dress(a:var Sculpture,c:Carry) =
  let b=bones()
  proc slab(a:var Sculpture,n:string,p:Pose,at,size:Vec3)=
    a.put(root(),n,brick,skin,p*moveBy(at[0],at[1],at[2])*scaling[Local,Local](size[0],size[1],size[2]))
  a.slab("pelvis",c.pelvis,vec3(0,3,0),vec3(1.4,0.8,0.9))
  a.slab("chest",c.chest,vec3(0,4.6,0),vec3(2.1,1.7,1.3))
  a.slab("head",c.head,vec3(0,6,0),vec3(0.7,0.8,0.7))
  for s in RigSide:
    a.slab("thigh" & $s,c.thigh[s],(b.hip[s]+b.knee[s])*0.5,vec3(0.5,1.1,0.6))
    a.slab("shin" & $s,c.shin[s],(b.knee[s]+b.ankle[s])*0.5,vec3(0.5,1.1,0.6))
    a.slab("foot" & $s,c.foot[s],vec3(b.ankle[s][0],0.2,0.2),vec3(0.8,0.4,1.7))
    a.slab("arm" & $s,c.arm[s],(b.shoulder[s]+b.elbow[s])*0.5,vec3(0.5,1,0.5))
    a.slab("fore" & $s,c.fore[s],(b.elbow[s]+b.wrist[s])*0.5,vec3(0.5,1.1,0.5))

func tone(t,tension,stance:float32):Tone=Tone(t:t,tension:tension,stance:stance)
let red=buildFighter("red",bones(),dress,30000,6.4)
var tonnes=0'f32
for l in Limb:
  tonnes+=red.share[l]
  doAssert red.hulls[l].size[0]>0.1 and red.share[l]>300
doAssert abs(tonnes-30000)<30
# Soles reach the ground, so nothing starts sunk or hovering.
doAssert abs(red.hulls[footL].centre[1]-red.hulls[footL].size[1]/2)<0.02

# Every bone starts on its parent's end, whatever pose is asked for.
var guard=Fighter(bones:red.bones,ring:(2'f32,4'f32))
guard.stand(0,0,0)
guard.root=line(mark(0,0,-0.3,0,rest))
guard.turn=line(mark(0,0,0,0))
guard.chest=line(mark(0,20,30,0,rest))
guard.head=guard.turn
for s in RigSide:guard.guard[s]=line(mark(0,0.1,-0.7,1.6,rest))
let posed=red.jointed(guard.carryAt(0))
for l in Limb:
  if l!=pelvisBody:
    doAssert length(posed[l].point(red.bones.pivot(l))-posed[l.parent].point(red.bones.pivot(l)))<1e-3

proc ready(t:float32):Carry=guard.carryAt(t)
proc lifted(h:float32):Motion=(proc(t:float32):Carry =
  result=guard.carryAt(0)
  template up(p:untyped)=p=moveBy(0,h,0)*p
  result.pelvis.up; result.chest.up; result.head.up
  for s in RigSide:
    result.thigh[s].up; result.shin[s].up; result.foot[s].up
    result.arm[s].up; result.fore[s].up; result.hand[s].up)

proc openKnee(c:Carry,s:RigSide):float32 =
  ## How far a knee has come apart.
  length(c.shin[s].point(red.bones.knee[s])-c.thigh[s].point(red.bones.knee[s]))

const baker="build/rigid/ragdoll"
proc run() =
  let folder=createTempDir("sculpt-ragdoll-","")
  defer:removeDir(folder)

  block ratedAnkles:
    let rated=buildFighter("blue",bones(),dress,30000,6.4,ankleTorque=2500)
    var p=ragdollPlan(0.1)
    p.enlist(rated,ready,[tone(0,1,1)])
    var count=0
    for j in p.links:
      if ".foot." in j.load:
        inc count
        doAssert j.torque==2500
    doAssert count==2

  block reader: # A take is refused if its plan has changed since.
    var p=ragdollPlan(0.1)
    p.enlist(red,ready,[tone(0,1,1)])
    p.prop("car",vec3(6,0.5,0),vec3(1.8,1,4.5),1500)
    p.save(folder/"a.plan.json")
    let text=readFile(folder/"a.plan.json")
    var take=FightTake(version:ragdollVersion,revision:revision,plan:fingerprint(text))
    for r in 0..<p.rowsOf:
      for m in p.masses:
        take.rows.add [m.at.p[0]+r.float32*0.1'f32,m.at.p[1],m.at.p[2],m.at.q[0],m.at.q[1],m.at.q[2],m.at.q[3]]
    take.touches.add Touch(row:3,a:p.massOf("car"),b:p.massOf("red.chest"),p:[6'f32,0.8,1],n:[1'f32,0,0],impulse:9000,speed:7)
    writeFile(folder/"a.take.json",$toJson(take))
    let r=readTake(folder/"a.plan.json",folder/"a.take.json")
    doAssert abs(r.bodyAt("car",1.5/120).translationPart[0]-6.15)<1e-3
    doAssert length(r.carryAt(red,0).chest.point(red.bones.neck)-posed[chestBody].point(red.bones.neck))<1e-3
    # That contact dents the car, bends its panel only once hit, and throws one flash.
    let d=r.dents("car")
    doAssert d.len==1 and d[0].push[0]>0
    # A hand lighter than `light` counts, because of the machine on the end of it.
    doAssert r.behind(p.massOf("red.fore.R"))>r.weightOf(p.massOf("red.fore.R"))*3
    doAssert r.behind(p.massOf("car"))==1500
    doAssert r.dents("car",light=r.behind(0)+1).len==0
    doAssert r.flashes.len==1 and r.flashes[0].energy>1500
    let panel=brick.finely(0.2)
    doAssert panel.triangles.len>brick.triangles.len
    let place=moveBy(0,0,0)*scaling[Local,Local](1.8,1,4.5)
    doAssert panel.crumple(place,d,-1,3).vertices==panel.vertices
    let bent=panel.crumple(place,d,9,3)
    bent.validate()
    doAssert bent.vertices!=panel.vertices
    writeFile(folder/"a.plan.json",text.replace("1500","1600"))
    doAssertRaises(ValueError):discard readTake(folder/"a.plan.json",folder/"a.take.json")

  block scrap:
    doAssert scrapBurst(vec3(0,2,0),vec3(1,0,0),0,20)==nil
    let early=scrapBurst(vec3(0,2,0),vec3(1,0,0),0.1,20)
    let late=scrapBurst(vec3(0,2,0),vec3(1,0,0),20,20)
    early.validate()
    late.validate()
    for v in late.vertices:doAssert v.rawVec3[1] in 0'f32..0.5'f32 # On the road, and staying there.

  block kept: # Late passes read the take the pictures came from, whatever the plan says now.
    var p=ragdollPlan(0.1)
    p.prop("car",vec3(6,0.5,0),vec3(1.8,1,4.5),1500)
    doAssertRaises(IOError):discard p.bake(folder/"none",keep=true)
    p.save(folder/"k.plan.json")
    let text=readFile(folder/"k.plan.json")
    var take=FightTake(version:ragdollVersion,revision:revision,plan:fingerprint(text))
    for r in 0..<p.rowsOf:take.rows.add [6'f32,0.5,0,0,0,0,1]
    writeFile(folder/"k.take.json",$toJson(take))
    var moved=ragdollPlan(0.1)
    moved.prop("car",vec3(6.0005,0.5,0),vec3(1.8,1,4.5),1500)
    doAssert abs(moved.bake(folder/"k",keep=true).bodyAt("car",0).translationPart[0]-6)<1e-6
    doAssert readFile(folder/"k.plan.json")==text

  if not fileExists(baker):
    echo "ragdoll ok (reader only, build ",baker," with physics/build.sh to test the simulation)"
    return

  block clings:
    # Dropping past a ledge, a boot clamps on to it. A reach at something far off is
    # reported as the miss it is.
    var p=ragdollPlan(1.2)
    p.enlist(red,lifted(1.6),[tone(0,0.8,0)])
    p.prop("step",vec3(-1.2,0.5,0.3),vec3(1.4,1.0,2.4))
    p.cling(red,port,0.1,1.1,"step",vec3(-1.0,1.0,0.2),0.5)
    p.punch(red,starboard,0.3,0.6,"",vec3(0,4,20),12)
    let r=p.bake(folder/"cling",baker)
    # An authored pose shown as solved is the take's own first frame, so no seam.
    let (shown,first)=(red.asSolved(lifted(1.6)(0)),r.carryAt(red,0))
    for l in Limb:
      let c=red.hulls[l].centre
      doAssert length(shown.carryOf(l).point(c)-first.carryOf(l).point(c))<0.01
    var gripped=false
    for s in r.snaps:gripped=gripped or s.what=="grip red.foot.L step"
    let near=r.nearest
    echo "boot came within ",formatFloat(near[0].gap,ffDecimal,2)," m, fist missed by ",formatFloat(near[1].gap,ffDecimal,1)
    doAssert gripped and near[0].hand=="red.foot.L" and near[0].gap<0.5
    doAssert near[1].gap>10 and near[1].at in 0.3'f32..0.62'f32
    # Started half way, it is the same take on a later clock.
    let half=r.later(0.4)
    doAssert abs(half.seconds-(r.seconds-0.4))<1e-4
    for t in [0'f32,0.1,0.17]:
      doAssert length(half.bodyAt(red.id(chestBody),t).translationPart-r.bodyAt(red.id(chestBody),t+0.4).translationPart)<1e-4
    doAssert half.touches.len<r.touches.len
    doAssertRaises(ValueError):discard r.later(99)

  block stands:
    var p=ragdollPlan(2)
    p.enlist(red,ready,[tone(0,1,1)])
    let r=p.bake(folder/"stand",baker)
    doAssert length(r.centreAt(red,2)-r.centreAt(red,0))<0.35
    doAssert length(r.speedAt(red,1.9))<0.1

  block heavy:
    # Thirty limp tonnes dropped on a road. With no muscles to push it up again, any
    # rise is bounce. It may keep 2% of its energy, and the road must pay.
    var p=ragdollPlan(2)
    p.street([-8'f32,-8],[8'f32,8])
    p.enlist(red,lifted(4),[tone(0,0,0)],drift=vec3(0,-4,0))
    let r=p.bake(folder/"drop",baker)
    var fastest,rebound=0'f32
    for i in 1..230:
      let v=r.speedAt(red,i.float32/120)[1]
      fastest=min(fastest,v)
      if i>75:rebound=max(rebound,v)
    echo "fell at ",formatFloat(-fastest,ffDecimal,1)," m/s, came back at ",formatFloat(rebound,ffDecimal,2)
    doAssert fastest< -8 and rebound*rebound<0.02*fastest*fastest
    doAssert r.gouges.len>0 and r.gouged(0).len>0
    # Named bodies that only stand there leave the road whole.
    var all:seq[string]
    for l in Limb:all.add red.id(l)
    doAssert r.gouged(0,spare=all).len==0

  block trade:
    # A tackle in the air. The pair leaves with the momentum it brought.
    let blue=buildFighter("blue",bones(),dress,15000,6.4)
    var p=ragdollPlan(0.5)
    p.enlist(red,lifted(9),[tone(0,0.6,0)])
    p.enlist(blue,(proc(t:float32):Carry =
      let c=lifted(9)(t)
      result=c
      template over(q:untyped)=q=moveBy(0,0,-7)*q
      result.pelvis.over; result.chest.over; result.head.over
      for s in RigSide:
        result.thigh[s].over; result.shin[s].over; result.foot[s].over
        result.arm[s].over; result.fore[s].over; result.hand[s].over),[tone(0,0.6,0)],drift=vec3(0,0,30))
    let r=p.bake(folder/"trade",baker)
    let after=r.speedAt(red,0.45)[2]*30000+r.speedAt(blue,0.45)[2]*15000
    echo "momentum kept ",formatFloat(after/(15000*30),ffDecimal,3)
    doAssert abs(after/(15000*30)-1)<0.04
    doAssert r.speedAt(red,0.45)[2]>5 and r.flashes.len>0

  block torn:
    # Dropped on a knee that tears, the leg comes off and he keeps the other one.
    var p=ragdollPlan(2)
    p.street([-8'f32,-8],[8'f32,8])
    p.enlist(red,lifted(4),[tone(0,0,0)],drift=vec3(0,-4,0))
    p.frail(red,shinR,2e5)
    let r=p.bake(folder/"torn",baker)
    let gone=r.tornAt(red,shinR)
    echo "knee gave way at ",gone
    doAssert gone>0.04 and gone<1.9 and r.tornAt(red,shinL)>1e8
    let down=r.carryAt(red,1.95)
    echo "knees open by ",down.openKnee(port)," and ",down.openKnee(starboard)
    doAssert down.openKnee(port)<0.1 and down.openKnee(starboard)>0.1
  echo "ragdoll ok"
run()
