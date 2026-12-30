## The fight as one simulation. Each beat is planned from where the last one really
## left both machines, so nothing jumps and every blow has a cause. Marks say where
## a machine wants its body. The solver decides what it gets.
## World metres, +Z up the avenue, the sun low in -Z.
import std/[math,os]
import sculpt/[compose,brawl,ragdoll,mocap,jank,fightcam]
import ./fighters
export fighters,ragdoll

const
  arena* = [[-12.4'f32,-38],[12.4'f32,40]]  ## Asphalt that can break.
  charge* = 0'f32
  launch* = 4.0'f32     ## Fight clock when the GT's last boot drives it off the road.
  tonnes* = fighterMass
  # The car: flat out, claws in the road, then four strides.
  flatOut = 44'f32
  sprint = 13'f32
  pushOff = 16'f32
  braking* = 1.5'f32
  strides* = 1.12'f32    ## Seconds of running before the leap.
  skidding* = 1.2'f32    ## Seconds before the leap at which it stops sliding and runs.
  lane = 0.1'f32
  unfold* = launch-strides-braking ## The car starts to come apart.
  hammer* = launch+1.2'f32         ## Fists go up over its back.
  shove* = launch+1.95'f32
  trade* = launch+5.0'f32          ## It comes back in, jabbing.
  haymaker* = launch+7.0'f32       ## His one answer.
  reeling* = launch+8.8'f32        ## It spins off the fist, then throws itself back at him.
  fists* = launch+11.4'f32         ## Both arms go up.
  ending* = launch+14.0'f32        ## He straightens over it.
  takeoff = 3.0'f32     ## Where along the avenue it leaves the ground.

type
  Cast* = object
    big*:Heavy
    car*:Quick
    bw*,gt*:Build
  Cut* = object
    take*:RagdollTake
    start*:float32
  Bout* = object
    crew*:Cast
    cuts*:seq[Cut]
    run:Fighter
    loose:seq[array[2,Jank]]
    plates:array[2,Plates]
  Car* = object
    name*:string
    at*:Vec3
    yaw*:float32
    paint*:int

proc castOf*(bw,gt:RigidTake):Cast =
  let big=bw.heavy
  let car=gt.quick
  result=Cast(big:big,car:car)
  result.bw=buildFighter("bw",big.bones,proc(a:var Sculpture,c:Carry)=a.emit(big,c),tonnes[0],8.15,3,ankleTorque=fighterStrength[0].leg.torque.float32)
  result.gt=buildFighter("gt",car.bones,(proc(a:var Sculpture,c:Carry)=
    a.emit(car,c,Drive(beat:9.6,scale:gtScale,live:1,car:moveBy(0,0,0)))),tonnes[1],5.3,3.2,ankleTorque=fighterStrength[1].leg.torque.float32)

proc one(x,y,z:float32):Line=line(mark(0,x,y,z,rest))
proc fresh(b:Build,x,z,yaw,crouch:float32,width=0.42'f32,stagger=0.35'f32):Fighter =
  ## A ready stance. Take the lines apart from here.
  result=Fighter(bones:b.bones,idle:0)
  result.travel(mark(0,x,crouch,z,rest))
  result.turn=one(0,yaw,0)
  result.chest=one(10,0,0)
  result.head=one(-4,0,0)
  for s in RigSide:result.guard[s]=one(0.1,-1.0,1.7)
  result.stand(x,z,yaw,width,stagger)
proc wants(f:Fighter):Motion=(proc(t:float32):Carry=f.carryAt(t))
proc flying(c:Carry,by:Vec3):Carry =
  let up=moveBy(by[0],by[1],by[2])
  result=c
  result.pelvis=up*c.pelvis
  result.chest=up*c.chest
  result.head=up*c.head
  for s in RigSide:
    result.thigh[s]=up*c.thigh[s]
    result.shin[s]=up*c.shin[s]
    result.foot[s]=up*c.foot[s]
    result.arm[s]=up*c.arm[s]
    result.fore[s]=up*c.fore[s]
    result.hand[s]=up*c.hand[s]
proc tone(t,tension,stance:float32):Tone=Tone(t:t,tension:tension,stance:stance)
proc road(p:var FightPlan)=p.street([-30'f32,-60],[30'f32,60])

# Cars stand where the traffic left them.
const traffic* = [
  Car(name:"car.0",at:vec3(9.0,0.52,-17.5),yaw:184,paint:0),
  Car(name:"car.1",at:vec3(-6.2,0.52,-14.0),yaw: -14,paint:1),
  Car(name:"car.2",at:vec3(4.4,0.52,-24.5),yaw:171,paint:2),
  Car(name:"car.3",at:vec3(-9.2,0.52,3.0),yaw:3,paint:3),
  Car(name:"car.4",at:vec3(8.9,0.52,20.0),yaw:182,paint:4),
  Car(name:"car.5",at:vec3(-4.4,0.52,-32.5),yaw:9,paint:1),
  Car(name:"car.6",at:vec3(-8.8,0.52,14.0),yaw: -4,paint:0),
  Car(name:"car.7",at:vec3(8.6,0.52,33.0),yaw:176,paint:4)]
func carNames*():seq[string] =
  for c in traffic:result.add c.name
proc park(p:var FightPlan,after:RagdollTake=nil) =
  ## Later takes find every car where the last one left it.
  for c in traffic:
    p.prop(c.name,c.at,vec3(1.78,0.96,4.5),1500,c.yaw,0.55)
    if after!=nil:p.resume(c.name,after)
  # The arcade on the west corners.
  for z in [-28'f32,28]:p.prop("wall" & $int(z),vec3(-30,12,z),vec3(27.5,24,25))

proc then(a,b:Motion,at:float32,over=0.3'f32):Motion=hands(a,b,at,at+over)
proc held(c:Carry):Motion=(proc(t:float32):Carry=c)

func road*(t:float32):float32 =
  ## The GT along the avenue until it leaps: a car, then a skid, then a run.
  let left=max(0'f32,launch-t)
  let run=min(left,strides)
  let skid=clamp(left-strides,0'f32,braking)
  takeoff+pushOff*run-(pushOff-sprint)*run*run/(2*strides)+sprint*skid+(flatOut-sprint)*skid*skid/(2*braking)+flatOut*max(0'f32,left-strides-braking)

proc sprinter(c:Cast,seen=false):Fighter =
  ## Time zero is the moment it leaves the road. The solver starts from this pose. The
  ## run the camera sees lifts each boot after 0.17 s: at 15 m/s a planted one is
  ## soon out of reach, and drags the hips down after it.
  let light=if seen:0.05'f32 else:0
  result=c.gt.fresh(lane,takeoff,180,-0.7,0.1,0)
  var path:seq[Mark]
  for i in 0..14:
    let t= -1.4'f32+i.float32*0.1
    let beat=0.5'f32+0.5*cos((t+0.05)/0.28*2*PI.float32) # Low as each boot takes the weight.
    path.add mark(t,lane,(if t< -1.05: -0.55'f32 else: -0.30-0.13*beat)-0.16*smoothstep(-0.24,-0.08,t)+0.42*smoothstep(-0.07,0,t),road(launch+t))
  path.add mark(0.4,lane,0.1,takeoff-pushOff*0.4)
  result.root=line(path)
  result.turn=line(mark(-1.4,2,180,0,rest),mark(-1.0,12,180,0),mark(-0.2,14,180,0),mark(0,18,180,0),mark(0.3,30,180,0,rest))
  result.chest=line(mark(-1.4,8,0,0,rest),mark(-0.98,2,-22,0),mark(-0.70,2,22,0),mark(-0.42,2,-22,0),mark(-0.14,8,22,0),mark(0.12,2,-24,0,rest))
  result.head=one(-12,0,0)
  let first=road(launch-skidding)
  for s in RigSide:result.steps[s]= @[step(-9,lane-s.outward*0.95,first-(if s==port:0.9'f32 else: -0.5),180,0)]
  for i,at in [-0.98'f32,-0.70,-0.42,-0.14]:
    let s=if i mod 2==0:starboard else:port
    # Each boot lands ahead of the hips and stays put until they have passed over it.
    result.pace(s,at,lane-s.outward*0.5,road(launch+at)-1.15,180,[0.22'f32,0.46,0.34+light,0.34+light][i],0.55)
  # The free leg swings through. The other stays behind, pushing.
  result.pace(starboard,0.20,lane-0.5,takeoff-pushOff*0.2-0.9,180,0.36+light*1.8,0.7)
  result.pace(port,0.50,lane+0.5,takeoff-pushOff*0.5+0.8,180,0.46,0.5)
  for s in RigSide:
    let k=if s==port:1'f32 else: -1'f32
    result.guard[s]=line(mark(-1.4,0.7,-1.5,0.6,rest),mark(-0.98,0.3,-0.7,0.35+0.85*k),mark(-0.70,0.3,-0.7,0.35-0.85*k),mark(-0.42,0.3,-0.7,0.35+0.85*k),
      mark(-0.14,0.3,-0.7,0.35-0.85*k),mark(0.12,0.3,0.1,1.2,rest))

proc fight*(c:Cast,dir:string,keep=false,until=99'f32):Bout =
  ## `keep` reads the takes the pictures were made from and simulates nothing.
  ## `until` stops early while a beat is being worked out.
  createDir dir
  result.crew=c
  # ------------------------------------------------- 0. Breakwater waits in the road
  const home= -6'f32
  var wall=c.bw.fresh(0,home,0,-0.25,0.35,0.5)
  wall.travel(mark(0,0,-0.12,home,rest),mark(1.7,0,-0.12,home,rest),mark(2.7,0,-0.55,home,rest),mark(4.0,0,-0.7,home+0.3,rest))
  wall.chest=line(mark(0,2,0,0,rest),mark(1.7,2,0,0,rest),mark(2.8,16,-10,0,rest),mark(4.0,24,-8,0,rest))
  wall.head=line(mark(0,4,0,0,rest),mark(2.8,-14,0,0,rest))
  for s in RigSide:
    wall.guard[s]=line(mark(0,0.3,-2.3,0.5,rest),mark(1.7,0.3,-2.3,0.5,rest),mark(2.8,0.35,-0.9,1.7,rest),mark(4.0,0.2,-0.7,2.0,rest))
  var p=ragdollPlan(launch+0.02)
  p.road
  p.enlist(c.bw,wall.wants,[tone(0,1,1)])
  p.park
  let a=p.bake(dir/"wait",keep=keep)
  result.cuts.add Cut(take:a,start:charge)

  # Everything from the leap on is one take. A beat is planned, simulated from the
  # start, read, and the next beat is planned from what happened.
  let rush=c.sprinter
  result.run=c.sprinter(seen=true)
  var bw:Motion=(proc(t:float32):Carry=wall.carryAt(t+launch))
  var gt:Motion=rush.wants
  var bwTone= @[tone(0,1,1),tone(0.30,1,1),tone(0.36,0.8,0.15),tone(0.75,1,0.5),tone(1.0,1,1)]
  var gtTone= @[tone(0,1,0),tone(0.4,1,0.4),tone(0.9,1,1)]
  var moves:seq[proc(p:var FightPlan)]
  proc roll(seconds:float32,name:string):RagdollTake =
    var p=ragdollPlan(min(until,seconds))
    p.road
    p.enlist(c.bw,bw,bwTone,after=a,since=launch,grip=0.85,reflex=Reflexes(slack:0.06,floor:0.45,recover:0.35))
    p.enlist(c.gt,gt,gtTone,drift=vec3(0,3.6,-2.5),reflex=Reflexes(slack:0.07,floor:0.4,recover:0.4))
    p.park(a)
    for m in moves:p.m
    p.bake(dir/name,keep=keep)
  proc spot(r:RagdollTake,b:Build,t,yaw:float32):Vec3 =
    ## The ground under a machine that faces along the avenue.
    let w=b.bones.waist
    let q=r.carryAt(b,t).pelvis.point(w)
    let k=if abs(yaw)>90: -1'f32 else:1'f32
    vec3(q[0]-w[0]*k,0,q[2]-w[2]*k)
  # ------------------------------------------- 1. Off a planted boot, into his chest
  moves.add proc(p:var FightPlan) =
    for s in RigSide:p.grab(c.gt,s,0.16,1.75,c.bw.id(chestBody),vec3(-s.outward*1.5,5.5,1.9),1.5,18,hold=5e5)
  let hit=roll(1.3,"beat1")

  # ------------------------------ 2. He digs in, hammers its back, and shoves it off
  block:
    let t=1.0'f32
    let (b,g)=(hit.spot(c.bw,t,0),hit.spot(c.gt,t,180))
    var f=c.bw.fresh(b[0],b[2],0,-0.45,0.35,0.7)
    f.chest=line(mark(t,8,0,0,rest),mark(1.35,-16,14,0),mark(1.62,44,-8,0,rest),mark(1.70,-10,0,0),mark(2.10,-14,0,0),mark(2.37,30,0,0,rest),mark(3.05,12,0,0,rest))
    f.head=one(-6,0,0)
    f.guard[starboard]=line(mark(t,0.2,-0.6,1.8,rest),mark(1.38,0.2,2.0,0.2),mark(1.62,-0.4,-1.3,2.1,rest),mark(1.85,-0.2,-0.9,1.1,rest),mark(2.10,0.1,-0.8,0.9),mark(2.37,-0.1,-0.5,2.7,rest),mark(3.05,0.2,-1.2,1.6,rest))
    f.guard[port]=line(mark(t,0.2,-0.6,1.8,rest),mark(1.38,0.2,1.9,0.3),mark(1.62,-0.4,-1.3,2.1,rest),mark(1.85,-0.2,-0.9,1.1,rest),mark(2.10,0.1,-0.8,0.9),mark(2.37,-0.1,-0.5,2.7,rest),mark(3.05,0.2,-1.2,1.6,rest))
    f.travel(mark(t,b[0],-0.45,b[2],rest),mark(2.05,b[0],-0.6,b[2],rest),mark(2.40,b[0],-0.45,b[2]+0.7,rest))
    bw=bw.then(f.wants,t,0.25)
    var e=c.gt.fresh(b[0]*0.5+g[0]*0.5,b[2]+3.0,180,-0.35,0.15,-0.9)
    e.turn=line(mark(t,16,180,0,rest),mark(2.15,12,180,0,rest),mark(2.55,-4,180,0,rest),mark(3.85,10,180,0,rest))
    # Thrown back on its boots: it lands low, claws out, and skids.
    e.travel(mark(2.15,g[0],-0.35,b[2]+3.0),mark(2.55,g[0],-0.5,b[2]+7.0),mark(3.55,g[0],-0.75,b[2]+12.5,rest))
    for s in RigSide:
      e.guard[s]=line(mark(t,0,0.2,1.5,rest),mark(2.15,0,0,1.4,rest),mark(2.60,0.9,0.1,0.6,rest),mark(3.65,0.4,-1.0,0.9,rest))
      e.pace(s,2.60,g[0]-s.outward*1.1,b[2]+7.6+(if s==port:1.0'f32 else: -0.4),180,0.35,0.25)
    gt=gt.then(e.wants,0.75,0.3)
    moves.add proc(p:var FightPlan) =
      for s in RigSide:
        p.punch(c.bw,s,1.42,1.66,c.gt.id(chestBody),c.gt.hulls[chestBody].centre+vec3(s.outward*0.5,0.7,-0.6),20,5e5)
        p.punch(c.bw,s,2.09,2.46,c.gt.id(chestBody),c.gt.hulls[chestBody].centre+vec3(-s.outward*0.8,0.1,0.5),19,5.6e5)
    gtTone.add [tone(1.6,1,1),tone(1.7,0.5,0.3),tone(1.95,0.9,0.8),tone(2.15,0.9,0.2),tone(2.60,1,0.6),tone(3.2,1,1)]
  let shoved=roll(4.0,"beat2")

  # ------------------- 3. He comes on. It goes back in swinging, and he answers once
  let jabs=readClip(readFile("assets/mocap/three_jabs_haymaker.bvh"),cmuUnit)
  let loaded=readClip(readFile("assets/mocap/loaded_right.bvh"),cmuUnit)
  const box=5.30'f32    ## The first jab leaves.
  const late=box+1.05   ## He starts to load while the haymaker is still coming.
  block:
    let t=3.2'f32
    let (b,g)=(shoved.spot(c.bw,t,0),shoved.spot(c.gt,t+0.6,180))
    let stop=b[2]+3.4 # Two heavy steps.
    var f=c.bw.fresh(b[0],b[2],0,-0.3,0.3,0.5)
    f.travel(mark(t,b[0],-0.35,b[2],rest),mark(3.75,b[0],-0.3,b[2]+1.3),mark(4.35,b[0],-0.3,stop-0.5),mark(4.7,b[0],-0.35,stop,rest))
    f.pace(starboard,3.80,b[0]+1.15,b[2]+2.2,0,0.5,0.5)
    f.pace(port,4.40,b[0]-1.15,stop+0.7,0,0.5,0.5)
    f.chest=line(mark(t,10,0,0,rest),mark(3.8,8,-12,0),mark(4.4,10,12,0),mark(4.8,8,0,0,rest))
    for s in RigSide:f.guard[s]=one(0.25,-1.2,1.5)
    let heavy=loaded.stunt(c.bw,0.02,1.65,at=vec3(b[0],0,stop),facing=0,pace=1.2,contrast=0.3)
    bw=bw.then(f.wants,t,0.3).then((proc(t:float32):Carry=heavy.carryAt(max(0'f32,t-late))),4.7,0.35)
    # Out of the skid, a breath, and two quick steps in.
    let near=stop+4.05
    var e=c.gt.fresh(g[0],g[2],180,-0.55,0.35,-0.3)
    e.travel(mark(t,g[0],-0.6,g[2],rest),mark(3.7,g[0],-0.75,g[2]),mark(4.55,g[0],-0.5,g[2]-0.1),mark(5.2,b[0]+0.3,-0.45,near,rest))
    e.turn=line(mark(t,10,180,0,rest),mark(4.05,14,180,0,rest),mark(5.2,8,180,0,rest))
    e.pace(port,4.72,b[0]+0.3+0.9,(g[2]+near)*0.5-0.6,180,0.28,0.3)
    e.pace(starboard,5.06,b[0]+0.3-0.9,near+0.4,180,0.28,0.3)
    for s in RigSide:e.guard[s]=line(mark(t,0.5,-0.7,0.8,rest),mark(4.5,0.1,0.1,1.1,rest))
    let quick=jabs.stunt(c.gt,1.0,2.95,at=vec3(b[0]+0.3,0,near),facing=180,pace=1.35,contrast=0.3)
    gt=gt.then(e.wants,3.5,0.6).then(quick.wants(-box),box-0.2,0.25)
    moves.add proc(p:var FightPlan) =
      p.aimed(c.gt,quick,c.bw.id(chestBody),c.bw.bones.waist+vec3(0,1.1,1.0),begin= -box,force=9e5)
      p.aimed(c.bw,heavy,c.gt.id(headBody),c.gt.bones.neck+vec3(0,0.5,0.2),begin= -late,force=1.6e6)
    gtTone.add [tone(3.4,0.45,0.8),tone(4.4,0.6,1),tone(5.1,1,1),tone(box+2.2,1,1),tone(box+2.45,0.35,0.2)]
  let spun=roll(9.6,"beat3")

  # ------------------- 4. He walks it down and brings both fists over the top
  block:
    let t=8.1'f32
    let (b,g)=(spun.spot(c.bw,t+0.3,0),spun.centreAt(c.gt,9.5))
    let way=unit(vec3(g[0]-b[0],0,g[2]-b[2]))
    let side=vec3(way[2],0,-way[0]) # His right.
    let yaw=radToDeg(arctan2(way[0],way[2]))
    let stop=vec3(g[0],0,g[2])-way*5.2
    let far=dot(stop-b,way)
    var f=c.bw.fresh(b[0],b[2],yaw,-0.35,0.35,0.3)
    proc on(u:float32):Vec3=b+way*(far*u)
    proc go(t,u,y:float32,r=flow):Mark=mark(t,on(u)[0],y,on(u)[2],r)
    let lunge=1+0.9'f32/far
    f.travel(go(t,0,-0.45,rest),go(8.9,0,-0.35,rest),go(9.5,0.30,-0.3),go(10.15,0.66,-0.3),go(10.8,1,-0.4,rest),go(11.35,1,-0.4,rest),
      go(12.0,0.97,-0.10,rest),go(12.2,1.02,-0.15),go(12.62,lunge,-1.35,rest),go(13.5,lunge,-1.3,rest),go(15.4,1,-0.12,rest))
    f.turn=line(mark(t,0,yaw*0.5,0,rest),mark(9.4,0,yaw,0,rest),mark(18,0,yaw,0,rest))
    for (at,s,u,ahead) in [(9.38'f32,starboard,0.40'f32,0.25'f32),(10.02'f32,port,0.76'f32,0.3'f32),(10.68'f32,starboard,1.0'f32,0'f32),(12.35'f32,port,1.0'f32,1.3'f32),(14.7'f32,port,1.0'f32,0.2'f32)]:
      let p=on(u)+side*(s.outward*1.25)+way*ahead
      f.pace(s,at,p[0],p[2],yaw,0.48,0.4)
    f.chest=line(mark(t,4,0,0,rest),mark(9.38,2,10,0),mark(10.02,2,-10,0),mark(10.8,4,0,0,rest),mark(11.35,8,0,0,rest),mark(12.0,-22,0,0,rest),mark(12.2,-18,0,0),mark(12.62,50,0,0,rest),mark(13.5,44,0,0,rest),mark(15.4,2,0,0,rest))
    f.head=line(mark(t,-2,0,0,rest),mark(11.3,14,0,0,rest),mark(13.6,-10,0,0,rest),mark(15.4,18,0,0,rest),mark(16.5,-2,0,0,rest))
    for s in RigSide:
      f.guard[s]=line(mark(t,0.3,-2.0,0.9,rest),mark(10.8,0.3,-2.0,0.9,rest),mark(11.35,0.1,-0.8,1.7),mark(12.0,-0.35,2.3,-0.3,rest),mark(12.2,-0.35,2.3,0.2),mark(12.62,-0.3,-1.7,2.1,rest),
        mark(13.5,0.0,-1.7,1.9,rest),mark(15.4,0.4,-2.3,0.5,rest))
    bw=bw.then(f.wants,t,0.5)
    moves.add proc(p:var FightPlan) =
      for s in RigSide:
        p.punch(c.bw,s,12.20,12.66,c.gt.id(chestBody),c.gt.hulls[chestBody].centre+vec3(s.outward*0.4,0.6,0.4),32,1.5e6)
    gtTone.add [tone(9.4,0.35,0.4),tone(10.4,0.5,0.8),tone(12.3,0.5,0.7),tone(12.5,0.15,0),tone(13.6,0,0)]
  let b=roll(17.0,"fight")
  result.cuts.add Cut(take:b,start:launch)

# ------------------------------------------------------------- Reading it back
func cutAt*(m:Bout,t:float32):int =
  for i,c in m.cuts:
    if t>=c.start:result=i
func past*(m:Bout,i:int):float32 =
  ## When a take hands over to the next.
  if i<m.cuts.high:m.cuts[i+1].start else:m.cuts[i].start+m.cuts[i].take.seconds
proc running(m:Bout,t:float32):Carry =
  ## The GT before the solver has it. Until its first stride it slides on its claws.
  let s=max(t-launch,-skidding)
  result=m.run.carryAt(s).flying(vec3(0,0,road(t)-road(launch+s)))
  # The solver bends knees and elbows its own way. Arrive in its first pose.
  const ease=0.22'f32
  if t>launch-ease:
    let first=m.cuts[1].take.carryAt(m.crew.gt,0).flying(vec3(0,0,road(t)-road(launch)))
    let was=result
    result=hands((proc(t:float32):Carry=was),(proc(t:float32):Carry=first),launch-ease,launch)(t)
proc centre*(m:Bout,gt:bool,t:float32):Vec3 =
  let c {.cursor.}=m.cuts[m.cutAt(t)]
  let b {.cursor.}=if gt:m.crew.gt else:m.crew.bw
  if gt and t<launch: # Still a car.
    let p=m.cuts[1].take.centreAt(b,0)
    return vec3(p[0],0.75+(p[1]-0.75)*smoothstep(launch-2.4,launch-1,t),p[2]+road(t)-takeoff)
  c.take.centreAt(b,clamp(t-c.start,0'f32,c.take.seconds))
proc pose*(m:Bout,gt:bool,t:float32):Carry =
  if gt and t<launch:return m.running(t)
  let c {.cursor.}=m.cuts[m.cutAt(t)]
  c.take.carryAt(if gt:m.crew.gt else:m.crew.bw,clamp(t-c.start,0'f32,c.take.seconds))

proc ride*(m:Bout,gt:bool,l:Limb,t:float32):Pose =
  ## The move of one body from standing, for a lens bolted to it.
  let c {.cursor.}=m.cuts[m.cutAt(t)]
  c.take.rideAt((if gt:m.crew.gt else:m.crew.bw).id(l),clamp(t-c.start,0'f32,c.take.seconds))

proc hulls*(m:Bout,gt:bool,t:float32):seq[array[8,Vec3]] =
  let b {.cursor.}=if gt:m.crew.gt else:m.crew.bw
  if gt and t<launch:return b.hullsOf(m.running(t))
  let c {.cursor.}=m.cuts[m.cutAt(t)]
  c.take.hullsAt(b,clamp(t-c.start,0'f32,c.take.seconds))

proc drive*(m:Bout,t:float32):Drive =
  ## The car unfolds on the road, boots first, while the claws take its speed off.
  let open=clamp((t-(launch-strides-braking))/braking,0'f32,1'f32)
  result.beat=if open<1:2.3+2.75*open else:min(9.6'f32,5.05+(t-launch+strides)*2)
  result.travel=90-(road(t)-road(launch))
  result.scale=roadScale+(gtScale-roadScale)*smoothstep(0.2,1,open)
  # Both claws take the weight as soon as the tail swings under. Later than this
  # the car comes apart in the air, over its own sparks.
  result.live=smoothstep(0.13,0.34,open)
  result.car=moveBy(lane,0,road(t)-0.2)*yaw(radians(PI.float32))

func spared*(c:Cut):seq[string]=carNames() ## Too light to break the road.
proc shaken*(m:var Bout) =
  ## Loose armour for every take, read once.
  for c in m.cuts:m.loose.add [c.take.jank(m.crew.bw),(if c.start<launch:Jank() else:c.take.jank(m.crew.gt))]
proc rattle*(a:var Sculpture,m:var Bout,gt:bool,first:int,t:float32) =
  let i=if gt:max(1,m.cutAt(t)) else:m.cutAt(t)
  let c=m.cuts[i]
  a.rattle(first,m.loose[i][ord(gt)],m.plates[ord(gt)],clamp(t-c.start,0'f32,c.take.seconds))
