## Carrier points for rigs whose dressing changes during the shot. Read
## the actual bake, including deployed hands, ride and grounded poses.
import std/[strutils,math]
import sculpt/[compose,auto_body,ragdoll]
import ../breakwater/[machine,blocking]
import ../ford_gt/[race_gt,timing,circuit]
from ../ford_gt/apex_gt import gtStrength
import ../ironclad/ironclad
import ./cast_strength

func articulated(s:var LoadSample,spec:MachineStrength,recipe:Recipe,
                 poses:seq[Pose],world:Pose) =
  # Fixed bases have zero solver mass. Reserve one third for the
  # chassis and distribute the rest by the authored moving mass ratios.
  let base=spec.kg/3
  var moving=0.0
  for part in recipe.parts:moving+=part.mass.float64
  for i,part in recipe.parts:
    if part.mass>0:
      s.addMass((spec.kg-base)*part.mass.float64/moving,(world*poses[i]).translationPart)
  s.addMass(base,(world*poses[recipe.partIndex("chassis")]).translationPart)

proc gtProbe*(file:string):LoadProbe =
  let take=apexRig.readRigid(file)
  let gp=buildRaceScene(take).transformers[0].ground
  proc pad(path:string):string =
    if path.endsWith("/tire") or path.endsWith("/bearing/contact"):return path
    if "/sabot/" in path:return if "boot.R" in path:"right" else:"left"
  result=proc(sec:float64):LoadSample =
    let t=sec.float32
    let world=raceFrame(t)*raceAttitude(t)
    var art:Sculpture
    var sample:LoadSample
    proc measure(poses:var seq[Pose],trays:var array[2,Pose],crown:var Pose) =
      sample.articulated(gtStrength,apexRig,poses,world)
    art.emitRunner(root().child("run",world),take,gp,rigTime(t),autoGlassFinish(),t,direct=measure)
    sample.addContacts(art,pad)
    sample

proc crawlerProbe*(file:string):LoadProbe =
  let take=ironcladRig.readRigid(file)
  let gp=ironcladGrounding()
  result=proc(sec:float64):LoadSample =
    let tick=Tick(round(48000*sec).int64)
    let p=solveGroundedPose(gp,ironcladRig,take,tick,ironcladUpperBody)
    result.articulated(crawlerStrength,ironcladRig,p.poses,moveBy(0,0,0))
    for support in gp.supports:
      if int64(tick) in int64(support.activeFrom)..int64(support.activeUntil):
        let i=ironcladRig.partIndex(support.partName)
        result.addShoe(p.poses[i],ironcladRig.parts[i].size)

proc truckProbe*(file:string):LoadProbe =
  let take=machine.machine.readRigid(file)
  result=proc(sec:float64):LoadSample =
    let p=take.deploy(Tick(round(48000*sec).int64))
    let kg=rescueStrength.kg
    result.addMass(kg*0.28,p.body.translationPart)
    result.addMass(kg*0.24,p.pos(p.cab))
    for side,l in p.sides:
      for joint in [l.thigh,l.shin,l.arm,l.fore]:result.addMass(kg*0.045,p.pos(joint))
      for w in l.wheels:
        let centre=p.pos(w)
        result.addMass(kg*0.02,centre)
        # Approximate the finite contact patch on this level road.
        if centre[1]<=tireR+0.004:
          result.addShoe(moveBy(centre[0],centre[1]-tireR,centre[2]),vec3(0.46,0,0.16))
      result.addShoe(p.body*l.foot*moveBy(0,-0.29,-0.55),soleSize)
      if side==starboard and p.brace.engaged>0:
        result.addShoe(p.body*l.fist*moveBy(0,-palmHeight,0),vec3(0.54,0,0.38))

proc inspectFighter*(prefix,actor:string,spec:MachineStrength,first,last:float64,hz:int):bool =
  ## Normal impulses come from the physics solver on its native clock.
  ## Contact normals are aggregated per pair. No tangential impulse is
  ## recorded, so avoid inferring grip or COP from externally struck poses.
  let take=readTake(prefix & ".plan.json",prefix & ".take.json")
  let dt=take.plan.every.float64/take.plan.hz.float64
  if hz<=0 or abs(dt*hz.float64-1)>1e-8:
    raise newException(ValueError,"Use the recorded fight rate of " & $(1/dt) & " Hz")
  if not (first>=0 and last>=first and last<=take.plan.seconds.float64):
    raise newException(ValueError,"Outside fight take")
  var kg=0.0
  var feet=0
  for m in take.plan.masses:
    if m.actor==actor:
      kg+=m.mass
      if ".foot." in m.name:inc feet
  if abs(kg-spec.kg)>spec.kg*1e-5 or feet!=2:
    raise newException(ValueError,"Mismatched fight cast")
  var contacts=0
  var peak=0.0
  var whenPeak=0.0
  echo "seconds,foot,ground_impulse_Ns,mean_contact_N,strut,violations"
  for e in take.touches:
    let t=e.row.float64*dt
    if e.b!= -1 or t<first or t>last:continue
    let part=take.plan.masses[e.a]
    if part.actor!=actor or ".foot." notin part.name:continue
    inc contacts
    let force=e.impulse.float64/dt
    let use=force/spec.leg.thrust
    if use>peak:
      peak=use
      whenPeak=t
    echo t,",",part.name,",",e.impulse,",",force,",",use,",",(if use>1:"strutOverload" else:"")
  if contacts==0:raise newException(ValueError,"No loaded feet in requested interval")
  stderr.writeLine spec.name," / ",contacts," boot contacts. Peak normal load ",round(100*peak,1),"% at ",round(whenPeak,3)," s"
  peak<=1
