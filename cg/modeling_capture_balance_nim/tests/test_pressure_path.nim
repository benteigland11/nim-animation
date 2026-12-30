import ../src/pressure_path

# Manufacture the horizontal pressure error of a known trajectory, including
# nonuniform normal force and zero boundary velocities. Recover both axes.
const dt=1.0/96
let expected=[[0.1,0.2],[0.11,0.18],[0.14,0.17],[0.18,0.13],[0.2,0.11]]
var path:seq[PressureError]
for i,x in expected:
  var p=PressureError(height:1.1+0.12*i.float,normal:21-3*i.float)
  for k in 0..1:
    let a=(expected[max(0,i-1)][k]-2*x[k]+expected[min(expected.high,i+1)][k])/(dt*dt)
    p.delta[k]=x[k]-p.height*a/p.normal
  path.add p
let answer=pressureShift(path,dt)
for i,x in expected:
  for k in 0..1:doAssert abs(answer[i][k]-x[k])<1e-10
path[2].normal=0
var rejected=false
try:discard pressureShift(path,dt)
except ValueError:rejected=true
doAssert rejected
