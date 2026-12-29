## Export both controller decisions and measured actor response.
import std/[os,strutils]
import sculpt/recovery
import ./fitting_check
import ./principals, ./steady, ./passage

let who=Player(parseInt(paramStr(1)))
let locked=paramStr(2)=="locked"
let live=paramStr(2) in ["inertia","isolated"]
let study=balanceStudy(who,locked,live,paramStr(2)!="isolated")
let rig=steadyActor(who,study)
echo "actor,locked,frame,phase,steps,foot,x,z,vx,vz,capture_x,capture_z,pressure_x,pressure_z,gap_m,force_x,force_z,right_x,right_y,right_z,left_x,left_y,left_z,mark_x,mark_z,left_share,right_N,left_N,pelvis_y,lean,bank,right_arm,left_arm,min_cell,pants_gap_mm,hand_gap_mm,coat_gap_mm", (if live:",com_x,com_y,com_z,Hx,Hy,Hz,Ixx,Iyy,Izz,pivot_x,pivot_z,offset_x,offset_z" else:"")
for n in 0..min(frames-1,int(int64(study.lastBalanceTick) div 2000)):
  let t=Tick(2000*n)
  let f=study.balanceAt(t)
  let w=rig.beatAt(t)
  let m=rig.skeleton.motorFrame(t)
  let (cell,gap,hand,coat)=rig.fitReadings(who,t)
  var row= @[$who,$locked,$n,$f.phase,$f.landings,$f.foot]
  for v in [f.state.position,f.state.velocity,f.capture,f.pressure]:
    for x in v:row.add $x
  row.add $f.gap
  for x in f.force:row.add $x
  for foot in f.soles:
    for x in foot:row.add $x
  for x in f.target:row.add $x
  row.add $f.leftShare
  for x in m.normal:row.add $x
  for x in [w.gait.pelvis[1],w.stance.incline,w.stance.bank,w.stance.arms[0].swing,
            w.stance.arms[1].swing,cell,gap.float32*1000,hand*1000,coat*1000]:row.add $x
  if live:
    let q=f.momentum
    for v in [q.centre,q.angular]:
      for x in v:row.add $x
    for i in 0..2:row.add $q.inertia[i][i]
    for v in [f.pivot,f.pelvisOffset]:
      for x in v:row.add $x
  echo row.join(",")
