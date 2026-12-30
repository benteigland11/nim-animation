import std/math
import sculpt/machine_spin
import sculpt/machine_landing
import ../../cg/modeling_centroidal_momentum_nim/src/terrain_contact

# Deliberately asymmetric moving stock. Include internal angular momentum,
# a moving local origin and all three axes of world rotation.
proc shape(t:float32):LoadSample =
  let u=t.float64
  for i,p in [[1.0,0.0,0.0],[-1.0,0,0],[0.0,2,0],[0.0,0,1],[0.0,-1,-1]]:
    var q=p
    q[0]*=1.5+u
    q[1]+=u*0.1
    q[2]+=u*p[0]*0.8
    result.masses.add MassPoint(kg:1+i.float64,at:q)
const target=[8.0,-12,4]
let f=spinFlight(1,target,shape)
doAssert f.active and f.momentum==target
proc measured(i:int):seq[MassPoint] =
  let t=i.float32/192
  let a=f.spinAt(t).cols
  for m in shape(t).masses:
    var world=MassPoint(kg:m.kg)
    for j in 0..2:
      for k in 0..2:world.at[j]+=a[k][j].float64*m.at[k]
    result.add world
var prev=measured(-192)
for i in -191..0:
  let next=measured(i)
  let m=centroidal(prev,next,1.0/192)
  for j in 0..2:doAssert abs(m.angular[j]-target[j])<0.002
  prev=next
doAssert measured(0)==shape(0).masses
let first=shape(-1'f32/192)
let last=shape(0)
let inbound=incomingSpin(first,last,target,1'f32/192).cols
let full=f.spinAt(-1'f32/192).cols
for j in 0..2:
  for k in 0..2:doAssert abs(inbound[j][k]-full[j][k])<1e-7
let still=spinFlight(0.5,[0.0,0,0],shape)
doAssert abs(still.spinAt(-0.4).cols[0][2])>0.01
template rejects(body:untyped) =
  block:
    var rejected=false
    try:discard body
    except ValueError:rejected=true
    doAssert rejected
rejects spinFlight(0,target,shape)
rejects spinFlight(1,[1e8,0.0,0],shape)
rejects SpinFlight().spinAt(0)
rejects rewindSpin(@[first.masses[0]],@[last.masses[0]],rollBasis(0),target,0.01)
echo "Free spin, internal counterrotation, changing inertia and rejected intervals passed."
