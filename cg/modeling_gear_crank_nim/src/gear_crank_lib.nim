## Cartesian frame. Origin at the driver axis. +X right, +Y along the
## slider guides, +Z towards the viewer. Angles in radians, distances in
## one consistent length unit (mm by default). Positive is counterclockwise.
import std/math

type
  GearCrank* = object
    driver*, follower*: int
    pitchModule*, eccentric*, rod*: float64
  CrankSample* = object
    centre*, pin*, slider*: array[2,float64]
    rotation*, crank*: float64

func gearCrank*(driver, follower: int, pitchModule, eccentric, rod: float64): GearCrank =
  ## Tooth counts >= 18, positive module (pitch diameter / tooth count).
  ## Positive throw within the driven root circle. Rod must exceed throw.
  if min(driver,follower)<18 or pitchModule<=0 or eccentric<=0 or
      rod<=eccentric or not (pitchModule*float64(max(driver,follower))+rod < Inf) or
      not (eccentric < (float64(follower)/2-1.25)*pitchModule):
    raise newException(ValueError,"Invalid external gear pair or connecting rod")
  GearCrank(driver:driver,follower:follower,pitchModule:pitchModule,eccentric:eccentric,rod:rod)

func crankAt*(p:GearCrank, input, bearing, index:float64): CrankSample =
  ## Input rotation, follower bearing from driver, and pin index on follower.
  ## Both wheels have a tooth centred on +X at zero rotation.
  if p.driver<18 or p.follower<18 or not (abs(input)+abs(bearing)+abs(index)<Inf):
    raise newException(ValueError,"Invalid crank sample")
  let distance=(float64(p.driver)+float64(p.follower))*p.pitchModule/2
  result.centre=[distance*cos(bearing),distance*sin(bearing)]
  result.rotation=bearing+PI+PI/p.follower.float64 -
    (input-bearing)*p.driver.float64/p.follower.float64
  result.crank=result.rotation+index
  let x=p.eccentric*cos(result.crank)
  result.pin=[result.centre[0]+x,result.centre[1]+p.eccentric*sin(result.crank)]
  result.slider=[result.centre[0],result.pin[1]+sqrt((p.rod-x)*(p.rod+x))]

func spurOutline*(teeth:int, pitchModule:float64, flankSteps=5,
                  backlash=0.0):seq[array[2,float64]] =
  ## Standard 20 degree involute with radial root transitions. At least 18
  ## teeth, positive module, >=2 samples per flank. Backlash is the removed
  ## arc length per tooth at the pitch circle in [0, 0.25 module].
  if teeth<18 or flankSteps<2 or not (pitchModule>0 and pitchModule*teeth.float64<Inf and
      backlash>=0 and backlash<=pitchModule*0.25):
    raise newException(ValueError,"Invalid gear geometry")
  let pitch=teeth.float64*pitchModule/2
  let root=pitch-1.25*pitchModule
  let outer=pitch+pitchModule
  let pressure=degToRad(20.0)
  let base=pitch*cos(pressure)
  let half=(PI/teeth.float64-backlash/pitch)/2+tan(pressure)-pressure
  let start=max(root,base)
  for i in 0..<teeth:
    let mid=2*PI*i.float64/teeth.float64
    for sign in [-1,1]:
      let s=sign.float64
      if sign<0 and start>root:
        result.add [root*cos(mid-half),root*sin(mid-half)]
      for j in 0..flankSteps:
        let t=(if sign<0:j else:flankSteps-j).float64/flankSteps.float64
        let r=start+(outer-start)*t
        let phi=arccos(clamp(base/r,0.0,1.0))
        let a=mid+s*(half-tan(phi)+phi)
        result.add [r*cos(a),r*sin(a)]
      if sign>0 and start>root:
        result.add [root*cos(mid+half),root*sin(mid+half)]
