import std/[os,strutils,sets]
import sculpt/loadbank
import ../../examples/breakwater/[machine,loose_sand,armor,powerclock]

const fingers=loadBank([0'f32,0.016,0.048],0.13,0.48,0.047,75,2.8,5200)
static:
  doAssert not compiles(block:
    const invalid=loadBank([-0.01'f32],0.13,0.48,0.047,75,2.8,5200)
    discard invalid)
proc press(t:Tick):array[3,float32] =
  if t.int64 in 4800..24000:result=[0.045'f32,0.045,0.045]
let replay=fingers.bakeLoad(Tick(48000),press)
let held=replay.strokeAt(Tick(23000))
doAssert held[0]>held[1] and held[1]>0 and held[2]==0
doAssert replay.strokeAt(Tick(4900))[0]<held[0]
doAssert replay.strokeAt(Tick(24001))[0]>held[0]*0.95
doAssert replay.strokeAt(Tick(48000))[0]<0.001
doAssert replay.strokeAt(Tick(23000))==held
doAssert replay.strokeAt(Tick(-500))[0]==0
echo "PASS independent clearance, inertia, recovery and random seek"

let path=getEnv("BREAKWATER_TAKE")
if path.len>0:
  let rig=machine.machine.readRigid(path).onSand()
  let fixed=rig.base.onSand(locked=true)
  var moved:HashSet[string]
  var first:array[4,int]
  for k in 840..1120:
    let p=rig.inSand(Tick(k*200))
    for i,v in p.sides[starboard].fingerLoad:
      if v>0.06 and first[i]==0:first[i]=k
  for f in [87,90,96,103,108,115,154,167,206,225,240,246]:
    let tick=Tick(f*2000)
    let pose=rig.inSand(tick)
    let unloaded=fixed.inSand(tick)
    var active,control:Sculpture
    let source=int64(mechanismTick(tick)).float32/2000
    active.dress(pose,source,rigFrame(tick))
    control.dress(unloaded,source,rigFrame(tick))
    doAssert active.pieces.len==control.pieces.len
    for i,part in active.pieces:
      let name=string(part.id)
      if "/claw/" notin name and "/boot/" notin name:continue
      doAssert name==string(control.pieces[i].id)
      for probe in [localPoint(0,0,0),localPoint(0.04,0.05,0.02)]:
        let a=part.toWorld.apply(probe).rawVec3
        let b=control.pieces[i].toWorld.apply(probe).rawVec3
        if length(a-b)>0.001:moved.incl(name[0..<name.rfind('/')])
  echo "First finger responses (240 Hz) ",first
  echo moved.len," distinct mounted groups changed vs identical pose with rockers locked"
  doAssert min(first)>0 and max(first)-min(first)>=3
  for i in 0..3:
    doAssert "/rescue/starboard/claw/metacarpal/guide" & $i & "/rack" in moved
    for j in 0..2:
      doAssert "/rescue/starboard/claw/digit" & $i & "/link" & $j & "/fulcrum/rocker/catch" in moved
  for side in ["port","starboard"]:
    for i in -2..2:doAssert "/rescue/" & side & "/boot/cap" & $i & "/ratchet" in moved
  doAssert "/rescue/starboard/claw/metacarpal/equalizer/connectingRod" in moved
