## Necessary bounds for a ground wrench, in SI. Assumes unilateral contact
## and an isotropic traction envelope. Passing is not a contact-force solve.
import std/math
import ./centroidal_momentum_lib
export centroidal_momentum_lib

type
  LegRating* = object
    thrust*,shear*,torque*:float64
  Violation* = enum missingSupport, lostLoad, tipRisk, tractionLoss, strutOverload,
                        pinOverload, swivelOverload
  Demand* = object
    faults*:set[Violation]
    utilization*:array[Violation,float64]
    requiredTwist*,availableTwist*,normal*,shear*,margin*,spin*:float64
    pads*:int
    sharedLoad*:float64  ## Lower bound on the lighter leg's normal force in a pair.
  LoadTick* = object
    age*:float64
    demand*:Demand
  StrengthReport* = object
    samples*:int
    trace*:seq[LoadTick]
    faults*:set[Violation]
    peak*:array[Violation,float64]
    worstTime*:array[Violation,float64]
    peakNormal*,peakShear*,peakTwist*,peakSpin*:float64
    minMargin*,marginTime*:float64
    first*:Demand
    firstTime*:float64

func legRating*(thrust,shear,torque:float64):LegRating =
  if not (min(thrust,min(shear,torque))>0 and thrust+shear+torque<Inf):
    raise newException(ValueError,"Expected positive finite leg ratings")
  LegRating(thrust:thrust,shear:shear,torque:torque)

func hydraulicLeg*(bore,pressure,pin,pinStress,arm:float64,ramCount=2,pinCount=2):LegRating =
  ## Ideal full-bore ram extension, double-shear pins and a separate
  ## equal-capacity swivel cylinder bank at effective lever arm.
  if not (min(bore,pin)>0 and ramCount>0 and pinCount>0):
    raise newException(ValueError,"Invalid ram or pin geometry")
  let thrust=ramCount.float64*PI*bore*bore*pressure/4
  legRating(thrust,pinCount.float64*2*PI*pin*pin*pinStress/4,thrust*arm)

func assess*(rating:LegRating,h:GroundLoad,points:openArray[GroundPoint],
             starts:openArray[int],grip:float64):Demand =
  ## One start offset per independently rated leg, not one per vertex.
  discard legRating(rating.thrust,rating.shear,rating.torque)
  if not (grip>=0 and grip<Inf):raise newException(ValueError,"Invalid grip")
  result.pads=starts.len
  result.normal=h.force[1]
  result.margin=h.margin
  result.spin=h.motion.angular[1]
  result.requiredTwist=abs(h.twist)
  result.shear=hypot(h.force[0],h.force[2])
  if h.state==noSupport or starts.len==0:
    result.faults.incl missingSupport
    return
  if h.state==unloaded or result.normal<=0:
    result.faults.incl lostLoad
    return
  if h.state==tipping:result.faults.incl tipRisk
  if h.state==sliding:result.faults.incl tractionLoss
  for i,s in starts:
    if s<0 or s>=points.len or (if i==0:s!=0 else:s<=starts[i-1]):
      raise newException(ValueError,"Invalid pad boundaries")
  # For r measured from the COP, weighted mean(r)=0. For ANY centre c,
  # E|r|² <= max|point-c|² - |COP-c|². Cauchy-Schwarz caps the yaw
  # couple using the friction budget left after horizontal braking.
  var lo=[Inf,Inf]
  var hi=[-Inf,-Inf]
  for p in points:
    for k in 0..1:
      lo[k]=min(lo[k],p[k])
      hi[k]=max(hi[k],p[k])
  let centre=[0.5*(lo[0]+hi[0]),0.5*(lo[1]+hi[1])]
  func d2(a,b:GroundPoint):float64=(a[0]-b[0])^2+(a[1]-b[1])^2
  var radius2=0.0
  for p in points:radius2=max(radius2,d2(p,centre))
  let arm=sqrt(max(0.0,radius2-d2(h.pressure,centre)))
  let capacity=grip*result.normal
  result.availableTwist=arm*sqrt(max(0.0,capacity^2-result.shear^2))
  # Projection onto the line between two pad centres bounds how little
  # each can carry. A second contact cannot instantly double leg strength.
  var share=1.0/starts.len.float64
  var couple=0.0
  if starts.len==2:
    var mid:array[2,GroundPoint]
    for leg in 0..1:
      let last=if leg==0:starts[1] else:points.len
      for i in starts[leg]..<last:
        for k in 0..1:mid[leg][k]+=points[i][k]/float64(last-starts[leg])
    let span=sqrt(d2(mid[0],mid[1]))
    couple=(sqrt(d2(mid[0],h.pressure))+sqrt(d2(mid[1],h.pressure)))*rating.shear
    if span>1e-9:
      func axis(p:GroundPoint):float64 =
        ((p[0]-mid[0][0])*(mid[1][0]-mid[0][0])+(p[1]-mid[0][1])*(mid[1][1]-mid[0][1]))/span
      let aim=axis(h.pressure)
      var low=[Inf,Inf]
      var high=[-Inf,-Inf]
      for i,p in points:
        let k=ord(i>=starts[1])
        low[k]=min(low[k],axis(p))
        high[k]=max(high[k],axis(p))
      let second=if high[1]>high[0]:(aim-high[0])/(high[1]-high[0]) else:0.0
      let first=if low[1]>low[0]:(low[1]-aim)/(low[1]-low[0]) else:0.0
      share=max(share,max(first,second))
      result.sharedLoad=max(0.0,min(first,second))*result.normal
  elif starts.len>2:
    # Even a wheel or hand at its pin limit can contribute no more
    # than that shear times its distance from the centre of pressure.
    for i,start in starts:
      let stop=if i+1<starts.len:starts[i+1] else:points.len
      var far=0.0
      for k in start..<stop:far=max(far,d2(points[k],h.pressure))
      couple+=sqrt(far)*rating.shear
  template check(kind:Violation,value,limit:float64) =
    block:
      let v=value
      let bound=limit
      result.utilization[kind]=if bound>0:v/bound elif v>0:Inf else:0
      if v>bound:result.faults.incl kind
  # Outside the support polygon there is no pressure distribution to
  # test for torsion. Keep the tip failure and the independent shear test.
  let twistingForce=if h.margin<0:0.0 elif arm>0:result.requiredTwist/arm elif result.requiredTwist>0:Inf else:0.0
  check(tractionLoss,hypot(result.shear,twistingForce),capacity)
  check(strutOverload,min(share,1.0)*result.normal,rating.thrust)
  check(pinOverload,result.shear,starts.len.float64*rating.shear)
  check(swivelOverload,result.requiredTwist,starts.len.float64*rating.torque+couple)

func record*(r:var StrengthReport,d:Demand,age:float64) =
  if r.samples==0 or d.margin<r.minMargin:
    r.minMargin=d.margin
    r.marginTime=age
  inc r.samples
  r.trace.add LoadTick(age:age,demand:d)
  if r.faults=={} and d.faults!={}:
    r.first=d
    r.firstTime=age
  r.faults=r.faults+d.faults
  r.peakNormal=max(r.peakNormal,d.normal)
  r.peakShear=max(r.peakShear,d.shear)
  r.peakTwist=max(r.peakTwist,d.requiredTwist)
  r.peakSpin=max(r.peakSpin,abs(d.spin))
  for v in Violation:
    if d.utilization[v]>r.peak[v]:
      r.peak[v]=d.utilization[v]
      r.worstTime[v]=age
