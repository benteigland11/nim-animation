## Verify poses on the same clock as the five-view inspection.
import std/[os,strutils]
from ./layer_check import skinGap
import sculpt/[anatomyview,contacts,skeletaldynamics]
import ./principals, ./passage, ./actions

let who=Player(parseInt(paramStr(1)))
let mode=paramStr(2)
let dynamic=paramCount()==3 and paramStr(3)=="motors"
let settings=if dynamic:driveSettings() else:DriveSettings()
let rig=case mode
  of "walk":prepareWalk(who,streetClothes,manners[who],motors=settings)
  of "lunge":rehearsal(who,avenSolt,motors=settings)
  of "sit":rehearsal(who,who,true,settings)
  of "crouch":rehearsal(who,edrinVale,motors=settings)
  of "step":rehearsal(who,corinDace,motors=settings)
  else:raise newException(ValueError,"walk, lunge, sit, crouch or step")
let prefix="/" & $who & "/"
echo "actor,action,frame,volume,minCell,maxCell,lag_mm,peak_tension_N,contact_mm,body_mm,coat_mm,hip_m,turn_rad,reach_rad,coat_seat_mm,coat_leg_mm,hand_leg_mm,skin_gap_mm,loaded_volume,loaded_min,loaded_max",
  (if dynamic:",right_N,left_N,residual_Nm,shoulder_Nm,elbow_Nm,hip_Nm,knee_Nm,bow_rad,knee_rad,extension_stop" else:"")
for n in 0..<frames:
  let t=Tick(2000*n)
  let beat=rig.beatAt(t)
  let body=rig.actor.bodySample(t)
  let v=body.volume
  let drape=rig.sampleDrape(t)
  var tension,feedback:float32
  for r in body.routes:tension=max(tension,r.state.tension)
  for p in drape.reactions:feedback=max(feedback,1000*length(p))
  let depth=drape.abdominalProfile()[4]
  let pressure=rig.actor.loadedVolume(drape)
  let skin=lowerBody(beat,drape,rig.tissue.sampleLegs(t))
  let gap=skinGap(skin.surface,rig.pants.dressedLegs(skin,t)).distance
  doAssert gap>0 and pressure.minRatio>0
  if n in [0,26,49,70,95]:rig.actor.bodySurface(rig.tissue,t,beat).validate()
  var art:Sculpture
  art.addWalker(who,t,rig)
  let seat=art.surfaceGap(prefix & "coat",prefix & "seat").toFloat32
  var thigh=1'f32
  var hand=1'f32
  for i,leg in beat.gait.legs:
    let pants=prefix & "trouser" & $i
    thigh=min(thigh,art.surfaceGap(prefix & "coat",pants).toFloat32)
    hand=min(hand,art.surfaceGap(prefix & "hand" & $i & "/flesh",pants).toFloat32)
    doAssert abs(length(leg.hip-leg.knee)-rig.style.thigh)<2e-6
    doAssert abs(length(leg.knee-leg.ankle)-rig.style.shin)<2e-6
    let arm=body.skeleton.arm[i]
    let rest=rig.actor.bodySample(Tick(0)).skeleton.arm[i]
    for j in 1..2:doAssert abs(length(arm[j]-arm[j-1])-length(rest[j]-rest[j-1]))<2e-6
    if leg.planted:
      for z in [-heelReach,toeReach]:
        let foot=apply(leg.footMount(i==1),localPoint(0,-ankleHeight,z))
        doAssert abs(foot.y)<2e-6
  var extra=""
  if dynamic:
    let f=rig.skeleton.motorFrame(t)
    for id,axis in f.axes:
      let r=castMotors[id].limit
      doAssert axis.angle>=r.low and axis.angle<=r.high
    for i,leg in beat.gait.legs:
      if not (leg.heelDown or leg.toeDown):doAssert f.normal[i]==0
      for region in LegRegion:
        doAssert rig.tissue.sampleLegs(t).legStats(i==1,region).minRatio>0
    for x in [f.normal[0],f.normal[1],f.unbalancedNm,f.axes[shoulderL].pulls.moment,
              f.axes[elbowL].pulls.moment,f.axes[hipL].pulls.moment,f.axes[kneeL].pulls.moment,
              f.axes[bow].angle,f.axes[kneeL].angle,float64(f.reachStop)]:
      extra.add "," & $x
  echo who,",",mode,",",n,",",v.totalRatio,",",v.minRatio,",",v.maxRatio,",",
    body.lagMm,",",tension,",",feedback,",",depth.bodyMm,",",depth.coatMm,",",
    beat.gait.pelvis[1],",",beat.stance.turn,",",beat.stance.arms[1].swing,",",
    1000*seat,",",1000*thigh,",",1000*hand,",",1000*gap,",",pressure.totalRatio,",",
    pressure.minRatio,",",pressure.maxRatio,extra
