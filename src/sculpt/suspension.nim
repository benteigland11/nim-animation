## Chassis response over a prescribed road path. +Z forward, +Y up.
import std/math
import ./[forms,pursuit]
export forms,pursuit

type
  Suspension* = object
    pitchGain,rollGain,travel,pivot,dt:float32
    weights:array[64,float32]
  RideSample* = object
    body*,axle*:Pose
    pitchRad*,rollRad*,heave*:float32
  RoadLoad* = proc(t:float32):DriveState {.closure,noSideEffect.}

func suspension*(hz,damping,pitchPerG,rollPerG,travel:float32,pivot=0'f32):Suspension =
  ## Under-damped body mode. Gains in degrees per g, travel and pivot height
  ## in rig metres. Preintegrate the impulse response over four periods.
  if not (hz>0 and damping>=0.2 and damping<1 and pitchPerG>=0 and rollPerG>=0 and
          travel>0 and hz+pitchPerG+rollPerG+travel+abs(pivot)<Inf):
    raise newException(ValueError,"Invalid suspension or travel")
  result.pitchGain= -pitchPerG*PI.float32/(180*9.81)
  result.rollGain=rollPerG*PI.float32/(180*9.81)
  result.travel=travel
  result.pivot=pivot
  result.dt=4/(hz*result.weights.len.float32)
  let w=sqrt(1-damping*damping)
  var previous=1'f32
  for i,weight in result.weights.mpairs:
    let phase=8*PI.float32*(i+1).float32/result.weights.len.float32
    # The oldest load is held constant into the past. DC gain is one.
    let residual=if i==result.weights.high:0'f32
                 else:exp(-damping*phase)*(cos(w*phase)+damping/w*sin(w*phase))
    weight=previous-residual
    previous=residual

func rideAt*(rig:Suspension,time:float32,road:RoadLoad,
             compression=0'f32,coupling=1'f32):RideSample =
  ## Sample physical seconds in any order. Compression (+ down) can come
  ## from a vault, road seam or other contact solver. Decouple during flight.
  if not (rig.dt>0 and isFinite(time) and isFinite(compression) and
          coupling in 0'f32..1'f32 and road!=nil):
    raise newException(ValueError,"Invalid suspension sample")
  if coupling>0:
    for i,weight in rig.weights:
      let r=road(time-(i.float32+0.5)*rig.dt)
      if not isFinite(r.accel) or not isFinite(r.sideAccel):
        raise newException(ValueError,"Nonfinite road load")
      result.pitchRad+=weight*r.accel
      result.rollRad+=weight*r.sideAccel
    result.pitchRad*=rig.pitchGain*coupling
    result.rollRad*=rig.rollGain*coupling
  result.heave= -clamp(compression,-rig.travel,rig.travel)*coupling
  let p=result.pitchRad
  let r=result.rollRad
  let up=moveBy(0,rig.pivot,0)
  let down=moveBy(0,-rig.pivot,0)
  result.body=moveBy(0,result.heave,0)*up*roll(radians(r))*pitch(radians(p))*down
  result.axle=up*pitch(radians(-p))*roll(radians(-r))*down*moveBy(0,-result.heave,0)
