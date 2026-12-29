## Right-handed Cartesian metres. +Y is up, origin on the horizontal floor.
## Fixed substeps, solid spheres, Coulomb sliding and constant rolling resistance.
## Use steps much shorter than the time to cross a radius. Isolated impacts
## and resting on the plane are supported. This is not a stacking solver.
import std/math

type
  Triple* = array[3,float64]
  Body* = object
    centre*, velocity*, omega*:Triple  ## metres, m/s, rad/s in world space
    axes*:array[3,Triple]              ## local X/Y/Z columns in world space
    radius*,mass*:float64             ## metres, kg
  Collision* = object
    first*,second*:int                ## second = -1 denotes the floor
    point*:Triple
    speed*,impulse*:float64           ## incoming normal m/s and normal N s
  Response* = object
    gravity*,rollDrag*:float64        ## downward acceleration and rolling deceleration, m/s^2
    spinDrag*:float64                 ## resting torsional deceleration, rad/s^2
    rebound*,pairRebound*:float64     ## restitution in [0,1]
    friction*,sleepSpeed*:float64     ## Coulomb coefficient, bounce cutoff in m/s

func plus(a,b:Triple):Triple =
  for i in 0..2: result[i] = a[i]+b[i]
func times(a:Triple,x:float64):Triple =
  for i in 0..2: result[i] = a[i]*x
func dot(a,b:Triple):float64 = a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
func cross(a,b:Triple):Triple =
  [a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
func magnitude*(v:Triple):float64 = sqrt(dot(v,v))
func finite(v:Triple):bool = abs(v[0])<Inf and abs(v[1])<Inf and abs(v[2])<Inf
func sphereBody*(centre:Triple,radius,mass:float64,velocity=default(Triple),omega=default(Triple)):Body =
  if not (radius>0 and radius<Inf and mass>0 and mass<Inf and
          centre.finite and velocity.finite and omega.finite):
    raise newException(ValueError,"Expected finite sphere and positive mass and radius")
  result = Body(centre:centre,velocity:velocity,omega:omega,radius:radius,mass:mass)
  for k in 0..2:result.axes[k][k]=1

func surfaceSpeed*(b:Body,offset:Triple):Triple =
  ## Velocity at a world-space offset from the centre.
  plus(b.velocity,cross(b.omega,offset))

func impulse(v,n:Triple,invMass,rebound:float64,cfg:Response):tuple[j:Triple,normal:float64] =
  let speed = -dot(v,n)
  if speed<=0:return
  result.normal = speed*(if speed<cfg.sleepSpeed:1.0 else:1+rebound)/invMass
  let slip = plus(v,times(n,speed))
  let tangent = slip.magnitude
  result.j = times(n,result.normal)
  if tangent>0:
    # I=2/5 mr². Inverse effective mass for a tangent impulse is 7/(2m).
    result.j = plus(result.j,times(slip,-min(1/(3.5*invMass),cfg.friction*result.normal/tangent)))

func kick(b:var Body,offset,j:Triple) =
  b.velocity = plus(b.velocity,times(j,1/b.mass))
  b.omega = plus(b.omega,times(cross(offset,j),2.5/(b.mass*b.radius*b.radius)))

func advance*(bodies:var openArray[Body],dt:float64,cfg:Response):seq[Collision] =
  ## dt in seconds. Returned events exclude support forces below sleepSpeed.
  if not (dt>0 and dt<Inf and cfg.rebound in 0.0..1.0 and cfg.pairRebound in 0.0..1.0):
    raise newException(ValueError,"Invalid step or restitution")
  for v in [cfg.gravity,cfg.rollDrag,cfg.spinDrag,cfg.friction,cfg.sleepSpeed]:
    if not (v>=0 and v<Inf):raise newException(ValueError,"Invalid material response")
  for b in bodies:
    if not (b.radius>0 and b.radius<Inf and b.mass>0 and b.mass<Inf and
            b.centre.finite and b.velocity.finite and b.omega.finite):
      raise newException(ValueError,"Invalid body")
  for b in bodies.mitems:
    let w = b.omega.magnitude
    if w>0:
      let n = times(b.omega,1/w)
      let c = cos(w*dt)
      let s = sin(w*dt)
      for axis in b.axes.mitems:
        axis = plus(plus(times(axis,c),times(cross(n,axis),s)),times(n,(1-c)*dot(n,axis)))
    b.velocity[1] -= cfg.gravity*dt
    b.centre = plus(b.centre,times(b.velocity,dt))
  for i in 0..<bodies.len:
    for k in i+1..<bodies.len:
      var a = bodies[i]
      var b = bodies[k]
      let delta = plus(a.centre,times(b.centre,-1))
      let d = delta.magnitude
      let penetration = a.radius+b.radius-d
      if penetration<0:continue
      if d==0:raise newException(ValueError,"Coincident centres")
      let n = times(delta,1/d)
      let invMass = 1/a.mass+1/b.mass
      a.centre = plus(a.centre,times(n,penetration/(invMass*a.mass)))
      b.centre = plus(b.centre,times(n,-penetration/(invMass*b.mass)))
      let armA = times(n,-a.radius)
      let armB = times(n,b.radius)
      let v = plus(a.surfaceSpeed(armA),times(b.surfaceSpeed(armB),-1))
      let hit = impulse(v,n,invMass,cfg.pairRebound,cfg)
      a.kick(armA,hit.j)
      b.kick(armB,times(hit.j,-1))
      if -dot(v,n)>cfg.sleepSpeed:
        result.add Collision(first:i,second:k,point:plus(a.centre,armA),speed: -dot(v,n),impulse:hit.normal)
      bodies[i]=a
      bodies[k]=b
  for i,b in bodies.mpairs:
    if b.centre[1]>b.radius:continue
    b.centre[1]=b.radius
    let arm = [0.0,-b.radius,0.0]
    let v = b.surfaceSpeed(arm)
    let hit = impulse(v,[0.0,1.0,0.0],1/b.mass,cfg.rebound,cfg)
    b.kick(arm,hit.j)
    if -v[1]>cfg.sleepSpeed:
      result.add Collision(first:i,second: -1,point:plus(b.centre,arm),speed: -v[1],impulse:hit.normal)
    elif hit.normal>0 and b.surfaceSpeed(arm).magnitude<cfg.sleepSpeed:
      b.omega[1] -= clamp(b.omega[1],-cfg.spinDrag*dt,cfg.spinDrag*dt)
      let speed = hypot(b.velocity[0],b.velocity[2])
      if speed>0:
        let scale = max(0.0,1-cfg.rollDrag*dt/speed)
        for axis in [0,2]:
          b.velocity[axis] *= scale
          b.omega[axis] *= scale

func closePack*(radius:float64,rings:int,base=0.0):seq[seq[Triple]] =
  ## Hexagonal close packing on y=base, alternating A/B layers. Lengths in m.
  ## Each upper centre sits over a triangular support of three lower spheres.
  ## rings is the number of hexagonal shells surrounding the bottom centre.
  if rings notin 0..12 or not (radius>0 and radius<Inf and abs(base)<Inf):
    raise newException(ValueError,"Invalid packing")
  for layer in 0..2*rings:
    let offset = (layer mod 2).float64
    let y = base+radius*(1+layer.float64*sqrt(8/3))
    var points:seq[Triple]
    for j in -rings..rings:
      for i in -rings..rings:
        let x = radius*(float64(2*i+j)+offset)
        let z = radius*sqrt(3.0)*(j.float64+offset/3)
        if layer==0:
          if max(max(abs(i),abs(j)),abs(i+j))>rings:continue
        else:
          var supports = 0
          for q in result[^1]:
            if abs(q[2]-z)>2*radius:continue
            let dx=q[0]-x
            let dz=q[2]-z
            if dx*dx+dz*dz<2*radius*radius:inc supports
          if supports<3:continue
        points.add [x,y,z]
    if points.len==0:break
    result.add points
