## Export once per take, independent of render workers and camera samples.
import std/[os,json,math]
import sculpt/[foley,procession]
import ./last_light, ./passage, ./signal_terrace, ./principals
from ./ensemble import builds

proc record(folder:string) =
  let count=edit.cuts[^1]
  let rig=keeperPerformance(count)
  var stage=soundStage(Tick(count*2000))
  var previous=dock
  var lifted=false
  var log="frame,closure,palm_x,palm_y,palm_z,glass_x,glass_y,glass_z,clavicle_x,clavicle_y,clavicle_z,blade_x,blade_y,blade_z\n"
  for n in 0..<count:
    let t=Tick(n*2000)
    let s=n.float32/24
    let view=cameraAt(t).art.camera
    let mic=listener(view.eye,view.target)
    let palm=carrySphere(gripAt(t)).sphereCenter(rig.actor.handAnchors(t))
    let glass=rig.lightPosition(t)
    let shoulder=rig.beatAt(t).stance.shoulderLandmarks(builds[edrinVale],styles[edrinVale].grade,true)
    log.add $n & "," & $gripAt(t)
    for p in [palm,glass,shoulder.socket,shoulder.tip]:
      for v in p:log.add "," & $v
    log.add "\n"
    if n>0 and gripAt(t)>=0.38 and gripAt(Tick(int64(t)-2000))<0.38:
      stage.impact("touch",t,0.006,mic,Point[World](dock))
    if not lifted and glass[1]>dock[1]+0.003:
      stage.impact("release",t,0.011,mic,Point[World](dock))
      lifted=true
    stage.control("wool",t,if n==0:0'f32 else:length(palm-previous)*24,mic,Point[World](palm))
    stage.control("glass",t,brightness(t),mic,Point[World](glass))
    stage.control("reply",t,reply(s),mic,worldPoint(2,1.7,4))
    previous=palm
  writeFile(folder/"motion.csv",log)
  writeFile(folder/"events.json",$stage.cueSheet)

when isMainModule:record(paramStr(1))
