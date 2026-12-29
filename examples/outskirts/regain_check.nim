## Record the dressed performance at the original frame times.
import std/[os,strutils]
import sculpt/recovery
import ./principals, ./passage, ./regain, ./fitting_check

proc measure(who:Player) =
  let (take,path)=resumeStudy(who)
  let rig=returningActor(who)
  echo "actor,frame,phase,right_N,left_N,pelvis_x,pelvis_y,pelvis_z,right_x,right_y,right_z,left_x,left_y,left_z,right_roll,left_roll,right_swing,left_swing,lean,cell,pants_mm,hand_mm,coat_mm"
  for n in 0..<durationFrames:
    let t=Tick(n*2000)
    let w=rig.beatAt(t)
    let m=rig.skeleton.motorFrame(t)
    let f=take.balanceAt(t)
    let phase=if int64(t)>=int64(path.departureTick):"walk"
              elif f.regained:"settle"
              elif f.closing:"close"
              elif f.landings>0:"transfer"
              elif f.phase!=braced:"catch"
              else:"stand"
    let (cell,gap,hand,coat)=rig.fitReadings(who,t)
    var row= @[$who,$n,phase,$m.normal[0],$m.normal[1]]
    for p in [w.gait.pelvis,w.gait.legs[0].ankle,w.gait.legs[1].ankle]:
      for v in p:row.add $v
    for leg in w.gait.legs:row.add $leg.pitch
    for arm in w.stance.arms:row.add $arm.swing
    for v in [w.stance.incline,cell,gap*1000,hand*1000,coat*1000]:row.add $v
    echo row.join(",")

measure(Player(parseInt(paramStr(1))))
