## Sample the exact actors, wrist landmarks and sleeve nodes used on screen.
import sculpt/skeletaldynamics
import ./motor_study, ./passage
echo "frame,trial,load_N,target_rad,shoulder_rad,elbow_rad,shoulder_Nm,elbow_Nm,flex_N,extend_N,hand_y_mm,sleeve_y_mm,right_N,left_N,bank_rad,hip_y_mm"
var actors:array[Trial,Walker]
for trial in Trial:actors[trial]=studyRig(trial)
for n in 0..<frames:
  let t=Tick(n*2000)
  let goal=reaching(t).stance.arms[1].swing
  for trial,rig in actors:
    let frame=rig.skeleton.motorFrame(t)
    let arm=frame.axes[shoulderL]
    let elbow=frame.axes[elbowL]
    let wrist=rig.actor.bodySample(t).skeleton.arm[1][2]
    let sleeve=rig.sampleDrape(t).sleevePoints[1]
    echo n,",",trial,",",-frame.force[1][1],",",goal,",",arm.angle,",",elbow.angle,",",
      arm.pulls.moment,",",elbow.pulls.moment,",",elbow.pulls.flexN,",",elbow.pulls.extendN,",",
      wrist[1]*1000,",",sleeve[^1].y*1000,",",frame.normal[0],",",frame.normal[1],",",
      frame.axes[bankAxis].angle,",",frame.height*1000
