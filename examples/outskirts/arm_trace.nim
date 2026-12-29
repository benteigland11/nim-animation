## Measure driven sockets and rendered wrist anchors rather than target angles.
import std/[math,os,strutils]
import sculpt/recovery
import ./arm_pass, ./principals, ./regain, ./steady, ./passage, ./fitting_check, ./crossing
from ./ensemble import builds

proc record(outDir,mode:string) =
  let who=edrinVale
  let style=styles[who]
  let build=builds[who]
  let take=case mode
    of "before":armPass(who,walkingIntent(loose,armFollow=0.0))
    of "prior":armPass(who,walkingIntent(loose,fitArms=false))
    of "prior-push":crossing(true,walkingIntent(loose,afterRecovery=true,fitArms=false))
    of "fixed":armPass(who,walkingIntent(loose,shoulderFollow=0.0))
    of "fixed-push":crossing(true,walkingIntent(loose,afterRecovery=true,shoulderFollow=0.0))
    of "after":armPass(who)
    of "push":crossing(true)
    else:raise newException(ValueError,"Invalid arm take")
  let rig=steadyActor(who,take,frameCount=durationFrames)
  let trace=open(outDir/(mode & ".csv"),fmWrite)
  defer:trace.close()
  let mesh=open(outDir/(mode & "-fit.csv"),fmWrite)
  defer:mesh.close()
  trace.writeLine("frame,side,phase,upper,elbow,spread,carry,wrist_ratio,side_mm,ref_upper,ref_elbow,ref_spread,ref_carry,ref_ratio,curl,ankle_z")
  mesh.writeLine("frame,side,cell,pants_mm,hand_mm,coat_mm,wrist_z,palm_z,tilt,splay,cuff_mm,hand_coat_mm")
  for k in 0..durationFrames*20:
    let t=Tick(k*100)
    let f=take.balanceAt(t)
    let w=rig.beatAt(t)
    doAssert f.phase!=lost and rig.skeleton.motorFrame(t).normal==f.normal
    for i in 0..1:
      let sign=2*i.float32-1
      let q=w.stance.armJoints(build,style.grade,i==1)
      let u=q[1]-q[0]
      let v=q[2]-q[1]
      let upper=arctan2(u[2],-u[1])
      let elbow=arctan2(v[2],-v[1])-upper
      let sample=swingSample(f.stridePhase,i==1)
      var row= @[$(k/20),$i,$f.stridePhase]
      for x in [upper,elbow,arcsin(sign*unit(u)[0]),arcsin(sign*unit(v)[0])]:
        row.add $radToDeg(x)
      row.add $((u[2]+v[2])/(length(u)+length(v)))
      row.add $(1000*sign*(u[0]+v[0]))
      for x in [sample.upper,sample.elbow,sample.spread,sample.carry]:
        row.add $radToDeg(x)
      row.add $sample.forwardRatio
      row.add $w.walkingCurl(i==1)
      row.add $(w.gait.legs[1-i].ankle[2]-w.gait.pelvis[2])
      trace.writeLine(row.join(","))
  trace.flushFile()
  for n in 0..<durationFrames:
    let t=Tick(n*2000)
    let w=rig.beatAt(t)
    let drape=rig.sampleDrape(t)
    var handCoat:array[2,float32]
    let (cell,pants,hand,coat)=rig.fitReadings(who,t,addr handCoat)
    var art:Sculpture
    art.walkingHands(root(),w,rig.actor.handAnchors(t),enamel(vec3(1,1,1),0,1))
    for i in 0..1:
      let p=art.pieces[i]
      doAssert string(p.id)=="/hand" & $i & "/flesh"
      let anchor=localPoint(0,-0.022,0)
      let wrist=apply(p.toWorld,anchor).rawVec3
      let cuff=apply(drape.cuffMount(i==1),anchor).rawVec3
      let palm=apply(p.toWorld,localPoint(0,0.055,0)).rawVec3
      let down=unit(palm-wrist)
      let hip=w.gait.pelvis
      var row= @[$n,$i]
      for v in [cell,pants*1000,hand*1000,coat*1000,wrist[2]-hip[2],palm[2]-hip[2],
          radToDeg(arctan2(down[2],-down[1])),radToDeg(arctan2(down[0],-down[1])),1000*length(cuff-wrist),1000*handCoat[i]]:
        row.add $v
      mesh.writeLine(row.join(","))

when isMainModule:
  if paramCount()!=2:quit "arm_trace folder before|prior|prior-push|fixed|fixed-push|after|push"
  createDir(paramStr(1))
  record(paramStr(1),paramStr(2))
