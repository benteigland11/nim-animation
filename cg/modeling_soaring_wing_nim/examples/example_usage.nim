import soaring_wing_lib
let rest = default(Triple)
let pose = wingPose(1,rest,[0.2'f32,0.3,0.25],rest,[0.4'f32,-0.4,0.2],rest)
echo pose.attach(2,1,[0.3'f32,0,0.08])
