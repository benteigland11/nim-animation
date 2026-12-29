import sculpt/[cinema,procession,grasp,filmmaking]
import ../../examples/outskirts/[last_light,passage,signal_terrace]

static:
  doAssert edit.cuts == @[0,62,107,162,234,303,380,493,600]
  doAssert edit.angles.len == page.shotLines.len
  doAssert not compiles(block:
    const bad = carrySphere(1.12))
  doAssert not compiles(block:
    const bad = carrySphere(0.8,radius=metres(0.07)))

doAssert reply(16)==0 and reply(17.6)==1 and reply(18.5)==0 and reply(19)==1
let rig=lighthouseRig(164)
var peak=0'f32
for n in [0,129,137,145,149,153,157,161,163]:
  let t=Tick(n*2000)
  let frame=rig.actor.handAnchors(t)
  for left in [true,false]:
    for r in [0.034'f32,0.036,0.038]:
      let grip=carrySphere(1,left,metres(r))
      let center=grip.sphereCenter(frame,0.25)
      let local=apply(inverse(frame.wristMount(left,0.25)).value,Point[Local](center))
      doAssert length(apply(ballSocket(metres(r)),local).rawVec3)<1e-5
      doAssert center==carrySphere(0,left,metres(r)).sphereCenter(frame,0.25)
  let light=rig.lightPosition(t)
  let palm=carrySphere(1).sphereCenter(frame)
  if n<135:doAssert light==dock
  if n in 129..145:doAssert length(palm-dock)<0.004
  if n>=149:
    doAssert length(light-palm)<1e-6
    doAssert light[1]>=dock[1]-0.001
    peak=max(peak,light[1]-dock[1])
doAssert peak>0.06
echo "PASS both skeletal sockets, grip radii, dock alignment, lift, reply and 600-frame edit"

# The final portrait crosses atan2's wrap at the back of the skydome.
for y in [-0.12'f32,0.025,0.13]:
  let a=dusk(worldPoint(0,0,0),worldDirection(-1e-6,y,-1),Tick(1100000))
  let b=dusk(worldPoint(0,0,0),worldDirection(1e-6,y,-1),Tick(1100000))
  doAssert length(a-b)<0.001
