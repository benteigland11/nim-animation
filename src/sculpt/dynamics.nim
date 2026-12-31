## Local-space particle dynamics. Metres, kilograms, seconds and 48 kHz scene ticks.
## XPBD distance constraints, ordered projection, kinematic anchors and contact.
## See examples/sculpt/DYNAMICS.md for the sampling and cache contracts.
import std/[math, tables, options]
import ../cache/store as storage
import ../cache/sha256 as digest
import ./forms, ./clayclothes
import ../../cg/modeling_inertial_response_nim/src/inertial_response_lib
from ../../cg/modeling_mesh_clearance_nim/src/mesh_clearance_lib import nearestWeights, closePairs
import ../../cg/modeling_hinge_drive_nim/src/hinge_drive_lib
export forms, hinge_drive_lib

const
  SolverVersion* = "sculpt-xpbd-1"
  maxNodes = 250_000
  maxAxes=6
  maxLinks = 2_000_000

type
  Particle* = distinct int
  SheetVelocity* = proc(u,v:float32): Direction[Local] {.closure.}
  PathFn* = proc(time: Tick): Point[Local] {.closure, noSideEffect.}
  WindFn* = proc(p: Point[Local], time: Tick): Direction[Local] {.closure, noSideEffect.}
  SdfColliderFn* = proc(p: Point[Local], time: Tick): float32 {.closure, noSideEffect.}
  SolverSettings* = object
    stepTicks*, iterations*, checkpointSteps*, maxCheckpoints*: int
    gravity*: Direction[Local]
    damping*, airDensity*: float32
  AngleTrack* = proc(t:Tick):float32 {.closure,noSideEffect.}
  MountTrack* = proc(t:Tick):Pose {.closure,noSideEffect.}
  Motor = object
    drive:HingeDrive
    target:AngleTrack
  HingeAxis* = object
    id*:Particle
    pivot*,axis*:Vec3
  HingeSample* = object
    angle*,speed*:float32 # radians and radians/s
    motor*,contact*:float32 # N m. Contact averaged over the last solver step.
  Chain = ref object
    base:MountTrack
    axes:seq[HingeAxis]
  Node = object
    motor:int
    stretchLimit:float32
    start: Point[Local]
    velocity: Direction[Local]
    invMass: float32
    anchor,base: PathFn
    window:int
    spring,drag:float32 # driven displacement, measured from the motor target
    guide:int # 1-based support slot for a transported cloth panel
  LinkKind* = enum structural, diagonal, bending, tether
  Link = object
    a,b: int
    length, compliance: float32
    kind: LinkKind
  Face = array[3, int]
  Obstacle = object
    chain:Chain
    response,tip,first,past:int # offsets are 1-based, zero means prescribed
    leverage:float32
    center: PathFn # nil for a static obstacle
    origin, normal: Vec3
    radius, friction: float32
  SdfObstacle = object
    sdf: SdfColliderFn
    friction, compliance, margin: float32
  SurfaceTrack* = proc(t:Tick):seq[Point[Local]] {.closure,noSideEffect.}
  DrapeSurface = object
    first,count:int
    body:SurfaceTrack
    faces:seq[array[3,int32]]
    clearance,travel,friction:float32
    reaction:int
    exchange:bool
    regions,lining:seq[int]
    weights,limits,reserve,gaps:seq[float32]
  Support = object
    id:int
    origin,previous,normal:Vec3
    gap,limit,friction:float32
    reaction:int
    layered,exchange:bool
    weight,reserve:float32
  System* = object
    motors:seq[Motor]
    shells:seq[DrapeSurface]
    nodes: seq[Node]
    links: seq[Link]
    faces: seq[Face]
    obstacles, guards: seq[Obstacle]
    sdfObstacles: seq[SdfObstacle]
    spacing,rub:float32
    wind: WindFn
  ParticleFrame* = object
    loads:seq[float32]
    time*: Tick
    positions*: seq[Point[Local]]
    velocities*: seq[Direction[Local]]
  Diagnostics* = object
    particles*, links*, triangles*, contacts*: int
    maxStretch*, maxCompression*, maxSpeed*, maxPenetration*, maxPinError*: float32
    worstLink*: int
    stretchByKind*, compressionByKind*: array[LinkKind,float32]
  SimulationReport* = object
    name*: string
    solver*: string
    stepTicks*, iterations*: int
    metrics*: Diagnostics
  ReplayStats* = object
    steps*, restores*, checkpoints*, checkpointBytes*: int
    diskHits*, diskWrites*, corruptions*: int
  Simulation* = ref object
    panels:seq[array[3,int32]]
    model: System
    cfg: SolverSettings
    origin: int64
    cursor: ParticleFrame
    saved: seq[ParticleFrame]
    future: ParticleFrame
    work: ReplayStats
    disk: CacheStore
    identity: string
    hung: bool            # Clay: cloth on the posed body, nothing integrated.
    lift: seq[float32]    # Its distance from the body, as cut.
    pins: seq[int]        # Sewn points. The unseen ends of tethers stay out.
  Sheet* = object
    first: int
    cols*, rows*: int  ## cell counts, not vertex counts
  Strand* = object
    first: int
    segments*: int
  Fabric* = object
    first: int
    reference: Mesh
  Contact = object
    base,priorBase:Pose
    center, previous, normal: Vec3
    friction, radius: float32

func settings*(stepTicks = 200, iterations = 10,
               gravity = localOffset(0,-9.81,0), damping = 0.75'f32,
               airDensity = 1.225'f32, checkpointSteps = 60,
               maxCheckpoints = 32): SolverSettings =
  SolverSettings(stepTicks: stepTicks, iterations: iterations, gravity: gravity,
    damping: damping, airDensity: airDensity, checkpointSteps: checkpointSteps,
    maxCheckpoints: maxCheckpoints)

func nonnegative(x: float32): bool = x >= 0 and isFinite(x)
func count*(system: System): int = system.nodes.len
func constraintCount*(system: System): int = system.links.len

proc check(system: System, id: Particle) =
  if int(id) notin 0..<system.nodes.len: raise newException(ValueError, "Unknown particle " & $int(id))

proc particle*(system: var System, start: Point[Local], mass = 1'f32,
               velocity = localOffset(0,0,0)): Particle =
  if not isFinite(start) or not isFinite(velocity) or not isFinite(mass) or
     mass < 1e-9 or mass > 1e9 or system.nodes.len >= maxNodes:
    raise newException(ValueError, "Invalid particle position, velocity, mass or count")
  result = Particle(system.nodes.len)
  system.nodes.add Node(start: start, velocity: velocity, invMass: 1'f32/mass)

proc responseNode*(system:var System,mass,stiffness,damping:float32):Particle =
  ## Spring-damped displacement from a driven path. The motor balances
  ## gravity. Contact impulses are integrated in the parent frame.
  if not nonnegative(stiffness) or stiffness==0 or not nonnegative(damping):
    raise newException(ValueError,"Invalid response spring")
  result=system.particle(localPoint(0,0,0),mass)
  system.nodes[int(result)].spring=stiffness
  system.nodes[int(result)].drag=damping

proc inertialNode*(system:var System,base:PathFn,mass,stiffness,damping:float32,
                   windowTicks=600):Particle =
  ## A spring displacement relative to a moving base. The acceleration
  ## estimate uses three samples ending at the current tick, never a future pose.
  if base==nil or windowTicks notin 1..48000:raise newException(ValueError,"Invalid motion history")
  result=system.responseNode(mass,stiffness,damping)
  system.nodes[int(result)].base=base
  system.nodes[int(result)].window=windowTicks

proc pin*(system: var System, id: Particle, motion: PathFn = nil) =
  system.check(id)
  system.nodes[int(id)].invMass = 0
  system.nodes[int(id)].anchor = motion

proc setMass*(system: var System, id: Particle, mass: float32) =
  system.check(id)
  if system.nodes[int(id)].invMass == 0 or mass < 1e-9 or mass > 1e9 or not isFinite(mass):
    raise newException(ValueError, "Expected a free particle and positive finite mass")
  system.nodes[int(id)].invMass = 1'f32/mass

proc connect*(system: var System, a,b: Particle, compliance = 0'f32,
              restLength = metres(0), kind = structural) =
  ## A zero restLength uses the initial separation. Compliance is inverse stiffness.
  system.check(a)
  system.check(b)
  let length = if restLength.toFloat32 == 0:
                 length(system.nodes[int(a)].start-system.nodes[int(b)].start)
               else: restLength.toFloat32
  if int(a) == int(b) or not nonnegative(compliance) or
      not isFinite(length) or length < 1e-7 or system.links.len >= maxLinks:
    raise newException(ValueError, "Invalid distance constraint")
  system.links.add Link(a: int(a), b: int(b), length: length, compliance: compliance, kind: kind)

proc limitSpan*(system: var System, a,b: Particle, maximum: Metres,
                compliance = 0'f32) =
  ## Unilateral tether. Loose endpoints feel no force until the span is taut.
  if maximum.toFloat32 <= 0: raise newException(ValueError, "Expected a positive span")
  system.connect(a,b,compliance,maximum,tether)

proc guideNode*(model:var System,node:Particle,path:PathFn,origin:Tick,
                slack:Metres,compliance=0'f32) =
  ## Zero slack locks the particle. Otherwise a separate, massless guide
  ## caps travel while leaving gravity and collisions active inside the span.
  let length=slack.toFloat32
  if path==nil or not (length>=0 and isFinite(length) and compliance>=0 and isFinite(compliance)):
    raise newException(ValueError,"Invalid motion constraint")
  if length==0:
    model.pin(node,path)
  else:
    model.check(node)
    if length<1e-7 or model.links.len>=maxLinks:raise newException(ValueError,"Invalid tether span or count")
    let handle=model.particle(path(origin))
    model.pin(handle,path)
    model.limitSpan(node,handle,slack,compliance)

proc airflow*(system: var System, field: WindFn) =
  system.wind = field

proc ground*(system: var System, point: Point[Local], up = localOffset(0,1,0),
             friction = 0.35'f32) =
  if not isFinite(point) or not (friction >= 0 and friction <= 1):
    raise newException(ValueError, "Invalid ground or friction")
  system.obstacles.add Obstacle(origin: point.rawVec3, normal: unit(up.rawVec3), friction: friction)

proc sphereCollider*(system: var System, center: PathFn, radius: Metres, friction = 0.15'f32) =
  if center == nil or not isFinite(radius.toFloat32) or radius.toFloat32 <= 0 or
      not (friction >= 0 and friction <= 1):
    raise newException(ValueError, "Invalid spherical collider")
  system.obstacles.add Obstacle(center: center, radius: radius.toFloat32, friction: friction)

proc sphereCollider*(system: var System, center: Point[Local], radius: Metres, friction = 0.15'f32) =
  if not isFinite(center): raise newException(ValueError, "Invalid spherical collider position")
  if not isFinite(radius.toFloat32) or radius.toFloat32 <= 0 or not (friction >= 0 and friction <= 1):
    raise newException(ValueError, "Invalid spherical collider")
  system.obstacles.add Obstacle(origin: center.rawVec3, radius: radius.toFloat32, friction: friction)

proc addSdfCollider*(system: var System, sdf: SdfColliderFn, friction = 0.45'f32,
                     compliance = 0.0'f32, margin = 0.0'f32) =
  ## Attach an analytic/procedural Signed-Distance collider with Coulomb friction and
  ## optional soft-tissue pad compliance (compliance = 0 -> rigid body/shoulder collider).
  if sdf == nil or not (friction >= 0 and friction <= 1) or not nonnegative(compliance) or
     not nonnegative(margin):
    raise newException(ValueError, "Invalid SDF collider parameters")
  system.sdfObstacles.add SdfObstacle(sdf: sdf, friction: friction, compliance: compliance, margin: margin)

func node*(s: Sheet, col, row: int): Particle =
  if col notin 0..s.cols or row notin 0..s.rows or s.cols < 1 or s.rows < 1:
    raise newException(ValueError, "Sheet index out of range")
  Particle(s.first + row*(s.cols+1)+col)

func node*(s: Strand, i: int): Particle =
  if i notin 0..s.segments or s.segments < 1:
    raise newException(ValueError, "Strand index out of range")
  Particle(s.first+i)

proc strand*(system: var System, segments: int, spine: Curve, mass = 0.1'f32,
             stretch = 1e-6'f32, flex = 0.003'f32): Strand =
  if segments notin 1..<maxNodes or not nonnegative(stretch) or not nonnegative(flex):
    raise newException(ValueError, "Invalid strand settings")
  result = Strand(first: system.count, segments: segments)
  let links = system.links.len
  try:
    for i in 0..segments:
      let id = system.particle(spine(i.float32/segments.float32), mass/(segments+1).float32)
      if i > 0: system.connect(result.node(i-1), id, stretch)
      if i > 1: system.connect(result.node(i-2), id, flex, kind=bending)
  except CatchableError:
    system.nodes.setLen(result.first)
    system.links.setLen(links)
    raise

func checkCell(system: System, face: Face) =
  let p = system.nodes[face[0]].start
  let area = length(cross(system.nodes[face[1]].start-p, system.nodes[face[2]].start-p))
  if not isFinite(area) or area <= 1e-12: raise newException(ValueError, "Collapsed cloth cell")

proc cloth*(system: var System, cols, rows: int, surface: Surface,
            mass = 0.25'f32, stretch = 0.00001'f32, shear = 0.0002'f32,
            flex = 0.008'f32, initial: Surface = nil, drift: SheetVelocity = nil): Sheet =
  ## Warps, wefts, both diagonals, and compliant two-hop bending surrogates.
  ## Surface sets rest lengths. Supply initial for a different starting pose
  ## and drift for starting velocities in metres per second at the same UVs.
  if cols notin 1..<maxNodes or rows notin 1..<maxNodes or
     (cols+1)*(rows+1) > maxNodes-system.count or not nonnegative(stretch) or
     not nonnegative(shear) or not nonnegative(flex):
    raise newException(ValueError, "Invalid cloth resolution or compliance")
  result = Sheet(first: system.count, cols: cols, rows: rows)
  let links = system.links.len
  let faces = system.faces.len
  try:
    for j in 0..rows:
      for i in 0..cols:
        let areaShare = (if i in [0,cols]: 0.5'f32 else: 1'f32) *
                        (if j in [0,rows]: 0.5'f32 else: 1'f32)
        let q = system.particle(surface(i.float32/cols.float32, j.float32/rows.float32),
                                mass*areaShare/(cols*rows).float32)
        if i > 0: system.connect(result.node(i-1,j), q, stretch)
        if j > 0: system.connect(result.node(i,j-1), q, stretch)
        if i > 1: system.connect(result.node(i-2,j), q, flex, kind=bending)
        if j > 1: system.connect(result.node(i,j-2), q, flex, kind=bending)
        if i > 0 and j > 0:
          let a = result.node(i-1,j-1)
          let b = result.node(i,j-1)
          let c = result.node(i-1,j)
          system.connect(a, q, shear, kind=diagonal)
          system.connect(b, c, shear, kind=diagonal)
          for face in [[int(a), int(b), int(q)], [int(a), int(q), int(c)]]:
            system.checkCell(face)
            system.faces.add face
    if initial != nil or drift != nil:
      for j in 0..rows:
        for i in 0..cols:
          let u = i.float32 / cols.float32
          let v = j.float32 / rows.float32
          let k = int(result.node(i,j))
          if initial != nil: system.nodes[k].start = initial(u,v)
          if drift != nil: system.nodes[k].velocity = drift(u,v)
          if not isFinite(system.nodes[k].start) or not isFinite(system.nodes[k].velocity):
            raise newException(ValueError, "Nonfinite cloth pose or velocity")
      if initial != nil:
        for k in faces..<system.faces.len: system.checkCell(system.faces[k])
  except CatchableError:
    system.nodes.setLen(result.first)
    system.links.setLen(links)
    system.faces.setLen(faces)
    raise

func position*(frame: ParticleFrame, id: Particle): Point[Local] =
  if int(id) notin 0..<frame.positions.len: raise newException(ValueError, "Particle missing from sample")
  frame.positions[int(id)]

func target(node: Node, time: Tick): Point[Local] =
  result = if node.anchor == nil: node.start else: node.anchor(time)
  if not isFinite(result): raise newException(ValueError, "Nonfinite anchor at tick " & $int64(time))

func contacts(obstacles:openArray[Obstacle], a,b: Tick): seq[Contact] =
  for collider in obstacles:
    var c = Contact(normal: collider.normal, radius: collider.radius,
      friction: collider.friction, center: collider.origin, previous: collider.origin)
    if collider.chain!=nil:
      c.base=collider.chain.base(b)
      c.priorBase=collider.chain.base(a)
    if collider.center != nil:
      c.center = collider.center(b).rawVec3
      c.previous = collider.center(a).rawVec3
      if not isFinite(c.center) or not isFinite(c.previous):
        raise newException(ValueError, "Nonfinite collider at tick " & $int64(b))
    result.add c

proc faceSphere*(system:var System, center:PathFn, radius:Metres, friction=0.3'f32) =
  ## Collide with the entire triangulated cloth, including face interiors.
  ## Discrete contact. Keep relative travel per substep well below the radius.
  if center==nil or not (radius.toFloat32>0 and isFinite(radius.toFloat32)) or
      not (friction>=0 and friction<=1):
    raise newException(ValueError,"Invalid face collider")
  system.guards.add Obstacle(center:center,radius:radius.toFloat32,friction:friction)

proc reactiveSphere*(system:var System,cloth:Fabric,centre:PathFn,radius:Metres,
                     driver:Particle,friction=0.3'f32,tip=Particle(-1),leverage=0'f32) =
  ## A moving sphere whose centre includes a dynamic translation and optionally
  ## a weighted second displacement. Use a zero path for an absolute particle.
  system.check(driver)
  if not (leverage>=0 and leverage<=1) or cloth.reference==nil or
      cloth.first+cloth.reference.vertices.len>system.count:
    raise newException(ValueError,"Invalid contact binding")
  if leverage>0:system.check(tip)
  let first=cloth.first
  let past=first+cloth.reference.vertices.len
  if int(driver) in first..<past or (leverage>0 and
      (int(tip)==int(driver) or int(tip) in first..<past)):
    raise newException(ValueError,"Contact driver must be independent of the panel")
  system.faceSphere(centre,radius,friction)
  system.guards[^1].response=int(driver)+1
  system.guards[^1].first=first
  system.guards[^1].past=past
  if leverage>0:
    system.guards[^1].tip=int(tip)+1
    system.guards[^1].leverage=leverage

proc hingeNode*(system:var System,drive:HingeDrive,target:AngleTrack):Particle =
  ## X holds an angle in radians, measured from the bind pose. The pivot
  ## and axis belong to the chain, so multiple pads can share this motor.
  if target==nil or drive.stiffness<=0:
    raise newException(ValueError,"A driven hinge needs a target and restoring torque")
  let h=hingeDrive(drive.inertia,drive.stiffness,drive.damping,drive.lower,drive.upper)
  result=system.responseNode(h.inertia,h.stiffness,h.damping)
  system.motors.add Motor(drive:h,target:target)
  system.nodes[int(result)].motor=system.motors.len

func hingeSample*(sim:Simulation,frame:ParticleFrame,id:Particle):HingeSample =
  sim.model.check(id)
  let slot=sim.model.nodes[int(id)].motor-1
  if slot notin 0..<frame.loads.len:raise newException(ValueError,"Expected a sampled hinge")
  let motor=sim.model.motors[slot]
  let state=HingeState(angle:frame.position(id).x,speed:frame.velocities[int(id)].rawVec3[0])
  result=HingeSample(angle:state.angle,speed:state.speed,contact:frame.loads[slot],
    motor:motor.drive.motorTorque(state,motor.target(frame.time)))

proc hingedSphere*(system:var System,cloth:Fabric,base:MountTrack,point:Point[Local],
                   radius:Metres,wrist:Particle,joints:openArray[HingeAxis],friction=0.3'f32) =
  ## Revolute axes in bind coordinates, in order from root to tip.
  ## The moving base may reflect the hand. It must preserve lengths.
  if base==nil or not isFinite(point) or joints.len notin 1..maxAxes:
    raise newException(ValueError,"Invalid contact chain")
  for i,h in joints:
    system.check(h.id)
    if system.nodes[int(h.id)].motor==0 or int(h.id)==int(wrist) or
        not isFinite(h.pivot) or not isFinite(h.axis) or abs(length(h.axis)-1)>0.0001:
      raise newException(ValueError,"Invalid revolute axis")
    for j in 0..<i:
      if int(joints[j].id)==int(h.id):raise newException(ValueError,"Repeated hinge")
  func rest(t:Tick):Point[Local]=point
  system.reactiveSphere(cloth,rest,radius,wrist,friction)
  system.guards[^1].chain=Chain(base:base,axes: @joints)

type Gradients=array[maxAxes,Vec3]
func swivel(q,axis:Vec3,s,c:float32):Vec3 {.inline.} =
  q*c+cross(axis,q)*s+axis*(dot(axis,q)*(1-c))

func forward[T](chain:Chain,base:Pose,point:Vec3,x:openArray[T],grad:var Gradients):Vec3 =
  # Product of exponentials. The angular Jacobian for each joint is
  # axis × lever, transported through its ancestors and the moving base.
  var q=point
  for i in countdown(chain.axes.high,0):
    let h=chain.axes[i]
    let a=when T is Vec3:x[int(h.id)][0] else:x[int(h.id)].x
    let s=sin(a)
    let c=cos(a)
    q=h.pivot+swivel(q-h.pivot,h.axis,s,c)
    grad[i]=cross(h.axis,q-h.pivot)
    for j in i+1..chain.axes.high:grad[j]=swivel(grad[j],h.axis,s,c)
  for j in 0..chain.axes.high:
    grad[j]=apply(base,Direction[Local](grad[j])).rawVec3
  apply(base,Point[Local](q)).rawVec3

func centreAt(ball:Obstacle,contact:Contact,x:openArray[Vec3]):Vec3 =
  var grad:Gradients
  result=contact.center
  if ball.chain!=nil:result=ball.chain.forward(contact.base,result,x,grad)
  if ball.response!=0:
    result=result+x[ball.response-1]
    if ball.tip!=0:result=result+x[ball.tip-1]*ball.leverage

type
  FaceHit* = object
    obstacle*,triangle*:int
    point*:Point[Local]
    normal*:Vec3
    particles*:array[3,Particle]
    weights*:Vec3
    gap*:float32
  FaceLog = object
    seen:seq[bool]
    corrections:seq[FaceHit]
  Pair = tuple[face,ball:int]

func nearby(model:System, x:openArray[Vec3], balls:openArray[Contact],
            pad:float32):seq[Pair] =
  if balls.len==0:return
  var centres=newSeq[Vec3](balls.len)
  var first=x.len
  var past=0
  var lo,hi:Vec3
  for j,b in balls:
    let g=model.guards[j]
    first=min(first,g.first)
    past=max(past,if g.past==0:x.len else:g.past)
    centres[j]=g.centreAt(b,x)
    for k in 0..2:
      let low=centres[j][k]-b.radius
      let high=centres[j][k]+b.radius
      lo[k]=if j==0:low else:min(low,lo[k])
      hi[k]=if j==0:high else:max(high,hi[k])
  for i,f in model.faces:
    if f[0]<first or f[0]>=past:continue
    let a=x[f[0]]
    let b=x[f[1]]
    let c=x[f[2]]
    var mid,half:Vec3
    for k in 0..2:
      let low=min(a[k],min(b[k],c[k]))
      let high=max(a[k],max(b[k],c[k]))
      mid[k]=(low+high)*0.5
      half[k]=(high-low)*0.5+pad
    if mid[0]+half[0]<lo[0] or mid[0]-half[0]>hi[0] or
       mid[1]+half[1]<lo[1] or mid[1]-half[1]>hi[1] or
       mid[2]+half[2]<lo[2] or mid[2]-half[2]>hi[2]:continue
    for j,s in balls:
      let g=model.guards[j]
      if g.past>0 and (f[0]<g.first or f[0]>=g.past):continue
      if abs(centres[j][0]-mid[0])<=half[0]+s.radius and
         abs(centres[j][1]-mid[1])<=half[1]+s.radius and
         abs(centres[j][2]-mid[2])<=half[2]+s.radius:
        result.add (i,j)

func weighted(f:Face,w:Vec3,x:openArray[Vec3]):Vec3 {.inline.} =
  x[f[0]]*w[0]+x[f[1]]*w[1]+x[f[2]]*w[2]

func faceHits*(sim:Simulation,frame:ParticleFrame,margin=0.0001'f32):seq[FaceHit] =
  ## Query the actual triangles at this tick. IDs use insertion order.
  if frame.positions.len!=sim.model.count or not nonnegative(margin):
    raise newException(ValueError,"Invalid face contact query")
  if sim.model.guards.len==0:return
  let balls=contacts(sim.model.guards,frame.time,frame.time)
  var x=newSeq[Vec3](frame.positions.len)
  for i,p in frame.positions:x[i]=p.rawVec3
  for pair in sim.model.nearby(x,balls,margin):
    let f=sim.model.faces[pair.face]
    let g=sim.model.guards[pair.ball]
    var s=balls[pair.ball]
    s.center=g.centreAt(s,x)
    let w=nearestWeights(s.center,x[f[0]],x[f[1]],x[f[2]])
    let p=f.weighted(w,x)
    let gap=length(p-s.center)-s.radius
    if gap<=margin:
      result.add FaceHit(obstacle:pair.ball,triangle:pair.face,point:Point[Local](p),gap:gap,
        particles:[Particle(f[0]),Particle(f[1]),Particle(f[2])],weights:w,normal:(if length(p-s.center)>1e-9:unit(p-s.center) else:vec3(0,1,0)))

proc constrainFaces(model:System, x:var seq[Vec3], old:ParticleFrame,
                    balls:openArray[Contact], pairs:openArray[Pair],
                    log:ptr FaceLog=nil) =
  for pair in pairs:
    let f=model.faces[pair.face]
    let g=model.guards[pair.ball]
    var s=balls[pair.ball]
    var grad:Gradients
    if g.chain!=nil:
      s.center=g.chain.forward(s.base,s.center,x,grad)+x[g.response-1]
    else:s.center=g.centreAt(s,x)
    let w=nearestWeights(s.center,x[f[0]],x[f[1]],x[f[2]])
    let delta=f.weighted(w,x)-s.center
    let d=length(delta)
    if d>=s.radius:continue
    var previous:Vec3
    var mobility:float32
    for i,k in f:
      previous=previous+old.positions[k].rawVec3*w[i]
      mobility+=w[i]*w[i]*model.nodes[k].invMass
    if g.response!=0:
      mobility+=model.nodes[g.response-1].invMass
      s.previous=s.previous+old.positions[g.response-1].rawVec3
      if g.tip!=0:
        mobility+=g.leverage*g.leverage*model.nodes[g.tip-1].invMass
        s.previous=s.previous+old.positions[g.tip-1].rawVec3*g.leverage
    if mobility==0 and g.chain==nil:continue
    if g.chain!=nil:
      var scratch:Gradients
      s.previous=g.chain.forward(s.priorBase,balls[pair.ball].previous,old.positions,scratch)+
        old.positions[g.response-1].rawVec3
    let prior=previous-s.previous
    let n=if d>1e-8:delta*(1'f32/d)
          elif length(prior)>1e-8:unit(prior)
          else:vec3(0,1,0)
    if log!=nil and not log.seen[pair.ball]:
      log.seen[pair.ball]=true
      log.corrections.add FaceHit(obstacle:pair.ball,triangle:pair.face,
        particles:[Particle(f[0]),Particle(f[1]),Particle(f[2])],weights:w,normal:n,
        point:Point[Local](s.center+n*s.radius),gap:d-s.radius)
    let push=s.radius-d
    # Only the relative tangential travel is eligible for friction.
    let slip=delta-prior
    let tangent=slip-n*dot(slip,n)
    let correction=n*push-tangent*min(1'f32,push*s.friction/max(1e-9'f32,length(tangent)))
    if g.chain!=nil:
      # Project the whole sticking/sliding impulse onto each angular DOF.
      # A stop contributes no inverse mass when pushed further into its limit.
      for j,h in g.chain.axes:
        let k=int(h.id)
        let axis=model.nodes[k]
        let drive=model.motors[axis.motor-1].drive
        let moment= -dot(grad[j],correction)
        if (x[k][0]<=drive.lower and moment<0) or (x[k][0]>=drive.upper and moment>0):continue
        let lever=dot(grad[j],n)
        mobility+=lever*lever*axis.invMass
      if mobility==0:continue
      for j,h in g.chain.axes:
        let k=int(h.id)
        let axis=model.nodes[k]
        let drive=model.motors[axis.motor-1].drive
        x[k][0]=clamp(x[k][0]-dot(grad[j],correction)*axis.invMass/mobility,drive.lower,drive.upper)
    for i,k in f:
      x[k]=x[k]+correction*(w[i]*model.nodes[k].invMass/mobility)
    if g.response!=0:
      x[g.response-1]=x[g.response-1]-correction*(model.nodes[g.response-1].invMass/mobility)
      if g.tip!=0:
        x[g.tip-1]=x[g.tip-1]-correction*(g.leverage*model.nodes[g.tip-1].invMass/mobility)

func signedGap(c: Contact, p: Vec3): float32 {.inline.} =
  if c.radius == 0: dot(p-c.center,c.normal)
  else: length(p-c.center)-c.radius

func contactNormal(c: Contact, p: Vec3): Vec3 {.inline.} =
  if c.radius == 0: return c.normal
  let d = p-c.center
  let n = length(d)
  if n < 1e-9: vec3(0,1,0) else: d*(1'f32/n)

func project(c: Contact, p: var Vec3) {.inline.} =
  let gap = c.signedGap(p)
  if gap < 0: p = p - c.contactNormal(p)*gap

func sweepContact(c: Contact, old: Vec3, p: var Vec3) =
  ## First impact against a translating sphere in its relative frame.
  if c.radius == 0: return
  let a = old-c.previous
  let delta = (p-c.center)-a
  let speed2 = dot(delta,delta)
  let toward = dot(a,delta)
  let d = dot(a,a)-c.radius*c.radius
  if speed2 < 1e-16 or toward >= 0 or d < -1e-6: return
  let det = toward*toward-speed2*d
  if det <= 0: return
  let t = max(0'f32, (-toward-sqrt(det))/speed2)
  if t > 1: return
  let normal = c.contactNormal(c.center+a+delta*t)
  let gap = dot(p-c.center,normal)-c.radius
  if gap < 0: p = p-normal*gap

proc selfContact*(model:var System, thickness:Metres, friction=0.18'f32) =
  ## Keep nonadjacent cloth triangles separated, including different panels.
  ## Thickness is the requested centre-surface spacing, in metres.
  if not (thickness.toFloat32>0 and isFinite(thickness.toFloat32) and friction>=0 and friction<=1):
    raise newException(ValueError,"Invalid fabric contact thickness or friction")
  model.spacing=thickness.toFloat32
  model.rub=friction

type Fold = object
  a,b:Face
  left,right,normal,prior:Vec3
  scale:float32

func narrow(v:array[3,float64]):Vec3 =
  vec3(v[0].float32,v[1].float32,v[2].float32)

type FoldContact* = object
  first*,second*:int         ## Triangle indices in insertion order.
  gap*,slide*:float32        ## Separation (m) and relative tangential speed (m/s).
  point*:Point[Local]       ## Midpoint between closest surface points.

func foldContacts*(sim:Simulation,frame:ParticleFrame,margin:Metres):seq[FoldContact] =
  ## Independent narrow phase on the posed sheet, including interpolated samples.
  ## No direction is inferred for an already intersecting pair.
  if not nonnegative(margin.toFloat32) or frame.positions.len!=sim.model.count or
      frame.velocities.len!=sim.model.count:
    raise newException(ValueError,"Invalid fold contact query")
  if sim.panels.len==0:return
  var x=newSeq[Vec3](frame.positions.len)
  for i,p in frame.positions:
    x[i]=p.rawVec3
    if not isFinite(frame.velocities[i]):raise newException(ValueError,"Invalid fold velocity")
  for h in closePairs(x,sim.panels,margin.toFloat32):
    let a=sim.model.faces[h.faceA]
    let b=sim.model.faces[h.faceB]
    let p=narrow(h.pointA)
    let q=narrow(h.pointB)
    var hit=FoldContact(first:h.faceA,second:h.faceB,gap:h.distance.float32,
                        point:Point[Local]((p+q)*0.5))
    if length(p-q)>1e-9:
      let left=nearestWeights(p,x[a[0]],x[a[1]],x[a[2]])
      let right=nearestWeights(q,x[b[0]],x[b[1]],x[b[2]])
      var velocity:Vec3
      for k in 0..2:
        velocity=velocity+frame.velocities[a[k]].rawVec3*left[k]-
                          frame.velocities[b[k]].rawVec3*right[k]
      let normal=unit(p-q)
      hit.slide=length(velocity-normal*dot(velocity,normal))
    result.add hit

func foldPairs(sim:Simulation, old:ParticleFrame, x:openArray[Vec3]):seq[Fold] =
  ## Freeze material witnesses on the previous side of a potential crossing.
  ## The extent of predicted displacements bounds relative travel. A common
  ## translation of both panels does not increase the query radius.
  if sim.panels.len==0:return
  var rest=newSeq[Vec3](x.len)
  var lo,hi:Vec3
  for i,p in old.positions:
    rest[i]=p.rawVec3
    let move=x[i]-rest[i]
    if i==0:lo=move;hi=move
    for k in 0..2:
      lo[k]=min(lo[k],move[k])
      hi[k]=max(hi[k],move[k])
  let radius=sim.model.spacing+max(sim.model.spacing,length(hi-lo))
  for h in closePairs(rest,sim.panels,radius):
    if h.distance<=1e-10:continue
    let a=sim.model.faces[h.faceA]
    let b=sim.model.faces[h.faceB]
    let left=nearestWeights(narrow(h.pointA),rest[a[0]],rest[a[1]],rest[a[2]])
    let right=nearestWeights(narrow(h.pointB),rest[b[0]],rest[b[1]],rest[b[2]])
    # A single closest pair on a flat support can leave another corner
    # unsupported. Also project each moving corner against a pinned face.
    template constrain(l,r:Vec3) =
      block:
        let prior=a.weighted(l,rest)-b.weighted(r,rest)
        if length(prior)>1e-9 and length(prior)<=radius+1e-6:
          var mobility=0'f32
          for k in 0..2:
            mobility+=l[k]*l[k]*sim.model.nodes[a[k]].invMass+
                      r[k]*r[k]*sim.model.nodes[b[k]].invMass
          if mobility>0:
            result.add Fold(a:a,b:b,left:l,right:r,normal:unit(prior),
                            prior:prior,scale:1'f32/mobility)
    constrain(left,right)
    template fixed(face:Face):bool =
      sim.model.nodes[face[0]].invMass==0 and sim.model.nodes[face[1]].invMass==0 and
        sim.model.nodes[face[2]].invMass==0
    if fixed(a) or fixed(b):
      for k in 0..2:
        var corner:Vec3
        corner[k]=1
        if fixed(a) and right[k]<0.99999:
          let w=nearestWeights(rest[b[k]],rest[a[0]],rest[a[1]],rest[a[2]])
          constrain(w,corner)
        if fixed(b) and left[k]<0.99999:
          let w=nearestWeights(rest[a[k]],rest[b[0]],rest[b[1]],rest[b[2]])
          constrain(corner,w)

proc separate(model:System, x:var seq[Vec3], folds:openArray[Fold]) =
  for c in folds:
    let delta=c.a.weighted(c.left,x)-c.b.weighted(c.right,x)
    let push=model.spacing-dot(delta,c.normal)
    if push<=0:continue
    let slip=delta-c.prior
    let tangent=slip-c.normal*dot(slip,c.normal)
    let friction=min(1'f32,model.rub*push/max(1e-9'f32,length(tangent)))
    let impulse=(c.normal*push-tangent*friction)*c.scale
    for k in 0..2:
      let i=c.a[k]
      let j=c.b[k]
      x[i]=x[i]+impulse*(model.nodes[i].invMass*c.left[k])
      x[j]=x[j]-impulse*(model.nodes[j].invMass*c.right[k])

proc drapeOver*(system:var System,cloth:Fabric,body:SurfaceTrack,
                initial:openArray[Point[Local]],clearance=metres(0.004),
                travel=metres(0.036),friction=0.32'f32,lining:openArray[Particle]=[],
                travelMap:openArray[Metres]=[],clearanceMap:openArray[Metres]=[],
                exchange=false) =
  ## Matched surface coordinates. The body supplies positions in the fabric's
  ## vertex order, with the same outward winding. Rest lengths come from the
  ## unposed pattern. Loose tethers limit sliding to the local tangent patch.
  ## A travel map overrides the common tether radius per vertex, for
  ## example to keep a thigh fitted and let a cuff move freely.
  ## A clearance map specifies the full thickness at each vertex, including folded seams.
  ## Optional lining maps each vertex onto an earlier fabric. Its live
  ## particles supply contact origins and slip velocities. The support
  ## track still provides the smooth outward normal of the underlying body.
  ## With exchange, solve pressure and tangential slip on both fabrics.
  ## The final pass seats the outer layer against the settled inner one.
  if exchange and lining.len==0:raise newException(ValueError,"Pressure exchange needs a lining")
  let gap=clearance.toFloat32
  let limit=travel.toFloat32
  if body==nil or cloth.reference==nil or not nonnegative(gap) or
      not nonnegative(limit) or limit<=gap or not (friction>=0 and friction<=1) or
      initial.len!=cloth.reference.vertices.len or cloth.first+initial.len>system.nodes.len:
    raise newException(ValueError,"Invalid fabric support or drape allowance")
  for shell in system.shells:
    if shell.first==cloth.first:raise newException(ValueError,"Duplicate drape surface")
  for p in initial:
    if not isFinite(p):raise newException(ValueError,"Nonfinite starting drape")
  var inner:seq[int]
  if lining.len>0:
    if lining.len!=initial.len:raise newException(ValueError,"Missing lining particles")
    for node in lining:
      if int(node) notin 0..<cloth.first:raise newException(ValueError,"Expected an earlier lining")
      inner.add int(node)
  var limits:seq[float32]
  if travelMap.len>0:
    if travelMap.len!=initial.len:raise newException(ValueError,"Incorrect drape travel count")
    for value in travelMap:
      let radius=value.toFloat32
      if not (isFinite(radius) and radius>gap):
        raise newException(ValueError,"Drape travel must exceed the lining clearance")
      limits.add radius
  var gaps:seq[float32]
  if clearanceMap.len>0:
    if clearanceMap.len!=initial.len:raise newException(ValueError,"Incorrect clearance count")
    for i,value in clearanceMap:
      let thickness=value.toFloat32
      let radius=if limits.len>0:limits[i] else:limit
      if not nonnegative(thickness) or thickness>=radius:
        raise newException(ValueError,"Clearance must be smaller than local travel")
      gaps.add thickness
  for i,p in initial:system.nodes[cloth.first+i].start=p
  system.shells.add DrapeSurface(first:cloth.first,count:initial.len,body:body,
    faces:cloth.reference.triangles,lining:inner,exchange:exchange,limits:limits,gaps:gaps,clearance:gap,travel:limit,friction:friction)

proc yieldRegion*(system:var System,cloth:Fabric,driver:Particle,weights:openArray[float32]) =
  ## Give a region of a drape support one compliant displacement. Regions
  ## cannot overlap. Preserve the cloth rest metric, even across regions.
  system.check(driver)
  let node=system.nodes[int(driver)]
  if node.motor!=0 or node.spring<=0 or node.invMass==0:
    raise newException(ValueError,"Expected a free translational response node")
  for shell in system.shells.mitems:
    if shell.first!=cloth.first:continue
    if shell.lining.len>0 or shell.reaction!=0 or weights.len!=shell.count or
        int(driver) in shell.first..<shell.first+shell.count:
      raise newException(ValueError,"Invalid yielding region")
    for i,w in weights:
      if not (w in 0'f32..1'f32) or (w>0 and shell.regions.len!=0 and shell.regions[i]!=0):
        raise newException(ValueError,"Invalid or overlapping support weights")
    shell.regions.setLen(shell.count)
    shell.weights.setLen(shell.count)
    for i,w in weights:
      if w>0:
        shell.regions[i]=int(driver)+1
        shell.weights[i]=w
    return
  raise newException(ValueError,"Attach a body surface before binding a region")

proc followPanel*(system:var System,cloth:Fabric,driver:Particle,
                  weights,limits:openArray[float32],reserve:openArray[float32]=[],stretchLimit=0'f32) =
  ## Transport the panel's in-plane reference along a bending guide. The
  ## guide yields under the equal and opposite local contact correction.
  system.check(driver)
  var offset=0
  for shell in system.shells.mitems:
    if shell.first==cloth.first:
      if shell.regions.len!=0 or weights.len!=shell.count or limits.len!=shell.count or
          int(driver) in shell.first..<shell.first+shell.count:
        raise newException(ValueError,"Wrong panel binding")
      for i,w in weights:
        let gap=if shell.gaps.len>0:shell.gaps[i] else:shell.clearance
        if not (w>=0 and w<=1 and limits[i]>gap and isFinite(limits[i])):
          raise newException(ValueError,"Invalid panel weight or travel")
      if reserve.len!=0:
        if reserve.len!=shell.count:raise newException(ValueError,"Wrong compression map size")
        for amount in reserve:
          if not (amount>=0 and amount<=1):raise newException(ValueError,"Invalid warp reserve")
      if not nonnegative(stretchLimit):raise newException(ValueError,"Invalid stretch limit")
      shell.reserve = @reserve
      shell.reaction=int(driver)+1
      shell.weights = @weights
      shell.limits = @limits
      for i in 0..<shell.count:
        system.nodes[cloth.first+i].guide=offset+i+1
        system.nodes[cloth.first+i].stretchLimit=stretchLimit
      return
    offset+=shell.count
  raise newException(ValueError,"Attach a body surface before binding the panel")

func supports(model:System,previous,at:Tick):seq[Support] =
  for shell in model.shells:
    let q=shell.body(at)
    let old=if int64(previous)==int64(at):q else:shell.body(previous)
    if q.len!=shell.count or old.len!=shell.count:
      raise newException(ValueError,"Body topology changed during drape")
    var normals=newSeq[Vec3](q.len)
    for face in shell.faces:
      let n=cross(q[face[1]]-q[face[0]],q[face[2]]-q[face[0]]).rawVec3
      for v in face:normals[v]=normals[v]+n
    for i,p in q:
      if not isFinite(p) or not isFinite(old[i]) or length(normals[i])<1e-10:
        raise newException(ValueError,"Invalid support vertex " & $i)
      result.add Support(id:shell.first+i,origin:p.rawVec3,previous:old[i].rawVec3,
        normal:unit(normals[i]*1e6'f32),gap:shell.clearance,limit:shell.travel,
        friction:shell.friction,reaction:shell.reaction)
      if shell.limits.len>0:result[^1].limit=shell.limits[i]
      if shell.gaps.len>0:result[^1].gap=shell.gaps[i]
      if shell.regions.len>0:
        result[^1].reaction=shell.regions[i]
        result[^1].weight=shell.weights[i]
      elif shell.reaction!=0:
        if shell.reserve.len>0:result[^1].reserve=shell.reserve[i]
        result[^1].weight=shell.weights[i]
      if shell.lining.len>0:
        # Keep the guide and its course coordinate for panelLengths.
        # Only the contact plane follows the live inner particle.
        result[^1].reaction=shell.lining[i]+1
        result[^1].layered=true
        result[^1].exchange=shell.exchange

func contactOrigin(c:Support,driver:Vec3):Vec3 {.inline.} =
  if c.layered:driver else:c.origin+driver*c.weight

type LayerContact* = object
  samples*,touching*:int
  minGap*,maxSlide*:float32 ## Signed clearance beyond thickness (m), peak slip at contact (m/s).

proc layerContact*(sim:Simulation,frame:ParticleFrame,panel=Fabric()):LayerContact =
  ## Sample moving lining constraints at this tick, excluding sewn pins.
  ## Pass the outer panel to isolate one layer pair.
  if frame.positions.len!=sim.model.nodes.len or frame.velocities.len!=frame.positions.len:
    raise newException(ValueError,"Expected a frame from the layered simulation")
  for support in sim.model.supports(frame.time,frame.time):
    let i=support.id
    if not support.layered or sim.model.nodes[i].invMass==0:continue
    if panel.reference!=nil and i notin panel.first..<panel.first+panel.reference.vertices.len:continue
    let j=support.reaction-1
    let gap=dot((frame.positions[i]-frame.positions[j]).rawVec3,support.normal)-support.gap
    if result.samples==0 or gap<result.minGap:result.minGap=gap
    inc result.samples
    if gap<=1e-5:
      inc result.touching
      let v=frame.velocities[i].rawVec3-frame.velocities[j].rawVec3
      result.maxSlide=max(result.maxSlide,length(v-support.normal*dot(v,support.normal)))

proc constrain(s:Support,x:var Vec3,previous:Vec3,slide:bool) {.inline.} =
  let d=x-s.origin
  let dist=length(d)
  if dist>s.limit:x=s.origin+d*(s.limit/dist)
  let correction=s.gap-dot(x-s.origin,s.normal)
  if correction<=0:return
  x=x+s.normal*correction
  if slide and s.friction>0:
    # Coulomb slip relative to the moving body, never to the studio floor.
    let motion=(x-s.origin)-(previous-s.previous)
    let tangent=motion-s.normal*dot(motion,s.normal)
    x=x-tangent*min(1'f32,correction*s.friction/max(1e-8'f32,length(tangent)))

  # Project onto the rim if correcting contact left the travel sphere.
  if length(x-s.origin)>s.limit:
    let centre=s.origin+s.normal*s.gap
    let tangent=(x-centre)-s.normal*dot(x-centre,s.normal)
    x=centre+unit(tangent)*sqrt(s.limit*s.limit-s.gap*s.gap)

func panelLengths(model:System,supports:seq[Support]):seq[float32] =
  # Preserve the material metric around the arm. Across a joint, measure
  # longitudinal links on the transported pattern to allow elbow flexion.
  var transported=false
  for shell in model.shells:
    if shell.reaction!=0:transported=true
  if not transported:return
  for i,link in model.links:
    let a=model.nodes[link.a].guide
    let b=model.nodes[link.b].guide
    if a==0 or b==0:continue
    if result.len==0:result.setLen(model.links.len)
    let u=supports[a-1]
    let v=supports[b-1]
    let d=length(u.origin-v.origin)
    if abs(u.weight-v.weight)>0.00001:
      # Keep some of the original warp instead of consuming the entire
      # shortening at a joint. Excess length can lift off the support.
      let reserve=(u.reserve+v.reserve)*0.5'f32
      let extra=clamp(link.length-d,0'f32,d*0.18'f32)*reserve
      result[i]=max(1e-6'f32,d+extra)

proc hang(sim: Simulation) =
  ## Only when a body carries every free particle. A flag or a loose tie has
  ## nothing to hang from, so it is still simulated.
  if sim.model.shells.len == 0: return
  var carried = newSeq[bool](sim.model.nodes.len)
  for shell in sim.model.shells:
    for i in shell.first..<shell.first+shell.count: carried[i] = true
  for i, node in sim.model.nodes:
    if node.motor > 0 or (node.invMass > 0 and node.spring == 0 and node.base == nil and not carried[i]): return
  sim.hung = true
  for link in sim.model.links:
    if link.kind != tether: (carried[link.a] = true; carried[link.b] = true)
  for i, node in sim.model.nodes:
    if node.invMass == 0 and carried[i]: sim.pins.add i
  for c in sim.model.supports(Tick(max(0'i64,sim.origin)),Tick(max(0'i64,sim.origin))):
    sim.lift.add clamp(dot(sim.model.nodes[c.id].start.rawVec3-c.origin,c.normal),c.gap,max(c.gap,c.limit))

proc hungAt(sim: Simulation, at: Tick): ParticleFrame =
  result = sim.saved[0]
  result.time = at
  for i in sim.pins: result.positions[i] = sim.model.nodes[i].target(at)
  for k, c in sim.model.supports(at,at):
    if sim.model.nodes[c.id].invMass > 0:
      result.positions[c.id] = Point[Local](c.origin+c.normal*sim.lift[k])

proc simulate*(system: System, cfg = settings(), start = Tick(0)): Simulation =
  ## Freeze a copy of the topology. Each playback cursor has its own cache.
  if system.nodes.len == 0 or cfg.stepTicks notin 1..48000 or cfg.iterations notin 1..256 or
     cfg.checkpointSteps notin 1..1_000_000 or cfg.maxCheckpoints notin 1..4096 or
     not isFinite(cfg.gravity) or not nonnegative(cfg.damping) or not nonnegative(cfg.airDensity):
    raise newException(ValueError, "Invalid system or solver settings")
  if int64(start) < -high(int64) div 2 or int64(start) > high(int64) div 2:
    raise newException(ValueError, "Start tick outside simulation range")
  result = Simulation(model: system, cfg: cfg, origin: int64(start))
  result.cursor.time = start
  discard system.obstacles.contacts(start,start)
  discard system.guards.contacts(start,start)
  result.cursor.loads.setLen(system.motors.len)
  for n in system.nodes:
    if n.motor>0:
      let m=system.motors[n.motor-1]
      let a=m.target(start)
      if not isFinite(a):raise newException(ValueError,"Nonfinite initial angle")
      result.cursor.positions.add localPoint(clamp(a,m.drive.lower,m.drive.upper),0,0)
    else:result.cursor.positions.add n.target(start)
    result.cursor.velocities.add (if n.invMass == 0: default(Direction[Local]) else: n.velocity)
  if system.spacing>0:
    if system.faces.len==0:raise newException(ValueError,"Self contact needs cloth triangles")
    for face in system.faces:
      result.panels.add [face[0].int32,face[1].int32,face[2].int32]
    var rest:seq[Vec3]
    for p in result.cursor.positions:rest.add p.rawVec3
    if closePairs(rest,result.panels,1e-9).len>0:
      raise newException(ValueError,"Cloth starts with intersecting faces")
  result.saved.add result.cursor
  if movementOnly: result.hang()

proc advance(sim: Simulation, state: ParticleFrame, log:ptr FaceLog=nil): ParticleFrame =
  let cfg = sim.cfg
  let h = cfg.stepTicks.float32 / 48000'f32
  let invH = 1'f32/h
  let decay = exp(-h*cfg.damping)
  result.time = Tick(int64(state.time)+int64(cfg.stepTicks))
  let colliders = sim.model.obstacles.contacts(state.time, result.time)
  let shellContacts=sim.model.supports(state.time,result.time)
  let lengths=sim.model.panelLengths(shellContacts)
  let n = sim.model.nodes.len
  var x = newSeq[Vec3](n)
  var force = newSeq[Vec3](n)
  var predicted = newSeq[Vec3](n)
  result.velocities.setLen(n)
  var lambda = newSeq[float32](sim.model.links.len)
  if cfg.airDensity > 0:
    for face in sim.model.faces:
      let a = face[0]
      let b = face[1]
      let c = face[2]
      let p = state.positions[a].rawVec3
      let q = state.positions[b].rawVec3
      let r = state.positions[c].rawVec3
      let areaNormal = cross(q-p,r-p)
      let area2 = length(areaNormal)
      if area2 < 1e-10: continue
      var air: Vec3
      if sim.model.wind != nil:
        air = sim.model.wind(Point[Local]((p+q+r)*(1'f32/3)), state.time).rawVec3
        if not isFinite(air): raise newException(ValueError, "Nonfinite airflow at tick " & $int64(state.time))
      let drift = (state.velocities[a]+state.velocities[b]+state.velocities[c])*(1'f32/3)
      let speed = dot(air-drift.rawVec3, areaNormal)/area2
      # Signed pressure, one half times density times area, shared equally.
      let share = areaNormal*(cfg.airDensity/12*speed*abs(speed))
      for k in face: force[k] = force[k]+share
  for i, node in sim.model.nodes:
    if node.invMass == 0:
      x[i] = node.target(result.time).rawVec3
    else:
      let old = state.positions[i].rawVec3
      let acceleration = cfg.gravity.rawVec3+force[i]*node.invMass
      var velocity = state.velocities[i].rawVec3*decay+acceleration*h
      if node.motor>0:
        let m=sim.model.motors[node.motor-1]
        let q=HingeState(angle:old[0],speed:state.velocities[i].rawVec3[0])
        let p=m.drive.advanceHinge(q,m.target(result.time),h)
        predicted[i]=vec3(p.angle,0,0)
        x[i]=predicted[i]
        result.velocities[i]=localOffset(p.speed,0,0)
        continue
      if node.base!=nil:
        let at=int64(result.time)
        let span=int64(node.window)
        let a=node.base(Tick(at-2*span)).rawVec3
        let b=node.base(Tick(at-span)).rawVec3
        let c=node.base(result.time).rawVec3
        let spring=inertialSpring(1/node.invMass,node.spring,node.drag)
        template axis(j:int):float32 =
          spring.relativeSpeed(old[j],state.velocities[i].rawVec3[j],a[j],b[j],c[j],span.float32/48000,h)
        velocity=vec3(axis(0),axis(1),axis(2))
      elif node.spring>0:
        # Backward Euler motor. A free response remains exactly at zero.
        velocity=(state.velocities[i].rawVec3-old*(h*node.spring*node.invMass))*
          (1'f32/(1+h*node.invMass*(node.drag+h*node.spring)))
      result.velocities[i] = Direction[Local](velocity)
      predicted[i] = old+velocity*h
      x[i] = predicted[i]
      # A motor stores a displacement, not a point in the scene.
      if node.spring==0:
        for c in colliders: c.sweepContact(old,x[i])
  let balls=sim.model.guards.contacts(state.time,result.time)
  let folds=sim.foldPairs(state,x)
  var pairs:seq[Pair]
  for pass in 0..<cfg.iterations:
    # Alternate direction to reduce bias while preserving a fixed reduction order.
    for j in 0..<sim.model.links.len:
      let k = if (pass and 1) == 0: j else: sim.model.links.high-j
      let link = sim.model.links[k]
      let wa = sim.model.nodes[link.a].invMass
      let wb = sim.model.nodes[link.b].invMass
      if wa+wb == 0: continue
      let diff = x[link.a]-x[link.b]
      let dist = length(diff)
      let alpha = link.compliance*invH*invH
      let rest=if lengths.len>0 and lengths[k]>0:lengths[k] else:link.length
      var dl = (rest-dist-alpha*lambda[k])/(wa+wb+alpha)
      let cap=sim.model.nodes[link.a].stretchLimit
      if cap>0 and link.kind==structural:
        # A loose weave becomes taut after its initial compliance runs out.
        dl=min(dl,(rest*(1+cap)-dist)/(wa+wb))
      if link.kind == tether:
        dl = min(dl, -lambda[k])
        if dl == 0: continue
      lambda[k] += dl
      var dir: Vec3
      if dist > 1e-9:
        dir = diff*(1'f32/dist)
      else:
        let initial = sim.model.nodes[link.a].start-sim.model.nodes[link.b].start
        dir = if length(initial) < 1e-9: vec3(1,0,0) else: unit(initial.rawVec3)
      x[link.a] = x[link.a]+dir*(wa*dl)
      x[link.b] = x[link.b]-dir*(wb*dl)
    for c in colliders:
      for i, node in sim.model.nodes:
        if node.invMass > 0 and node.spring==0: c.project(x[i])
    for sdfObs in sim.model.sdfObstacles:
      let eps = 0.001'f32
      let relax = 1.0'f32 / (1.0'f32 + sdfObs.compliance * invH * invH)
      for i, node in sim.model.nodes:
        if node.invMass <= 0 or node.spring>0: continue
        let gap = sdfObs.sdf(Point[Local](x[i]), result.time) - sdfObs.margin
        if gap < 0'f32:
          let gx = sdfObs.sdf(Point[Local](x[i] + vec3(eps, 0, 0)), result.time) -
                   sdfObs.sdf(Point[Local](x[i] - vec3(eps, 0, 0)), result.time)
          let gy = sdfObs.sdf(Point[Local](x[i] + vec3(0, eps, 0)), result.time) -
                   sdfObs.sdf(Point[Local](x[i] - vec3(0, eps, 0)), result.time)
          let gz = sdfObs.sdf(Point[Local](x[i] + vec3(0, 0, eps)), result.time) -
                   sdfObs.sdf(Point[Local](x[i] - vec3(0, 0, eps)), result.time)
          let gLen = sqrt(gx * gx + gy * gy + gz * gz)
          let n = if gLen > 1e-8'f32: vec3(gx / gLen, gy / gLen, gz / gLen) else: vec3(0, 1, 0)
          x[i] = x[i] - n * (gap * relax)
          # Coulomb tangential friction damping relative to previous step position
          if sdfObs.friction > 0'f32:
            let prev = state.positions[i].rawVec3
            let disp = x[i] - prev
            let tang = disp - n * dot(disp, n)
            let tLen = length(tang)
            if tLen > 1e-7'f32:
              let maxSlip = min(tLen, abs(gap) * sdfObs.friction)
              x[i] = x[i] - tang * (maxSlip / tLen)
    if folds.len>0:sim.model.separate(x,folds)
    if balls.len>0:
      if pass==0 or pass==cfg.iterations-1:
        pairs=sim.model.nearby(x,balls,0.004)
      sim.model.constrainFaces(x,state,balls,pairs,log)
    for contact in shellContacts:
      let i=contact.id
      if sim.model.nodes[i].invMass>0:
        if contact.reaction==0:
          contact.constrain(x[i],state.positions[i].rawVec3,true)
        else:
          let j=contact.reaction-1
          let w=if contact.layered:1'f32 else:contact.weight
          var c=contact
          c.origin=contact.contactOrigin(x[j])
          c.previous=if contact.layered:state.positions[j].rawVec3
                     else:c.previous+state.positions[j].rawVec3*w
          var q=x[i]
          c.constrain(q,state.positions[i].rawVec3,true)
          let wi=sim.model.nodes[i].invMass
          # Resolve layers inside out. The last projection must not push
          # the already fitted lining back through its own support.
          if contact.layered and (not contact.exchange or pass==cfg.iterations-1 or
              dot(x[i]-c.origin,c.normal)>=c.gap):
            # A travel tether alone must never pull the inner layer.
            x[i]=q
            continue
          let wj=sim.model.nodes[j].invMass
          let correction=(q-x[i])*(1'f32/(wi+w*w*wj))
          x[i]=x[i]+correction*wi
          x[j]=x[j]-correction*(w*wj)
  result.positions.setLen(n)
  result.loads.setLen(sim.model.motors.len)
  for i, node in sim.model.nodes:
    # Preserve predicted velocity exactly in free flight. Only corrections
    # require position differencing, avoiding cancellation at short steps.
    var vel = if node.invMass == 0: (x[i]-state.positions[i].rawVec3)*invH
              else: result.velocities[i].rawVec3+(x[i]-predicted[i])*invH
    if node.motor>0:
      let d=sim.model.motors[node.motor-1].drive
      result.loads[node.motor-1]=(x[i][0]-predicted[i][0])*d.inertia*invH*invH
      if (x[i][0]<=d.lower and vel[0]<0) or (x[i][0]>=d.upper and vel[0]>0):vel[0]=0
    if node.invMass > 0 and node.spring==0:
      for c in colliders:
        if c.signedGap(x[i]) <= 1e-6:
          let normal = c.contactNormal(x[i])
          let transport = (c.center-c.previous)*invH
          let rel = vel-transport
          let speed = dot(rel,normal)
          let tangent = rel-normal*speed
          vel = transport + tangent*(1-c.friction) + normal*max(0'f32,speed)
    if not isFinite(vel) or not isFinite(x[i]):
      raise newException(ValueError, "Diverged at particle " & $i & " tick " & $int64(result.time))
    result.positions[i] = Point[Local](x[i])
    result.velocities[i] = Direction[Local](vel)
  inc sim.work.steps

iterator faceSteps*(sim:Simulation,through:Tick):tuple[frame:ParticleFrame,corrections:seq[FaceHit]] =
  ## Replay from the origin through an inclusive fixed-step boundary for foley.
  ## Report the first active projection per sphere per step, in solver order.
  ## Point lies on the sphere, gap is negative before the correction. A later
  ## iteration can separate the surfaces before faceHits measures the pose.
  ## Leaves playback and its caches intact. Steps count as solver work.
  let last=int64(through)
  if last<sim.origin or last>high(int64) div 2 or (last-sim.origin) mod sim.cfg.stepTicks!=0:
    raise newException(ValueError,"Expected a fixed-step boundary at or after the origin")
  var state=sim.saved[0]
  yield (state,newSeq[FaceHit]())
  while int64(state.time)<last:
    var log=FaceLog(seen:newSeq[bool](sim.model.guards.len))
    state=sim.advance(state,addr log)
    yield (state,log.corrections)

type FaceStrike* = tuple[tick:Tick, hit:FaceHit]

proc firstStrike*(sim:Simulation,through:Tick,guards:Slice[int]):Option[FaceStrike] =
  ## Rehearse a reaction against one group of faceSphere guards. Stops at
  ## the first correction in solver order, including transient contacts.
  ## Keep the reacting paths identical through the returned tick when
  ## building the performance. The rehearsal never moves the playback cursor.
  if guards.a<0 or guards.b<guards.a or guards.b>=sim.model.guards.len:
    raise newException(ValueError,"Expected a nonempty range of faceSphere indices")
  for frame,hits in sim.faceSteps(through):
    for h in hits:
      if h.obstacle in guards:return some((frame.time,h))

include ./checkpoint_io

proc remember(sim: Simulation) =
  let elapsed = int64(sim.cursor.time)-sim.origin
  if (elapsed div sim.cfg.stepTicks) mod sim.cfg.checkpointSteps != 0: return
  if sim.disk.enabled: sim.storeState()
  if sim.cfg.maxCheckpoints == 1: return
  # Keep the origin permanently. Do not displace newer saves on a backward seek.
  if int64(sim.saved[^1].time) >= int64(sim.cursor.time): return
  if sim.saved.len == sim.cfg.maxCheckpoints: sim.saved.delete(1)
  sim.saved.add sim.cursor

proc stats*(sim: Simulation): ReplayStats =
  result = sim.work
  result.checkpoints = sim.saved.len
  result.checkpointBytes = sim.saved.len*(sim.model.nodes.len*2*sizeof(Vec3)+sim.model.motors.len*sizeof(float32))

proc rewind*(sim: Simulation) =
  ## Reset memory checkpoints and counters. A configured disk cache remains active.
  sim.saved.setLen(1)
  sim.cursor = sim.saved[0]
  sim.future = default(ParticleFrame)
  sim.work = default(ReplayStats)

proc sample*(sim: Simulation, at: Tick): ParticleFrame =
  ## Earlier ticks hold the initial pose, allowing a centered shutter at frame zero.
  ## Fractional samples never feed back into the fixed-step trajectory.
  if sim.hung: return sim.hungAt(at)
  let t = int64(at)
  if t <= sim.origin:
    result = sim.saved[0]
    result.time = at
    return
  if t > high(int64) div 2: raise newException(ValueError, "Sample tick outside simulation range")
  let h = int64(sim.cfg.stepTicks)
  let base = t-(t-sim.origin) mod h
  if int64(sim.cursor.time) > base or
      (int64(sim.cursor.time) < int64(sim.saved[^1].time) and int64(sim.cursor.time) < base):
    for i in countdown(sim.saved.high,0):
      let savedTime = int64(sim.saved[i].time)
      if savedTime <= base:
        if int64(sim.cursor.time) > base or savedTime > int64(sim.cursor.time):
          sim.cursor = sim.saved[i]
          sim.future = default(ParticleFrame)
          inc sim.work.restores
        break
  if sim.disk.enabled: sim.tryRestore(base)
  while int64(sim.cursor.time) < base:
    if sim.future.positions.len != 0: sim.cursor = move(sim.future)
    else: sim.cursor = sim.advance(sim.cursor)
    sim.remember()
  if base == t: return sim.cursor
  if sim.future.positions.len == 0: sim.future = sim.advance(sim.cursor)
  let u = float32(t-base)/float32(h)
  result = sim.cursor
  result.time = at
  for j,v in sim.cursor.loads:result.loads[j]=v+(sim.future.loads[j]-v)*u
  let colliders = sim.model.obstacles.contacts(at,at)
  for i, node in sim.model.nodes:
    if node.invMass == 0:
      result.positions[i] = node.target(at)
    else:
      var pos = lerp(sim.cursor.positions[i],sim.future.positions[i],float64(u)).rawVec3
      if node.spring==0:
        for c in colliders: c.project(pos)
      result.positions[i] = Point[Local](pos)
    let v = sim.cursor.velocities[i]
    result.velocities[i] = v + (sim.future.velocities[i]-v)*u

  if sim.model.guards.len>0 or sim.panels.len>0:
    let balls=sim.model.guards.contacts(at,at)
    var x=newSeq[Vec3](result.positions.len)
    for i,p in result.positions:x[i]=p.rawVec3
    let pairs=sim.model.nearby(x,balls,0.001)
    let folds=sim.foldPairs(sim.cursor,x)
    for pass in 0..<3:
      sim.model.separate(x,folds)
      sim.model.constrainFaces(x,result,balls,pairs)
    for i,p in x:result.positions[i]=Point[Local](p)

  for contact in sim.model.supports(at,at):
    let i=contact.id
    if sim.model.nodes[i].invMass>0:
      var x=result.positions[i].rawVec3
      var c=contact
      if c.reaction!=0:c.origin=c.contactOrigin(result.positions[c.reaction-1].rawVec3)
      c.constrain(x,x,false)
      result.positions[i]=Point[Local](x)

proc diagnose*(sim: Simulation, frame: ParticleFrame): Diagnostics =
  result.particles = sim.model.nodes.len
  result.links = sim.model.links.len
  result.triangles = sim.model.faces.len
  result.worstLink = -1
  if frame.positions.len != result.particles or frame.velocities.len != result.particles:
    raise newException(ValueError, "Particle frame count mismatch")
  let tick = Tick(max(sim.origin, int64(frame.time)))
  let colliders = sim.model.obstacles.contacts(tick,tick)
  for i,n in sim.model.nodes:
    let p = frame.positions[i]
    if not isFinite(p) or not isFinite(frame.velocities[i]):
      raise newException(ValueError, "Nonfinite particle state at " & $i)
    if n.motor>0:continue
    result.maxSpeed = max(result.maxSpeed, length(frame.velocities[i]))
    if n.invMass == 0: result.maxPinError = max(result.maxPinError, length(n.target(tick)-p))
    if n.spring>0:continue
    for c in colliders:
      let gap = c.signedGap(p.rawVec3)
      if gap <= 1e-5: inc result.contacts
      result.maxPenetration = max(result.maxPenetration,-gap)
  let supports=sim.model.supports(tick,tick)
  let lengths=sim.model.panelLengths(supports)
  for contact in supports:
    var origin=contact.origin
    if contact.reaction!=0:origin=contact.contactOrigin(frame.positions[contact.reaction-1].rawVec3)
    let gap=dot(frame.positions[contact.id].rawVec3-origin,contact.normal)-contact.gap
    if gap<=1e-5:inc result.contacts
    result.maxPenetration=max(result.maxPenetration,-gap)
  for h in sim.faceHits(frame,1e-5):
    inc result.contacts
    result.maxPenetration=max(result.maxPenetration,-h.gap)
  for i,link in sim.model.links:
    let rest=if lengths.len>0 and lengths[i]>0:lengths[i] else:link.length
    let strain = length(frame.positions[link.a]-frame.positions[link.b])/rest-1
    if link.kind == tether and strain <= 0: continue
    if abs(strain) > max(result.maxStretch,result.maxCompression): result.worstLink = i
    result.stretchByKind[link.kind] = max(result.stretchByKind[link.kind],strain)
    result.compressionByKind[link.kind] = max(result.compressionByKind[link.kind],-strain)
    result.maxStretch = max(result.maxStretch,strain)
    result.maxCompression = max(result.maxCompression,-strain)

func pointAt*(s: Sheet, frame: ParticleFrame, u,v: float32): Point[Local] =
  ## Barycentric lookup using exactly the same diagonal as patch().
  if not (u >= 0 and u <= 1 and v >= 0 and v <= 1):
    raise newException(ValueError, "Sheet UV outside [0,1]")
  let x = u*s.cols.float32
  let y = v*s.rows.float32
  let i = min(int(x),s.cols-1)
  let j = min(int(y),s.rows-1)
  let a = frame.position(s.node(i,j))
  let d = frame.position(s.node(i+1,j+1))
  let tx = x-i.float32
  let ty = y-j.float32
  if tx > ty:
    a + (frame.position(s.node(i+1,j))-a)*(tx-ty) + (d-a)*ty
  else:
    a + (frame.position(s.node(i,j+1))-a)*(ty-tx) + (d-a)*tx

proc meshAt*(s: Sheet, frame: ParticleFrame): Mesh =
  result = patch(s.cols, s.rows, proc(u,v: float32): Point[Local] =
    frame.position(s.node(int(round(u*s.cols.float32)), int(round(v*s.rows.float32)))))
  if result.triangles.len != 2*s.cols*s.rows:
    raise newException(ValueError, "Cloth triangle collapsed at tick " & $int64(frame.time))

proc curveAt*(s: Strand, frame: ParticleFrame): Curve =
  ## Interpolating Catmull-Rom curve through the simulated cable nodes.
  let points = frame.positions
  if s.segments < 1 or s.first+s.segments >= points.len:
    raise newException(ValueError, "Strand missing from sample")
  result = proc(u: float32): Point[Local] =
    if not (u >= 0 and u <= 1): raise newException(ValueError, "Curve parameter outside [0,1]")
    let x = u*s.segments.float32
    let i = min(int(x),s.segments-1)
    let t = x-i.float32
    let a = points[s.first+max(i-1,0)]
    let b = points[s.first+i]
    let c = points[s.first+i+1]
    let d = points[s.first+min(i+2,s.segments)]
    let v = 1-t
    b+(c-b)*(t*t*(3-2*t))+(c-a)*(0.5'f32*v*v*t)-(d-b)*(0.5'f32*t*t*v)

func node*(fabric: Fabric, i: int): Particle =
  if fabric.reference == nil or i notin 0..<fabric.reference.vertices.len:
    raise newException(ValueError, "Fabric index out of range")
  Particle(fabric.first+i)

proc fabric*(system: var System, mesh: Mesh, mass = 0.25'f32, stretch = 1e-5'f32,
             flex = 0.005'f32): Fabric =
  ## Simulate an indexed surface. Shared indices define material continuity.
  ## Each interior edge gets one extra link across the two opposite corners.
  mesh.validate()
  if mesh.vertices.len > maxNodes-system.count or not nonnegative(stretch) or
     not nonnegative(flex) or mesh.triangles.len > maxLinks:
    raise newException(ValueError, "Invalid fabric size or compliance")
  result = Fabric(first: system.count, reference: Mesh())
  result.reference[] = mesh[]
  var weights = newSeq[float64](mesh.vertices.len)
  var total: float64
  for face in mesh.triangles:
    let a = mesh.vertices[face[0]]
    let area = length64(cross(mesh.vertices[face[1]]-a, mesh.vertices[face[2]]-a))
    for idx in face: weights[idx] += area
    total += 3*area
  let links = system.links.len
  let faces = system.faces.len
  var opposite = initTable[(int,int), int]()
  try:
    for i,p in mesh.vertices:
      discard system.particle(p, mass*float32(weights[i]/total))
    for tri in mesh.triangles:
      let f = [int(tri[0])+result.first, int(tri[1])+result.first, int(tri[2])+result.first]
      system.faces.add f
      for k in 0..2:
        let a = f[k]
        let b = f[(k+1) mod 3]
        let other = f[(k+2) mod 3]
        let edge = (min(a,b), max(a,b))
        if edge notin opposite:
          system.connect(Particle(a), Particle(b), stretch)
          opposite[edge] = other
        else:
          let previous = opposite[edge]
          if previous < 0 or previous == other:
            raise newException(ValueError, "Duplicate or non-manifold fabric triangle")
          system.connect(Particle(previous), Particle(other), flex, kind=bending)
          opposite[edge] = -1
  except CatchableError:
    system.nodes.setLen(result.first)
    system.links.setLen(links)
    system.faces.setLen(faces)
    raise

proc meshAt*(fabric: Fabric, frame: ParticleFrame): Mesh =
  if fabric.reference == nil or fabric.first+fabric.reference.vertices.len > frame.positions.len:
    raise newException(ValueError, "Fabric missing from sample")
  var i = fabric.first
  result = fabric.reference.deform(proc(p: Point[Local],u,v: float32): Point[Local] =
    result = frame.positions[i]
    inc i)

proc report*(sim: Simulation, name: string, frame: ParticleFrame): SimulationReport =
  result = SimulationReport(name: name, solver: SolverVersion, stepTicks: sim.cfg.stepTicks,
    iterations: sim.cfg.iterations)
  if not sim.hung: result.metrics = sim.diagnose(frame)
