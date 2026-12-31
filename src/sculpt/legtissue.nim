## Three elastic volumes per leg in the +Z cast frame. A fixed-rate
## bake makes cuts, out-of-order shutter samples and control renders identical.
import std/math
import ./stride, ./clayclothes
import ../../cg/modeling_tetra_elasticity_nim/src/tetra_elasticity_lib
export stride

const
  sectors=16
  rows=7
  layer=sectors*rows
  step=200'i64
  dt=step.float32/48000

type
  LegRegion* = enum seatPad,thighPad,calfPad
  MuscleGroup* = enum gluteals,quadriceps,hamstrings,plantarFlexors,adductors
  MuscleLoad* = array[MuscleGroup,float32]

type
  MuscleHead* = enum
    gluteusMaximus,gluteusMedius,rectusFemoris,vastusMedialis,vastusLateralis,
    bicepsFemoris,semitendinosus,medialCalf,lateralCalf,soleus,adductorLongus,adductorMagnus
  Belly = object
    zone:LegRegion
    group:MuscleGroup
    centre,span,azimuth,sweep,width,depth,effort:float32

func belly(zone:LegRegion,group:MuscleGroup,centre,span,angle,sweep,width,mm,effort:float32):Belly =
  # Origin at the distal end. Positive angles run around the outside
  # of either limb. Sweep is the change in bearing over one span.
  if not (centre in 0'f32..1'f32 and span in 0.06'f32..0.6 and
      width in 10'f32..100'f32 and mm in 0'f32..20'f32 and effort in 0'f32..2'f32):
    raise newException(ValueError,"Invalid muscle attachment")
  Belly(zone:zone,group:group,centre:centre,span:span,azimuth:degToRad(angle),
    sweep:degToRad(sweep),width:degToRad(width),depth:mm*0.001,effort:effort)

const atlas:array[MuscleHead,Belly]=[
  gluteusMaximus:belly(seatPad,gluteals,0.43,0.34,165,19,60,12,1.12),
  gluteusMedius:belly(seatPad,gluteals,0.66,0.28,105,8,43,6,0.72),
  rectusFemoris:belly(thighPad,quadriceps,0.43,0.28,4,5,23,10,1.14),
  vastusMedialis:belly(thighPad,quadriceps,0.185,0.15,-39,-12,30,13,1.22),
  vastusLateralis:belly(thighPad,quadriceps,0.39,0.28,61,16,35,14,1.16),
  bicepsFemoris:belly(thighPad,hamstrings,0.42,0.27,143,14,32,13,1.16),
  semitendinosus:belly(thighPad,hamstrings,0.36,0.28,-151,-11,29,11,1.14),
  medialCalf:belly(calfPad,plantarFlexors,0.59,0.20,-153,10,31,14,1.18),
  lateralCalf:belly(calfPad,plantarFlexors,0.68,0.18,145,-9,29,12,1.10),
  soleus:belly(calfPad,plantarFlexors,0.43,0.24,180,0,80,7,0.65),
  adductorLongus:belly(thighPad,adductors,0.67,0.26,-51,17,25,8,0.91),
  adductorMagnus:belly(thighPad,adductors,0.64,0.32,-125,13,29,10,1.04)]

func influence(b:Belly,bearing,v:float32):float32 =
  let x=(v-b.centre)/b.span
  let d=bearing-b.azimuth-b.sweep*x
  # Chord distance is continuous across the rear seam. Both tendons
  # fall to zero at the endpoints, including for short distal bellies.
  exp(-x*x-2*(1-cos(d))/(b.width*b.width))*ease(0,0.13,v)*ease(1,0.86,v)

func muscleDepth*(zone:LegRegion,left:bool,u,v:float32):float32 =
  ## Resting relief in metres in the same coordinates as tissueShift.
  let a=(if left:Turn else: -Turn)*u
  for b in atlas:
    if b.zone==zone:result+=b.depth*b.influence(a,v)

type
  HeadLoads* = array[MuscleHead,float32]
  LegMaterial* = object
    gains:HeadLoads
    thighScale,seatScale:float32
    density,stiffness,bulk,damping,drive:float32
    iterations:int
  LegRecruitment* = proc(t:Tick,i:int,baseline:MuscleLoad):MuscleLoad {.closure,noSideEffect.}
  LegTrack* = proc(t:Tick):WalkPose {.closure,noSideEffect.}
  LegStats* = object
    minRatio*,maxRatio*,totalRatio*,travelMm*:float32
  Layer = array[layer,Vec3]
  Grid = array[2*layer,Vec3]
  Region = object
    rest,now,old:Grid
    solid:Solid
    pull:array[MuscleHead,Layer]
  SurfaceMotion = object
    offset:Layer
    stats:LegStats
  LegSample* = object
    loads:array[2,MuscleLoad]
    tension:array[2,HeadLoads]
    pads:array[2,array[LegRegion,SurfaceMotion]]
  LegTake* = ref object
    first,last:Tick
    frames:seq[LegSample]

func legMaterial*(stiffness=36000'f32,bulk=335000'f32,damping=49'f32,
                  driveMm=3.8'f32,density=995'f32,iterations=8):LegMaterial =
  ## Studio controls. Moduli in pascals, damping in inverse seconds,
  ## deep contraction in mm and density in kg/m³.
  if not (stiffness in 1000'f32..1e6'f32 and bulk in 5000'f32..1e7'f32 and
      damping in 0'f32..400'f32 and driveMm in 0'f32..7'f32 and
      density in 200'f32..2000'f32 and iterations in 1..32):
    raise newException(ValueError,"Invalid lower body material")
  result=LegMaterial(thighScale:1,seatScale:1,stiffness:stiffness,bulk:bulk,damping:damping,
    drive:driveMm*0.001,density:density,iterations:iterations)

  for gain in result.gains.mitems:gain=1

const naturalLegs* = legMaterial()

func scaledPads*(m:LegMaterial,seat,thigh:float32):LegMaterial =
  ## Transverse scale of the rest solids. Preserve distal attachments.
  if not (seat in 0.7'f32..1.3'f32 and thigh in 0.7'f32..1.3'f32):
    raise newException(ValueError,"Invalid leg tissue scale")
  result=m
  result.seatScale=seat
  result.thighScale=thigh

func withStrength*(m:LegMaterial,head:MuscleHead,gain:float32):LegMaterial =
  ## Scale one muscle's active pull without resizing its resting outline.
  if not (gain in 0'f32..1.5):raise newException(ValueError,"Muscle gain outside 0..1.5")
  result=m
  result.gains[head]=gain

template muscleDrive*(base:LegMaterial,head:static[MuscleHead],gain:static[float32]):LegMaterial =
  static:doAssert gain in 0'f32..1.5,"Muscle drive requires gain from 0 to 1.5"
  base.withStrength(head,gain)

func node(i,j:int):int = (i mod sectors)+j*sectors

func lattice():array[6*sectors*(rows-1),Tetrahedron] =
  # Close the circumferential seam. Use the same face diagonal as the
  # triangle interpolation in tissueShift, including at the last sector.
  var n=0
  for j in 0..<rows-1:
    for i in 0..<sectors:
      let a=node(i,j)
      let x=node(i+1,j)-a
      for p in [[x,sectors,layer],[x,layer,sectors],[sectors,x,layer],
                [sectors,layer,x],[layer,x,sectors],[layer,sectors,x]]:
        result[n]=[a,a+p[0],a+p[0]+p[1],a+p[0]+p[1]+p[2]]
        inc n

const cells=lattice()

# Compile the mirrored fibre directions at each material point once.
# A shortening fibre draws the two slopes towards the belly and expands
# transversely. The compliant outer nodes follow through the tetrahedra.
const fibres=block:
  var table:array[bool,array[MuscleHead,Layer]]
  for left in [false,true]:
    let side=if left:1'f32 else: -1'f32
    for head,b in atlas:
      for j in 1..<rows-1:
        let v=j.float32/(rows-1)
        let x=(v-b.centre)/b.span
        for i in 0..<sectors:
          let a=Turn*i.float32/sectors
          let radial=vec3(sin(a),0,cos(a))
          let along=vec3(side*b.sweep*cos(a),1,-side*b.sweep*sin(a))
          table[left][head][node(i,j)]=(radial-along*(0.85*x))*
            (b.effort*b.influence(side*a,v))
  table

func makeRegion(zone:LegRegion,leg:LegPose,m:LegMaterial,left:bool):Region =
  for head,b in atlas:
    if b.zone!=zone:continue
    for k,displacement in fibres[left][head]:
      result.pull[head][k]=displacement*m.drive
  let span=case zone
    of seatPad:0.19'f32
    of thighPad:length(leg.hip-leg.knee)
    of calfPad:length(leg.knee-leg.ankle)
  if not (span in 0.12'f32..0.8'f32):raise newException(ValueError,"Invalid segment length")
  var fixed:array[2*layer,bool]
  for j in 0..<rows:
    let v=j.float32/(rows-1)
    let radius=case zone
      of seatPad:(0.074+0.018*sin(v*PI.float32))*m.seatScale
      of thighPad:0.048+(0.080*m.thighScale-0.048)*ease(0,0.82,v)
      of calfPad:0.032+0.028*sin(PI.float32*v)*ease(0,0.55,v)
    for i in 0..<sectors:
      let a=Turn*i.float32/sectors
      let relief=muscleDepth(zone,left,i.float32/sectors,v)
      for z in 0..1:
        let k=node(i,j)+layer*z
        let r=(radius+relief*0.64)*(if z==0:0.54 else:1.0)
        result.rest[k]=vec3(sin(a)*r,(v-0.5)*span,cos(a)*r*1.14)
        fixed[k]=z==0 or j==0 or j==rows-1
  result.solid=elasticSolid(result.rest,cells,fixed,m.density,m.stiffness,m.bulk)
  result.now=result.rest
  result.old=result.rest

func mount(w:WalkPose,i:int,zone:LegRegion):Pose =
  let leg=w.legs[i]
  if zone==seatPad:
    let p=leg.hip
    return moveBy(p[0],p[1],p[2])*yaw(radians(w.twist))*roll(radians(-w.tilt))
  let top=if zone==thighPad:leg.hip else:leg.knee
  let base=if zone==thighPad:leg.knee else:leg.ankle
  let p=(top+base)*0.5
  let up=unit(top-base)
  moveBy(p[0],p[1],p[2])*pitch(radians(arctan2(up[2],up[1])))*
    roll(radians(-arcsin(clamp(up[0],-1'f32,1'f32))))

func activation(before,leg:LegPose):MuscleLoad =
  # Estimate recruitment from support, knee bend and relative motion.
  # Work in the cast frame (+Z forward) so root translation cancels.
  let flex=1-dot(unit(leg.hip-leg.knee),unit(leg.knee-leg.ankle))
  let swing=1-leg.support
  let advance=((leg.knee-leg.hip)-(before.knee-before.hip))[2]/dt
  let extend=((leg.ankle-leg.knee)-(before.ankle-before.knee))[2]/dt
  result[gluteals]=leg.support*(0.65+0.35*ease(0,0.55,-advance))
  result[quadriceps]=leg.support*(0.36+0.64*ease(0,0.15,flex))+
    swing*0.42*ease(0,1.2,extend)
  # Posterior thigh brakes the extending lower leg in late swing.
  result[hamstrings]=leg.support*0.27+swing*(0.30*ease(0,0.8,-extend)+
    0.78*ease(0,1.4,extend)*ease(0,0.12,(leg.knee-leg.hip)[2]))
  # Resist lateral displacement under load. Keep an unloaded, stationary
  # limb passive so individual heads can still be isolated in a take.
  let spread=abs(unit(leg.hip-leg.knee)[0])
  result[adductors]=leg.support*(0.34+0.42*ease(0,0.26,spread)+0.24*ease(0,0.6,flex))
  result[plantarFlexors]=leg.support*(0.24+0.76*ease(0,0.22,leg.pitch))

func muscleLoad*(s:LegSample,left:bool):MuscleLoad=s.loads[int(left)]

func headLoad*(sample:LegSample,left:bool):HeadLoads =
  ## Effective drive, including casting gains and changes of leverage.
  ## Animation controls, not forces in newtons.
  sample.tension[int(left)]

func distribute(load:MuscleLoad,leg:LegPose,m:LegMaterial):HeadLoads =
  # The rectus and long hamstrings span the hip and knee. Approximate
  # excursion with opposing lever arms. A deeply flexed knee shortens
  # gastrocnemius and shifts ankle work towards the single-joint soleus.
  let thigh=unit(leg.hip-leg.knee)
  let shin=unit(leg.knee-leg.ankle)
  let bend=arccos(clamp(dot(thigh,shin),-1'f32,1'f32))
  let hip=arctan2(-thigh[2],thigh[1])
  let ankle=arctan2(shin[2],shin[1])-leg.pitch
  let bent=ease(0.20,1.42,bend)
  for head,b in atlas:
    let leverage=case head
      of rectusFemoris:1+0.24*(bend-hip)
      of vastusMedialis:1.16-0.23*bent
      of vastusLateralis:0.92+0.24*bent
      of semitendinosus,bicepsFemoris:1+0.24*(hip-bend)
      of medialCalf,lateralCalf:1-0.31*bent+0.17*ankle
      of soleus:0.92+0.38*bent
      of adductorLongus:1-0.22*hip
      of adductorMagnus:1+0.25*hip
      of gluteusMaximus:1+0.24*hip
      of gluteusMedius:1+0.44*abs(thigh[0])
    result[head]=load[b.group]*m.gains[head]*clamp(leverage,0.60'f32,1.28'f32)

proc advance(r:var Region,prev,now,next:Pose,zone:LegRegion,
             load:HeadLoads,m:LegMaterial):SurfaceMotion =
  let decay=exp(-dt*m.damping)
  let back=inverse(next).value
  var predicted=r.rest
  for j in 1..<rows-1:
    for i in 0..<sectors:
      let k=node(i,j)
      for head,level in load:
        if atlas[head].zone==zone:predicted[k]=predicted[k]+r.pull[head][k]*level
      # Free flight in the parent frame, with damping only on velocity
      # relative to the moving support. Constant translation cancels.
      let h=k+layer
      let q=Point[Local](r.now[h])
      let current=apply(now,q).rawVec3
      let carry=current-apply(prev,q).rawVec3
      let relative=apply(prev,Direction[Local](r.now[h]-r.old[h])).rawVec3
      predicted[h]=apply(back,Point[Local](current+carry+relative*decay)).rawVec3
  let stats=r.solid.project(predicted,dt,m.iterations)
  if stats.minRatio<=0:raise newException(ValueError,"Inverted lower body tissue cell")
  r.old=r.now
  r.now=predicted
  result.stats=LegStats(minRatio:stats.minRatio,maxRatio:stats.maxRatio,totalRatio:stats.totalRatio)
  for k in 0..<layer:
    let d=predicted[k+layer]-r.rest[k+layer]
    result.offset[k]=apply(next,Direction[Local](d)).rawVec3
    result.stats.travelMm=max(result.stats.travelMm,length(d)*1000)

proc bakeLegs*(track:LegTrack,first,last:Tick,material=naturalLegs,
               muscles:LegRecruitment=nil):LegTake =
  ## Include one velocity sample before first, and round the final solve
  ## up to the next physics tick for subframe interpolation.
  if track==nil or int64(first)>=int64(last) or material.iterations==0 or
      int64(first)<low(int64)+step or int64(last)>high(int64)-step:
    raise newException(ValueError,"Invalid leg performance")
  result=LegTake(first:first,last:last)
  var previous=track(Tick(int64(first)-step))
  var current=track(first)
  var regions:array[2,array[LegRegion,Region]]
  var frame:LegSample
  for i in 0..1:
    for zone in LegRegion:
      regions[i][zone]=makeRegion(zone,current.legs[i],material,i==1)
      frame.pads[i][zone].stats=LegStats(minRatio:1,maxRatio:1,totalRatio:1)
  result.frames.add frame
  if movementOnly:return # One resting sample stands for the whole take.
  var time=int64(first)
  while time<int64(last):
    time+=step
    let next=track(Tick(time))
    for i in 0..1:
      var target=activation(current.legs[i],next.legs[i])
      if muscles!=nil:target=muscles(Tick(time),i,target)
      # Filter the recruitment signal on the solver clock. Muscle tension
      # decays more slowly than it develops when a foot leaves the floor.
      for g,value in frame.loads[i].mpairs:
        let tau=if target[g]>value:0.031'f32 else:0.066'f32
        value+=(target[g]-value)*(1-exp(-dt/tau))
      frame.tension[i]=distribute(frame.loads[i],next.legs[i],material)
      for zone in LegRegion:
        frame.pads[i][zone]=regions[i][zone].advance(previous.mount(i,zone),
          current.mount(i,zone),next.mount(i,zone),zone,frame.tension[i],material)
    result.frames.add frame
    previous=current
    current=next

template legPerformance*(track:LegTrack,first,last:static[Tick],
                         material:LegMaterial=naturalLegs):LegTake =
  static:doAssert int64(first)<int64(last),"Leg performance needs an increasing interval"
  bakeLegs(track,first,last,material)

func sampleLegs*(take:LegTake,t:Tick):LegSample =
  if take==nil or int64(t)<int64(take.first) or int64(t)>int64(take.last):
    raise newException(ValueError,"Outside leg performance")
  if take.frames.len==1:return take.frames[0]
  let elapsed=int64(t)-int64(take.first)
  let n=int(elapsed div step)
  let f=(elapsed mod step).float32/step.float32
  result=take.frames[n]
  if f==0:return
  for i in 0..1:
    for group,l in result.loads[i].mpairs:l+=f*(take.frames[n+1].loads[i][group]-l)
    for h,l in result.tension[i].mpairs:l+=f*(take.frames[n+1].tension[i][h]-l)
    for zone in LegRegion:
      let b=take.frames[n+1].pads[i][zone]
      template pad:untyped = result.pads[i][zone]
      for k,d in pad.offset.mpairs:d=d+(b.offset[k]-d)*f
      # Report conservative cell bounds over the two adjacent solves.
      pad.stats.minRatio=min(pad.stats.minRatio,b.stats.minRatio)
      pad.stats.maxRatio=max(pad.stats.maxRatio,b.stats.maxRatio)
      pad.stats.totalRatio+=f*(b.stats.totalRatio-pad.stats.totalRatio)
      pad.stats.travelMm=0
      for d in pad.offset:pad.stats.travelMm=max(pad.stats.travelMm,length(d)*1000)

func legStats*(s:LegSample,left:bool,zone:LegRegion):LegStats=s.pads[int(left)][zone].stats

func tissueShift*(s:LegSample,left:bool,zone:LegRegion,u,v:float32):Vec3 =
  ## u wraps from the front toward +X. v goes from distal to proximal.
  let x=(u-floor(u))*sectors
  let y=clamp(v,0'f32,1'f32)*(rows-1)
  let i=int(x)
  let j=min(rows-2,int(y))
  let a=x-i.float32
  let b=y-j.float32
  template d(x,y:int):Vec3=s.pads[int(left)][zone].offset[node(x,y)]
  d(i,j)*(1-max(a,b))+d(i+1,j+1)*min(a,b)+
    (if a>b:d(i+1,j)*(a-b) else:d(i,j+1)*(b-a))
