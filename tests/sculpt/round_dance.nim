## Compare toe pivots, flat ankles and heading in world space, including the spot turn.
from std/math import hypot
import sculpt/rounddance

static:
  doAssert not compiles(block:
    const bad=roundDance(1.4,0,0.33,18,13,1))
  doAssert not compiles(block:
    const bad=danceLanding(overlap=0.5))
  doAssert not compiles(block:
    const bad=roundDance(1.4,0,0.33,18,13,5,default(DanceLanding)))

proc check(dance:RoundDance,style:WalkStyle,last:int64) =
  var held,flat:array[2,bool]
  var anchors,axes,ankles,prevToes:array[2,Vec3]
  var slip,twist,reach,impact,heelSpeed:float32
  var prevHeels:array[2,float32]
  var contacts,settled,rollingOff,sharing:int
  var previousLoad=1'f32
  var maxTransfer=0'f32
  for k in 0..last div 200:
    let t=Tick(k*200)
    let beat=dance.danceBeat(style,t)
    let root=beat.placement
    doAssert abs(beat.gait.legs[0].support+beat.gait.legs[1].support-1)<1e-5
    let load=beat.gait.legs[0].support
    maxTransfer=max(maxTransfer,abs(load-previousLoad))
    previousLoad=load
    if beat.gait.legs[0].support>0 and beat.gait.legs[1].support>0:inc sharing
    for i,leg in beat.gait.legs:
      let ankle=apply(root,Point[Local](leg.ankle)).rawVec3
      let axis=apply(root*yaw(radians(leg.heading)),localOffset(0,0,1)).rawVec3
      let shoe=root*leg.footMount(i==1)
      let toe=apply(shoe,localPoint(0,-ankleHeight,toeReach)).rawVec3
      let heel=apply(shoe,localPoint(0,-ankleHeight,-heelReach)).rawVec3
      doAssert toe[1] >= -1e-6 and heel[1] >= -1e-6
      reach=max(reach,ankle[1])
      if leg.support>0:doAssert leg.toeDown
      if leg.toeDown:
        doAssert abs(toe[1])<1e-6
        if not held[i]:
          anchors[i]=toe
          axes[i]=axis
          if k>0:
            inc contacts
            doAssert heel[1]>0.015
            impact=max(impact,240*length(toe-prevToes[i]))
        slip=max(slip,length(toe-anchors[i]))
        twist=max(twist,length(axis-axes[i]))
      if leg.planted:
        if not flat[i]:
          ankles[i]=ankle
          if k>0:
            inc settled
            heelSpeed=max(heelSpeed,240*abs(prevHeels[i]-heel[1]))
        slip=max(slip,length(ankle-ankles[i]))
      elif flat[i]:
        doAssert leg.toeDown and leg.support>0
        inc rollingOff
      held[i]=leg.toeDown
      flat[i]=leg.planted
      prevToes[i]=toe
      prevHeels[i]=heel[1]
  echo contacts," plants, max drift mm ",1000*slip," heading error ",twist,
    ", max contact speed m/s toe ",impact," heel ",heelSpeed," shared ticks ",sharing
  doAssert contacts>=20 and slip<0.00001 and twist<0.00001 and reach>0.18
  doAssert settled==contacts and rollingOff==contacts
  doAssert impact<0.5 and heelSpeed<0.25
  doAssert sharing>last div 200 div 7 and maxTransfer<0.15
  doAssert length(dance.centreAt(Tick(0))-dance.centreAt(Tick(last)))<1e-5

check(roundDance(1.44,0.86,1'f32/3,18,13,6),walkStyle(0.505,0.14,0.195,0.024),384000)
check(roundDance(1.25,0.15,0.4,16,5,5,danceLanding(0.24,0.058,0.16)),walkStyle(0.48,0.38,0.18,0.03,scale=0.95),403200)

# Rehearse the turn with another performer. The belt must stay sewn onto the
# same waist while the hem lags the pivot. Seek back after release as at a cut.
import sculpt/fittedcast
import ../../examples/outskirts/womenswear
proc checkPhrase() =
  # The same ten-second clock, fit and beats as the sunrise cut.
  const dance=roundDance(1.44,0.86,10'f32/24,18,13,6)
  let form=forms[Woman.miraSen]
  let style=form.style
  check(dance,style,480000)
  func at(frame:int):WalkBeat=dance.danceBeat(style,Tick(frame*2000))
  var dy,change:float32
  for f in 2..239:
    let y=at(f).gait.pelvis[1]
    let prev=at(f-1).gait.pelvis[1]
    dy=max(dy,abs(y-prev))
    change=max(change,abs(y-2*prev+at(f-2).gait.pelvis[1]))
  echo "Peak pelvis travel and second difference per frame in mm ",dy*1000," ",change*1000
  doAssert dy<0.028 and change<0.015
  # Compare the rising and falling edges of the palm opening with
  # upper-arm motion across the entire phrase, including both reversals.
  for side in 0..1:
    var rising,falling:int
    for f in 6..238:
      let prev=at(f-1)
      let now=at(f)
      let open=now.greeting[side]-prev.greeting[side]
      if abs(open)<0.003:continue
      let lead=at(f-4).stance.arms[side].outward-at(f-5).stance.arms[side].outward
      doAssert open*lead>0
      if open>0:inc rising
      else:inc falling
    doAssert rising>20 and falling>20
    echo "Delayed palm on side ",side," opening and closing frames ",rising," ",falling
  let glide=at(20)
  doAssert glide.gait.legs[1].support==0
  doAssert glide.gait.legs[1].ankle[1]>glide.gait.legs[0].ankle[1]+0.14
  for f in [100,210]:
    let pose=at(f)
    let free=pose.gait.legs[1-(f div 10) mod 2]
    doAssert free.support==0 and free.pitch>0.5
    doAssert free.ankle[2]<free.hip[2]-0.34
    let hover=length(dance.centreAt(Tick((f+2)*2000))-dance.centreAt(Tick((f-2)*2000)))
    doAssert hover>0.02 and hover<0.085
  let crouch=at(120)
  let apex=at(160)
  doAssert apex.gait.pelvis[1]>crouch.gait.pelvis[1]+0.065
  let high=apex.stance.armJoints(form.build,style.grade,true)
  let low=apex.stance.armJoints(form.build,style.grade,false)
  doAssert high[2][1]>high[0][1]+0.30 and high[2][1]>low[2][1]+0.23
  echo "Gather to turn rise mm ",1000*(apex.gait.pelvis[1]-crouch.gait.pelvis[1]),
    ", wrist separation in height mm ",1000*(high[2][1]-low[2][1])
checkPhrase()

block sustainedTurn:
  # Check body-space timing in the world, with the motors and ground
  # response enabled. A still pose alone misses a snap on either side.
  const style=forms[Woman.miraSen].style
  const glide=roundDance(1.44,0.86,10'f32/24,18,13,6,sustained=true)
  check(glide,style,480000)
  proc peak(d:RoundDance):tuple[accel,jerk:array[3,float32]] =
    func steps(t:Tick):WalkBeat=d.danceBeat(style,t)
    let model=Woman.miraSen.model(1000)
    let h=model.performModel(steps,Tick(484800),
      motors=driveSettings(mass=60).withGroundReaction(friction=0.7)).human
    doAssert h.skeleton.toeStrikes(Tick(480000)).len==24
    var prev,delta,previousAccel:array[3,Vec3]
    for i in 0..239:
      let t=Tick(i*2000)
      let w=h.motion(t)
      let bones=h.body.bonesAt(t)
      doAssert not h.skeleton.motorFrame(t).reachStop
      for j,v in [w.gait.pelvis,bones.arm[0][2],bones.arm[1][2]]:
        let p=apply(w.placement,Point[Local](v)).rawVec3
        let accel=(p-prev[j])-delta[j]
        if i>=2:result.accel[j]=max(result.accel[j],length(accel)*24*24)
        if i>=3:result.jerk[j]=max(result.jerk[j],length(accel-previousAccel[j])*24*24*24)
        previousAccel[j]=accel
        delta[j]=p-prev[j]
        prev[j]=p
  let control=peak(roundDance(1.44,0.86,10'f32/24,18,13,6))
  let flowing=peak(glide)
  echo "Peak pelvis and wrist acceleration m/s² ",control.accel," -> ",flowing.accel
  echo "Peak pelvis and wrist jerk m/s³ ",control.jerk," -> ",flowing.jerk
  for j in 0..2:
    doAssert flowing.accel[j]<0.8*control.accel[j]
    doAssert flowing.jerk[j]<0.8*control.jerk[j]

proc checkSkirt() =
  let model=Woman.miraSen.model(1000)
  let style=model.form.style
  const dance=roundDance(1.44,0.86,1'f32/3,18,13,6)
  func steps(t:Tick):WalkBeat=dance.danceBeat(style,Tick(t.int64+192000))
  let take=model.performModel(steps,Tick(128000))
  let h=take.human
  # Measure the superior silhouette on the rendered skin in four
  # bands along the humerus while the lateral bearing points up.
  var observed:array[2,int]
  var largest:float32
  for f in countup(0,60,4):
    let t=Tick(f*2000)
    let bones=h.body.bonesAt(t)
    let skin=h.body.bodySurface(h.legs,t,h.motion(t),area=SkinArea.shoulders)
    for i,arm in bones.arm:
      let axis=unit(arm[1]-arm[0])
      let outDir=bones.armOutward[i]
      let up=unit(bones.spine[^1]-bones.spine[0])
      if dot(outDir,up)<0.8:continue
      let tissue=h.body.armAt(t,i)
      var high:array[4,float32]
      for p in skin.vertices:
        let d=p.rawVec3-arm[0]
        let u=dot(d,axis)/length(arm[1]-arm[0])
        if u<0 or u>=0.4 or abs(dot(d,cross(axis,outDir)))>0.024:continue
        let k=int(10*u)
        high[k]=max(high[k],dot(d,outDir)/tissue.skinRadius(u,0,1))
      inc observed[i]
      for ratio in high:
        largest=max(largest,ratio)
        doAssert ratio in 0.85'f32..1.42'f32
  doAssert min(observed[0],observed[1])>=4
  echo "Raised arm samples ",observed,", max cap / muscle radius ",largest
  let dress=SummerStyle.marigold.summerLook
  let fit=take.fitOutfit(dress,sceneInertia=true)
  var bound:array[2,Mesh]
  for k in [18,40,18]:
    var art:Sculpture
    art.addModel(root().child("dancer",identity[Local,Local]()),fit,Tick(k*2000))
    var count=0
    var faceBound=false
    for part in art.pieces:
      if part.id.string=="/dancer/cast/face":
        faceBound=part.finish.neckDye==model.skin.base
      let index=["/dancer/shoulders","/dancer/bareLeg0"].find(part.id.string)
      if index<0:continue
      inc count
      doAssert part.finish.dermis!=nil and part.finish.shader==nil
      doAssert part.anatomy==model.face.role.anatomy
      let mesh=part.mesh
      doAssert mesh.varying.len==mesh.vertices.len and mesh.uv.len==mesh.vertices.len
      if index==0:
        doAssert part.finish.neckDye==model.skin.base
        var rim,arm:bool
        for uv in mesh.uv:
          if uv[0] < -0.99:rim=true
          if uv[0]>0.8:arm=true
        doAssert rim and arm
      if bound[index]==nil:bound[index]=mesh
      else:
        doAssert mesh.varying==bound[index].varying and mesh.uv==bound[index].uv
        doAssert (mesh.vertices==bound[index].vertices)==(k==18)
    doAssert count==2 and faceBound
  echo "PASS rest-space skin on moving shoulders and legs across a seek"
  let control=take.human.sewSkirt(dress.lowerPattern)
  var saved:Mesh
  var peak=0'f32
  for f in [0,18,30,40,58,30]:
    let t=Tick(f*2000)
    let frame=fit.drape.sampleDrape(t)
    var a,b:Sculpture
    let spinning=a.addSkirt(root(),fit.skirt,frame,t)
    let still=b.addSkirt(root(),control,frame,t)
    if f==30:
      if saved==nil:saved=spinning
      else:doAssert saved.vertices==spinning.vertices
    for i,p in spinning.vertices:
      let delta=length(p.rawVec3-still.vertices[i].rawVec3)
      doAssert isFinite(delta)
      if spinning.uv[i][1]==0:doAssert delta<0.00001
      if spinning.uv[i][1]>0.9:peak=max(peak,delta)
  echo "Turning hem peak displacement versus actor-local solve mm ",peak*1000
  doAssert peak>0.015
checkSkirt()

# The controller must resolve support without trusting scripted load shares.
static:
  doAssert not compiles(block:
    const bad=driveSettings().withGroundReaction(friction= -0.1))
  doAssert not compiles(block:
    const bad=driveSettings(reactive=true).withGroundReaction())

proc checkReaction() =
  const
    dance=roundDance(1.44,0.86,10'f32/24,18,13,6)
    form=forms[Woman.miraSen]
    style=form.style
    mass=60.0
    grip=0.70
    cfg=driveSettings(mass=mass).withGroundReaction(friction=grip)
    last=Tick(484800)
  func path(t:Tick):WalkBeat=dance.danceBeat(style,t)
  func position(w:WalkBeat):Vec3=apply(w.placement,Point[Local](w.gait.pelvis)).rawVec3
  # A resting actor should balance gravity on two level soles. The
  # friction limit must not introduce a sideways force on its own.
  func standing(t:Tick):WalkBeat =
    style.plantedBeat([vec3(-0.1,0,0),vec3(0.1,0,0)],Stance(),drop=0.035)
  let rest=driveSkeleton(style,form.build,standing,Tick(12000),cfg)
  let still=rest.motorFrame(Tick(12000))
  for force in still.groundForces:
    doAssert abs(force[1]-mass*9.81/2)<0.1
    doAssert force[0]==0 and force[2]==0
  let take=driveSkeleton(style,form.build,path,last,cfg)
  let fine=driveSkeleton(style,form.build,path,last,cfg,ticks=50)
  doAssert rest.toeStrikes(Tick(12000)).len==0
  let hits=take.toeStrikes(Tick(480000))
  let finer=fine.toeStrikes(Tick(480000))
  doAssert hits.len==24 and finer.len==hits.len
  doAssert take.toeStrikes(hits[0].at).len==0
  doAssert take.toeStrikes(Tick(hits[0].at.int64+1)) == @[hits[0]]
  for j,hit in hits:
    doAssert hit.left==finer[j].left and abs(hit.at.int64-finer[j].at.int64)<=100
    let side=ord(hit.left)
    var expected=0.0
    for k in 0..38:
      let force=take.motorFrame(Tick(hit.at.int64+k*100)).groundForces[side]
      expected+=force[1].float64*(if k==38:40.0 else:100.0)/48000
    doAssert expected>0 and abs(expected-hit.impulse.float64)<0.0001
  try:
    discard take.toeStrikes(last,Tick(0))
    doAssert false
  except ValueError:discard
  var peak,displaced,error,drift,impulse,refined:float64
  var saturated,contacts:int
  var prior=take.motorFrame(Tick(0))
  var pos=take.drivenBeat(Tick(0)).position
  var anchor:array[2,Vec3]
  var held:array[2,bool]
  var velocity:array[2,float64]
  for k in 0..4800:
    let t=Tick(100*k)
    let w=take.drivenBeat(t)
    let frame=take.motorFrame(t)
    let forces=frame.groundForces
    let total=forces[0]+forces[1]
    let p=w.position
    doAssert not frame.reachStop and total[1]>0
    for i,leg in w.gait.legs:
      let force=forces[i]
      doAssert force[1]>=0 and hypot(force[0],force[2])<=grip*force[1]+1e-4
      if not leg.toeDown:
        doAssert force==vec3(0,0,0) and leg.support==0
      else:
        let toe=apply(w.placement*leg.footMount(i==1),localPoint(0,-ankleHeight,toeReach)).rawVec3
        if not held[i]:
          anchor[i]=toe
          if k>0:
            doAssert hits[contacts].at.int64==t.int64 and hits[contacts].left==(i==1)
            doAssert length(hits[contacts].point.rawVec3-toe)<1e-6
            inc contacts
            doAssert force[1]==0
        drift=max(drift,length(toe-anchor[i]).float64)
      held[i]=leg.toeDown
      doAssert abs(leg.support-force[1]/total[1])<1e-5
      doAssert abs(length(leg.hip-leg.knee)-style.thigh)<1e-5
      doAssert abs(length(leg.ankle-leg.knee)-style.shin)<1e-5
    if hypot(total[0],total[2])>=grip*total[1]-0.001:inc saturated
    if k>0:
      # Impulse and momentum must agree with the motion used for dressing.
      impulse=max(impulse,abs(mass*(frame.speed-prior.speed+9.81/480)-total[1].float64/480))
      doAssert abs((p[1]-pos[1])-frame.speed/480)<1e-6
      for j,axis in [0,2]:
        let v=(p[axis]-pos[axis]).float64*480
        if k>1:error=max(error,abs(v-velocity[j]-total[axis].float64/(480*mass)))
        velocity[j]=v
    if k mod 20==0:
      refined=max(refined,length(fine.drivenBeat(t).position-p).float64)
      displaced=max(displaced,length(path(t).position-p).float64)
    peak=max(peak,total[1].float64)
    prior=frame
    pos=p
  echo "Ground reaction N ",peak," / 24 landings, cone ticks ",saturated,
    ", shift mm ",1000*displaced,", toe drift mm ",1000*drift,
    ", impulse error Ns ",impulse,", lateral dv error ",error,", 960 Hz delta mm ",1000*refined
  doAssert contacts==24 and drift<1e-5 and saturated>0 and saturated<480
  doAssert impulse<1e-5 and error<0.001 and refined<0.002
  doAssert peak>mass*9.81*1.2 and peak<mass*9.81*2 and displaced in 0.01..0.05
  let replay=take.drivenBeat(Tick(169957))
  discard take.drivenBeat(Tick(440000))
  doAssert replay==take.drivenBeat(Tick(169957))
  # A frictionless floor removes all horizontal impulse. Keep the
  # control short enough for the original planted marks to be reachable.
  let slick=driveSkeleton(style,form.build,path,Tick(12000),
    driveSettings(mass=mass).withGroundReaction(friction=0))
  let start=slick.drivenBeat(Tick(0)).position
  let mid=slick.drivenBeat(Tick(6000)).position
  let stop=slick.drivenBeat(Tick(12000)).position
  for axis in [0,2]:
    doAssert abs(stop[axis]+start[axis]-2*mid[axis])<1e-5
  doAssert length(stop-take.drivenBeat(Tick(12000)).position)>0.01
checkReaction()
