import std/[math,strutils]
import sculpt/tailoring

proc dressed(cut:CoatCut,breath,brace:float32,sleeves=true):Sculpture =
  result.dressTorso(root(),cut,breath,brace,moveBy(0,0.0056*breath,0),sleeves=sleeves)

proc part(s:Sculpture,name:string):Piece =
  for p in s.pieces:
    if p.id.string==name:return p
  raise newException(ValueError,"Missing piece " & name)

func nearest(mesh:Mesh,x,y:float32):Vec3 =
  var best=Inf.float32
  for p in mesh.vertices:
    let d=(p.x-x)^2+(p.y-y)^2
    if p.z>0 and d<best:
      best=d
      result=p.rawVec3
  doAssert best<0.0002

for cut in CoatCut:
  let name=if cut==flight:"/tunic" else:"/coat"
  let inhale=dressed(cut,1,0.82)
  let rest=dressed(cut,0,0)
  let replay=dressed(cut,1,0.82)
  let base=rest.part(name)
  let full=inhale.part(name)
  doAssert base.finish.base==coatCloth(cut).base
  doAssert inhale.pieces.len==rest.pieces.len and replay.pieces.len==rest.pieces.len
  for i,p in inhale.pieces:
    let q=rest.pieces[i]
    let r=replay.pieces[i]
    doAssert p.id.string==q.id.string and q.id.string==r.id.string
    doAssert p.mesh.triangles==q.mesh.triangles and p.mesh.uv==q.mesh.uv
    doAssert p.mesh.varying==q.mesh.varying
    doAssert p.mesh.vertices==r.mesh.vertices and p.toWorld==r.toWorld
  # Rib cage movement must be present in local vertices, separate from lift.
  doAssert base.mesh.nearest(0,-0.33)[2]+0.005 < full.mesh.nearest(0,-0.33)[2]
  doAssert abs(base.mesh.nearest(0,-0.586)[2]-full.mesh.nearest(0,-0.586)[2])<0.0005
  doAssert full.mesh.varying.len==base.mesh.vertices.len
  for i,v in base.mesh.vertices:doAssert v.rawVec3==full.mesh.varying[i]
  for side in [-1,1]:
    let arm="/tailoring/sleeve" & $side
    let sleeve=inhale.part(arm)
    var cap= -1'f32
    var outer=0'f32
    for v in sleeve.mesh.vertices:
      cap=max(cap,v.y)
      outer=max(outer,v.x*side.float32)
    let drop=[0.207'f32,0.237,0.227,0.223,0.227][cut.ord]
    doAssert abs(cap+drop-0.049)<0.012 and outer in 0.230'f32 .. 0.27'f32
    doAssert rest.part(arm).mesh.vertices!=sleeve.mesh.vertices
    doAssert sleeve.toWorld==full.toWorld
  let posed=dressed(cut,0.4,0.33,sleeves=false)
  for p in posed.pieces:doAssert "sleeve" notin p.id.string
  if cut==pullover:
    for band in ["wristband-1","wristband1","neckband","waistband"]:
      let path="/tailoring/" & band
      doAssert inhale.part(path).toWorld==full.toWorld
      doAssert inhale.part(path).mesh.vertices!=rest.part(path).mesh.vertices
    for piece in posed.pieces:doAssert "wristband" notin piece.id.string
    for piece in inhale.pieces:
      for detail in ["knot","lapel","placket","button","strap","welt"]:
        doAssert detail notin piece.id.string
  else:
    let detail=if cut in {tweed,shawl}:"/tailoring/lapel1/face" else:"/tailoring/side1/yoke"
    doAssert inhale.part(detail).mesh.vertices!=rest.part(detail).mesh.vertices
    doAssert inhale.part("/tailoring/placket").toWorld==full.toWorld
  echo "PASS ",cut," chest expansion, sleeve fit, stable weave, layered motion and replay"

for value in [-0.1'f32,1.1,NaN.float32,Inf.float32]:
  for b in [true,false]:
    var caught=false
    try:
      discard (if b:dressed(tweed,value,0) else:dressed(tweed,0,value))
    except ValueError:caught=true
    doAssert caught
echo "PASS invalid posture weights"

proc fitting(shape:TorsoBuild,pose:Stance):Sculpture =
  result.dressTorso(root(),tweed,build=shape,stance=pose)

block independentBuild:
  let short=fitting(TorsoBuild.compact,Stance())
  let tall=fitting(TorsoBuild.longWaisted,Stance())
  let a=short.part("/tailoring/sleeve1")
  let b=tall.part("/tailoring/sleeve1")
  doAssert a.finish.base==b.finish.base and a.mesh.triangles==b.mesh.triangles
  doAssert abs(a.mesh.vertices[0].y-b.mesh.vertices[0].y-0.030)<0.0001
  doAssert short.part("/coat").mesh.vertices!=tall.part("/coat").mesh.vertices
  echo "PASS independent body measurements under one coat"

block settling:
  const shape=TorsoBuild.compact
  func lift(t:Tick):Stance =
    let x=ease(0,0.26,float32(int64(t))/48000)
    result.arms[0]=ArmPose(swing:0.215*x,bend:0.306*x)
  proc relative(t:Tick):float32 =
    let pose=lift.settleSleeves(t,shape)
    let posed=fitting(shape,pose)
    let instant=fitting(shape,lift(t))
    let sleeve=posed.part("/tailoring/sleeve-1").mesh
    let fixed=instant.part("/tailoring/sleeve-1").mesh
    doAssert sleeve.varying==fixed.varying and sleeve.triangles==fixed.triangles
    var total=0
    for i,v in sleeve.vertices:
      if fixed.vertices[i].y in -0.46'f32 .. -0.36'f32:
        result+=v.z-fixed.vertices[i].z
        inc total
    doAssert total>0
    result=result/total.float32
  let early=relative(Tick(5100))
  let late=relative(Tick(14400))
  let settled=relative(Tick(63000))
  echo "Sleeve mean forward displacement in mm ",early*1000," ",late*1000," ",settled*1000
  doAssert early < -0.001 and late>0.0003
  doAssert abs(settled)<0.0005
  let t=Tick(9407)
  let first=fitting(shape,lift.settleSleeves(t,shape))
  discard lift.settleSleeves(Tick(-230),shape)
  discard lift.settleSleeves(Tick(99000),shape)
  let replay=fitting(shape,lift.settleSleeves(t,shape))
  for i,p in first.pieces:
    doAssert p.mesh.vertices==replay.pieces[i].mesh.vertices
  let still=fitting(shape,lift.settleSleeves(Tick(-1200),shape))
  doAssert first.part("/tailoring/sleeve1").mesh.vertices==still.part("/tailoring/sleeve1").mesh.vertices
  doAssert first.part("/coat").mesh.vertices!=still.part("/coat").mesh.vertices
  echo "PASS local armhole pull, inertial lag, overshoot, settling and subframe replay"

block cuttingTable:
  const fittedCoat=cutPattern(12,14,18,3.0,5.5,0.71,7.0)
  static:
    doAssert fittedCoat==coatPattern(12,14,18,3,5.5,0.71,7)
    doAssert not compiles(cutPattern(12,14,18,4.0,5.5,0.71,7.0))
  let loose=coatPattern(31,32,34,3,5.5,0.85,13)
  var snug,roomy:Sculpture
  snug.dressTorso(root(),tweed,pattern=fittedCoat)
  roomy.dressTorso(root(),tweed,pattern=loose)
  let a=snug.part("/coat").mesh
  let b=roomy.part("/coat").mesh
  for (station,allowance) in [(6,19'f32),(9,18'f32),(11,16'f32)]:
    let index=station*12*184+46
    doAssert abs((a.vertices[index].x-b.vertices[index].x)*1000-allowance)<0.01
  for side in [-1,1]:
    let path="/tailoring/sleeve" & $side
    let close=snug.part(path).mesh
    let wide=roomy.part(path).mesh
    doAssert close.vertices[0]!=wide.vertices[0]
    doAssert close.vertices[^1]==wide.vertices[^1]
  for n in [-2'f32,NaN.float32,Inf.float32]:
    var invalid=loose
    invalid.roll=n
    var caught=false
    try:snug.dressTorso(root(),uniform,pattern=invalid)
    except ValueError:caught=true
    doAssert caught
  echo "PASS checked pattern, independent chest, waist and skirt ease and fixed cuff"
