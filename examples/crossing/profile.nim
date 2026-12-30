## Sample the road and shutter clocks separately. Metres, seconds, mph.
import std/[os, math, strformat, json]
import sculpt/compose
import ./[coverage,stunt]
import ../breakwater/[machine,loose_sand,blocking]
let take=machine.machine.readRigid(paramStr(1)).onSand()
if paramCount()>1:
  var edit=timeline.actionManifest
  edit["fingers"] = %fist
  writeFile(paramStr(2),pretty(edit))
const
  firstFly=chase.sightline.frame
  pastFly=chase.landing.frame
  apexFrame=chase.launch.frame+missFrames div 2
  # Central ramp rate after the two smooth transitions.
  centerRate=(48-18).float32/(missFrames-18).float32
  mph=2.2369363'f32
var peak,exitSpeed,first,fast:float32
echo "frame,edit_s,gt_road_mph,gt_screen_longitudinal_mph,gt_road_accel_mps2,truck_road_mph,truck_x_m,truck_y_m,truck_z_m,mechanism_frame,palm_x_m,palm_y_m,palm_z_m,gt_z_m,eye_x_m,eye_y_m,eye_z_m,skip_s,source_s"
for i in 0..<timeline.actionEnd.frame:
  let screen=timeline.actionTick(i)
  let s=timeline.sourceSeconds(screen)
  if i>0:doAssert s>timeline.sourceSeconds(timeline.actionTick(i-1))
  proc distance(delta:int):float32 =
    let tick=int64(screen)+delta
    # Extend the opening approach for the centered velocity sample.
    gtPoint(if tick<0:tick.float32/48000 else:timeline.sourceSeconds(Tick(tick)))[2]
  let g=racingAt(s)
  let (p,f,_)=take.poseTruck(s)
  let r=escapeAt(s)
  let v=hypot(g.speed,g.sideSpeed)
  let shown=if i==chase.seal.frame:g.speed else:abs(distance(-240)-distance(240))*100
  let truck=if s<12:p.roadState.speed+leadIn(s).speed else:hypot(r.speed,r.sideSpeed)
  let accel=hypot(g.accel,g.sideAccel)
  peak=max(peak,accel)
  if i==pastFly-1:exitSpeed=v
  if i<chase.approach.frame:first=max(first,v)
  if i>=chase.seal.frame:fast=max(fast,truck)
  if i in firstFly..<pastFly:doAssert timeline.actionAt(screen).angle==flyover
  if i==apexFrame:
    doAssert abs(shown-v*0.617*centerRate)<0.07
    doAssert abs(p.body.cols[2][0])>0.5
  if i==chase.miss.frame+36:doAssert p.body.cols[2][2]< -0.99
  if i==pastFly+103:doAssert f==0
  if i>=chase.seal.frame:doAssert gtPoint(s)[2]<p.body.translationPart[2]
  let c=timeline.actionAt(screen).angle.frameAt(screen,take)
  let root=p.body.translationPart
  let palm=p.pos(p.sides[starboard].fist)
  echo &"{i},{i.float32/timeline.actionFps.float32:.4f},{v*mph:.2f},{shown*mph:.2f},{accel:.2f},{truck*mph:.2f},{root[0]:.2f},{root[1]:.3f},{root[2]:.2f},{f:.2f},{palm[0]:.2f},{palm[1]:.2f},{palm[2]:.2f},{gtPoint(s)[2]:.2f},{c.eye.rawVec3[0]:.2f},{c.eye.rawVec3[1]:.2f},{c.eye.rawVec3[2]:.2f},{timeSkip(s):.2f},{s:.6f}"
stderr.writeLine &"GT opening peak {first*mph:.2f} mph, last visible {exitSpeed*mph:.2f} mph, peak road acceleration {peak:.2f} m/s². Rescue exit {fast*mph:.2f} mph"
doAssert peak<8
