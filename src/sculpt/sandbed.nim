## Local loose sand on a horizontal datum. Press oriented rigid shapes into
## a height field, redistribute their cut volume and avalanche the free faces.
import std/math
import ./[forms,motion,surface,api]

type
  SandBed* = object
    x0,z0,dx,slope,loose:float32
    nx,nz:int
  SandPress* = object
    pose:Pose
    half:Vec3
    corners:seq[Vec3]
    faces:seq[array[3,int32]]
  SandReplay* = ref object
    bed:SandBed
    fps:int
    frames:seq[seq[float32]]

func sandBed*(center:Vec3,cols,rows:int,pitch:float32,repose=32'f32,
              looseFraction=0.78'f32):SandBed =
  ## Grid pitch in metres. The balance of displaced sand compacts in place.
  if not isFinite(center) or center[1]!=0 or cols<5 or rows<5 or
     not (isFinite(pitch) and pitch>0 and repose>0 and repose<90 and
          looseFraction>=0 and looseFraction<=1):
    raise newException(ValueError,"Invalid sand bed")
  SandBed(nx:cols,nz:rows,dx:pitch,slope:tan(repose*Turn/360),loose:looseFraction,
    x0:center[0]-0.5*pitch*float32(cols-1),z0:center[2]-0.5*pitch*float32(rows-1))

func sandPress*(pose:Pose,size:Vec3):SandPress =
  ## Full box dimensions. The local axes must be rigid.
  if not isFinite(size) or min(size)<=0 or not isFinite(pose.translationPart):
    raise newException(ValueError,"Invalid sand contact")
  for i in 0..2:
    for j in i..2:
      var d=0'f32
      for k in 0..2:d+=pose.cols[i][k]*pose.cols[j][k]
      if not (abs(d-float32(ord(i==j)))<0.001):
        raise newException(ValueError,"Expected a rigid sand contact")
  SandPress(pose:pose,half:size*0.5)

func sandPress*(part:Piece):SandPress =
  ## Use the actual mounted triangles, including their scale and bevels.
  if part.mesh==nil or part.mesh.triangles.len==0:
    raise newException(ValueError,"Expected solid contact geometry")
  result.corners=newSeqOfCap[Vec3](part.mesh.vertices.len)
  var low=Inf.float32
  for v in part.mesh.vertices:
    let p=part.toWorld.apply(v).rawVec3
    low=min(low,p[1])
    result.corners.add p
  if low<=0.22:result.faces=part.mesh.triangles

proc project(b:SandBed,stamp:SandPress,cap:var seq[float32]) =
  # Depth buffer from below. Skip vertical faces and overhead geometry.
  if stamp.faces.len==0:return
  var points=newSeqOfCap[Vec3](stamp.corners.len)
  for p in stamp.corners:
    let v=vec3((p[0]-b.x0)/b.dx,p[1],(p[2]-b.z0)/b.dx)
    points.add v
    # A narrow bevel can cross the datum between samples without any
    # projected triangle covering a grid node. Retain its low vertex at
    # the nearest node, at most half a cell away along either axis.
    if v[1]<0:
      let x=int(round(v[0]))
      let z=int(round(v[2]))
      if x>0 and x<b.nx-1 and z>0 and z<b.nz-1:
        let i=z*b.nx+x
        cap[i]=min(cap[i],v[1])
  for tri in stamp.faces:
    let a=points[tri[0]]
    let v=points[tri[1]]
    let w=points[tri[2]]
    if min(a[1],min(v[1],w[1]))>0.22:continue
    let e=v-a
    let g=w-a
    let det=e[0]*g[2]-e[2]*g[0]
    if abs(det)<1e-7:continue
    template span(axis,limit:int):untyped =
      max(1,ceil(min(a[axis],min(v[axis],w[axis]))).int)..min(limit-2,floor(max(a[axis],max(v[axis],w[axis]))).int)
    for z in span(2,b.nz):
      for x in span(0,b.nx):
        let dx=x.float32-a[0]
        let dz=z.float32-a[2]
        let u=(dx*g[2]-dz*g[0])/det
        let t=(dz*e[0]-dx*e[2])/det
        if u < -0.00001 or t < -0.00001 or u+t>1.00001:continue
        let y=a[1]+u*e[1]+t*g[1]
        let i=z*b.nx+x
        if y<=0.22:cap[i]=min(cap[i],y)

func bottom(shape:SandPress,x,z:float32):float32 =
  # Intersect a vertical line with all three pairs of slabs. A rolling
  # boot therefore meets the ground at the toe before the heel.
  let c=shape.pose.translationPart
  var lo= -Inf.float32
  var hi=Inf.float32
  for j in 0..2:
    let axis=shape.pose.cols[j]
    let a=(x-c[0])*axis[0]+(z-c[2])*axis[2]
    let b=axis[1]
    if abs(b)<1e-6:
      if abs(a)>shape.half[j]:return Inf.float32
    else:
      let mid= -a/b
      let span=shape.half[j]/abs(b)
      lo=max(lo,mid-span)
      hi=min(hi,mid+span)
      if lo>hi:return Inf.float32
  c[1]+lo

proc bakeSand*(bed:SandBed,frames,fps:int,
               contacts:proc(frame:int):seq[SandPress] {.closure.},
               sweep:proc(frame:int):Vec3 {.closure.}=nil):SandReplay =
  ## Bake once in time order. Each shutter sample interpolates two states.
  if bed.dx<=0 or frames<=0 or fps<=0 or contacts==nil:
    raise newException(ValueError,"Expected a sand bed, clock and contacts")
  result=SandReplay(bed:bed,fps:fps)
  let n=bed.nx*bed.nz
  var h=newSeq[float32](n)
  var cap=newSeq[float32](n)
  var blocked=newSeq[bool](n)
  var loosened=newSeq[float32](n)
  var change=newSeq[float32](n)
  var rough=newSeq[float32](n)
  for i in 0..<n:rough[i]=variation(7859,i).draw(0,0.67,1.33)
  let d=bed.dx
  # Ring of receiving cells. Normalize over uncovered cells so overlapping
  # fingers never create extra sand or force it through the palm.
  var ring:seq[tuple[offset:int,weight:float32]]
  let radius=max(2,int((if sweep==nil:0.195 else:0.341)/d))
  for z in -radius..radius:
    for x in -radius..radius:
      let r=sqrt(float32(z*z+x*x))/float32(radius)
      if r<1:ring.add (z*bed.nx+x,1-r*r)
  for f in 0..<frames:
    let stamps=contacts(f)
    # A plough carries material toward its leading edge instead of
    # dropping a symmetric ring back into its own furrow.
    let speed=if sweep==nil:vec3(0,0,0) else:sweep(f)
    if not isFinite(speed):raise newException(ValueError,"Invalid sand sweep")
    let bias=speed*(0.54/max(1'f32,length(speed)))
    for i in 0..<n:cap[i]=Inf.float32
    for shape in stamps:
      if shape.corners.len>0:
        bed.project(shape,cap)
        continue
      let c=shape.pose.translationPart
      let r=length(shape.half)
      if c[1]>r+0.32:continue
      let x0=max(1,int(floor((c[0]-r-bed.x0)/d)))
      let z0=max(1,int(floor((c[2]-r-bed.z0)/d)))
      let x1=min(bed.nx-2,int(ceil((c[0]+r-bed.x0)/d)))
      let z1=min(bed.nz-2,int(ceil((c[2]+r-bed.z0)/d)))
      for z in z0..z1:
        for x in x0..x1:
          let i=z*bed.nx+x
          cap[i]=min(cap[i],shape.bottom(bed.x0+d*float32(x),bed.z0+d*float32(z)))
    # A receiving patch must have room for an actual pile. Sand in a
    # narrow finger gap can still move by slope flux, but the gap cannot
    # take the displaced volume of an entire neighbouring finger.
    let clearance=max(1,int(round(0.067/d)))
    for i in 0..<n:blocked[i]=false
    for z in 1..<bed.nz-1:
      for x in 1..<bed.nx-1:
        let i=z*bed.nx+x
        if cap[i]==Inf.float32:continue
        for row in max(0,z-clearance)..min(bed.nz-1,z+clearance):
          for col in max(0,x-clearance)..min(bed.nx-1,x+clearance):
            blocked[row*bed.nx+col]=true
    var disturbed=false
    for i in 0..<n:
      # Disturbed sand flows at a shallower angle for a short time
      # after a solid withdraws. Let friction recover as it settles.
      if cap[i]<0:loosened[i]=1
      else:loosened[i]=max(0'f32,loosened[i]-2.6/fps.float32)
      if loosened[i]>0:disturbed=true
    # Route each column toward its nearest open edge. The material that
    # stays loose forms a rough bank before cascading down either side.
    for i in 0..<n:
      if h[i]<=cap[i]:continue
      let cut=h[i]-cap[i]
      h[i]=cap[i]
      let x=i mod bed.nx
      let z=i div bed.nx
      var best=high(int)
      var outlet= -1
      for (sx,sz) in [(1,0),(-1,0),(0,1),(0,-1),(1,1),(1,-1),(-1,1),(-1,-1)]:
        var a=x
        var b=z
        let base=if sx*sz==0:10 else:14
        let cost=base-round(10*(bias[0]*sx.float32+bias[2]*sz.float32)).int
        var dist=0
        while dist+cost<best:
          a+=sx
          b+=sz
          dist+=cost
          if a<=radius or a>=bed.nx-1-radius or b<=radius or b>=bed.nz-1-radius:break
          if not blocked[b*bed.nx+a]:
            best=dist
            outlet=b*bed.nx+a
            break
      if outlet<0:raise newException(ValueError,"Extend the sand bed beyond the contact")
      var sum=0'f32
      for (off,w) in ring:
        if not blocked[outlet+off]:sum+=w*rough[outlet+off]
      let scale=cut*bed.loose/sum
      for (off,w) in ring:
        if not blocked[outlet+off]:h[outlet+off]+=scale*w*rough[outlet+off]
    # Jacobi flux. Never flow into a buried solid. On withdrawal the
    # unblocked wall collapses inward until it reaches the repose angle.
    # A moving cutter leaves a longer, freshly sheared bank than a
    # static stamp. Resolve its collapse before the material locks again.
    let iterations=if sweep!=nil and disturbed and length(speed)<0.01:576 else:192
    for step in 0..<max(1,round(iterations/fps).int):
      for z in 1..<bed.nz-1:
        for x in 1..<bed.nx-1:
          let i=z*bed.nx+x
          for k in [1,bed.nx,bed.nx-1,bed.nx+1]:
            let j=i+k
            let limit=bed.slope*d*(1-0.64*max(loosened[i],loosened[j]))*(if k==1 or k==bed.nx:1'f32 else:1.414214'f32)
            let diff=h[i]-h[j]
            if abs(diff)<=limit:continue
            let a=if diff>0:i else:j
            let b=if diff>0:j else:i
            if cap[b]!=Inf.float32:continue
            let flux=(abs(diff)-limit)*0.116
            change[a]-=flux
            change[b]+=flux
      for i in 0..<n:
        h[i]+=change[i]
        change[i]=0
    result.frames.add h

func sample(s:SandReplay,i:int,sec:float32):float32 =
  let t=clamp(sec*s.fps.float32,0'f32,float32(s.frames.high))
  let k=int(t)
  lerp(s.frames[k][i],s.frames[min(k+1,s.frames.high)][i],t-k.float32)

func sandHeight*(s:SandReplay,x,z,sec:float32):float32 =
  let b=s.bed
  let u=(x-b.x0)/b.dx
  let v=(z-b.z0)/b.dx
  if u<0 or v<0 or u>float32(b.nx-1) or v>float32(b.nz-1):return 0
  let ix=min(b.nx-2,int(u))
  let iz=min(b.nz-2,int(v))
  let i=iz*b.nx+ix
  template row(i:int):float32=lerp(s.sample(i,sec),s.sample(i+1,sec),u-ix.float32)
  lerp(row(i),row(i+b.nx),v-iz.float32)

proc sandMesh*(s:SandReplay,sec:float32,skirt=0'f32):Mesh =
  ## Optional lowered border for overlapping the level surrounding mesh.
  let b=s.bed
  result=Mesh()
  for z in 0..<b.nz:
    for x in 0..<b.nx:
      let i=z*b.nx+x
      let h=s.sample(i,sec)
      let edge=x==0 or x==b.nx-1 or z==0 or z==b.nz-1
      result.vertices.add localPoint(b.x0+x.float32*b.dx,if edge:h-skirt else:h,b.z0+z.float32*b.dx)
      let normal=if edge:vec3(0,1,0) else:unit(vec3(s.sample(i-1,sec)-s.sample(i+1,sec),
          2*b.dx,s.sample(i-b.nx,sec)-s.sample(i+b.nx,sec)))
      result.normals.add Normal[Local](normal)
      result.uv.add [float32(x)/(b.nx-1).float32,float32(z)/(b.nz-1).float32]
      if x>0 and z>0:
        let k=i.int32
        let w=b.nx.int32
        result.triangles.add [k-w-1,k-1,k]
        result.triangles.add [k-w-1,k,k-w]

proc openBed*(ground:Mesh,b:SandBed) =
  ## Cut a hole in an existing flat datum. Retain boundary triangles that
  ## span the edge. Their flat overlap must agree with the patch at rest.
  var inside=newSeq[bool](ground.vertices.len)
  for i,v in ground.vertices:
    let p=v.rawVec3
    inside[i]=p[0]>=b.x0 and p[0]<=b.x0+b.dx*(b.nx-1).float32 and
              p[2]>=b.z0 and p[2]<=b.z0+b.dx*(b.nz-1).float32
  var count=0
  for tri in ground.triangles:
    if inside[tri[0]] and inside[tri[1]] and inside[tri[2]]:continue
    ground.triangles[count]=tri
    inc count
  ground.triangles.setLen(count)
