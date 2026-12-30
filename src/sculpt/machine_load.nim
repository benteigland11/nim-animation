## Estimate the required ground reaction from the same poses the planner uses.
## +Y up, level floor Y=0, distances in metres, times in seconds, masses in kg.
import std/[math,algorithm,tables]
import ./[api,assemblyaudit]
import ../../cg/modeling_centroidal_momentum_nim/src/contact_strength
export contact_strength

type
  StockLoad* = object
    rest:Sculpture
    points:seq[MassPoint]
    pads:seq[seq[int]]
    tolerance:float32
  LoadSample* = object
    masses*:seq[MassPoint]
    contacts*:seq[GroundPoint]
    soles*:seq[int]  ## Start index of each loaded pad in contacts.
  LoadReport* = object
    counts*:array[LoadState,int]
    worstMargin*,peakFriction*,peakMomentum*:float64
    firstFailure*:int
    violations*:set[Violation]

func envelopeMass*(p:Piece):MassPoint =
  ## Relative filled-box estimate. Replace with measured kg and local centroid
  ## per rigid piece where known. No density or wall thickness is inferred.
  var lo=vec3(Inf,Inf,Inf)
  var hi= -lo
  for v in p.mesh.vertices:
    for i in 0..2:
      lo[i]=min(lo[i],v.rawVec3[i])
      hi[i]=max(hi[i],v.rawVec3[i])
  let m=p.toWorld.cols
  template col(i:int):Vec3=vec3(m[i][0],m[i][1],m[i][2])
  result.kg=abs(dot(col(0),cross(col(1),col(2)))).float64
  for i in 0..2:
    result.kg*=(hi[i]-lo[i]).float64
    result.at[i]=(hi[i].float64+lo[i].float64)*0.5

proc stockLoad*(parked:Sculpture,kg:float64,contact:proc(id:string):bool,
                weigh:proc(p:Piece):MassPoint=envelopeMass,tolerance=0.004'f32,
                supportKey:proc(id:string):string=nil):StockLoad =
  ## Freeze the mass distribution once. Every positive weight gets a local
  ## centre, normalized to kg total. Zero weight may designate cosmetic trim.
  if not (kg>0 and kg<Inf and tolerance>=0 and tolerance<Inf) or contact==nil or weigh==nil:
    raise newException(ValueError,"Invalid mass model")
  result.rest=parked
  result.tolerance=tolerance
  var total=0.0
  var groups:Table[string,int]
  for i,p in parked.pieces:
    let m=weigh(p)
    if not (m.kg>=0 and m.kg<Inf and abs(m.at[0])+abs(m.at[1])+abs(m.at[2])<Inf):
      raise newException(ValueError,"Invalid mass at " & p.id.string)
    result.points.add m
    total+=m.kg
    if contact(p.id.string):
      # Cleats, toes and heel plates sharing a strut count only once.
      if supportKey==nil:result.pads.add @[i]
      else:
        let key=supportKey(p.id.string)
        if key.len==0:raise newException(ValueError,"Empty support key")
        if key notin groups:
          groups[key]=result.pads.len
          result.pads.add @[]
        result.pads[groups[key]].add i
  if not (total>0 and total<Inf) or result.pads.len==0:
    raise newException(ValueError,"Missing load or contact stock")
  for m in result.points.mitems:m.kg*=kg/total

func weightAt*(model:StockLoad,index:int):float64=model.points[index].kg

proc loadSample*(model:StockLoad,art:Sculpture,includeContacts=true):LoadSample =
  if model.points.len==0 or model.points.len!=art.pieces.len:
    raise newException(ValueError,"Missing or changed load stock")
  for i,p in art.pieces:
    requireRigidStock(model.rest.pieces[i],p)
    let m=model.points[i]
    if m.kg==0:continue
    let point=p.toWorld.apply(localPoint(m.at[0].float32,m.at[1].float32,m.at[2].float32)).rawVec3
    result.masses.add MassPoint(kg:m.kg,at:[point[0].float64,point[1].float64,point[2].float64])
  if not includeContacts:return
  for pad in model.pads:
    let start=result.contacts.len
    for i in pad:
      let p=art.pieces[i]
      for v in p.mesh.vertices:
        let q=p.toWorld.apply(v).rawVec3
        if q[1] < -model.tolerance:raise newException(ValueError,"Support below floor " & p.id.string)
        if q[1]<=model.tolerance:result.contacts.add [q[0].float64,q[2].float64]
    if result.contacts.len>start:result.soles.add start

type LoadClock* = object
  ## Playback seconds for each uniformly spaced source sample.
  arrivals*:seq[float64]
  sourceStep*:float64
  report*:LoadReport

func sourceAt*(clock:LoadClock,seconds:float64):float64 =
  if clock.arrivals.len<3 or not (seconds>=0 and seconds<Inf):
    raise newException(ValueError,"No supported route or invalid playback time")
  let i=clock.arrivals.upperBound(seconds)
  if i==clock.arrivals.len:return clock.sourceStep*clock.arrivals.high.float64
  let a=clock.arrivals[i-1]
  ((i-1).float64+(seconds-a)/(clock.arrivals[i]-a))*clock.sourceStep

proc measure(samples:openArray[LoadSample],steps:seq[float64],grip,gravity,reserve:float64,
             failed:var seq[int],rating:LegRating):LoadReport =
  result.firstFailure= -1
  result.worstMargin=Inf
  for i,s in samples:
    let load=groundLoad(samples[max(0,i-1)].masses,s.masses,
      samples[min(samples.high,i+1)].masses,s.contacts,steps[max(0,i-1)],
      grip,gravity,reserve,steps[min(i,steps.high)])
    inc result.counts[load.state]
    let faults=if rating==LegRating(): {} else:rating.assess(load,s.contacts,s.soles,grip).faults
    result.violations=result.violations+faults
    if load.state!=supported or faults!={}:
      failed.add i
      if result.firstFailure<0:result.firstFailure=i
    result.worstMargin=min(result.worstMargin,load.margin)
    result.peakFriction=max(result.peakFriction,load.friction)
    let v=load.motion.velocity
    result.peakMomentum=max(result.peakMomentum,load.motion.kg*sqrt(v[0]*v[0]+v[1]*v[1]+v[2]*v[2]))

proc loadClock*(samples:openArray[LoadSample],dt,grip:float64,
                gravity=9.81,reserve=0.0,attempts=12,blendSeconds=0.5,
                locked:seq[float64] = @[],rating=LegRating()):LoadClock =
  ## Re-time a sampled path without changing joint values. Hold both ends
  ## for one extra tick to include starts and stops. Grow a smooth speed
  ## reduction around each failed load sample, then recompute the reactions.
  ## No playable clock is returned on failure. Acceleration is sampled.
  ## A branch may inherit the prefix of another clock's arrivals, including
  ## the interval crossing the interruption. Never rewrite that history.
  if samples.len<3 or attempts<0 or not (dt>0 and dt<Inf and blendSeconds>0 and blendSeconds<Inf):
    raise newException(ValueError,"Invalid load history or clock")
  result.sourceStep=dt
  var steps=newSeq[float64](samples.high)
  for v in steps.mitems:v=dt
  if locked.len>samples.len or (locked.len>0 and locked[0]!=0):
    raise newException(ValueError,"Invalid inherited load clock")
  for j in 1..<locked.len:
    if not (locked[j]>locked[j-1] and locked[j]<Inf):
      raise newException(ValueError,"Non-increasing inherited time")
    steps[j-1]=locked[j]-locked[j-1]
  for pass in 0..attempts:
    var failed:seq[int]
    result.report=measure(samples,steps,grip,gravity,reserve,failed,rating)
    if failed.len==0:
      result.arrivals.add 0
      for j,step in steps:
        result.arrivals.add(if j+1<locked.len:locked[j+1] else:result.arrivals[^1]+step)
      return
    if pass==attempts or result.report.counts[noSupport]>0:return
    var next=steps
    for i in failed:
      let local=max(steps[max(i-1,0)],steps[min(i,steps.high)])
      for j in max(0,locked.len-1)..<steps.len:
        let d=max(0.0,abs(j.float64+0.5-i.float64)-0.5)*dt/blendSeconds
        if d<1:
          let w=1-d*d*(3-2*d)
          next[j]=max(next[j],dt+w*(local*1.25-dt))
    steps=move(next)

proc auditLoad*(samples:openArray[LoadSample],dt,grip:float64,
                gravity=9.81,reserve=0.0,rating=LegRating()):LoadReport =
  loadClock(samples,dt,grip,gravity,reserve,attempts=0,rating=rating).report
