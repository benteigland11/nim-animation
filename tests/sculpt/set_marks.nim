## One set supplies the actor's waypoints, prop and camera keep-outs.
import std/math
import sculpt/environment
from ../../examples/cafe/pickup import chair,aisle,cup
import ../../examples/outskirts/[principals,passage]
from ../../examples/outskirts/ensemble import builds

type
  Mark=enum entrance,around,corner,drink
  Angle=enum wide
let room=WorldEnvironment[Mark,Angle](keepOuts: @[chair])
for m in entrance..corner:
  room.marks[m]=EnvMark(name: $m,position:Point[World](aisle[ord(m)]),grounded:true)
room.marks[drink]=EnvMark(name:"cup",position:Point[World](cup),facing:worldDirection(0,0,1))
room.setups[wide]=defaultEnvCameraSetup("wide",drink)
room.setups[wide].eye=worldPoint(3.65,1.41,1.18)
doAssert room.validateEnvironment().len==0
let camera=room.setupCameraAt(wide,0)
let config=room.setups[wide]
doAssert camera.fovDeg in 1'f32..170'f32
doAssert abs(camera.apertureM-config.mm*0.001/(2*config.stop))<1e-6

let route=[room.markPos(entrance).rawVec3,room.markPos(around).rawVec3,room.markPos(corner).rawVec3]
let forward=room.markFacing(drink).rawVec3
let facing=arctan2(forward[0],forward[2])
let take=styles[corinDace].planPickup(builds[corinDace],route,room.markPos(drink).rawVec3,
                                     facing,Tick(179520),room.keepOuts)
doAssert take.target==cup
for i in 1..take.approach.stepCount:
  let w=take.pickupBeat(take.approach.landing(i))
  doAssert w.floorGap(room.keepOuts[0])>0
# Put the camera in the same chair and test the setup diagnostic independently.
room.setups[wide].eye=worldPoint(chair.center[0],1.33,chair.center[2])
var caught=false
for issue in room.validateEnvironment():
  if issue.kind=="cameraInKeepOut":caught=true
doAssert caught
echo "PASS shared set marks and chair clearance"
