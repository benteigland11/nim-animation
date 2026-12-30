## A machine's physical assumptions travel with the rig, independently of
## shot timing, renderer and camera. World metres, kilograms, seconds, Y up.
import std/[math,tables]
import ./[api,machine_load]
export machine_load

type
  MachineStrength* = object
    name*:string
    kg*,grip*,reserve*:float64
    leg*:LegRating
  SupportKey* = proc(id:string):string  ## Empty excludes trim from the support hull.
  LoadProbe* = proc(t:float64):LoadSample

func machineStrength*(name:string,kg:float64,leg:LegRating,
                      grip=0.82,reserve=0.02):MachineStrength =
  if name.len==0 or not (kg>0 and grip>0 and reserve>=0 and kg+grip+reserve<Inf):
    raise newException(ValueError,"Invalid machine name, mass, grip or support reserve")
  MachineStrength(name:name,kg:kg,grip:grip,reserve:reserve,
                  leg:legRating(leg.thrust,leg.shear,leg.torque))

proc bindStock*(spec:MachineStrength,art:Sculpture,key:SupportKey):StockLoad =
  if key==nil:raise newException(ValueError,"Missing support selector")
  stockLoad(art,spec.kg,proc(id:string):bool=key(id).len>0,supportKey=key)

proc supportedClock*(spec:MachineStrength,samples:openArray[LoadSample],dt:float64,
                     locked:seq[float64] = @[]):LoadClock =
  for sample in samples:
    var kg=0.0
    for m in sample.masses:kg+=m.kg
    if abs(kg-spec.kg)>spec.kg*1e-5:raise newException(ValueError,"Mismatched stock mass")
  loadClock(samples,dt,spec.grip,reserve=spec.reserve,locked=locked,rating=spec.leg)

func demand*(spec:MachineStrength,a,b,c:LoadSample,dt:float64):Demand =
  let h=groundLoad(a.masses,b.masses,c.masses,b.contacts,dt,spec.grip,reserve=spec.reserve)
  if abs(h.motion.kg-spec.kg)>spec.kg*1e-5:
    raise newException(ValueError,spec.name & " sample mass disagrees with rig")
  spec.leg.assess(h,b.contacts,b.soles,spec.grip)

proc inspectMotion*(spec:MachineStrength,probe:LoadProbe,first,last:float64,
                    hz=96,flight:proc(t:float64):bool=nil):StrengthReport =
  ## Sample one tick beyond either end for real incoming and outgoing
  ## velocities. Skip only explicitly declared, actually unsupported flight.
  if not (first<=last and abs(first)+abs(last)<Inf and hz>0) or probe==nil:
    raise newException(ValueError,"Invalid inspection interval")
  let dt=1.0/hz.float64
  var a=probe(first-dt)
  var b=probe(first)
  for i in 0..int(floor((last-first)*hz.float64+1e-8)):
    let t=first+i.float64*dt
    let c=probe(first+(i+1).float64*dt)
    if flight==nil or not flight(t) or b.contacts.len!=0:
      result.record(spec.demand(a,b,c,dt),t)
    a=move(b)
    b=c
  if result.samples==0:raise newException(ValueError,"No grounded samples in requested interval")

func addMass*(s:var LoadSample,kg:float64,centre:Vec3) =
  if not (kg>0 and kg<Inf):raise newException(ValueError,"Expected positive carrier mass")
  s.masses.add MassPoint(kg:kg,at:[centre[0].float64,centre[1].float64,centre[2].float64])

func addPad*(s:var LoadSample,points:openArray[Vec3],tolerance=0.004'f32) =
  ## One patch per independent load path. Use actual world corners for
  ## tilted soles. A raised corner cannot enlarge the support polygon.
  let start=s.contacts.len
  for p in points:
    if p[1] < -tolerance:raise newException(ValueError,"Contact below floor by " & $(-p[1]))
    if p[1]<=tolerance:s.contacts.add [p[0].float64,p[2].float64]
  if s.contacts.len>start:s.soles.add start

func addShoe*(s:var LoadSample,at:Pose,size:Vec3,tolerance=0.004'f32) =
  var corners:array[8,Vec3]
  for i,v in corners.mpairs:
    template half(j:int):float32=size[j]*(if (i and (1 shl j))==0: -0.5'f32 else:0.5'f32)
    v=at.apply(localPoint(half(0),half(1),half(2))).rawVec3
  s.addPad(corners,tolerance)

proc addContacts*(s:var LoadSample,art:Sculpture,key:SupportKey,tolerance=0.004'f32) =
  ## For rigs with transient dressing, get only the contacts from the mesh.
  ## Mass still follows persistent carriers supplied separately by the rig.
  var patches:OrderedTable[string,seq[Vec3]]
  for p in art.pieces:
    let group=key(p.id.string)
    if group.len==0:continue
    for v in p.mesh.vertices:
      let q=p.toWorld.apply(v).rawVec3
      if q[1]<=tolerance:patches.mgetOrPut(group,@[]).add q
  for points in patches.values:s.addPad(points,tolerance)
