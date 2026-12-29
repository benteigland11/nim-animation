import std/math
import sculpt/pursuit
const move = [roadChange(1,2,6,3),roadChange(4,3,-6,-3)]
static:
  doAssert move[0].peakDemand < 7
  doAssert not compiles(block:
    const bad=roadChange(0,0,1)
    discard bad)
let a=move.driveAt(0,12)
let b=move.driveAt(3,12)
let c=move.driveAt(7,12)
doAssert a.offset==0 and a.speed==12 and a.distance==0
doAssert b.distance==42 and b.speed==18 and b.offset==3 and b.sideAccel==0
doAssert c.distance==105 and c.speed==12 and c.offset==0 and c.sideSpeed==0
doAssert move.driveAt(1.2,12).steeringAngle(2.61)>0
doAssert move.driveAt(2.8,12).steeringAngle(2.61)<0
doAssert move.driveAt(2,12).heading>0 and b.heading==0
doAssert move.driveAt(0,0).steeringAngle(3)==0
for i in 1..839:
  let t=i.float32/120
  let s=move.driveAt(t,12)
  let before=move.driveAt(t-0.005,12)
  let after=move.driveAt(t+0.005,12)
  doAssert abs((after.distance-before.distance)*100-s.speed)<0.004
  doAssert abs((after.offset-before.offset)*100-s.sideSpeed)<0.002
  doAssert hypot(s.accel,s.sideAccel)<=move[0].peakDemand
echo "Throttle, turning, grip and distance checks passed"
const heavy=powerRun(1.62,22.352,25)
static:
  doAssert not compiles(block:
    const impossible=powerRun(1,30,10)
    discard impossible)
doAssert heavy.driveAt(-1).distance==0
doAssert abs(heavy.driveAt(25).speed-22.352)<0.0001
for i in 1..600:
  let t=i.float32/24
  let s=heavy.driveAt(t)
  let v=(heavy.driveAt(t+0.01).distance-heavy.driveAt(t-0.01).distance)/0.02
  doAssert abs(v-s.speed)<0.007 and s.accel<=1.621
echo "Power-limited launch calibrated to 50 mph in 25 s"
