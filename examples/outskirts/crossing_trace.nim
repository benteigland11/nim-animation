## Record actual leg loads, pressure, body trajectory and fitted wardrobe.
import std/[os,strutils]
import sculpt/recovery
import ./crossing, ./regain, ./passage, ./principals, ./steady, ./fitting_check

proc record(folder,name:string,disturbed:bool,intent:WalkingIntent) =
  let take=crossing(disturbed,intent)
  doAssert int64(take.lastBalanceTick)==int64(stopTick)
  let rig=steadyActor(edrinVale,take,frameCount=durationFrames)
  let trace=open(folder / (name & ".csv"),fmWrite)
  defer:trace.close()
  let fit=open(folder / (name & "-fit.csv"),fmWrite)
  defer:fit.close()
  trace.writeLine("tick,phase,steps,walking,foot,com_x,com_z,vx,vz,pressure_x,pressure_z,right_N,left_N,push_x,push_z,forecast_x,forecast_z,target_x,target_z,right_x,right_y,right_z,left_x,left_y,left_z,hip_y,right_pitch,left_pitch")
  fit.writeLine("frame,cell,pants_mm,hand_mm,coat_mm")
  for k in 0..durationFrames*20:
    let t=Tick(k*100)
    let f=take.balanceAt(t)
    let m=rig.skeleton.motorFrame(t)
    let w=rig.beatAt(t)
    doAssert f.normal==m.normal and f.phase!=lost
    var row= @[$int64(t),$f.phase,$f.steps,$int(f.walking),$f.foot]
    for pair in [f.state.position,f.state.velocity,f.pressure,m.normal,f.force,f.forecast,f.target]:
      for v in pair:row.add $v
    for p in f.soles:
      for v in p:row.add $v
    row.add $w.gait.pelvis[1]
    for v in f.pitch:row.add $v
    trace.writeLine(row.join(","))
    if k mod 20==0 and k<durationFrames*20:
      let (cell,gap,hand,coat)=rig.fitReadings(edrinVale,t)
      fit.writeLine([$int(k div 20),$cell,$(gap*1000),$(hand*1000),$(coat*1000)].join(","))

when isMainModule:
  if paramCount() notin 1..2:quit "crossing_trace folder [steady|push|reduced]"
  let mode=if paramCount()==2:paramStr(2) else:"all"
  if mode notin ["steady","push","reduced","all"]:quit "Unknown walking take"
  let folder=paramStr(1)
  createDir(folder)
  if mode in ["all","steady"]:record(folder,"steady",false,crossHall)
  if mode in ["all","push"]:record(folder,"push",true,crossHall)
  if mode in ["all","reduced"]:record(folder,"reduced",false,reducedDrive)
