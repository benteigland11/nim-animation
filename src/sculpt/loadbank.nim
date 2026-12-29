## A row of independently sprung rockers on the Sculpt clock. Depth is the
## signed intrusion of each unloaded pad. Rotation relieves that intrusion.
import std/math
import ./[motion,surface]
import ../../cg/modeling_hinge_drive_nim/src/hinge_drive_lib

type
  LoadBank*[N:static int] = object
    drive:HingeDrive
    lever,rate:float32
    clearance:array[N,float32]
  LoadReplay*[N:static int] = ref object
    period:int64
    samples:seq[array[N,float32]]

func loadBank*[N:static int](clearance:array[N,float32],lever,travel,inertia,
    spring,damping,groundRate:float32):LoadBank[N] =
  ## Clearances and lever in metres, travel in radians, ground rate in N/m.
  static:doAssert N>0
  if not (lever>0 and isFinite(lever) and travel>0 and travel<0.5*PI and
      groundRate>0 and isFinite(groundRate) and spring>0):
    raise newException(ValueError,"Invalid rocker dimensions or resistance")
  for c in clearance:
    if not (c>=0 and isFinite(c)):raise newException(ValueError,"Invalid pad clearance")
  result.drive=hingeDrive(inertia,spring,damping,0,travel)
  result.clearance=clearance
  result.lever=lever
  result.rate=groundRate

proc bakeLoad*[N:static int](bank:LoadBank[N],last:Tick,
    penetration:proc(t:Tick):array[N,float32] {.closure.},hz=240):LoadReplay[N] =
  ## Rest at tick zero. Bake separately from cameras and shutter samples.
  if last.int64<=0 or hz<=0 or 48000 mod hz!=0 or penetration==nil or bank.lever<=0:
    raise newException(ValueError,"Expected a positive duration and an integral tick interval")
  let period=48000 div hz
  result=LoadReplay[N](period:period)
  var states:array[N,HingeState]
  var stroke:array[N,float32]
  result.samples.add stroke
  for k in 1..(last.int64+period-1) div period:
    let depth=penetration(Tick(min(last.int64,k*period)))
    for i in 0..<N:
      if not isFinite(depth[i]):raise newException(ValueError,"Invalid pad penetration")
      let arm=bank.lever
      let angle=states[i].angle
      let compression=max(0'f32,depth[i]-bank.clearance[i]-arm*sin(angle))
      let torque=bank.rate*compression*arm*cos(angle)
      states[i]=bank.drive.advanceHinge(states[i],0,1'f32/hz.float32,torque)
      stroke[i]=states[i].angle/bank.drive.upper
    result.samples.add stroke

func strokeAt*[N:static int](r:LoadReplay[N],t:Tick):array[N,float32] =
  let pos=clamp(t.int64,0'i64,r.samples.high.int64*r.period)
  let a=int(pos div r.period)
  let b=min(a+1,r.samples.high)
  let u=(pos mod r.period).float32/r.period.float32
  for i in 0..<N:result[i]=lerp(r.samples[a][i],r.samples[b][i],u)
