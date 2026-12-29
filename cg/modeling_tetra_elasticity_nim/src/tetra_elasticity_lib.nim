## Cartesian frame, metres. Origin at the reference solid's support.
## +X right, +Y up, +Z toward the observer. Both windings accepted.
## XPBD elastic projection of a predicted configuration. Mass is lumped
## by rest volume. Edge springs resist shape change, a separate signed
## volume constraint per cell resists compression. No contact solver.
import std/[math,tables]

type
  Position* = array[3,float32]
  Tetrahedron* = array[4,int]
  Edge = object
    id:array[2,int]
    length,compliance:float32
  Cell = object
    id:Tetrahedron
    volume,compliance:float32
  Stitch = object
    point,a,b:int
    fraction,compliance:float32
    offset:Position
  Solid* = object
    inverseMass:seq[float32]
    edges:seq[Edge]
    cells:seq[Cell]
    stitches:seq[Stitch]
  VolumeReport* = object
    minRatio*,maxRatio*,totalRatio*:float32

func diff(a,b:Position):Position {.inline.} =
  [a[0]-b[0],a[1]-b[1],a[2]-b[2]]
func scale(a:Position,s:float32):Position {.inline.} =
  [a[0]*s,a[1]*s,a[2]*s]
func dot(a,b:Position):float32 {.inline.} =
  a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
func cross(a,b:Position):Position {.inline.} =
  [a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
func finite(x:float32):bool {.inline.} = abs(x)<Inf
func volume(p:openArray[Position],id:Tetrahedron):float32 =
  let a=p[id[0]]
  dot(diff(p[id[1]],a),cross(diff(p[id[2]],a),diff(p[id[3]],a)))/6

func elasticSolid*(rest:openArray[Position],cells:openArray[Tetrahedron],
                   fixed:openArray[bool],density,stiffness,bulk:float32):Solid =
  ## Density in kg/m³, positive axial spring scale and bulk modulus in Pa.
  ## Fixed nodes take their prescribed positions from the incoming prediction.
  if rest.len!=fixed.len or cells.len==0 or not finite(density+stiffness+bulk) or
      min(density,min(stiffness,bulk))<=0:
    raise newException(ValueError,"Expected matching supports, cells and positive material")
  var mass=newSeq[float32](rest.len)
  var support=initOrderedTable[array[2,int],float32]()
  for id in cells:
    for k in id:
      if k notin 0..<rest.len:raise newException(ValueError,"Invalid node index")
    let v=volume(rest,id)
    if not finite(v) or v==0:raise newException(ValueError,"Degenerate cell")
    result.cells.add Cell(id:id,volume:v,compliance:abs(v)/bulk)
    for i,a in id:
      mass[a]+=density*abs(v)*0.25
      for j in i+1..3:
        let b=id[j]
        support.mgetOrPut([min(a,b),max(a,b)],0'f32)+=abs(v)/6
  for k,m in mass:
    if m<=0 or not finite(1/m):raise newException(ValueError,"Invalid node mass")
    result.inverseMass.add(if fixed[k]:0'f32 else:1/m)
  for id,weight in support:
    let d=diff(rest[id[1]],rest[id[0]])
    let l2=dot(d,d)
    result.edges.add Edge(id:id,length:sqrt(l2),compliance:l2/(stiffness*weight))

proc addParticle*(s:var Solid,massKg:float32):int =
  ## Append a dynamic point. Include its prediction after the volume nodes.
  if s.cells.len==0 or not (massKg>0 and finite(massKg) and finite(1/massKg)):
    raise newException(ValueError,"Expected a solid and a positive mass")
  result=s.inverseMass.len
  s.inverseMass.add 1/massKg

proc stitch*(s:var Solid,point,a,b:int,fraction,stiffness:float32,
             offset=default(Position)) =
  ## Vector spring in the simulation frame, N/m. At equilibrium
  ## p[point] = (1-fraction)*p[a] + fraction*p[b] + offset.
  ## For a single target use a==b and fraction=0.
  for k in [point,a,b]:
    if k notin 0..<s.inverseMass.len:raise newException(ValueError,"Invalid stitch index")
  if point==a or point==b or (a==b and fraction!=0) or
      not (fraction in 0'f32..1'f32 and stiffness>0 and finite(stiffness) and finite(1/stiffness)):
    raise newException(ValueError,"Invalid stitch")
  for x in offset:
    if not finite(x):raise newException(ValueError,"Nonfinite stitch offset")
  s.stitches.add Stitch(point:point,a:a,b:b,fraction:fraction,
    compliance:1/stiffness,offset:offset)

func measure*(s:Solid,p:openArray[Position]):VolumeReport =
  ## Signed ratios. A non-positive minimum means a collapsed or inverted cell.
  if s.cells.len==0 or p.len!=s.inverseMass.len:raise newException(ValueError,"Wrong point count")
  result.minRatio=Inf
  result.maxRatio= -Inf
  var total,current:float64
  for cell in s.cells:
    let r=volume(p,cell.id)/cell.volume
    if not finite(r):raise newException(ValueError,"Invalid volume ratio")
    result.minRatio=min(result.minRatio,r)
    result.maxRatio=max(result.maxRatio,r)
    total+=abs(cell.volume)
    current+=abs(cell.volume)*r
  result.totalRatio=float32(current/total)

proc project*(s:Solid,p:var openArray[Position],seconds:float32,iterations:int):VolumeReport =
  ## One prediction, positive step duration in seconds and positive sweep count.
  ## Multipliers persist across sweeps and are reset for each new timestep.
  if s.cells.len==0 or s.inverseMass.len!=p.len or not finite(seconds) or
      seconds<=0 or iterations<1:raise newException(ValueError,"Invalid projection")
  let invDt2=1'f32/(seconds*seconds)
  if not finite(invDt2):raise newException(ValueError,"Invalid timestep")
  for q in p:
    for x in q:
      if not finite(x):raise newException(ValueError,"Nonfinite prediction")
  var eLambda=newSeq[float32](s.edges.len)
  var vLambda=newSeq[float32](s.cells.len)
  var stitchLambda=newSeq[Position](s.stitches.len)
  for sweep in 0..<iterations:
    # Alternate traversal to reduce directional bias.
    template index(n,k:int):int = (if sweep mod 2==0:k else:n-1-k)
    # Use the transpose of the sampling weights for the return impulse.
    # Solve before the elastic and volume constraints on every sweep.
    for j in 0..<s.stitches.len:
      let k=index(s.stitches.len,j)
      let t=s.stitches[k]
      let u=1-t.fraction
      let v=t.fraction
      let w=s.inverseMass[t.point]
      let wa=s.inverseMass[t.a]*u
      let wb=s.inverseMass[t.b]*v
      let alpha=t.compliance*invDt2
      let denom=w+wa*u+wb*v+alpha
      for axis in 0..2:
        let target=u*p[t.a][axis]+v*p[t.b][axis]+t.offset[axis]
        let delta=(target-p[t.point][axis]-alpha*stitchLambda[k][axis])/denom
        stitchLambda[k][axis]+=delta
        p[t.point][axis]+=w*delta
        p[t.a][axis]-=wa*delta
        p[t.b][axis]-=wb*delta
    for j in 0..<s.edges.len:
      let k=index(s.edges.len,j)
      let e=s.edges[k]
      let a=e.id[0]
      let b=e.id[1]
      let d=diff(p[b],p[a])
      let size=sqrt(dot(d,d))
      let ma=s.inverseMass[a]
      let mb=s.inverseMass[b]
      if size==0 or ma+mb==0:continue
      let alpha=e.compliance*invDt2
      let delta=(e.length-size-alpha*eLambda[k])/(ma+mb+alpha)
      eLambda[k]+=delta
      let correction=scale(d,delta/size)
      p[a]=diff(p[a],scale(correction,ma))
      p[b]=diff(p[b],scale(correction,-mb))
    for j in 0..<s.cells.len:
      let k=index(s.cells.len,j)
      let c=s.cells[k]
      let id=c.id
      let a=p[id[0]]
      let u=diff(p[id[1]],a)
      let v=diff(p[id[2]],a)
      let w=diff(p[id[3]],a)
      var g:array[4,Position]
      g[1]=scale(cross(v,w),1'f32/6)
      g[2]=scale(cross(w,u),1'f32/6)
      g[3]=scale(cross(u,v),1'f32/6)
      g[0]=diff(diff(scale(g[1],-1),g[2]),g[3])
      let alpha=c.compliance*invDt2
      var weight=0'f32
      for i,node in id:weight+=s.inverseMass[node]*dot(g[i],g[i])
      if weight==0:continue
      let delta=(c.volume-dot(u,g[1])-alpha*vLambda[k])/(weight+alpha)
      vLambda[k]+=delta
      for i,node in id:p[node]=diff(p[node],scale(g[i],-delta*s.inverseMass[node]))
  for t in s.stitches:
    for k in [t.point,t.a,t.b]:
      for x in p[k]:
        if not finite(x):raise newException(ValueError,"Nonfinite stitch result")
  result=s.measure(p)
