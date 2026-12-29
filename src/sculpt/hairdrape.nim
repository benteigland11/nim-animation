## Included by casting. Work in the moving torso frame, with +Z forward.
## Rasterize both sides of the finished costume, including the neckline and yoke.
const
  pitch=0.002'f32
  cols=261
  rows=361
  empty= -1'f32
type ClothDepth = object
  depth:seq[float32]

func gridPoint(p:Vec3):Vec3 =
  vec3(p[0]/pitch+float32(cols div 2),-p[1]/pitch,p[2])

proc cover(front,back:var ClothDepth,mesh:Mesh,relative:Pose) =
  var points=newSeq[Vec3](mesh.vertices.len)
  for i,v in mesh.vertices:points[i]=gridPoint(apply(relative,v).rawVec3)
  for tri in mesh.triangles:
    let a=points[tri[0]]
    let b=points[tri[1]]
    let c=points[tri[2]]
    let u=b-a
    let v=c-a
    let det=u[0]*v[1]-u[1]*v[0]
    if abs(det)<1e-7:continue
    let x0=max(0,int(ceil(min(a[0],min(b[0],c[0])))))
    let x1=min(cols-1,int(floor(max(a[0],max(b[0],c[0])))))
    let y0=max(0,int(ceil(min(a[1],min(b[1],c[1])))))
    let y1=min(rows-1,int(floor(max(a[1],max(b[1],c[1])))))
    for y in y0..y1:
      for x in x0..x1:
        let dx=x.float32-a[0]
        let dy=y.float32-a[1]
        let r=(dx*v[1]-dy*v[0])/det
        let t=(dy*u[0]-dx*u[1])/det
        if r >= -1e-5 and t >= -1e-5 and r+t<=1.00001:
          let k=y*cols+x
          let z=a[2]+r*u[2]+t*v[2]
          front.depth[k]=max(front.depth[k],z)
          if back.depth.len>0:back.depth[k]=max(back.depth[k],-z)

func surfaceZ(front:ClothDepth,p:Vec3):float32 =
  let g=gridPoint(p)
  if g[0]<0 or g[0]>=cols-1 or g[1]<0 or g[1]>=rows-1:return empty
  let x=int(g[0])
  let y=int(g[1])
  let k=y*cols+x
  let dx=g[0]-x.float32
  let dy=g[1]-y.float32
  let a=front.depth[k]
  let b=front.depth[k+1]
  let c=front.depth[k+cols]
  let d=front.depth[k+cols+1]
  if min(min(a,b),min(c,d))==empty:return max(max(a,b),max(c,d))
  (a+(b-a)*dx)*(1-dy)+(c+(d-c)*dx)*dy

func fibrePoint(m:Mesh,k:int):Vec3 =
  let p=m.curveVertices[k]
  vec3(p[0],p[1],p[2])

proc drapeLocks(chest,back:ClothDepth,rest,posed:Mesh,toCloth:Pose,load:HairLoad,texture:HairTexture):Mesh =
  # Keep the groomed curl and the existing inertial deflection. Release
  # the low-frequency sweep which routes the lock over the shoulder.
  let toHead=inverse(toCloth).value
  new result
  result[]=posed[]
  for span in rest.curveMotion:
    let root=rest.fibrePoint(span.a)
    let tip=rest.fibrePoint(span.b)
    if root[1]-tip[1]<0.13:continue
    # Keep the route chosen at binding even if a spin carries a tip across
    # the shoulder. Mirror only the depth axis for the rear constraint.
    let rear=tip[2] < -0.035
    if tip[2]<0.035 and not (rear and back.depth.len>0):continue
    let sign=if rear: -1'f32 else:1'f32
    template support(p:Vec3):float32 =
      (if rear:back.surfaceZ(p) else:chest.surfaceZ(p))
    var prev=apply(toCloth,Point[Local](root)).rawVec3
    prev[2]*=sign
    var source=prev
    let radius=if rear:0.0016'f32+0.008*ease(0.081,0.124,-root[2])
               else:0.0012'f32+0.0035*ease(0.018,0.073,root[2])
    let curled=rear and texture in {ringlets,tightCoils}
    let clearance=if rear:0.0021'f32 else:0.0006'f32
    let half=max(1,int(0.045*(span.b-span.a).float32/(root[1]-tip[1])))
    for k in span.a+1..span.b:
      var next=apply(toCloth,Point[Local](posed.fibrePoint(k))).rawVec3
      next[2]*=sign
      let delta=next-source
      source=next
      let size=length(delta)
      if size<1e-8:continue
      let a=max(span.a,k-1-half)
      let b=min(span.b,k+half)
      let baseline=(rest.fibrePoint(b)-rest.fibrePoint(a))*(1/(b-a).float32)
      let depth=root[1]-rest.fibrePoint(k)[1]
      let release=if rear:ease(0,0.055,depth) else:ease(0.018,0.097,depth)
      var tangent=delta
      let ripple=sign*(rest.fibrePoint(k)[2]-rest.fibrePoint(k-1)[2]-baseline[2])
      tangent[2]-=release*(sign*baseline[2]+0.10*ripple)
      # The weight of the free end tensions the lock towards vertical.
      # Look down its path for support before reaching a steep collar.
      let down=max(0.1'f32*size,-tangent[1])
      let free=min(0.060'f32,(span.b-k+1).float32*down)
      # Guide the centreline over the shoulder. Applying the same
      # lookahead to each inward curl straightens the cut under load.
      let coil=if curled:ripple*release else:0'f32
      var slope=(tangent[2]-coil)/down
      # Let a loop fall back towards its support after it clears a fold.
      # Beyond the contact band leave the wind-driven tangent free.
      let slack=prev[2]-support(prev)-radius
      slope-=0.38*ease(0.001,0.020,slack)*ease(0.060,0.033,slack)*release
      for dist in [0.012'f32,0.024,0.041,0.060]:
        if dist>free:break
        let ahead=prev+vec3(tangent[0]*min(dist/down,1.5'f32),-dist,0)
        slope=max(slope,(support(ahead)+radius-prev[2])/dist)
      tangent[2]=slope*down+coil
      var point=prev+unit(tangent)*size
      # Project onto the fabric and then the sphere about the previous
      # vertex. Keep the root fixed and preserve every segment length.
      for pass in 0..4:
        # A chord can cut across a convex fold even with both ends clear.
        # The rootward end is fixed, so double the midpoint correction.
        let mid=(prev+point)*0.5
        let push=max(support(point)+radius-point[2],
          2*(support(mid)+clearance-mid[2]))
        if push<=0.00005:break
        let z=clamp(point[2]+push-prev[2],-size,size)
        let xy=vec3(tangent[0],tangent[1],0)
        let l=sqrt(max(0'f32,size*size-z*z))
        point=prev+xy*(l/max(1e-9'f32,length(xy)))+vec3(0,0,z)
      point[2]*=sign
      var local=apply(toHead,Point[Local](point)).rawVec3
      load.guardSegment(result.fibrePoint(k-1),local,size)
      for j in 0..2:result.curveVertices[k][j]=local[j]
      prev=apply(toCloth,Point[Local](local)).rawVec3
      prev[2]*=sign

proc settleHair*(art:var Sculpture,actor:CastFace,first:int,load:HairLoad,rear=true) =
  ## Call after the costume, hair motion and any bodice changes. Restrict
  ## the support pass to the current actor's pieces.
  if actor.haircut.cut notin {shoulderLength,waistLength} or
      actor.haircut.motion==HairMotion.fixed:return
  var shell,hair= -1
  for i in first..<art.pieces.len:
    let name=art.pieces[i].id.string
    if name.endsWith("/coat") or name.endsWith("/tunic"):shell=i
    if name.endsWith("/cast/hair"):hair=i
  if shell<0 or hair<0:raise newException(ValueError,"Missing dressed torso or hair")
  let local=inverse(art.pieces[shell].toWorld).value
  var front=ClothDepth(depth:newSeq[float32](cols*rows))
  for z in front.depth.mitems:z=empty
  var back:ClothDepth
  if rear:back.depth=front.depth
  for i in first..<art.pieces.len:
    let p=art.pieces[i]
    let name=p.id.string
    if i==shell or name.endsWith("/tailoring/neckband") or
        "/tailoring/lapel" in name or name.endsWith("/tailoring/bib") or
        name.endsWith("/shoulders") or name.endsWith("/tailoring/sleeve1") or
        name.endsWith("/tailoring/sleeve-1") or "/bodice/" in name:
      front.cover(back,p.mesh,compose(local,p.toWorld))
  let strands=art.pieces[hair]
  art.pieces[hair].mesh=front.drapeLocks(back,actor.hair.strands,strands.mesh,compose(local,strands.toWorld),load,actor.haircut.texture)

proc settleFrontHair*(art:var Sculpture,actor:CastFace,first:int,load:HairLoad) =
  ## Front-only control for existing shots with directed rear locks.
  art.settleHair(actor,first,load,rear=false)
