import std/[math,os,tempfiles]
import sculpt/[compose,ragdoll,motorist]

let dir=createTempDir("motorist","")

# It stops on its mark, facing the way it was going, on tyres that had to work for it.
let first=pullsUp("first",Body.sedan,dir,0.5,vec3(-2,0,-40),0,15,vec3(-2,0,0),0,sees=0.4)
doAssert first.moves and first.name=="first"
doAssert length(first.rests.translationPart-vec3(-2,first.rests.translationPart[1],0))<0.8
doAssert length(first.speed(0.2))>14 and length(first.speed(20))<0.01
doAssert first.braking(3) and not first.braking(0.6)
doAssert first.rolledAt(20)>24 and first.rolledAt(20)<44,$first.rolledAt(20) # Less than it went, by what it skidded.
var worst=0'f32
for k in 0..80:
  for w in 0..3:worst=max(worst,first.tyreOf(k.float32*0.05,w).load)
doAssert worst>1000

# The one behind runs into it if it comes in too fast, and not if it never moves.
let rammer=drivesOn("rammer",Body.van,dir,0,vec3(-2,0,-70),0,20,[(0'f32,vec3(-2,0,200))],seconds=6)
let hit=rammer.meet(first,0,6)
doAssert hit>1 and hit<5
let parked=stands("parked",Body.suv,9,0,180)
doAssert not parked.moves and rammer.meet(parked,0,6)>=6
doAssert not parked.rests.overlaps(parked.body.hardPart,first.rests,first.body.hardPart)

# A crash of their own takes over from the driving, without a jump.
var (a,b)=(first,rammer)
var p=ragdollPlan(2)
for c in [a,b]:p.enters(c,c.at(hit),c.speed(hit))
let crash=p.bake(dir/"crash")
let before=b.at(hit-0.001).translationPart
a.given(crash,hit)
b.given(crash,hit)
doAssert length(b.at(hit+0.001).translationPart-before)<0.2
doAssert crash.touched("first")<0.2 and crash.touched("nobody")==1e6
doAssert a.rests.translationPart[2]>first.rests.translationPart[2]+0.3 # Shunted.

# Far from the road the solver has, a car is left out and cannot fall off it.
var road=ragdollPlan(1)
road.park(Street(cars: @[parked,stands("edge",Body.sedan,40,0,0),stands("beyond",Body.sedan,0,90,0)]),reach=[-60'f32,60'f32],wide=30)
doAssert road.masses.len==1 and road.masses[0].name=="parked"

# Nobody touches it, so it does not tremble.
var idle=parked
let quiet=road.bake(dir/"quiet")
idle.settle([(quiet,0'f32,1e6'f32)])
doAssert idle.standing(0.5) and idle.still.len==1 and idle.still[0].at.translationPart==parked.rests.translationPart

# Something takes hold of a parked car and walks off with it.
var held=stands("held",Body.van,3,10,0)
held.carried(2,3,proc(t:float32):Pose=moveBy(0,0,(t-2)*4)*parked.rests)
doAssert held.at(1).translationPart==held.at(0).translationPart
doAssert abs(held.at(2.5).translationPart[2]-parked.rests.translationPart[2]-2)<1e-3
removeDir(dir)
echo "motorist ok"
