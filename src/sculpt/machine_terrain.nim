## Bind a rigid pose of an assembly to the same vertices used for rendering.
import std/[math,algorithm]
import ./[api,machine_load,brawl]
import ../../cg/modeling_centroidal_momentum_nim/src/terrain_contact
export terrain_contact

proc contactStock*(art:Sculpture,kg:float64,weigh:proc(p:Piece):MassPoint=envelopeMass):RigidCloud =
  proc whole(id:string):bool=true
  let stock=stockLoad(art,kg,whole,weigh)
  let m=stock.loadSample(art,includeContacts=false).masses
  var count=0
  for p in art.pieces:count+=p.mesh.vertices.len
  var vertices=newSeqOfCap[SupportVertex](count)
  for i,p in art.pieces:
    for v in p.mesh.vertices:
      let q=p.toWorld.apply(v).rawVec3
      vertices.add SupportVertex(owner:i,offset:[q[0].float64,q[1].float64,q[2].float64])
  rigidCloud(centroidal(m,m,1),move(vertices))

type
  Release* = object
    floor*:BankFloor
    rollDeg*,x*,z*,grip*,bounce*:float64
  GroundStrike* = object
    time*,impulse*:float64
    point*:Spatial
    owner*:int
  TerrainRoll* = object
    strikes*:seq[GroundStrike]
    source*:Release
    frames:seq[Pose]
    radians,times:seq[float64]
    planted*,withdrawing*,stowed*,peakAngle*,peakTorque*,positiveWork*,armImpulse*:float64
    plantOwner*:int
    hz*:int
    initial*,final*:BodyState
    first*,last*,hardest*:Touch
    peakImpulse*,peakLift*,energyGain*,initialEnergy*,endEnergy*:float64
    stopped*:bool

func releaseOn*(floor:BankFloor,rollDeg,x:float64,z=0.0,grip=0.68,bounce=0.08):Release =
  if not (abs(rollDeg)+abs(x)+abs(z)+grip<Inf and grip>=0 and bounce>=0 and bounce<=1):
    raise newException(ValueError,"Invalid release")
  Release(floor:floor,rollDeg:rollDeg,x:x,z:z,grip:grip,bounce:bounce)

func frame(c:RigidCloud,s:BodyState):Pose =
  let p=rotateBy(s.axes,c.centre)
  result=moveBy((s.centre[0]-p[0]).float32,(s.centre[1]-p[1]).float32,(s.centre[2]-p[2]).float32)
  for j in 0..2:
    for k in 0..2:result.cols[j][k]=s.axes[j][k].float32

proc settleOn*(cloud:RigidCloud,release:Release,hz=960,seconds=6.0):TerrainRoll =
  ## Keep the body latched until rest. A stopped body can still be inverted.
  if not (hz in 120..9600 and seconds>0 and seconds<=60):
    raise newException(ValueError,"Invalid simulation budget")
  result.source=release
  result.hz=hz
  let floor=release.floor
  var s=cloud.seated(floor,release.rollDeg*PI/180,release.x,release.z)
  result.initial=s
  result.first=cloud.lowest(s,floor)
  result.frames.add cloud.frame(s)
  result.initialEnergy=cloud.energy(s)
  var rest=0
  for i in 1..int(seconds*hz.float64):
    # Bisect hard impacts before accepting the contact. No after-the-fact
    # flattening of the finished pose to align a vehicle with the world.
    var remaining=1/hz.float64
    while remaining>1e-12:
      var dt=remaining
      let before=s
      var reaction:Reaction
      while true:
        s=before
        reaction=cloud.stepContact(s,floor,dt,release.grip,release.bounce)
        if reaction.lift<=0.00025:break
        dt*=0.5
        if dt<1e-8:raise newException(ValueError,"Unresolved terrain impact")
      remaining-=dt
      # Concentrated impact rather than the weight of a resting assembly.
      if reaction.normalImpulse>3*cloud.mass*9.81/hz.float64:
        var hit=GroundStrike(time:i.float64/hz.float64-remaining,
          impulse:reaction.normalImpulse,owner:reaction.hit.owner)
        for k in 0..2:hit.point[k]=s.centre[k]+reaction.hit.offset[k]
        result.strikes.add hit
      result.peakLift=max(result.peakLift,reaction.lift)
      if reaction.normalImpulse>result.peakImpulse:
        result.peakImpulse=reaction.normalImpulse
        result.hardest=reaction.hit
      result.energyGain=max(result.energyGain,cloud.energy(s)-result.initialEnergy)
    result.frames.add cloud.frame(s)
    if s.velocity.magnitude<0.004 and cloud.spinRate(s).magnitude<0.005:inc rest
    else:rest=0
    if rest>=hz div 5:
      result.stopped=true
      break
  result.final=s
  result.last=cloud.lowest(s,floor)
  result.endEnergy=cloud.energy(s)

func duration*(roll:TerrainRoll):float64 =
  if roll.times.len>0:roll.times[^1] else:roll.frames.high.float64/roll.hz.float64

func bracket(roll:TerrainRoll,time:float64):tuple[i:int,u:float64] =
  if roll.times.len==0:
    let sample=time*roll.hz.float64
    let i=min(int(sample),roll.frames.high-1)
    return (i,sample-i.float64)
  let i=roll.times.upperBound(time)-1
  (i,(time-roll.times[i])/(roll.times[i+1]-roll.times[i]))

func terrainFrame*(roll:TerrainRoll,time:float64):Pose =
  if not (time>=0 and time<Inf) or roll.frames.len==0:
    raise newException(ValueError,"Invalid terrain playback")
  if time>=roll.duration:return roll.frames[^1]
  let (i,u)=roll.bracket(time)
  settle(roll.frames[i],roll.frames[i+1],u.float32)

proc terrainGap*(art:Sculpture,floor:BankFloor):tuple[gap:float64,id:string] =
  ## Independent brute-force oracle in the rendered world frame.
  result.gap=Inf
  for p in art.pieces:
    for v in p.mesh.vertices:
      let w=p.toWorld.apply(v).rawVec3
      let gap=w[1].float64-floor.elevation(w[0].float64)
      if not (abs(gap)<Inf):raise newException(ValueError,"Invalid vertex")
      if gap<result.gap:result=(gap,p.id.string)

proc bankMesh*(floor:BankFloor,extent=120'f32,bankWidth=0'f32):Mesh =
  ## An explicit crease. Both physical planes appear in the rendered mesh.
  if not (extent>0 and extent<Inf):raise newException(ValueError,"Invalid bank size")
  result=Mesh()
  if not (bankWidth>=0 and bankWidth<=extent):raise newException(ValueError,"Invalid bank width")
  let width=if bankWidth>0:bankWidth else:extent
  # An optional distant plateau outside the simulation region. Its height
  # can only be lower than the conservative extension of the bank.
  for (left,right) in [(-extent,-width),(-width,0'f32),(0'f32,extent)]:
    if left==right:continue
    let (left,right)=(left,right) # Closures below need their own copy.
    # Keep the near field finely tessellated even for kilometre horizons.
    # Multi-kilometre triangles cause precision seams in procedural shading.
    func spacing(t,span:float32):float32 =
      if t==1:span else:2*(pow(1+span/2,t)-1)
    let panel=patch(60,136,proc(u,v:float32):Point[Local]=
      let x=floor.knee.float32+(if right<=0:right-spacing(1-u,right-left)
                                else:left+spacing(u,right-left))
      let z=copySign(spacing(abs(1-2*v),extent),1-2*v)
      localPoint(x,floor.elevation(max(x,floor.knee.float32-width)).float32,z))
    let base=int32(result.vertices.len)
    result.vertices.add panel.vertices
    result.normals.add panel.normals
    result.uv.add panel.uv
    for t in panel.triangles:result.triangles.add [base+t[0],base+t[1],base+t[2]]

proc clearanceHold*(clear:proc(held:float32):bool,steps=8):float32 =
  ## Minimum fraction of an actuator stroke to defer. The caller supplies
  ## a monotone clearance test and must still sweep the entire new stroke.
  if clear==nil or steps notin 1..24:raise newException(ValueError,"Invalid hold test")
  if clear(0):return 0
  if not clear(1):raise newException(ValueError,"No clearance even with stroke fully held")
  var lo=0'f32
  var hi=1'f32
  for pass in 0..<steps:
    let mid=(lo+hi)*0.5
    if clear(mid):hi=mid
    else:lo=mid
  hi

type HingeStock* = object
  body*,arm*:RigidCloud

proc hingeStock*(art:Sculpture,kg:float64,moves:proc(id:string):bool,
                 weigh:proc(p:Piece):MassPoint=envelopeMass):HingeStock =
  ## Partition once. Contact owner indices always address the original sculpture.
  if moves==nil:raise newException(ValueError,"Missing hinge selection")
  let stock=stockLoad(art,kg,proc(id:string):bool=true,weigh)
  let masses=stock.loadSample(art,includeContacts=false).masses
  var points:array[bool,seq[MassPoint]]
  var vertices:array[bool,seq[SupportVertex]]
  var j=0
  for i,p in art.pieces:
    let moving=moves(p.id.string)
    if stock.weightAt(i)>0:
      points[moving].add masses[j]
      inc j
    for v in p.mesh.vertices:
      let q=p.toWorld.apply(v).rawVec3
      vertices[moving].add SupportVertex(owner:i,offset:[q[0].float64,q[1].float64,q[2].float64])
  for k in [false,true]:
    let c=rigidCloud(centroidal(points[k],points[k],1),move(vertices[k]))
    if k:result.arm=c
    else:result.body=c

type PlantCycle* = object
  motor*:HingeDrive
  reach*,approach*,returnSpeed*,releaseUp*,timeout*:float64

func plantCycle*(motor:HingeDrive,reach,approach,returnSpeed:float64,
                 releaseUp=0.0,timeout=2.0):PlantCycle =
  ## Signed joint travel in radians. Slow approach until actual contact,
  ## withdraw after crossing a threshold on the chassis up vector or timeout.
  if not (abs(reach)>0 and abs(reach)<=PI and approach>0 and approach<=motor.speed and
      returnSpeed>0 and returnSpeed<=motor.speed and releaseUp >= -1 and releaseUp<=1 and
      timeout>0 and timeout<Inf):
    raise newException(ValueError,"Invalid plant cycle")
  PlantCycle(motor:motor,reach:reach,approach:approach,returnSpeed:returnSpeed,
    releaseUp:releaseUp,timeout:timeout)

func hingeAngle*(roll:TerrainRoll,time:float64):float64 =
  if not (time>=0 and time<Inf):raise newException(ValueError,"Invalid plant playback")
  if roll.radians.len==0:return 0
  if time>=roll.duration:return roll.radians[^1]
  let (i,u)=roll.bracket(time)
  roll.radians[i]+(roll.radians[i+1]-roll.radians[i])*u

proc pushOff(stock:HingeStock,release:Release,cycle:PlantCycle,initial:HingeState,
             hz:int,seconds:float64):TerrainRoll =
  if not (hz in 120..9600 and seconds>0 and seconds<=60):
    raise newException(ValueError,"Invalid simulation budget")
  let floor=release.floor
  template a:untyped=stock.body
  template b:untyped=stock.arm
  var s=initial
  result=TerrainRoll(source:release,hz:hz,initial:s.body,planted:Inf,withdrawing:Inf,
    stowed:Inf,plantOwner: -1,initialEnergy:a.energy(s.body)+b.energy(s.arm))
  result.first=a.lowest(s.body,floor)
  let tip=b.lowest(s.arm,floor)
  if tip.gap<result.first.gap:result.first=tip
  result.frames.add a.frame(s.body)
  result.times.add 0
  result.radians.add 0
  let step=1/hz.float64
  var rest=0
  var speed=0.0
  for i in 1..int(seconds*hz.float64):
    var remaining=step
    while remaining>1e-12:
      let now=i.float64*step-remaining
      if result.withdrawing==Inf and (s.body.axes[1][1]>=cycle.releaseUp or now>=cycle.timeout):
        result.withdrawing=now
      var motor=cycle.motor
      var target=cycle.reach
      if result.withdrawing<Inf:
        motor.speed=cycle.returnSpeed
        target=0
      elif result.planted==Inf:motor.speed=cycle.approach
      let before=s
      var dt=remaining
      var r:HingeReaction
      while true:
        s=before
        r=a.stepHinge(b,s,motor,target,floor,dt,release.grip,release.bounce)
        if max(r.body.lift,r.arm.lift)<=0.00025:break
        dt*=0.5
        if dt<1e-8:raise newException(ValueError,"Unresolved plant contact")
      remaining-=dt
      let t=now+dt
      if result.planted==Inf and r.arm.normalImpulse>0:
        result.planted=t
        result.plantOwner=r.arm.hit.owner
      result.armImpulse+=r.arm.normalImpulse
      result.peakTorque=max(result.peakTorque,abs(r.motorImpulse)/dt)
      result.peakAngle=max(result.peakAngle,abs(s.angle))
      result.positiveWork+=max(0.0,r.motorImpulse*(speed+r.speed)*0.5)
      speed=r.speed
      for j,hit in [r.body,r.arm]:
        if hit.normalImpulse>3*(a.mass+b.mass)*9.81*step:
          var strike=GroundStrike(time:t,impulse:hit.normalImpulse,owner:hit.hit.owner)
          let centre=if j==0:s.body.centre else:s.arm.centre
          for k in 0..2:strike.point[k]=centre[k]+hit.hit.offset[k]
          result.strikes.add strike
        result.peakLift=max(result.peakLift,hit.lift)
        if hit.normalImpulse>result.peakImpulse:
          result.peakImpulse=hit.normalImpulse
          result.hardest=hit.hit
      result.energyGain=max(result.energyGain,a.energy(s.body)+b.energy(s.arm)-result.initialEnergy)
      # Store impact substeps too. Interpolating across a velocity jump
      # can otherwise leave the hand hovering at the actual contact time.
      result.times.add t
      result.frames.add a.frame(s.body)
      result.radians.add s.angle
    if result.withdrawing<Inf and abs(s.angle)<1e-5 and abs(speed)<0.001:
      if result.stowed==Inf:result.stowed=i.float64*step
      if s.body.velocity.magnitude<0.004 and a.spinRate(s.body).magnitude<0.005:inc rest
      else:rest=0
    else:
      result.stowed=Inf
      rest=0
    if rest>=hz div 5:
      result.stopped=true
      break
  result.final=s.body
  result.last=a.lowest(s.body,floor)
  let lastTip=b.lowest(s.arm,floor)
  if lastTip.gap<result.last.gap:result.last=lastTip
  result.endEnergy=a.energy(s.body)+b.energy(s.arm)

proc plantOn*(stock:HingeStock,release:Release,cycle:PlantCycle,hz=960,seconds=6.0):TerrainRoll =
  let initial=stock.body.seatedPair(stock.arm,cycle.motor,release.floor,
    release.rollDeg*PI/180,release.x,release.z)
  stock.pushOff(release,cycle,initial,hz,seconds)

type FoldingRun* = object
  motion*:TerrainRoll
  atEnd*:Momentum

proc pushFrom*(stock:HingeStock,run:FoldingRun,cycle:PlantCycle,hz=960,seconds=6.0):TerrainRoll =
  let initial=stock.body.unlockPair(stock.arm,run.atEnd,run.motion.final)
  stock.pushOff(run.motion.source,cycle,initial,hz,seconds)

proc foldOn*(build:proc(t:float64):Sculpture,kg:float64,release:Release,
             duration:float64,samples=96,substeps=10):FoldingRun =
  ## Sample the real mechanism in its local frame. Track the whole assembly's
  ## COM through space while the centres and shape inside that frame change.
  if not (build!=nil and duration>0 and duration<=60 and samples in 50..960 and
          substeps in 1..64 and release.floor.slope==0):
    raise newException(ValueError,"Expected a finite fold on a level surface")
  let n=int(ceil(duration*samples.float64))
  let span=duration/n.float64
  var prev=build(0)
  let model=stockLoad(prev,kg,proc(id:string):bool=true)
  var left=model.loadSample(prev,false).masses
  let c=contactStock(prev,kg)
  var s=c.seated(release.floor,release.rollDeg*PI/180,release.x,release.z)
  var roll=TerrainRoll(source:release,hz:samples*substeps,initial:s,first:c.lowest(s,release.floor))
  var centre=c.centre
  roll.times.add 0
  roll.frames.add c.frame(s)
  for i in 1..n:
    let art=build(i.float64*span)
    let right=model.loadSample(art,false).masses
    let m=centroidal(left,right,span)
    var points:seq[StrokeVertex]
    let up=[s.axes[0][1],s.axes[1][1],s.axes[2][1]]
    # Cull points far from the plane in BOTH poses. Check the rotation
    # bound after each inner step so no untested vertex can reach it.
    const skin=0.00025
    let budget=0.16
    var radius=0.0
    for j,p in art.pieces:
      let before=prev.pieces[j].toWorld
      for v in p.mesh.vertices:
        let a=before.apply(v).rawVec3
        let b=p.toWorld.apply(v).rawVec3
        var q=StrokeVertex(owner:j)
        var y0=s.centre[1]
        var y1=y0
        var r0,r1:float64
        for k in 0..2:
          q.first[k]=a[k].float64-centre[k]
          q.last[k]=b[k].float64-m.centre[k]
          y0+=up[k]*q.first[k]
          y1+=up[k]*q.last[k]
          r0+=q.first[k]*q.first[k]
          r1+=q.last[k]*q.last[k]
        radius=max(radius,max(r0,r1))
        if min(y0,y1)<=budget+skin:points.add q
    let height=s.centre[1]
    for j in 1..substeps:
      let dt=span/substeps.float64
      var remaining=dt
      while remaining>1e-12:
        let prior=s
        var h=remaining
        var r:Reaction
        var u:float64
        while true:
          s=prior
          u=clamp((dt*j.float64-remaining+h)/span,0.0,1.0)
          r=s.stepStroke(m,points,u,span,h,release.grip,release.bounce)
          if r.lift<=skin:break
          h*=0.5
          if h<1e-8:raise newException(ValueError,"Unresolved moving contact")
        var d:Spatial
        for k in 0..2:d[k]=s.axes[k][1]-up[k]
        if d.magnitude*sqrt(radius)+height-s.centre[1]+r.lift>budget:
          raise newException(ValueError,"Fold moves too far per sample. Increase samples")
        remaining-=h
        let time=span*((i-1).float64+u)
        if r.normalImpulse>3*kg*9.81*dt:
          var strike=GroundStrike(time:time,impulse:r.normalImpulse,owner:r.hit.owner)
          for k in 0..2:strike.point[k]=s.centre[k]+r.hit.offset[k]
          roll.strikes.add strike
        roll.peakLift=max(roll.peakLift,r.lift)
        var current:RigidCloud
        for k in 0..2:current.centre[k]=centre[k]+u*(m.centre[k]-centre[k])
        roll.frames.add current.frame(s)
        roll.times.add time
    centre=m.centre
    left=right
    prev=art
  result.atEnd=centroidal(left,left,1)
  roll.final=s
  result.motion=move(roll)
