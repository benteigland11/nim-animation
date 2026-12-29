## Independent rays against the actual pullover, in its own moving frame.
import std/[algorithm,strutils]
import sculpt/[cinema,casting,groom]
import ../../examples/outskirts/[eden,salon]
import ../../cg/modeling_projected_triangle_grid_nim/src/projected_triangle_grid_lib

func at(m:Mesh,k:int):Vec3 =
  let v=m.curveVertices[k]
  vec3(v[0],v[1],v[2])

proc check(actor:CastFace,cut:EdenCut,frame:int,rear=false) =
  var coat,hair,old:Piece
  for settled in [false,true]:
    let shot=actor.salonShot(Tick(2000*max(0,frame)),-1.53,moving=frame>=0,
      shoulders=true,settled=settled)
    for piece in shot.art.pieces:
      if piece.id.string.endsWith("/coat"):coat=piece
      if piece.id.string.endsWith("/cast/hair"):
        if settled:hair=piece
        else:old=piece
  var grid=projectedGrid[array[3,int32],128,180]([-0.256'f32,-0.72'f32],0.004'f32)
  var cloth=coat.mesh
  for tri in cloth.triangles:
    grid.insert(cloth.vertices[tri[0]].rawVec3,cloth.vertices[tri[1]].rawVec3,
      cloth.vertices[tri[2]].rawVec3,tri,0.00001)
  let local=compose(inverse(coat.toWorld).value,hair.toWorld)
  let side=if rear: -1'f32 else:1'f32
  proc gap(q:Vec3):float32 =
    let p=apply(local,Point[Local](q)).rawVec3
    if p[1] > -0.16:return Inf
    let hit=raycastMesh(addr cloth,grid.candidates(p[0],p[1]),vec3(p[0],p[1],side),vec3(0,0,-side))
    if not hit.hit or side*hit.pos[2]<=0:return Inf
    1000*side*(p[2]-hit.pos[2])
  var base:Sculpture
  base.addCastHead(root(),actor,expression(),worldPoint(0,0,1))
  var rest:Mesh
  for piece in base.pieces:
    if piece.id.string=="/hair":rest=piece.mesh
  doAssert rest!=nil and rest.curveMotion.len>0
  var baseline,tips,closest,shoulder:seq[float32]
  var worst=1e3'f32
  var error:float32
  for span in rest.curveMotion:
    doAssert hair.mesh.at(span.a)==rest.at(span.a)
    let tip=rest.at(span.b)
    if abs(tip[2])<0.035 or rest.at(span.a)[1]-tip[1]<0.13:
      doAssert hair.mesh.at(span.b)==old.mesh.at(span.b)
      continue
    if side*tip[2]<0.035:continue
    var support=Inf.float32
    var upper=Inf.float32
    for k in span.a+1..span.b:
      let p=hair.mesh.at(k)
      let q=hair.mesh.at(k-1)
      error=max(error,abs(length(p-q)-length(rest.at(k)-rest.at(k-1))))
      let clearance=min(gap(p),gap((p+q)*0.5))
      worst=min(worst,clearance)
      if apply(local,Point[Local](p)).y > -0.26:upper=min(upper,clearance)
      if k>=span.b-(span.b-span.a) div 4:support=min(support,clearance)
    if upper<Inf:shoulder.add upper
    let a=gap(old.mesh.at(span.b))
    let b=gap(hair.mesh.at(span.b))
    if a<Inf and b<Inf:
      baseline.add a
      tips.add b
      closest.add support
  shoulder.sort()
  closest.sort()
  baseline.sort()
  tips.sort()
  let n=tips.len
  doAssert n>450
  echo cut," rear ",rear," frame ",frame,"  n ",n,"  median mm ",baseline[n div 2]," -> ",tips[n div 2],
    "  p90 ",tips[n*9 div 10],"  minimum ",worst,"  near end p90 ",closest[n*9 div 10],"  segment error mm ",error*1000

  doAssert worst>=0 and error<0.000001
  if rear:
    # The free end may swing clear. Test support near the shoulder
    # separately so a bend floating over the nape cannot pass on tips alone.
    doAssert shoulder.len>1000
    echo "Rear upper minimum p50 and p90 mm ",shoulder[shoulder.len div 2]," ",shoulder[shoulder.len*9 div 10]
    doAssert shoulder[shoulder.len div 2]<6 and shoulder[shoulder.len*9 div 10]<12
    doAssert tips[n div 2]<(if frame<0:12 else:26)
    doAssert closest[n*9 div 10]<15
    return
  if frame<0:
    doAssert tips[n div 2]<baseline[n div 2]*0.4
    doAssert tips[n div 2]<(if cut==EdenCut.curls:14 else:6)
    doAssert closest[n*9 div 10]<(if cut==EdenCut.curls:32 else:13)
  else:
    doAssert tips[n div 2]<10 and closest[n*9 div 10]<22

for cut in [EdenCut.sleek,EdenCut.waves,EdenCut.curls]:
  let actor=edenReed(cut,2400)
  check(actor,cut,-1)
  check(actor,cut,-1,true)
  if cut==EdenCut.sleek:
    when defined(fullTurn):
      for f in 0..47:check(actor,cut,f,true)
    else:
      for f in [0,11,22,32,47]:check(actor,cut,f,true)
  if cut==EdenCut.waves:
    when defined(fullTurn):
      for frame in 0..47:check(actor,cut,frame)
    else:
      for frame in [0,11,16,22,32,47]:check(actor,cut,frame)
