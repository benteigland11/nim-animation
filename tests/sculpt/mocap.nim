## Offline: recorded performances cast on machines, loose armour, and fight cameras.
import std/[math,jsonutils,json,os,tempfiles]
import sculpt/[compose,forms,brawl,ragdoll,mocap,jank,fightcam,wreckage]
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
  a.slab("vent",c.chest,vec3(0.5,5.1,0.7),vec3(0.4,0.3,0.05))
  a.slab("head",c.head,vec3(0,6,0),vec3(0.7,0.8,0.7))
  for s in RigSide:
    a.slab("thigh" & $s,c.thigh[s],(b.hip[s]+b.knee[s])*0.5,vec3(0.5,1.1,0.6))
    a.slab("shin" & $s,c.shin[s],(b.knee[s]+b.ankle[s])*0.5,vec3(0.5,1.1,0.6))
    a.slab("foot" & $s,c.foot[s],vec3(b.ankle[s][0],0.2,0.2),vec3(0.8,0.4,1.7))
    a.slab("arm" & $s,c.arm[s],(b.shoulder[s]+b.elbow[s])*0.5,vec3(0.5,1,0.5))
    a.slab("fore" & $s,c.fore[s],(b.elbow[s]+b.wrist[s])*0.5,vec3(0.5,1.1,0.5))
let red=buildFighter("red",bones(),dress,30000,6.4)
doAssert red.wears.len==14 # Every plate has a body to ride.

# The published figure for a 270 foot robot is one seventh of human speed.
doAssert abs(froude(82.3)-7)<0.2

let combo=readClip(readFile("assets/mocap/three_jabs_haymaker.bvh"),cmuUnit)
let flurry=readClip(readFile("assets/mocap/charging_flurry.bvh"),cmuUnit)

block casting:
  let plain=combo.stunt(red,0.02,3.4,contrast=0)
  let keen=combo.stunt(red,0.02,3.4,contrast=0.6)
  # Size sets the length. Contrast only moves time about inside it.
  doAssert abs(plain.seconds-3.38*froude(6.4))<1e-3 and abs(keen.seconds-plain.seconds)<1e-3
  doAssert abs(combo.stunt(red,0.02,3.4,pace=2).seconds-plain.seconds/2)<1e-3
  # Two jabs, a cross and a haymaker, each towards the front.
  doAssert plain.punches.len>=4
  for h in plain.punches:doAssert h.way[2]>0 and h.start<h.hit and h.hit<=h.stop+0.2 and h.speed>5
  # The burst itself goes by faster when the contrast is up.
  let (a,z)=(plain.punches[0],plain.punches[^1])
  let (c,d)=(keen.punches[0],keen.punches[^1])
  doAssert d.hit-c.hit<(z.hit-a.hit)*0.95
  # Soles stay on the road, pins stay on their joints, nothing jumps.
  for s in [plain,keen,flurry.stunt(red,0.02,2.9),flurry.stunt(red,0.02,2.9,mirror=true)]:
    var was=s.carryAt(0)
    for i in 0..int(s.seconds*60):
      let p=s.carryAt(i.float32/60)
      for side in RigSide:
        doAssert p.foot[side].point(red.bones.ankle[side])[1]>0.39
        doAssert length(p.shin[side].point(red.bones.knee[side])-p.thigh[side].point(red.bones.knee[side]))<1e-3
        doAssert length(p.fore[side].point(red.bones.elbow[side])-p.arm[side].point(red.bones.elbow[side]))<1e-3
        doAssert length(p.fore[side].point(red.bones.wrist[side])-was.fore[side].point(red.bones.wrist[side]))<1.2
      was=p

block aiming: # Fights where it is told to, from where it is put.
  let s=combo.stunt(red,0.02,3.4,at=vec3(4,0,-7),facing=90)
  for h in s.punches:doAssert h.way[0]>0
  let hips=s.carryAt(0).pelvis.point(vec3(0,3,0))
  doAssert abs(hips[0]-4)<0.3 and abs(hips[2]+7)<0.3

block mirrored: # A mirrored clip throws the same punches with the other hand.
  let a=combo.stunt(red,0.02,3.4)
  let b=combo.stunt(red,0.02,3.4,mirror=true)
  doAssert a.punches.len==b.punches.len
  for i,h in a.punches:
    doAssert b.punches[i].side!=h.side and abs(b.punches[i].hit-h.hit)<1e-3
    doAssert abs(b.punches[i].way[0]+h.way[0])<0.02 and abs(b.punches[i].way[2]-h.way[2])<0.02
  let (p,q)=(a.carryAt(2),b.carryAt(2))
  let (x,y)=(p.chest.point(vec3(0.7,5,0.4)),q.chest.point(vec3(-0.7,5,0.4)))
  doAssert abs(x[0]+y[0])<0.02 and abs(x[1]-y[1])<0.02 and abs(x[2]-y[2])<0.02

block handover:
  let s=combo.stunt(red,0.02,3.4)
  let still=proc(t:float32):Carry=s.carryAt(0)
  let m=still.hands(s.wants,1,1.5)
  doAssert m(0.5).chest.point(vec3(0,5,0))==s.carryAt(0).chest.point(vec3(0,5,0))
  doAssert length(m(2).chest.point(vec3(0,5,0))-s.carryAt(2).chest.point(vec3(0,5,0)))<1e-5
  var p=ragdollPlan(s.seconds)
  p.enlist(red,m,[ragdoll.Tone(t:0,tension:1,stance:1)])
  p.aimed(red,s,"",vec3(0,5,4))
  doAssert p.reaches.len>=3

doAssertRaises(ValueError):discard combo.stunt(red,2,99)
doAssertRaises(ValueError):discard combo.stunt(red,0,1,contrast=2)

proc stopped(folder:string,after:float32):RagdollTake =
  ## A take written by hand: the machine moves at 6 m/s and stops dead.
  var p=ragdollPlan(1.5)
  let pose=combo.stunt(red,0.02,3.4).carryAt(0)
  p.enlist(red,(proc(t:float32):Carry=pose),[ragdoll.Tone(t:0,tension:1,stance:1)])
  p.save(folder/"a.plan.json")
  var take=FightTake(version:ragdollVersion,revision:revision,plan:fingerprint(readFile(folder/"a.plan.json")))
  for r in 0..<p.rowsOf:
    for m in p.masses:
      take.rows.add [m.at.p[0]+6*min(r.float32/120,after),m.at.p[1],m.at.p[2],m.at.q[0],m.at.q[1],m.at.q[2],m.at.q[3]]
  writeFile(folder/"a.take.json",$toJson(take))
  readTake(folder/"a.plan.json",folder/"a.take.json")

proc loose() =
  let folder=createTempDir("sculpt-jank-","")
  defer:removeDir(folder)
  let r=stopped(folder,0.5)
  let j=r.jank(red)
  # Quiet at a steady speed, loud just after the stop, quiet again.
  doAssert length(j.lagAt(chestBody,2,0.45))<0.004
  var loud=0'f32
  for i in 0..30:loud=max(loud,length(j.lagAt(chestBody,2,0.5+i.float32/120)))
  doAssert loud>0.05
  doAssert length(j.lagAt(chestBody,2,1.45))<loud*0.05
  proc shaken(t:float32):tuple[vent,chest:float32] =
    var a,b:Sculpture
    var plates:Plates
    let c=r.carryAt(red,t)
    a.dress(c)
    b.dress(c)
    b.rattle(0,j,plates,t)
    for i in 0..<a.pieces.len:
      let d=length(a.pieces[i].toWorld.translationPart-b.pieces[i].toWorld.translationPart)
      if red.wears[a.pieces[i].id.string]==chestBody:
        if a.pieces[i].id.string.len<6 and d>0:result.vent=max(result.vent,d)
        if b.pieces[i].toWorld==a.pieces[i].toWorld:result.chest+=1
  var most=0'f32
  for i in 0..20:most=max(most,shaken(0.51+i.float32/120).vent)
  echo "vent shook ",most
  doAssert most>0.008 and most<0.011*6.4         # Seen, and never off its mounts.
  doAssert shaken(0.3).vent==0
  doAssert shaken(0.53).chest>=1                 # The chest plate itself is structure.
  # Two fighters side by side read. One behind the other does not.
  proc view(eye:Vec3):Reading =
    var shot:seq[Seen]
    for i in 0..12:
      let a=r.hullsAt(red,0.2+i.float32/24)
      var b=a
      for q in b.mitems:
        for c in q.mitems:c=c+vec3(5,0,0)
      let m=vec3(5,2.7,0)
      shot.add Seen(view:(eye,m,50'f32),bodies:[a,b])
    shot.readFight(840/360)
  let side=view(vec3(5,2,20))
  let line=view(vec3(28,2,0))
  doAssert side.tangle<0.05 and line.tangle>0.5
  doAssert side.fill[0] in 0.4'f32..0.9'f32 and side.pace>0 and side.off<0.1
  doAssert line.notes.len>side.notes.len
loose()

# A crash zoom arrives, runs past its mark by a little, and settles on it.
doAssert crashZoom(0,1,1.3,24,85)==24 and abs(crashZoom(4,1,1.3,24,85)-85)<0.5
doAssert crashZoom(1.3,1,1.3,24,85)>85 and crashZoom(1.3,1,1.3,24,85)<95
let hit=[Flash(t:1,at:vec3(0,0,0),energy:1e6)]
doAssert length(hit.jolt(0.9,vec3(8,1,0)))==0 and length(hit.jolt(1.02,vec3(8,1,0)))>length(hit.jolt(1.02,vec3(80,1,0)))
# The shock starts from rest. A camera that jumps inside an exposure shows two pictures.
doAssert length(hit.jolt(1.0005,vec3(8,1,0)))<length(hit.jolt(1.02,vec3(8,1,0)))*0.02

# The animatic draws a pose through the film's own lens: the near block hides the far one.
block previs:
  func cube(x,z:float32):array[8,Vec3] =
    for k in 0..7:
      result[k]=vec3(x+(if (k and 1)>0:1 else: -1),(if (k and 2)>0:2 else:0),z+(if (k and 4)>0:1 else: -1))
  let lens:fightcam.View=(vec3(0,1,12),vec3(0,1,0),35'f32)
  proc pixel(page:string,x,y:int):array[3,int] =
    let at=page.len-160*90*3+(y*160+x)*3
    for n in 0..2:result[n]=page[at+n].ord
  let (crimson,azure)=(vec3(0.9,0.1,0.1),vec3(0.1,0.1,0.9))
  let page=lens.sketch([(cube(0,0),crimson),(cube(0,-6),azure)],160,90)
  let back=lens.sketch([(cube(0,-6),azure),(cube(0,0),crimson)],160,90)
  doAssert page.len>160*90*3 and page[0..1]=="P6"
  doAssert page==back,"drawing order must not matter"
  let c=page.pixel(80,45)
  doAssert c[0]>c[2]*3
  let sky=page.pixel(80,2)
  doAssert sky[2]>sky[0]
  # A pose no solver has touched has a hull for every body, standing on the road.
  let still=red.hullsOf(combo.stunt(red,0.02,3.4).carryAt(0))
  doAssert still.len==red.hulls.len
  var low=9'f32
  for b in still:
    for v in b:low=min(low,v[1])
  doAssert abs(low)<0.3

# A body that teleports is caught. Honest speed, however high, is not.
block teleport:
  proc riding(jump:float32):auto =
    result=proc(t:float32):seq[array[8,Vec3]] =
      var fast,still:array[8,Vec3]
      for k in 0..7:fast[k]=vec3(0,0,t*200+(if t>0.5:jump else:0'f32))
      @[still,fast]
  doAssert riding(0).pops(0,1).len==0
  let found=riding(1.5).pops(0,1)
  doAssert found.len==1 and found[0].body==1
  doAssert abs(found[0].t-0.5)<0.01 and abs(found[0].metres-1.5)<0.05
echo "mocap ok"
