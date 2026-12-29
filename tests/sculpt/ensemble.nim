## Eye contact must use this frame's head pose, independent of visit order.
import sculpt/[cinema,subtext]

type
  Seat = enum a,b,c
  Mark = enum window,third,second,first

let
  sites:array[Seat,Mount]=[
    root().child("a",moveBy(-0.5,0,0)*yaw(radians(1.61))),
    root().child("b",moveBy(0,0,-0.5)),
    root().child("c",moveBy(0.5,0,0)*yaw(radians(-1.61)))]
  actor=Performer(eyes:[vec3(-0.03,-0.11,0.08),vec3(0.03,-0.11,0.08)])
  roles:array[Seat,Performer]=[actor,actor,actor]
  lanes:array[Seat,SightTrack[Mark]]=[
    sightTrack(second,[(1'f32,window)],travel=0.1),
    sightTrack(third,[]),sightTrack(first,[])]
  players:array[Seat,Mark]=[first,second,third]

var poses:array[Seat,ActingPose]
var marks:array[Mark,Point[World]]
marks[window]=worldPoint(0.1,0.13,0.47)

proc checkAt(t:Tick,weight:float32) =
  var eyes:array[Seat,Point[World]]
  for i in Seat:
    let step=(int64(t) mod 7000).float32*0.000003
    poses[i].body.head=moveBy(0,0.11+i.ord.float32*0.04,step)
    eyes[i]=sites[i].worldPoint(localPoint(0,i.ord.float32*0.04,0.08+step))
  let hit=ensembleTargets(sites,roles,poses,lanes,players,marks,t)
  let expected=eyes[b].rawVec3*(1-weight)+marks[window].rawVec3*weight
  doAssert length(hit[a].rawVec3-expected)<1e-5
  doAssert length(hit[b].rawVec3-eyes[c].rawVec3)<1e-5
  doAssert length(hit[c].rawVec3-eyes[a].rawVec3)<1e-5

checkAt(Tick(98000),1)
checkAt(Tick(32000),0)
checkAt(Tick(50400),0.5)
checkAt(Tick(0),0)
doAssert marks[third].rawVec3==vec3(0,0,0)
var duplicate=players
duplicate[c]=first
try:
  discard ensembleTargets(sites,roles,poses,lanes,duplicate,marks,Tick(0))
  doAssert false
except ValueError:discard
var missing=roles
missing[b]=nil
try:
  discard ensembleTargets(sites,missing,poses,lanes,players,marks,Tick(0))
  doAssert false
except ValueError:discard
echo "PASS three moving actors, prop saccade, seeks and invalid bindings"

block duringTurn:
  let site=sites[a]
  var pose=poses[a]
  pose.body.head=moveBy(0.01,0.09,0.02)*pitch(radians(0.26))*yaw(radians(-0.42))
  let head=site.child("posed",pose.body.head)
  let centre=(actor.eyes[0]+actor.eyes[1])*0.5
  let near=head.worldPoint(Point[Local](centre+vec3(0.07,0.02,0.9)))
  doAssert site.limitGaze(actor,pose,near).rawVec3==near.rawVec3
  for offset in [vec3(-0.31,0.42,0.24),vec3(0.42,0,0.21),vec3(0,-0.55,0.11)]:
    let far=head.worldPoint(Point[Local](centre+offset))
    let target=site.limitGaze(actor,pose,far)
    let local=head.localize(target).rawVec3
    let line=lineTo(centre,local)
    doAssert abs(line.yaw)<=21.001 and abs(line.pitch)<=14.001
    doAssert abs(length(local-centre)-length(offset))<1e-5
  for angle in [0'f32,90,NaN.float32]:
    try:
      discard site.limitGaze(actor,pose,near,vertical=degrees(angle))
      doAssert false
    except ValueError:discard
  try:
    discard site.limitGaze(actor,pose,head.worldPoint(localPoint(0,0,-1)))
    doAssert false
  except ValueError:discard
  echo "PASS head-local gaze limits and unchanged settled looks"
