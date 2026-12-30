## With build/rigid/drive present it drives, and holds the car to what tyres can do.
import std/[math,os,tempfiles,strformat]
import sculpt/[compose,brawl,roadcar]

const baker="build/rigid/drive"
func coupe(grip=1.1'f32):DrivePlan=roadCar(1500,vec3(1.9,1.1,4.6),2.7,1.62,0.34,grip)
proc legal(c:DrivenCar,past:float32,grip=1.1'f32,wheelbase=2.7'f32,length=4.6'f32) =
  let bad=illegalMoves((proc(t:float32):Pose=c.at(t)),0,past,grip,wheelbase,length)
  for b in bad:echo "  at ",b.t," s ",b.what
  doAssert bad.len==0
func level(c:DrivenCar,t:float32):float32=(let v=c.velocity(t);hypot(v[0],v[2]))

# The check on its own. A pivot on the spot in half a second is what no car can do.
func turnedIn(seconds:float32):proc(t:float32):Pose =
  result=proc(t:float32):Pose=moveBy(0,0,3*t)*spin(0,170*smoothstep(0,seconds,t),0)
doAssert illegalMoves(turnedIn(0.55),0,1,grip=1.9).len>0
doAssert illegalMoves(proc(t:float32):Pose=moveBy(0,0,12.5*t*t),0,1).len>0 # 25 m/s2 off the line.
doAssert illegalMoves(proc(t:float32):Pose=moveBy(0,0,20*t),0,1).len==0

block stands: # Two wheels come down out of the body and go back two metres on the road.
  func wheel(t,side:float32):Vec3=vec3(side,0.6*(1-smoothstep(0,0.4,t)),-2*smoothstep(0.3,1,t))
  let p=planted((proc(t:float32):seq[Vec3]= @[wheel(t,-1),wheel(t,1)]),0,1.2,vec3(0,0,1))
  doAssert p.at(0)==0 and p.at(-1)==0 and abs(p.at(1.2)-2)<0.06 and p.at(9)==p.at(1.2)
  for i in 40..120: # On the road they stay where they are, because the body goes instead.
    let t=i.float32/100
    doAssert abs(wheel(t,1)[2]+p.at(t)-(wheel(0.4,1)[2]+p.at(0.4)))<0.005
  # Nothing that stays in the air moves it.
  doAssert planted((proc(t:float32):seq[Vec3]= @[vec3(0,1,-3*t)]),0,1,vec3(0,0,1)).at(1)==0

proc run() =
  let folder=createTempDir("sculpt-roadcar-","")
  defer:removeDir(folder)
  block launch: # Straight, no faster than its driven tyres can push it.
    var p=coupe()
    p.seconds=3
    p.starts(vec3(0,0,0),0)
    p.looks(0,vec3(0,0,400))
    p.drives(0,throttle=1)
    let c=p.bake(folder/"launch",baker)
    echo &"launch {c.level(1):.1f} m/s after one second, {c.level(3):.1f} after three"
    doAssert c.level(1)>4 and c.level(1)<1.1*9.81
    doAssert abs(c.at(3).translationPart[0])<0.05
    c.legal(3)
    doAssert c.at(1.0).aim(vec3(0,0,1))[1]>0.002 # Its nose lifts.
  block stops: # Locked wheels hold rather less than rolling ones do at their best.
    var p=coupe()
    p.seconds=7
    p.starts(vec3(0,0,0),90,vec3(30,0,0))
    p.looks(0,vec3(900,0,0))
    p.drives(0,brake=1)
    let c=p.bake(folder/"stops",baker)
    let far=c.at(7).translationPart[0]
    echo &"stops from 30 m/s in {far:.0f} m"
    doAssert far>30*30/(2*1.1*9.81)*0.9 and far<85 and c.level(7)<0.1
  block corner: # Turned hard at speed it takes a wide arc and stays on its line.
    var p=coupe()
    p.seconds=4
    p.starts(vec3(0,0,0),0,vec3(0,0,20))
    p.looks(0,vec3(60,0,30))
    p.drives(0,throttle=0.3)
    let c=p.bake(folder/"corner",baker)
    var tightest=1e9'f32
    for i in 10..150:
      let t=i.float32/60
      if abs(c.whirl(t))>4:tightest=min(tightest,c.level(t)/(abs(c.whirl(t))*PI.float32/180))
    echo &"tightest turn {tightest:.0f} m at 20 m/s"
    doAssert tightest>20*20/(1.1*9.81)*0.7
    doAssert c.at(2.5).translationPart[0]>5
    c.legal(4)
  block reversed: # Thrown backwards with the tyres spinning forwards: it slides, bites and goes.
    var p=roadCar(18000,vec3(2.3,1.3,5.5),3.23,1.93,0.42,1.9,allWheels=true)
    p.seconds=1.6
    p.starts(vec3(0,0,0),0,vec3(0,0,-6))
    p.looks(0,vec3(0.6,0,30))
    p.drives(0,throttle=1,burn=7)
    p.drives(0.35,throttle=1,burn=1)
    let c=p.bake(folder/"reversed",baker)
    var back=0'f32
    for i in 0..96:back=min(back,c.at(i.float32/60).translationPart[2])
    echo &"slides back {-back:.2f} m, then {c.level(1.6):.1f} m/s forwards; wheelspin {c.tyre(0.2,2).scrub:.1f} m/s"
    doAssert back< -0.7 and back> -3 and c.velocity(1.6)[2]>12
    doAssert c.tyre(0.2,2).scrub>4 and c.tyre(1.5,2).scrub<6
    c.legal(1.6,1.9,3.23,5.5)
    # Reading it again needs no simulator, and a changed plan is not mistaken for it.
    doAssert p.bake(folder/"reversed","missing").at(1).translationPart==c.at(1).translationPart
  block about: # Pointed the wrong way, it lights up the back tyres and swings its tail round.
    var p=roadCar(18000,vec3(2.3,1.3,5.5),3.23,1.93,0.42,1.9,allWheels=true)
    p.seconds=3
    p.lock=55
    p.starts(vec3(0,0,0),0,vec3(1.4,0,2.4))
    p.looks(0,vec3(12,0,-3))
    p.looks(1.1,vec3(2,0,-14))
    p.drives(0,throttle=1,burn=16,swing=0.001)
    p.drives(1.8,throttle=1)
    let c=p.bake(folder/"about",baker)
    var smoke=0'f32
    for i in 0..60:smoke=max(smoke,c.tyre(i.float32/30,2).scrub)
    echo &"about turn: heading {c.heading(2.2):.0f} after 2.2 s, {c.level(2.2):.1f} m/s, wheelspin {smoke:.1f} m/s"
    doAssert abs(c.heading(2.2))>140 and abs(c.heading(0.5))<60 # Round, and not at once.
    doAssert smoke>4 and c.velocity(2.6)[2]< -6
    c.legal(2.8,1.9,3.23,5.5)
    doAssert readDrive(folder/"about").plan.heading==0
  block faces: # Off the mark backwards, and going the other way without ever stopping.
    for left in [true,false]:
      var p=roadCar(18000,vec3(2.3,1.3,5.5),3.23,1.93,0.42,1.9,allWheels=true)
      p.seconds=3.5
      p.lock=55
      p.starts(vec3(0,0,0),0)
      p.jTurn(0,left,vec3(0,0,-90))
      let c=p.bake(folder/("faces" & $ord(left)),baker)
      echo &"J-turn: {c.velocity(0.9)[2]:.1f} m/s backwards, heading {c.heading(1.8):.0f} at 1.8 s and {c.heading(2.6):.0f} at 2.6"
      doAssert abs(c.heading(0.9))<12 and c.velocity(0.9)[2]< -9 # Straight back at first.
      doAssert (c.heading(1.6)>20)==left                       # Round the way he was asked.
      doAssert abs(c.heading(2.8))>150 and c.velocity(3.2)[2]< -12
      for i in 60..210:doAssert c.level(i.float32/60)>2
      c.legal(3.4,1.9,3.23,5.5)
  echo "roadcar ok"
if fileExists(baker):run()
else:echo "roadcar: build/rigid/drive is not built, checked the rules only"
