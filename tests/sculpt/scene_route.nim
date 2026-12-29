## Contact timing and rendered walking poses must agree on the actor clock.
import std/math
import sculpt/staging
import ../../examples/office/morning
import ../../examples/outskirts/[principals,passage]
from ../../examples/outskirts/ensemble import builds

type
  Walker=enum player
  ObjectId=enum stone
  Camera=enum side

func crossing(who:Player,goal:StageMark,mode=RouteMode.inherit):StagePlan[Walker,ObjectId,Camera] =
  let role=StageRole(style:styles[who].withGait(manners[who]),build:builds[who],
    mark:stageMark(vec3(0,0,0),0))
  directScene(Walker,ObjectId,Camera):
    castAt player,role
    resting stone,vec3(1,0,0)
    cutTo side
    if mode==RouteMode.inherit:
      player.walkTo goal
    else:
      player.walkTo goal,mode=mode
    pauseFor 0.08

proc check[A,P,V](s:StagePlan[A,P,V],a:A,start,stop:Tick,goal:Vec3,forward:Vec3) =
  var held:array[2,array[2,bool]]
  var anchors:array[2,array[2,Vec3]]
  var last:Vec3
  var slip,highestPitch,lowestPitch,drive,peak,back:float32
  var touchdowns,events:int
  var swinging:array[2,bool]
  let style=s.stageRoleAt(a).style
  for n in countup(int64(start),int64(stop),100'i64):
    let w=s.stageAt(a,Tick(n)).body
    let p=apply(w.placement,Point[Local](w.gait.pelvis)).rawVec3
    if n>int64(start):
      peak=max(peak,length(p-last)*480)
      back=min(back,dot(p-last,forward)*480)
    last=p
    drive=max(drive,w.supportDrive)
    for i,leg in w.gait.legs:
      highestPitch=max(highestPitch,leg.pitch)
      lowestPitch=min(lowestPitch,leg.pitch)
      doAssert abs(length(leg.knee-leg.hip)-style.thigh)<1e-5
      doAssert abs(length(leg.ankle-leg.knee)-style.shin)<1e-5
      if leg.heelDown and swinging[i]:inc touchdowns
      swinging[i]=not leg.heelDown and not leg.toeDown
      let mount=w.placement*leg.footMount(i==1)
      for j,z in [-heelReach,toeReach]:
        let point=apply(mount,localPoint(0,-ankleHeight,z)).rawVec3
        let down=if j==0:leg.heelDown else:leg.toeDown
        doAssert point[1] >= -0.00001
        if down:
          if not held[i][j]:anchors[i][j]=point
          slip=max(slip,length(anchors[i][j]-point))
        held[i][j]=down
  for h in s.contacts:
    if h.id!="sole" or int64(h.at) notin int64(start)..int64(stop):continue
    inc events
    let w=s.stageAt(a,h.at).body
    var closest=Inf.float32
    for i,leg in w.gait.legs:
      if not leg.heelDown:continue
      let mount=w.placement*leg.footMount(i==1)
      for z in [-heelReach,0'f32]:
        let point=apply(mount,localPoint(0,-ankleHeight,z)).rawVec3
        closest=min(closest,length(point-h.point))
    doAssert closest<0.00001
  echo a," events ",events," strikes ",touchdowns," slip mm ",slip*1000,
    " pitch ",lowestPitch,"..",highestPitch," drive ",drive," speed ",back,"..",peak
  doAssert peak<1.65 and back > -0.06
  doAssert events==touchdowns and events>3
  doAssert slip<0.00001 and drive>0.9 and highestPitch>0.5 and lowestPitch < -0.12
  let endPose=s.stageAt(a,stop).body
  doAssert length(endPose.placement.translationPart-goal)<0.00001
  doAssert endPose.gait.legs[0].planted and endPose.gait.legs[1].planted

proc checkWidth[A,P,V](s:StagePlan[A,P,V],a:A,start,stop:Tick,lateral:Vec3) =
  # Compare successive heel strikes perpendicular to the route. The two
  # final contacts deliberately open back out to the standing pose.
  let style=s.stageRoleAt(a).style
  var heels:seq[float32]
  for e in s.contacts:
    if e.id=="sole" and int64(e.at) in int64(start)..int64(stop):
      heels.add dot(e.point,lateral)
  doAssert heels.len>=5
  var sumWidth=0'f32
  for i in 1..heels.high-2:
    let separation=abs(heels[i]-heels[i-1])
    sumWidth+=separation
    let spacing=separation/style.stageScale+2*heelReach*sin(footSplay)
    doAssert abs(spacing-max(0.12'f32,style.stepWidth))<0.009
  # The dress shoes turn out, so test the actual upper and sole vertices
  # throughout each pass. Positive horizontal separation rules out contact.
  var wardrobe:Sculpture
  let leather=enamel(vec3(0.04,0.03,0.02))
  wardrobe.addFootwear(root(),s.stageAt(a,start).body,leather,leather,leather,exposed=true)
  doAssert wardrobe.pieces.len==4
  var gap=Inf.float32
  for n in countup(int64(start),int64(stop),100'i64):
    let w=s.stageAt(a,Tick(n)).body
    var inner=[-Inf.float32,Inf.float32]
    for i,leg in w.gait.legs:
      let mount=leg.footMount(i==1)
      # addFootwear emits one rigid upper and sole per Oxford.
      for part in 0..1:
        for v in wardrobe.pieces[i*2+part].mesh.vertices:
          let x=apply(mount,v).rawVec3[0]
          if i==0:inner[0]=max(inner[0],x)
          else:inner[1]=min(inner[1],x)
    gap=min(gap,inner[1]-inner[0])
  echo a," mean moving heel spacing ",1000*sumWidth/(heels.len-3).float32,
    " mm, minimum lateral shoe clearance ",gap*1000*style.stageScale," mm"
  doAssert gap>0

let goal=stageMark(vec3(0,0,2.5),0)
for who in [edrinVale,corinDace]:
  let take=crossing(who,goal)
  take.check(player,Tick(0),take.stageDuration,goal.floor,vec3(0,0,1))
  take.checkWidth(player,Tick(0),take.stageDuration,vec3(1,0,0))
let control=crossing(edrinVale,goal,RouteMode.marked)
for n in countup(0'i64,int64(control.stageDuration),500'i64):
  for leg in control.stageAt(player,Tick(n)).body.gait.legs:doAssert leg.pitch==0

let office=morning()
office.check(Vale,office.beatAt("lift"),office.beatAt("glint"),windowCentre.floor,vec3(0,0,-1))
let straight=morning(aroundDesk=false)
straight.checkWidth(Vale,straight.beatAt("lift"),straight.beatAt("glint"),vec3(-1,0,0))
# Keep the passing leg low on a short indoor stride. Include roll about
# the toe in the measurement, not just the height of the sole target.
proc swingRange[A,P,V](s:StagePlan[A,P,V],a:A,start,stop:Tick):tuple[rise,bend:float32] =
  let scale=s.stageRoleAt(a).style.stageScale
  for n in countup(int64(start),int64(stop),100'i64):
    for leg in s.stageAt(a,Tick(n)).body.gait.legs:
      let thigh=unit(leg.knee-leg.hip)
      let shin=unit(leg.ankle-leg.knee)
      result.bend=max(result.bend,arccos(clamp(dot(thigh,shin),-1'f32,1'f32)))
      result.rise=max(result.rise,scale*(leg.ankle[1]-ankleHeight))

let easy=office.swingRange(Vale,office.beatAt("lift"),office.beatAt("glint"))
let free=crossing(edrinVale,goal)
let longStep=free.swingRange(player,Tick(0),free.stageDuration)
echo "Office and free stride peak ankle rise (mm) ",easy.rise*1000," ",longStep.rise*1000,
     " knee flexion (degrees) ",radToDeg(easy.bend)," ",radToDeg(longStep.bend)
doAssert easy.rise in 0.08'f32..0.125'f32 and easy.rise+0.015<longStep.rise
doAssert easy.bend<degToRad(67'f32) and easy.bend<longStep.bend
echo "PASS both scene directions, rolling contact, cue points and marked control"

# Short moves and zero-distance pivots still join the exact resting pose.
for dest in [stageMark(vec3(0.13,0,0),-0.70),stageMark(vec3(0,0,0),1.4)]:
  let turn=crossing(edrinVale,dest)
  let endTick=int64(turn.stageDuration)-3840
  let stop=turn.stageAt(player,Tick(endTick)).body
  let before=turn.stageAt(player,Tick(endTick-1)).body
  for i in 0..1:
    let a=apply(before.placement,Point[Local](before.gait.legs[i].ankle))
    let b=apply(stop.placement,Point[Local](stop.gait.legs[i].ankle))
    doAssert length(a.rawVec3-b.rawVec3)<0.00001
  doAssert length(stop.placement.translationPart-dest.floor)<0.00001

let style=styles[edrinVale]
try:
  discard sceneRoute(style,builds[edrinVale],vec3(0,0,0),goal.floor,0,0,Tick(0),
    [KeepOut(name:"chair",center:vec3(0,0,1.25),radius:0.18)])
  doAssert false
except ValueError as e:
  doAssert e.msg=="Route clips chair"

# Partial renders start a fresh history while the later cuts stay on the
# original performance clock. The reference study still has its old timing.
proc lensFor(v:Angle):Composition =
  result=proc(t:Tick):Exposure=composeShot(t,worldPoint(0,1,-1),worldPoint(0,1,0))
let start=office.beatAt("lift")
let full=office.stageEdit(lensFor)
let excerpt=office.stageEdit(lensFor,start)
for n in countup(int64(start),int64(office.stageDuration),2000'i64):
  doAssert full.cameraAt(Tick(n)).name==excerpt.cameraAt(Tick(n)).name
let study=morning(route=RouteMode.marked)
doAssert int64(study.stageDuration)==1705113
echo "PASS turns, short move, obstacle, cut replay and marked timing"
