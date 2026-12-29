## Linear free-surface perturbations on a uniform XZ grid in metres and seconds.
## Face velocities are staggered in space and lag height by half a step.
import std/math

type
  WaveGrid* = object
    nx, nz: int
    x0, z0, spacing, depth, dt, gravity, friction, lifetime: float32
    h, u, w, foam, pressure, nextFoam: seq[float32]
  WaterSample* = object
    height*, foam*, vx*, vz*: float32

func finite(x: float32): bool {.inline.} = abs(x) <= high(float32) and abs(x) < Inf

func waveGrid*(nx,nz: int, x0,z0,spacing,depth,dt: float32,
               gravity = 9.81'f32, damping = 0.44'f32, foamLife = 2.2'f32): WaveGrid =
  ## Bottom-left node at (x0,z0). Closed edges have zero normal flux.
  if nx < 3 or nz < 3 or nx > 4194304 div nz:
    raise newException(ValueError,"Expected 3 or more samples per axis and at most 4M nodes")
  for value in [x0,z0,spacing,depth,dt,gravity,damping,foamLife]:
    if not finite(value): raise newException(ValueError,"Nonfinite grid parameter")
  if min(min(spacing,depth),min(dt,gravity)) <= 0 or damping < 0 or foamLife <= 0 or
      not (sqrt(2.0*gravity.float64*depth.float64)*dt.float64 < spacing.float64):
    raise newException(ValueError,"Invalid depth, decay or unstable wave timestep")
  result = WaveGrid(nx:nx,nz:nz,x0:x0,z0:z0,spacing:spacing,depth:depth,dt:dt,
                    gravity:gravity,friction:exp(-damping*dt),lifetime:exp(-dt/foamLife))
  let n = nx*nz
  result.h.setLen(n)
  result.u.setLen(n)
  result.w.setLen(n)
  result.foam.setLen(n)
  result.pressure.setLen(n)
  result.nextFoam.setLen(n)

func press*(g: var WaveGrid, x,z,along,across,angle,head: float32, bubbles = 0'f32) =
  ## Add a smooth elliptical pressure head (metres) for the NEXT step only.
  ## Radii in metres. Positive angle in radians turns +X toward -Z.
  ## Bubbles is a tracer deposition rate per second at the centre.
  for v in [x,z,along,across,angle,head,bubbles]:
    if not finite(v): raise newException(ValueError,"Nonfinite pressure footprint")
  if along <= 0 or across <= 0 or bubbles < 0 or g.nx == 0:
    raise newException(ValueError,"Expected a grid, positive radii and nonnegative deposition")
  let c = cos(angle)
  let s = sin(angle)
  let radius = max(along,across)
  template index(v,origin: float32, n: int): int =
    int(clamp((v-origin)/g.spacing,0'f32,float32(n-1)))
  for j in index(z-radius,g.z0,g.nz)..index(z+radius,g.z0,g.nz):
    let dz = g.z0+j.float32*g.spacing-z
    for i in index(x-radius,g.x0,g.nx)..index(x+radius,g.x0,g.nx):
      let dx = g.x0+i.float32*g.spacing-x
      let a = (dx*c-dz*s)/along
      let b = (dx*s+dz*c)/across
      let f = 1-a*a-b*b
      if f > 0:
        let k = j*g.nx+i
        g.pressure[k] += head*f*f
        g.foam[k] = min(1'f32,g.foam[k]+g.dt*bubbles*f*f)

func blend(a,b,f: float32): float32 {.inline.} = a+(b-a)*f

func interp(g: WaveGrid, field: openArray[float32], x,z: float32): float32 {.inline.} =
  let u = clamp(x,0'f32,float32(g.nx-1))
  let v = clamp(z,0'f32,float32(g.nz-1))
  let i = min(g.nx-2,int(u))
  let j = min(g.nz-2,int(v))
  let k = j*g.nx+i
  let r = u-i.float32
  blend(blend(field[k],field[k+1],r),blend(field[k+g.nx],field[k+g.nx+1],r),v-j.float32)

func step*(g: var WaveGrid, breakSpeed = 0.75'f32, aeration = 2'f32) =
  ## Apply pressure gradients, conserve volume via shared faces, then backtrace
  ## the passive foam field. Aeration converts rapid upward motion to bubbles.
  if g.nx == 0 or not finite(breakSpeed) or breakSpeed < 0 or not finite(aeration) or aeration < 0:
    raise newException(ValueError,"Invalid wave grid or aeration")
  let h = g.dt/g.spacing
  let impulse = g.gravity*h
  let n = g.nx
  for j in 0..<g.nz:
    for i in 0..<n:
      let k = j*n+i
      let p = g.h[k]+g.pressure[k]
      if i+1 < n:
        g.u[k] = g.friction*(g.u[k]+impulse*(p-g.h[k+1]-g.pressure[k+1]))
      if j+1 < g.nz:
        g.w[k] = g.friction*(g.w[k]+impulse*(p-g.h[k+n]-g.pressure[k+n]))
  for j in 0..<g.nz:
    for i in 0..<n:
      let k = j*n+i
      let left = if i == 0: 0'f32 else: g.u[k-1]
      let back = if j == 0: 0'f32 else: g.w[k-n]
      let rise = (left-g.u[k]+back-g.w[k])*h*g.depth
      g.h[k] += rise
      g.pressure[k] = 0
      if not finite(g.h[k]):
        raise newException(ValueError,"Nonfinite wave response")
      let foam = if g.foam[k] == 0 and rise <= breakSpeed*g.dt and
                    abs(left)+abs(g.u[k])+abs(back)+abs(g.w[k]) == 0: 0'f32
                 else: g.interp(g.foam,i.float32-(left+g.u[k])*(0.5'f32*h),
                                       j.float32-(back+g.w[k])*(0.5'f32*h))
      g.nextFoam[k] = clamp(foam*g.lifetime+aeration*max(0'f32,rise-breakSpeed*g.dt),0'f32,1'f32)
  swap(g.nextFoam,g.foam)

func sample*(g: WaveGrid, x,z: float32): WaterSample =
  ## Zero extension outside the simulation domain.
  if g.nx == 0 or not finite(x) or not finite(z): raise newException(ValueError,"Invalid query")
  let u = (x-g.x0)/g.spacing
  let v = (z-g.z0)/g.spacing
  if u < 0 or v < 0 or u > (g.nx-1).float32 or v > (g.nz-1).float32: return
  result.height = g.interp(g.h,u,v)
  result.foam = g.interp(g.foam,u,v)
  result.vx = g.interp(g.u,u-0.5'f32,v)*min(1'f32,2*u)
  result.vz = g.interp(g.w,u,v-0.5'f32)*min(1'f32,2*v)

func volumeDelta*(g: WaveGrid): float64 =
  for h in g.h: result += h.float64
  result *= g.spacing.float64*g.spacing.float64
