import joint_route_lib
type Axis = enum slide, lift
const limits = [jointLimit(-1,1,2,4),jointLimit(0,1,1,4)]
proc clear(a,b:array[Axis,float32]):bool =
  # Pass the center only with the tool raised.
  a[slide]*b[slide]>0 or min(a[lift],b[lift])>=0.5
let path=jointRoute(array[Axis,JointLimit](limits),[-1'f32,0],[1'f32,0],clear,100)
doAssert path.status==routed
echo path.stops

# Redirect during braking. The old stroke and new command evaluate to the
# same positions and signed velocities at the handoff.
let bounds=array[Axis,JointLimit](limits)
let state:array[Axis,AxisMotion]=[AxisMotion(position:0,velocity:1),
                                 AxisMotion(position:0.4,velocity:0.8)]
let rates:array[Axis,float64]=[5.0,2.0]
let retract=bounds.retarget(state,[-1'f32,0],rates).trackFrom()
let redirect=retract.retargetAt(0.3,bounds,[1'f32,1],rates)
doAssert redirect.motionAt(0.3)==retract.motionAt(0.3)
echo redirect.eventTimes(slide,[0.05])
