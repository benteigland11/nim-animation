## Unsigned closest points on two indexed triangle surfaces, including open sheets.
## Cartesian, right handed. Origin: shared assembly datum. +X right, +Y up,
## +Z toward the viewer. Both inputs and the output use the same length unit.
## Coordinates enter as float32 and geometric predicates run in float64.
import std/math

type
  Position = array[3, float64]
  Face = array[3, int32]
  Triangle = array[3, Position]
  Clearance* = object
    distance*: float64
    pointA*, pointB*: Position
    faceA*, faceB*: int
  Bounds = object
    low, high: Position
  Node = object
    box: Bounds
    first, past, left, right: int
  Tree = object
    nodes: seq[Node]
    order: seq[int]
    boxes: seq[Bounds]

func `-`(a,b: Position): Position {.inline.} =
  [a[0]-b[0], a[1]-b[1], a[2]-b[2]]
func along(a,d: Position, t: float64): Position {.inline.} =
  [a[0]+t*d[0], a[1]+t*d[1], a[2]+t*d[2]]
func dot(a,b: Position): float64 {.inline.} =
  a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
func cross(a,b: Position): Position {.inline.} =
  [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]]

func candidate(best: var Clearance, a,b: Position) {.inline.} =
  # Keep distances squared until the query finishes.
  let d = a-b
  let d2 = dot(d,d)
  if d2 < best.distance:
    best.distance = d2
    best.pointA = a
    best.pointB = b

func inside(p: Position, tri: Triangle, n: Position): bool =
  for i in 0..2:
    if dot(cross(tri[(i+1) mod 3]-tri[i], p-tri[i]), n) < 0:
      return false
  true

func againstFace(a,b: Triangle, reverse: bool, best: var Clearance) =
  # A vertex can project into a face. An edge can also pierce its interior
  # without any vertex or boundary edge coinciding with the other surface.
  let n = cross(b[1]-b[0], b[2]-b[0])
  let n2 = dot(n,n)
  if n2 == 0: return # collapsed faces are handled by edge queries
  for i, p in a:
    let h = dot(p-b[0], n)
    let next = a[(i+1) mod 3]
    let k = dot(next-b[0], n)
    if (h < 0 and k > 0) or (k < 0 and h > 0):
      let hit = along(p, next-p, h/(h-k))
      if inside(hit,b,n):
        best.candidate(hit,hit)
        return
    let q = along(p,n,-h/n2)
    if inside(q,b,n):
      if reverse: best.candidate(q,p)
      else: best.candidate(p,q)

func closest(a,b: Triangle, best: var Clearance) =
  againstFace(a,b,false,best)
  if best.distance == 0: return
  againstFace(b,a,true,best)
  if best.distance == 0: return
  for i, p in a:
    let u = a[(i+1) mod 3]-p
    let uu = dot(u,u)
    for j, q in b:
      let v = b[(j+1) mod 3]-q
      let vv = dot(v,v)
      let w = q-p
      # Each vertex occurs once as a start point. These projections also
      # cover parallel, coplanar and zero length edges.
      let s = if uu == 0: 0.0 else: clamp(dot(w,u)/uu,0.0,1.0)
      let t = if vv == 0: 0.0 else: clamp(-dot(w,v)/vv,0.0,1.0)
      best.candidate(along(p,u,s),q)
      best.candidate(p,along(q,v,t))
      let n = cross(u,v)
      let det = dot(n,n)
      if det > 0:
        let x = dot(cross(w,v),n)/det
        let y = dot(cross(w,u),n)/det
        if x > 0 and x < 1 and y > 0 and y < 1:
          best.candidate(along(p,u,x),along(q,v,y))

func bounds(t: Triangle): Bounds =
  for i in 0..2:
    result.low[i] = min(t[0][i],min(t[1][i],t[2][i]))
    result.high[i] = max(t[0][i],max(t[1][i],t[2][i]))

func lowerBound(a,b: Bounds): float64 =
  for i in 0..2:
    let d = max(0.0,max(a.low[i]-b.high[i], b.low[i]-a.high[i]))
    result += d*d

func build(tree: var Tree, first,past: int): int =
  var box = tree.boxes[tree.order[first]]
  for i in first+1..<past:
    let b = tree.boxes[tree.order[i]]
    for k in 0..2:
      box.low[k] = min(box.low[k],b.low[k])
      box.high[k] = max(box.high[k],b.high[k])
  result = tree.nodes.len
  tree.nodes.add Node(box: box, first: first, past: past)
  if past-first <= 4: return
  let span = box.high-box.low
  var axis = 0
  for k in 1..2:
    if span[k] > span[axis]: axis = k
  let mid = box.high[axis]+box.low[axis]
  var split = first
  for i in first..<past:
    let b = tree.boxes[tree.order[i]]
    if b.low[axis]+b.high[axis] < mid:
      swap(tree.order[i],tree.order[split])
      inc split
  # Bound depth even for coincident or highly clustered triangle centres.
  if min(split-first,past-split) < max(1,(past-first) div 8):
    split = (past+first) div 2
  let left = tree.build(first,split)
  let right = tree.build(split,past)
  tree.nodes[result].left = left
  tree.nodes[result].right = right

func triangle(points: openArray[array[3,float32]], face: Face): Triangle =
  for i, index in face:
    for k in 0..2: result[i][k] = points[index][k].float64

func visit(tree: Tree, index: int, points: openArray[array[3,float32]],
           faces: openArray[Face], a: Triangle, box: Bounds, best: var Clearance) =
  let node = tree.nodes[index]
  if node.left == 0:
    for i in node.first..<node.past:
      let j = tree.order[i]
      if lowerBound(box,tree.boxes[j]) >= best.distance: continue
      let previous = best.distance
      closest(a,triangle(points,faces[j]),best)
      if best.distance < previous: best.faceB = j
    return
  var first = node.left
  var last = node.right
  var near = lowerBound(box,tree.nodes[first].box)
  var far = lowerBound(box,tree.nodes[last].box)
  if near > far:
    swap(near,far)
    swap(first,last)
  if near < best.distance: tree.visit(first,points,faces,a,box,best)
  if far < best.distance: tree.visit(last,points,faces,a,box,best)

func validate(points: openArray[array[3,float32]], faces: openArray[Face]) =
  if faces.len == 0: raise newException(ValueError,"Expected triangle faces")
  for point in points:
    for c in point:
      if not (abs(c) < Inf): raise newException(ValueError,"Non-finite coordinate")
  for face in faces:
    for index in face:
      if index < 0 or index >= points.len: raise newException(ValueError,"Invalid triangle index")

func meshClearance*(pointsA: openArray[array[3,float32]], facesA: openArray[Face],
                    pointsB: openArray[array[3,float32]], facesB: openArray[Face]): Clearance =
  ## Points must be finite, face lists nonempty, indices zero based.
  ## Intersections have zero gap. Does not infer solid containment or depth.
  if facesA.len < facesB.len:
    result = meshClearance(pointsB,facesB,pointsA,facesA)
    swap(result.faceA,result.faceB)
    swap(result.pointA,result.pointB)
    return
  validate(pointsA,facesA)
  validate(pointsB,facesB)
  # Index only the smaller surface. A detailed moving part against a simple
  # prop then needs just a linear pass over the moving part, with cheap culling.
  var tree: Tree
  for i, face in facesB:
    tree.order.add i
    tree.boxes.add bounds(triangle(pointsB,face))
  discard tree.build(0,facesB.len)
  result.distance = Inf
  for i, face in facesA:
    let a = triangle(pointsA,face)
    let box = bounds(a)
    if lowerBound(box,tree.nodes[0].box) >= result.distance: continue
    let previous = result.distance
    tree.visit(0,pointsB,facesB,a,box,result)
    if result.distance < previous: result.faceA = i
    if result.distance == 0: break
  result.distance = sqrt(result.distance)

func nearestWeights*(p,a,b,c:array[3,float32]):array[3,float32] =
  ## Barycentric weights for the closest point on the closed triangle abc.
  ## On degenerate input, consider the three boundary segments in order.
  var v:Triangle
  var q:Position
  for k in 0..2:
    q[k]=p[k]
    v[0][k]=a[k]
    v[1][k]=b[k]
    v[2][k]=c[k]
    for x in [p[k],a[k],b[k],c[k]]:
      if not (abs(x)<Inf):raise newException(ValueError,"Nonfinite triangle query")
  let ab=v[1]-v[0]
  let ac=v[2]-v[0]
  let n=cross(ab,ac)
  let det=dot(n,n)
  if det>0:
    let aq=q-v[0]
    let u=dot(cross(aq,ac),n)/det
    let w=dot(cross(ab,aq),n)/det
    if u>=0 and w>=0 and u+w<=1:
      return [(1-u-w).float32,u.float32,w.float32]
  var best=Inf
  for i in 0..2:
    let j=(i+1) mod 3
    let e=v[j]-v[i]
    let r=dot(e,e)
    let t=if r==0:0.0 else:clamp(dot(q-v[i],e)/r,0.0,1.0)
    let delta=along(v[i],e,t)-q
    let d=dot(delta,delta)
    if d<best:
      best=d
      result=[0'f32,0,0]
      result[i]=(1-t).float32
      result[j]=t.float32

func collect(tree:Tree, nodeId,i:int, a:Triangle, points:openArray[array[3,float32]],
             faces:openArray[Face], limit:float64, hits:var seq[Clearance]) =
  let node=tree.nodes[nodeId]
  if lowerBound(tree.boxes[i],node.box)>limit:return
  if node.left!=0:
    tree.collect(node.left,i,a,points,faces,limit,hits)
    tree.collect(node.right,i,a,points,faces,limit,hits)
    return
  for k in node.first..<node.past:
    let j=tree.order[k]
    if j<=i or lowerBound(tree.boxes[i],tree.boxes[j])>limit:continue
    let f=faces[j]
    if faces[i][0] in f or faces[i][1] in f or faces[i][2] in f:continue
    var best=Clearance(faceA:i,faceB:j,distance:Inf)
    closest(a,triangle(points,f),best)
    if best.distance<=limit:
      best.distance=sqrt(best.distance)
      hits.add best

func closePairs*(points:openArray[array[3,float32]], faces:openArray[Face],
                 margin:float32):seq[Clearance] =
  ## Each unordered pair of disjoint-index triangles within margin, once.
  ## Distance is unsigned and uses the input length unit. A zero margin finds
  ## intersections. Faces sharing even one index are excluded.
  if not (margin>=0 and margin<Inf):raise newException(ValueError,"Invalid pair margin")
  validate(points,faces)
  var tree:Tree
  for i,face in faces:
    tree.order.add i
    tree.boxes.add bounds(triangle(points,face))
  discard tree.build(0,faces.len)
  let limit=margin.float64*margin.float64
  for i,face in faces:
    tree.collect(0,i,triangle(points,face),points,faces,limit,result)

type ContactSurface* = ref object
  ## Immutable snapshot for repeated queries in one common coordinate frame.
  tree:Tree
  triangles:seq[Triangle]

func contactSurface*(points:openArray[array[3,float32]],faces:openArray[Face]):ContactSurface =
  validate(points,faces)
  new result
  for i,f in faces:
    let t=triangle(points,f)
    result.triangles.add t
    result.tree.order.add i
    result.tree.boxes.add bounds(t)
  discard result.tree.build(0,faces.len)

func beyondPlane(a,b:Triangle,limit:float64):bool =
  let n=cross(a[1]-a[0],a[2]-a[0])
  let x=dot(b[0]-a[0],n)
  let y=dot(b[1]-a[0],n)
  let z=dot(b[2]-a[0],n)
  let gap=max(min(x,min(y,z)),-max(x,max(y,z)))
  gap>0 and gap*gap>limit*dot(n,n)

func contact(a,b:ContactSurface,i,j:int,limit:float64,hit:var Clearance):bool =
  let x=a.tree.nodes[i]
  let y=b.tree.nodes[j]
  if lowerBound(x.box,y.box)>limit:return false
  if x.left!=0 and (y.left==0 or x.past-x.first>=y.past-y.first):
    return contact(a,b,x.left,j,limit,hit) or contact(a,b,x.right,j,limit,hit)
  if y.left!=0:
    return contact(a,b,i,y.left,limit,hit) or contact(a,b,i,y.right,limit,hit)
  for u in x.first..<x.past:
    let m=a.tree.order[u]
    if lowerBound(a.tree.boxes[m],y.box)>limit:continue
    for v in y.first..<y.past:
      let n=b.tree.order[v]
      if lowerBound(a.tree.boxes[m],b.tree.boxes[n])>limit:continue
      let p=a.triangles[m]
      let q=b.triangles[n]
      if beyondPlane(p,q,limit) or beyondPlane(q,p,limit):continue
      var pair=Clearance(distance:Inf,faceA:m,faceB:n)
      closest(p,q,pair)
      if pair.distance<=limit:
        hit=pair
        hit.distance=sqrt(pair.distance)
        return true

func firstContact*(a,b:ContactSurface,margin:float64,hit:var Clearance):bool =
  ## First surface witness within an inclusive margin. No nearest-point
  ## guarantee across faces. Use meshClearance for the global minimum.
  if a==nil or b==nil or not (margin>=0 and margin<Inf):
    raise newException(ValueError,"Expected prepared surfaces and a finite nonnegative margin")
  hit=Clearance(distance:Inf,faceA: -1,faceB: -1)
  contact(a,b,0,0,margin*margin,hit)
