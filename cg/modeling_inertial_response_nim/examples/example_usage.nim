import inertial_response_lib

# A moving platform accelerates upward at 2 m/s².
let mount=inertialSpring(0.25,250,12)
let dt=0.01'f32
let v=mount.relativeSpeed(0,0,0,dt*dt,4*dt*dt,dt,dt)
doAssert v<0
echo "Relative displacement in metres ",v*dt
