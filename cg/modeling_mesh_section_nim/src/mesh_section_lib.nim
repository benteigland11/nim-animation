## Cartesian, right handed. Origin at the longitudinal axis datum.
## +X right, +Y along the measured shaft, +Z forward. The cut is in XZ.
## Use one length unit throughout (default mm), area in its square.
import std/[math,tables]

type
  PlaneSection* = object
    area*,perimeter*:float64
    minX*,maxX*,minZ*,maxZ*:float64
    contour*:seq[array[2,float64]]
  Edge = array[2,int32]

func enclosingSection*(vertices:openArray[array[3,float32]],
                       triangles:openArray[array[3,int32]],height=0.0):PlaneSection =
  ## Return the innermost closed cut containing the axis at signed Y height.
  ## Zero area denotes no enclosing loop. Shared edges require shared indices.
  ## Disconnected open curves are ignored. Tangencies use the lower half-space.
  if not (abs(height)<Inf):raise newException(ValueError,"Invalid section height")
  var links:Table[Edge,seq[Edge]]
  for tri in triangles:
    var cut:array[2,Edge]
    var count=0
    for i in 0..2:
      let a=tri[i]
      let b=tri[(i+1) mod 3]
      if min(a,b)<0 or max(a,b)>=vertices.len:
        raise newException(ValueError,"Invalid triangle index")
      if (vertices[a][1].float64<height)!=(vertices[b][1].float64<height):
        cut[count]=[min(a,b),max(a,b)]
        inc count
    if count==2:
      for i in 0..1:links.mgetOrPut(cut[i],@[]).add cut[1-i]
  var visited:Table[Edge,bool]
  for start in links.keys:
    if visited.hasKey(start):continue
    var part=PlaneSection(minX:Inf,minZ:Inf,maxX: -Inf,maxZ: -Inf)
    var prev=start
    var k=start
    while not visited.hasKey(k):
      visited[k]=true
      if links[k].len!=2:break
      let a=vertices[k[0]]
      let b=vertices[k[1]]
      let t=(height-a[1])/(b[1].float64-a[1])
      let x=a[0].float64+(b[0].float64-a[0])*t
      let z=a[2].float64+(b[2].float64-a[2])*t
      part.contour.add [x,z]
      part.minX=min(part.minX,x)
      part.maxX=max(part.maxX,x)
      part.minZ=min(part.minZ,z)
      part.maxZ=max(part.maxZ,z)
      let next=links[k][int(links[k][0]==prev)]
      prev=k
      k=next
    if k!=start or part.contour.len<3:continue
    var inside=false
    var a=part.contour[^1]
    for b in part.contour:
      let cross=a[0]*b[1]-a[1]*b[0]
      part.area+=cross
      part.perimeter+=hypot(b[0]-a[0],b[1]-a[1])
      if (a[1]>0)!=(b[1]>0) and cross/(b[1]-a[1])>0:inside=not inside
      a=b
    part.area=abs(part.area)*0.5
    if inside and (result.area==0 or part.area<result.area):result=part
