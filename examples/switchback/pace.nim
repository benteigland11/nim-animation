## Road-only rehearsal. Match Apex's opening acceleration on the same clock.
import std/[math,strutils]
import ./rig
from ../crossing/stunt import racingAt,actionPace
func run(t:float32):DriveState =
  result=racingAt(t)
  result.distance-=racingAt(0).distance
  result.offset-=racingAt(0).offset
var peak=0'f32
for i in 0..240:
  let t=i.float32/48
  let car=run(t)
  peak=max(peak,hypot(car.speed,car.sideSpeed))
  if i mod 24==0:
    var model:Sculpture
    model.roadCoupe(root().child("rival",rx(0)),t,run)
    var tires=0
    for piece in model.pieces:
      if piece.id.string.endsWith("/spin/tire"):
        inc tires
        var low=Inf.float32
        for v in piece.mesh.vertices:low=min(low,piece.toWorld.apply(v).rawVec3[1])
        doAssert abs(low)<0.001
    doAssert tires==4
when actionPace:doAssert peak>52.7 and peak<53
echo "Peak prescribed road speed ",peak," m/s, ",peak*2.236936," mph"
