## Moving and rigid assemblies on a bank meeting a level runout. Metres, Y up,
## world angular momentum, rotations as three world-space column vectors.
## The max of two affine ground heights is convex. For a triangle the
## minimum clearance is attained at a vertex, even across the crease.
import std/math
import ./centroidal_momentum_lib
export centroidal_momentum_lib

type
  Basis* = array[3,Spatial]
  BankFloor* = object
    slope*,knee*:float64
  SupportVertex* = object
    offset*:Spatial
    owner*:int
  Node = object
    lo,hi:Spatial
    first,past,left,right:int
  RigidCloud* = object
    points:seq[SupportVertex]
    nodes:seq[Node]
    inverse:Basis
    mass*:float64
    centre*:Spatial
  BodyState* = object
    axes*:Basis
    centre*,velocity*,angular*:Spatial
  Touch* = object
    gap*:float64
    owner*:int
    bank*:bool
    offset*:Spatial
    drift:Spatial
  Reaction* = object
    hit*:Touch
    lift*,normalImpulse*:float64

func plus(a,b:Spatial):Spatial {.inline.}=[a[0]+b[0],a[1]+b[1],a[2]+b[2]]
func minus(a,b:Spatial):Spatial {.inline.}=[a[0]-b[0],a[1]-b[1],a[2]-b[2]]
func times(a:Spatial,x:float64):Spatial {.inline.}=[a[0]*x,a[1]*x,a[2]*x]
func dp(a,b:Spatial):float64 {.inline.}=a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
func cp(a,b:Spatial):Spatial {.inline.}=
  [a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
func magnitude*(a:Spatial):float64=sqrt(dp(a,a))
func rotateBy*(m:Basis,x:Spatial):Spatial {.inline.}=
  plus(plus(times(m[0],x[0]),times(m[1],x[1])),times(m[2],x[2]))
func local(m:Basis,x:Spatial):Spatial {.inline.}=[dp(m[0],x),dp(m[1],x),dp(m[2],x)]
func rollBasis*(radians:float64):Basis =
  let s=sin(radians)
  let c=cos(radians)
  [[c,s,0.0],[-s,c,0.0],[0.0,0.0,1.0]]

func bankFloor*(slope:float64,knee=0.0):BankFloor =
  if not (slope>=0 and slope+abs(knee)<Inf):raise newException(ValueError,"Invalid bank")
  BankFloor(slope:slope,knee:knee)
func elevation*(floor:BankFloor,x:float64):float64=max(0.0,(floor.knee-x)*floor.slope)

proc split(c:var RigidCloud,first,past:int):int =
  result=c.nodes.len
  var n=Node(lo:c.points[first].offset,hi:c.points[first].offset,first:first,past:past)
  c.nodes.add n
  for i in first+1..<past:
    for j in 0..2:
      n.lo[j]=min(n.lo[j],c.points[i].offset[j])
      n.hi[j]=max(n.hi[j],c.points[i].offset[j])
  let extent=minus(n.hi,n.lo)
  var k=0
  for j in 1..2:
    if extent[j]>extent[k]:k=j
  if past-first>32 and extent[k]>1e-9:
    let mid=(n.lo[k]+n.hi[k])*0.5
    var i=first
    var j=past
    while i<j:
      if c.points[i].offset[k]<mid:inc i
      else:
        dec j
        swap(c.points[i],c.points[j])
    if i>first and i<past:
      n.left=c.split(first,i)
      n.right=c.split(i,past)
  c.nodes[result]=n

func inertiaBody(motion:Momentum):RigidCloud =
  let a=motion.inertia
  let det=dp(a[0],cp(a[1],a[2]))
  if not (motion.kg>0 and motion.kg<Inf and det>0 and det<Inf and
          a[0][0]>0 and a[0][0]*a[1][1]>a[0][1]*a[0][1]):
    raise newException(ValueError,"Expected a nonempty rigid body with positive inertia")
  result.mass=motion.kg
  result.centre=motion.centre
  for i in 0..2:
    result.inverse[i]=times(cp(a[(i+1) mod 3],a[(i+2) mod 3]),1/det)

proc rigidCloud*(motion:Momentum,vertices:sink seq[SupportVertex]):RigidCloud =
  ## Input vertices and the mass model share the same rest frame.
  if vertices.len==0:raise newException(ValueError,"Empty stock")
  result=inertiaBody(motion)
  result.points=move(vertices)
  for p in result.points.mitems:
    p.offset=minus(p.offset,motion.centre)
    if not (dp(p.offset,p.offset)<Inf):raise newException(ValueError,"Nonfinite vertex")
  discard result.split(0,result.points.len)

func count*(c:RigidCloud):int=c.points.len

type
  Face = object
    dir:Spatial
    height:float64
    bank:bool
  Patch = object
    closest:Touch
    tips:array[8,Touch]
    bounds:array[8,float64]

func plane(s:BodyState,f:BankFloor,bank:bool):Face =
  let g=if bank:f.slope else:0.0
  Face(dir:local(s.axes,[g,1.0,0.0]),height:s.centre[1]+g*(s.centre[0]-f.knee),bank:bank)

proc query(c:RigidCloud,s:BodyState,f:Face,index:int,patch:var Patch,extra:float64) =
  let n=c.nodes[index]
  var bound=f.height
  for k in 0..2:
    bound+=f.dir[k]*(if f.dir[k]<0:n.hi[k] else:n.lo[k])
  if bound>(if extra==0:patch.closest.gap else:extra):return
  if n.left!=0:
    let a=c.nodes[n.left]
    let b=c.nodes[n.right]
    let swapOrder=dp(f.dir,minus(plus(a.lo,a.hi),plus(b.lo,b.hi)))>0
    c.query(s,f,if swapOrder:n.right else:n.left,patch,extra)
    c.query(s,f,if swapOrder:n.left else:n.right,patch,extra)
    return
  for i in n.first..<n.past:
    let p=c.points[i]
    let gap=f.height+dp(f.dir,p.offset)
    if gap>=patch.closest.gap and (extra==0 or gap>extra):continue
    let r=rotateBy(s.axes,p.offset)
    let t=Touch(gap:gap,owner:p.owner,offset:r,bank:f.bank)
    if gap<patch.closest.gap:patch.closest=t
    if extra!=0 and gap<=extra:
      let x=r[0]
      let z=r[2]
      for j,v in [x,z,-x,-z,x+z,x-z,z-x,-x-z]:
        if v>patch.bounds[j]:
          patch.bounds[j]=v
          patch.tips[j]=t

proc lowest*(c:RigidCloud,s:BodyState,f:BankFloor):Touch =
  if c.nodes.len==0:raise newException(ValueError,"Empty stock")
  var p:Patch
  p.closest.gap=Inf
  c.query(s,plane(s,f,false),0,p,0)
  if f.slope>0:c.query(s,plane(s,f,true),0,p,0)
  if not (abs(p.closest.gap)<Inf):raise newException(ValueError,"Invalid body frame")
  p.closest

proc seated*(c:RigidCloud,f:BankFloor,angle,x,z:float64):BodyState =
  ## Release at rest. Only this initial placement is prescribed.
  result.axes=rollBasis(angle)
  result.centre=[x,0.0,z]
  result.centre[1]= -c.lowest(result,f).gap

func inverseWorld(c:RigidCloud,s:BodyState,v:Spatial):Spatial {.inline.}=
  rotateBy(s.axes,rotateBy(c.inverse,local(s.axes,v)))
func spinRate*(c:RigidCloud,s:BodyState):Spatial=c.inverseWorld(s,s.angular)
func energy*(c:RigidCloud,s:BodyState):float64 =
  c.mass*(9.81*s.centre[1]+0.5*dp(s.velocity,s.velocity))+0.5*dp(s.angular,c.spinRate(s))

type Contact = object
  r,n,u,v,drift:Spatial
  dn,du,dv,jn,ju,jv,target:float64

func at(s:BodyState,c:RigidCloud,r:Spatial):Spatial {.inline.}=
  plus(s.velocity,cp(c.spinRate(s),r))
func effective(c:RigidCloud,s:BodyState,r,d:Spatial):float64 =
  let h=cp(r,d)
  1/(1/c.mass+dp(h,c.inverseWorld(s,h)))

proc applyImpulse(s:var BodyState,c:RigidCloud,r,j:Spatial) {.inline.}=
  s.velocity=plus(s.velocity,times(j,1/c.mass))
  s.angular=plus(s.angular,cp(r,j))

const skin=0.00025

proc advance(c:RigidCloud,s:var BodyState,dt:float64) =
  s.velocity[1]-=9.81*dt
  s.centre=plus(s.centre,times(s.velocity,dt))
  let w=c.spinRate(s)
  let speed=w.magnitude
  if speed>1e-12:
    let axis=times(w,1/speed)
    let sn=sin(speed*dt)
    let co=cos(speed*dt)
    for d in s.axes.mitems:
      d=plus(plus(times(d,co),times(cp(axis,d),sn)),times(axis,dp(axis,d)*(1-co)))

proc addPatch(result:var seq[Contact],patch:Patch,c:RigidCloud,s:BodyState,
              g,bounce:float64) =
  let n=times([g,1.0,0.0],1/hypot(g,1.0))
  let v=[0.0,0.0,1.0]
  let u=cp(n,v)
  for i in -1..7:
    let t=if i<0:patch.closest else:patch.tips[i]
    let r=t.offset
    var duplicate=false
    for t in result:
      let dr=minus(t.r,r)
      if t.n==n and dp(dr,dr)<1e-8:duplicate=true
    if duplicate:continue
    let vn=dp(n,plus(s.at(c,r),t.drift))
    result.add Contact(r:r,drift:t.drift,n:n,u:u,v:v,dn:c.effective(s,r,n),du:c.effective(s,r,u),
      dv:c.effective(s,r,v),target:(if vn < -0.5: -bounce*vn else:0.0))
proc manifold(c:RigidCloud,s:BodyState,f:BankFloor,bounce:float64):seq[Contact] =
  for bank in [false,true]:
    if bank and f.slope==0:continue
    var patch:Patch
    patch.closest.gap=Inf
    for k in patch.bounds.mitems:k= -Inf
    c.query(s,plane(s,f,bank),0,patch,skin)
    if patch.closest.gap>skin:continue
    result.addPatch(patch,c,s,if bank:f.slope else:0.0,bounce)

proc solve(c:RigidCloud,s:var BodyState,contacts:var seq[Contact],grip:float64) =
  for t in contacts.mitems:
    let j=max(0.0,t.jn+t.dn*(t.target-dp(t.n,plus(s.at(c,t.r),t.drift))))
    s.applyImpulse(c,t.r,times(t.n,j-t.jn))
    t.jn=j
    let vel=plus(s.at(c,t.r),t.drift)
    var x=t.ju-t.du*dp(t.u,vel)
    var z=t.jv-t.dv*dp(t.v,vel)
    let len=hypot(x,z)
    if len>grip*j:
      x*=grip*j/len
      z*=grip*j/len
    s.applyImpulse(c,t.r,plus(times(t.u,x-t.ju),times(t.v,z-t.jv)))
    t.ju=x
    t.jv=z

proc stepContact*(c:RigidCloud,s:var BodyState,f:BankFloor,dt,grip:float64,
                  bounce=0.08):Reaction =
  ## Semi-implicit gravity and free spin. Resolve the normal and two
  ## tangential impulses together with a Coulomb disk, no righting motor.
  if not (dt>0 and dt<=0.02 and grip>=0 and grip<Inf and bounce>=0 and bounce<=1):
    raise newException(ValueError,"Invalid contact step")
  c.advance(s,dt)
  result.hit=c.lowest(s,f)
  if result.hit.gap>skin:return
  result.lift=max(0.0,-result.hit.gap)
  s.centre[1]+=result.lift
  var contacts=c.manifold(s,f,bounce)
  for it in 0..<12:c.solve(s,contacts,grip)
  for t in contacts:result.normalImpulse+=t.jn

type
  HingeDrive* = object
    pivot*,axis*:Spatial
    torque*,speed*,gain*:float64
  HingeState* = object
    body*,arm*:BodyState
    angle*:float64
  HingeReaction* = object
    body*,arm*:Reaction
    motorImpulse*,speed*:float64

func hingeDrive*(pivot,axis:Spatial,torque,speed:float64,gain=18.0):HingeDrive =
  ## Both bodies share a rest frame. SI units, torque in Nm and speed in rad/s.
  let n=axis.magnitude
  if not (n>1e-9 and torque>=0 and speed>0 and gain>0 and
          n+pivot.magnitude+torque+speed+gain<Inf):
    raise newException(ValueError,"Invalid powered hinge")
  HingeDrive(pivot:pivot,axis:times(axis,1/n),torque:torque,speed:speed,gain:gain)

func turn(d,axis:Spatial,sn,co:float64):Spatial {.inline.} =
  plus(plus(times(d,co),times(cp(axis,d),sn)),times(axis,dp(axis,d)*(1-co)))

proc align(a,b:RigidCloud,s:var HingeState,h:HingeDrive) =
  # Eliminate integration drift in the five constrained coordinates without
  # translating the pair's centre of mass. Never prescribe a root rotation.
  let axis=rotateBy(s.body.axes,h.axis)
  let sn=sin(s.angle)
  let co=cos(s.angle)
  for i in 0..2:s.arm.axes[i]=turn(s.body.axes[i],axis,sn,co)
  let ra=rotateBy(s.body.axes,minus(h.pivot,a.centre))
  let rb=rotateBy(s.arm.axes,minus(h.pivot,b.centre))
  let delta=minus(plus(s.body.centre,ra),plus(s.arm.centre,rb))
  s.body.centre=minus(s.body.centre,times(delta,b.mass/(a.mass+b.mass)))
  s.arm.centre=plus(s.arm.centre,times(delta,a.mass/(a.mass+b.mass)))

proc seatedPair*(a,b:RigidCloud,h:HingeDrive,f:BankFloor,roll,x,z:float64):HingeState =
  result.body.axes=rollBasis(roll)
  result.body.centre=[x,0.0,z]
  result.arm.centre=result.body.centre
  a.align(b,result,h)
  let gap=min(a.lowest(result.body,f).gap,b.lowest(result.arm,f).gap)
  result.body.centre[1]-=gap
  result.arm.centre[1]-=gap

proc stepHinge*(a,b:RigidCloud,s:var HingeState,h:HingeDrive,target:float64,
                f:BankFloor,dt,grip:float64,bounce=0.08):HingeReaction =
  ## Integrate both bodies and solve the two ground manifolds, pin, two
  ## angular locks and servo together. Limit accumulated impulse per step.
  if not (dt>0 and dt<=0.02 and grip>=0 and grip+abs(target)<Inf and
          bounce>=0 and bounce<=1 and abs(h.axis.magnitude-1)<1e-8):
    raise newException(ValueError,"Invalid hinge step")
  template base:untyped=s.body
  template arm:untyped=s.arm
  s.angle+=dt*dp(minus(b.spinRate(arm),a.spinRate(base)),rotateBy(base.axes,h.axis))
  a.advance(base,dt)
  b.advance(arm,dt)
  a.align(b,s,h)
  result.body.hit=a.lowest(base,f)
  result.arm.hit=b.lowest(arm,f)
  result.body.lift=max(0.0,-result.body.hit.gap)
  result.arm.lift=max(0.0,-result.arm.hit.gap)
  let lift=max(result.body.lift,result.arm.lift)
  base.centre[1]+=lift
  arm.centre[1]+=lift
  var ca,cb:seq[Contact]
  if result.body.hit.gap+lift<=skin:ca=a.manifold(base,f,bounce)
  if result.arm.hit.gap+lift<=skin:cb=b.manifold(arm,f,bounce)
  let ra=rotateBy(base.axes,minus(h.pivot,a.centre))
  let rb=rotateBy(arm.axes,minus(h.pivot,b.centre))
  let axis=rotateBy(base.axes,h.axis)
  let side=cp(axis,if abs(axis[0])<0.8:[1.0,0,0] else:[0.0,1,0])
  let tangent=times(side,1/side.magnitude)
  let dirs=[tangent,cp(axis,tangent),axis]
  let command=clamp(h.gain*(target-s.angle),-h.speed,h.speed)
  var pin,spin:Spatial
  for k,d in dirs:
    pin[k]=1/(1/a.effective(base,ra,d)+1/b.effective(arm,rb,d))
    spin[k]=1/dp(d,plus(a.inverseWorld(base,d),b.inverseWorld(arm,d)))
  for it in 0..<24:
    a.solve(base,ca,grip)
    b.solve(arm,cb,grip)
    for k,d in dirs:
      let j=times(d,pin[k]*dp(d,minus(base.at(a,ra),arm.at(b,rb))))
      base.applyImpulse(a,ra,times(j,-1))
      arm.applyImpulse(b,rb,j)
    for k,d in dirs:
      let v=dp(d,minus(b.spinRate(arm),a.spinRate(base)))
      var j= -spin[k]*v
      if k==2:
        let total=clamp(result.motorImpulse+j+spin[k]*command,-dt*h.torque,dt*h.torque)
        j=total-result.motorImpulse
        result.motorImpulse=total
      base.angular=minus(base.angular,times(d,j))
      arm.angular=plus(arm.angular,times(d,j))
  result.speed=dp(axis,minus(b.spinRate(arm),a.spinRate(base)))
  for t in ca:result.body.normalImpulse+=t.jn
  for t in cb:result.arm.normalImpulse+=t.jn

type StrokeVertex* = object
  ## Same material point at consecutive shape samples, relative to each COM.
  first*,last*:Spatial
  owner*:int

func angularMomentum(c:RigidCloud,s:BodyState,w:Spatial):Spatial =
  # Invert the inverse inertia in the local frame.
  let a=c.inverse
  let v=local(s.axes,w)
  let det=dp(a[0],cp(a[1],a[2]))
  var h:Spatial
  for i in 0..2:h[i]=dp(v,cp(a[(i+1) mod 3],a[(i+2) mod 3]))/det
  rotateBy(s.axes,h)

proc unlockPair*(a,b:RigidCloud,whole:Momentum,state:BodyState):HingeState =
  ## Unlock a previously rigid arm at zero relative speed. Inherit the
  ## velocity of each centre including the orbital part of the momentum.
  let c=inertiaBody(whole)
  if abs(c.mass-a.mass-b.mass)>1e-6*c.mass or
      minus(times(plus(times(a.centre,a.mass),times(b.centre,b.mass)),1/c.mass),c.centre).magnitude>1e-5:
    raise newException(ValueError,"Hinge stock differs from incoming mass model")
  let w=c.spinRate(state)
  func inherited(child:RigidCloud):BodyState =
    let r=rotateBy(state.axes,minus(child.centre,c.centre))
    BodyState(centre:plus(state.centre,r),axes:state.axes,
      velocity:plus(state.velocity,cp(w,r)),angular:child.angularMomentum(state,w))
  result=HingeState(body:inherited(a),arm:inherited(b))

proc stepStroke*(s:var BodyState,m:Momentum,points:openArray[StrokeVertex],
                 u,span,dt,grip,bounce:float64):Reaction =
  ## Evolve a folding assembly over a level plane. The caller supplies
  ## the interval's centroidal momentum in the moving shape frame.
  ## Only external impulses change total angular momentum. Relative motion
  ## contributes to both carrier spin and the speed at each contact.
  if not (u>=0 and u<=1 and span>=dt and dt>0 and dt<=0.02 and span<Inf and
          grip>=0 and grip<Inf and bounce>=0 and bounce<=1):
    raise newException(ValueError,"Invalid shape step")
  let c=inertiaBody(m)
  let total=s.angular
  s.angular=minus(total,rotateBy(s.axes,m.angular))
  c.advance(s,dt)
  let localSpin=rotateBy(s.axes,m.angular)
  s.angular=minus(total,localSpin)
  let up=local(s.axes,[0.0,1,0])
  result.hit=Touch(gap:Inf,owner: -1)
  var patch:Patch
  for v in patch.bounds.mitems:v= -Inf
  for p in points:
    let delta=minus(p.last,p.first)
    let q=plus(p.first,times(delta,u))
    let gap=s.centre[1]+dp(up,q)
    if not (abs(gap)<Inf):raise newException(ValueError,"Nonfinite shape point")
    if gap>skin and gap>=result.hit.gap:continue
    let r=rotateBy(s.axes,q)
    let hit=Touch(owner:p.owner,gap:gap,offset:r,drift:rotateBy(s.axes,times(delta,1/span)))
    if gap<result.hit.gap:result.hit=hit
    if gap<=skin:
      let x=r[0]
      let z=r[2]
      for j,v in [x,z,-x,-z,x+z,x-z,z-x,-x-z]:
        if v>patch.bounds[j]:
          patch.bounds[j]=v
          patch.tips[j]=hit
  if result.hit.gap<=skin:
    patch.closest=result.hit
    result.lift=max(0.0,-result.hit.gap)
    s.centre[1]+=result.lift
    var contacts:seq[Contact]
    contacts.addPatch(patch,c,s,0.0,bounce)
    for i in 0..<12:c.solve(s,contacts,grip)
    for hit in contacts:result.normalImpulse+=hit.jn
    s.angular=plus(s.angular,localSpin)
  else:s.angular=total

type SpinInterval* = object
  ## A free-flight interval, indexed backwards from a prescribed final attitude.
  finish:Basis
  rotation:Spatial

func spun(axes:Basis,rotation:Spatial):Basis =
  let angle=magnitude(rotation)
  if angle<1e-14:return axes
  let axis=times(rotation,1/angle)
  let s=sin(angle)
  let c=cos(angle)
  for j in 0..2:result[j]=turn(axes[j],axis,s,c)

func rewindAt*(interval:SpinInterval,fraction:float64):Basis =
  ## Zero at the later end, one at the earlier end.
  if not (fraction in 0.0..1.0):raise newException(ValueError,"Invalid spin fraction")
  spun(interval.finish,times(interval.rotation,fraction))

func rewindSpin*(before,after:openArray[MassPoint],finish:Basis,
                 angular:Spatial,dt:float64):SpinInterval =
  ## Match the *world* orbital momentum of the two dressed configurations
  ## about their own centroids. Solve the finite rotation, including motion
  ## inside the carrier. No assumption of constant principal axes or inertia.
  let m=centroidal(before,after,dt)
  let centre=minus(m.centre,times(m.velocity,dt))
  if not (angular.magnitude<Inf and abs(dp(cp(finish[0],finish[1]),finish[2])-1)<1e-7):
    raise newException(ValueError,"Expected a finite spin and right handed frame")
  result.finish=finish
  # Cross covariance columns sum(m a b^T). A rotation of the earlier
  # configuration left-multiplies this matrix, independent of part count.
  var covariance:Basis
  for i,p in before:
    let a=finish.rotateBy(minus(p.at,centre))
    let b=finish.rotateBy(minus(after[i].at,m.centre))
    for j in 0..2:
      covariance[j]=plus(covariance[j],times(a,p.kg*b[j]))
  for iteration in 0..11:
    let c=spun(covariance,result.rotation)
    let observed=[c[2][1]-c[1][2],c[0][2]-c[2][0],c[1][0]-c[0][1]]
    let error=minus(observed,times(angular,dt))
    let trace=c[0][0]+c[1][1]+c[2][2]
    var jac:Basis
    for j in 0..2:
      jac[j]=times(c[j],-1)
      jac[j][j]+=trace
    let det=dp(jac[0],cp(jac[1],jac[2]))
    if not (det>1e-14*abs(trace*trace*trace) and det<Inf):break
    if error.magnitude<=1e-10*max(1.0,abs(trace)):return
    var delta:Spatial
    for j in 0..2:
      delta[j]=dp(error,cp(jac[(j+1) mod 3],jac[(j+2) mod 3]))/det
    result.rotation=plus(result.rotation,delta)
    if not (result.rotation.magnitude<0.5):break
  raise newException(ValueError,"Singular or undersampled spin interval")
