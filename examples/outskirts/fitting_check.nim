## Common clothing and tissue checks on the actual posed cast.
import sculpt/[recovery,contacts]
from ./layer_check import skinGap
import ./principals, ./passage

proc fitReadings*(rig:Walker,who:Player,t:Tick,handToCoat:ptr array[2,float32]=nil):tuple[cell,gap,hand,coat:float32] =
  let prefix="/" & $who & "/"
  let w=rig.beatAt(t)
  let m=rig.skeleton.motorFrame(t)
  let drape=rig.sampleDrape(t)
  let tissue=rig.tissue.sampleLegs(t)
  let skin=lowerBody(w,drape,tissue)
  let gap=skinGap(skin.surface,rig.pants.dressedLegs(skin,t)).distance
  var cell=rig.actor.loadedVolume(drape).minRatio
  var art:Sculpture
  art.addWalker(who,t,rig)
  var coat=art.surfaceGap(prefix & "coat",prefix & "seat").toFloat32
  var hand=1'f32
  for i,leg in w.gait.legs:
    for zone in LegRegion:
      cell=min(cell,tissue.legStats(i==1,zone).minRatio)
    let pants=prefix & "trouser" & $i
    coat=min(coat,art.surfaceGap(prefix & "coat",pants).toFloat32)
    if handToCoat!=nil:
      handToCoat[][i]=art.surfaceGap(prefix & "hand" & $i & "/flesh",prefix & "coat").toFloat32
    hand=min(hand,art.surfaceGap(prefix & "hand" & $i & "/flesh",pants).toFloat32)
    doAssert abs(length(leg.hip-leg.knee)-rig.style.thigh)<2e-6
    doAssert abs(length(leg.knee-leg.ankle)-rig.style.shin)<2e-6
    if not leg.heelDown and not leg.toeDown:doAssert m.normal[i]==0
  doAssert cell>0 and gap>0
  (cell.float32,gap.float32,hand,coat)
