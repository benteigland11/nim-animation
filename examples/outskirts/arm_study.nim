## Measure the rendered hands in the same travelling frame as the feet.
import std/[math,strutils,os]
import sculpt/[procession,handrig]
import ./principals, ./passage

const header="actor,frame,side,cycle,wrist_y_mm,tip_y_mm,knee_y_mm,side_mm,wrist_z_mm,palm_z_mm,opposite_foot_z_mm,thumb_forward,palm_in,tilt_deg,splay_deg,cuff_error_mm"
proc measure(who:Player,rig:Walker,label="") =

  for n in 0..<frames:
    let t=Tick(n*2000)
    let w=rig.style.steps(t)
    let drape=rig.sampleDrape(t)
    var art:Sculpture
    art.walkingHands(root(),w,rig.actor.handAnchors(t),castSkin())
    for i in 0..1:
      let side=2*i.float32-1
      let piece=art.pieces[i]
      doAssert string(piece.id)=="/hand" & $i & "/flesh"
      let pose=piece.toWorld
      let hip=w.gait.legs[i].hip
      let wrist=apply(pose,localPoint(0,-0.022,0)).rawVec3
      let cuff=apply(drape.cuffMount(i==1),localPoint(0,-0.022,0)).rawVec3
      let palm=apply(pose,localPoint(0,0.055,0)).rawVec3
      var tip=Inf.float32
      for v in piece.mesh.vertices:tip=min(tip,apply(pose,v).rawVec3[1])
      let down=unit(palm-wrist)
      let thumb=apply(pose,Direction[Local](vec3(-1,0,0))).rawVec3
      let normal=apply(pose,Direction[Local](vec3(0,0,1))).rawVec3
      let cycle=w.gait.phase/Turn+0.30-i.float32*0.5
      var row= @[$who,$n,$i]
      for x in [cycle-floor(cycle),(wrist[1]-hip[1])*1000,(tip-hip[1])*1000,
                (w.gait.legs[i].knee[1]-hip[1])*1000,side*(wrist[0]-hip[0])*1000,
                wrist[2]*1000,palm[2]*1000,w.gait.legs[1-i].ankle[2]*1000,
                thumb[2],-side*normal[0],radToDeg(arctan2(down[2],-down[1])),
                radToDeg(arctan2(side*down[0],-down[1])),length(wrist-cuff)*1000]:
        row.add $x
      if label.len>0:
        let earlier=rig.style.steps(Tick(n*2000-480)).gait.phase
        let later=rig.style.steps(Tick(n*2000+480)).gait.phase
        let cadence=(later-earlier)/Turn*2*60/0.02
        let pelvis=w.gait.pelvis
        row.add label
        for v in [cadence,pelvis[0]*1000,(w.lift[2]-pelvis[2])*1000,
                  (palm[2]-pelvis[2])*1000]:row.add $v
      echo row.join(",")

if commandLineParams() == @["--gaits"]:
  echo header,",gait,steps_per_minute,sway_mm,collar_lead_mm,palm_lead_mm"
  for kind in [GaitKind.loose,GaitKind.proper,GaitKind.slouchy]:
    measure(edrinVale,prepareWalk(edrinVale,streetClothes,gait(kind)),$kind)
elif paramCount()==0:
  echo header
  let looks=walkingWardrobe()
  for who in Player:measure(who,prepareWalk(who,looks))
else:quit "arm_study [--gaits]"
