## Collar-space upper arm tissue. The angular origin is the elbow flexor
## surface. Positive angles turn outwards on either arm. No garment inputs.
import std/math
import ./bodyplan, ./api
export bodyplan

type
  ArmHead* {.pure.}=enum frontDeltoid, middleDeltoid, rearDeltoid, biceps, brachialis, triceps
  ArmLoads* = array[ArmHead,float32]
  ArmRecruitment* = proc(t:Tick,side:int):ArmLoads {.closure,noSideEffect.}
  ArmBelly = object
    centre,span,area,anterior,lateral,shoulder,elbow:float32
  ArmTissue* = object
    activation*:ArmLoads
    fibres*:array[ArmHead,FibreState]
    areas:array[ArmHead,array[25,float32]]
    scale:float32

func belly(at,halfWidth,meanArea,bearing,shoulderMm,elbowMm:float32):ArmBelly =
  ## Area divided by pi in square mm, moment arms in mm per radian.
  if not (at in 0'f32..1'f32 and halfWidth in 0.1'f32..0.75'f32 and
      meanArea in 1'f32..600'f32 and bearing in -180'f32..180'f32 and
      abs(shoulderMm)<=45 and abs(elbowMm)<=45):
    raise newException(ValueError,"Invalid upper arm fibre")
  let angle=bearing*PI.float32/180
  ArmBelly(centre:at,span:halfWidth,area:meanArea,anterior:cos(angle),
    lateral:sin(angle),shoulder:shoulderMm,elbow:elbowMm)

# The typed enum table requires exactly one entry per head. Compile the
# mirrored angular weights and moment arm specifications once.
const anatomy:array[ArmHead,ArmBelly]=[
  ArmHead.frontDeltoid:belly(0.17,0.31,105,35,26,0),
  ArmHead.middleDeltoid:belly(0.14,0.34,122,90,8,0),
  ArmHead.rearDeltoid:belly(0.17,0.32,106,145,-21,0),
  ArmHead.biceps:belly(0.51,0.41,271,-8,6,35),
  ArmHead.brachialis:belly(0.67,0.32,143,47,0,23),
  ArmHead.triceps:belly(0.48,0.55,418,-168,-5,-22)]

func upperArmTissue*(lengthMm,girthScale,swing,flex:float32,loads:ArmLoads):ArmTissue =
  ## A reduced muscle belly per attachment. Shortening pulls material
  ## proximally. Preserve each muscle's integral along the humerus even
  ## where the proximal deltoid profile is truncated by the socket.
  if not (lengthMm in 150'f32..500'f32 and girthScale in 0.6'f32..1.5'f32 and
      abs(swing)<=PI and abs(flex)<=PI):
    raise newException(ValueError,"Invalid arm dimensions or articulation")
  result.scale=girthScale
  result.activation=loads
  for h,b in anatomy:
    let rest=lengthMm*(if h<=ArmHead.rearDeltoid:0.65'f32 else:1.0'f32)
    let span:float32=rest-b.shoulder*swing-b.elbow*(flex-0.24)
    let fibre=contract([[0'f32,0,0],[max(0.32'f32*rest,span)*0.001'f32,0,0]],
      rest*0.001,sqrt(b.area)*girthScale*0.001,loads[h],0.34)
    result.fibres[h]=fibre
    let ratio=clamp(fibre.length/(0.00082*rest),0.62'f32,1.26'f32)
    let centre=b.centre+0.24*(ratio-1)
    var sum=0'f32
    for j,a in result.areas[h].mpairs:
      let x=(j.float32/24-centre)/(b.span*ratio)
      a=max(0'f32,1-x*x)^2
      sum+=a*(if j==0 or j==24:0.5'f32 else:1'f32)
    for a in result.areas[h].mitems:a*=24*b.area/sum

func skinRadius*(tissue:ArmTissue,station,anterior,lateral:float32):float32 =
  ## Polar area sectors share a bone and deep tissue core. Sum areas
  ## before taking the root. Each head's angular kernel has mean one.
  if not (station in 0'f32..1'f32 and tissue.scale>0 and
      abs(anterior*anterior+lateral*lateral-1)<0.001):
    raise newException(ValueError,"Expected a unit arm bearing and axial fraction")
  let t=station*24
  let j=min(23,int(t))
  let w=t-j.float32
  var square=(29'f32+5*ease(0.72,1,station))^2
  for h,b in anatomy:
    let c=anterior*b.anterior+lateral*b.lateral
    let area=tissue.areas[h][j]*(1-w)+tissue.areas[h][j+1]*w
    square+=area*(1+0.92*c+0.20*(2*c*c-1))
  (sqrt(square)*tissue.scale+4.2)*0.001

func betweenArms*(a,b:ArmTissue,w:float32):ArmTissue =
  ## Interpolate conserved areas for shutter samples. Never mix actors.
  if w notin 0'f32..1'f32 or a.scale!=b.scale or a.scale<=0:
    raise newException(ValueError,"Expected matching arms and a fractional tick")
  if w==0:return a
  if w==1:return b
  result=a
  for h in ArmHead:
    for j,x in result.areas[h].mpairs:x+=(b.areas[h][j]-x)*w
    result.activation[h]+=(b.activation[h]-result.activation[h])*w
    # Keep the interpolated diagnostic fields consistent with the skin.
    let other=b.fibres[h]
    template mix(field:untyped) =
      when other.field is CablePoint:
        for j in 0..2:
          result.fibres[h].field[j]+=(other.field[j]-result.fibres[h].field[j])*w
      else:
        result.fibres[h].field+=(other.field-result.fibres[h].field)*w
    mix(length)
    mix(tension)
    mix(pullStart)
    mix(pullEnd)
    result.fibres[h].radius=a.fibres[h].radius*sqrt(a.fibres[h].length/result.fibres[h].length)

func armScale*(tissue:ArmTissue):float32=tissue.scale
