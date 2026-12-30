## Exercise the actual development route as well as the isolated arches.
import std/strutils
import sculpt/[development,speech,cinema]
import ../../examples/outskirts/expression_study

let bite=Bite(width:0.036,drop:0.030,recede:0.019)
proc pose(rig:DentalRig,jaw=0'f32,tongue=TonguePose()):Sculpture =
  result.addDentition(root(),rig,expression(jaw=jaw),tongue=tongue)
proc origin(p:Piece):Vec3 = apply(p.toWorld,localPoint(0,0,0)).rawVec3
proc edgeHeight(p:Piece):float32 =
  result=Inf.float32
  for point in p.mesh.vertices:result=min(result,point.rawVec3[1])

let
  speaker=studyCast[0].role
  rig=bindDentition(speaker,bite)
  still=rig.pose()
  repeat=bindDentition(speaker,bite).pose()
  open=rig.pose(0.25)
  lifted=rig.pose(0.25,TonguePose(tip:1,blade:0.7,advance:0.8))

doAssert still.pieces.len==16
for i,p in still.pieces:
  let q=open.pieces[i]
  let r=lifted.pieces[i]
  doAssert p.mesh.vertices==repeat.pieces[i].mesh.vertices
  doAssert p.finish.base==repeat.pieces[i].finish.base
  doAssert p.mesh.triangles==q.mesh.triangles and q.mesh.triangles==r.mesh.triangles
  if p.id.string.endsWith("/vault"):
    # The roof stays fixed while the floor follows the mandibular stroke.
    for vertex in p.mesh.vertices:
      let delta=apply(q.toWorld,vertex).rawVec3-apply(p.toWorld,vertex).rawVec3
      let fraction=(1-vertex.rawVec3[1])*0.5
      doAssert abs(delta[1]+fraction*0.0075)<1e-6
  elif "/mandible/" in p.id.string:
    doAssert length(q.origin-p.origin-vec3(0,-0.0075,-0.00475))<1e-6
  else:doAssert p.origin==q.origin
  if p.id.string.endsWith("/tongue"):
    doAssert r.mesh.vertices!=q.mesh.vertices
    doAssert r.mesh.vertices[^1].rawVec3[1]>q.mesh.vertices[^1].rawVec3[1]+0.009
  else:doAssert p.mesh==q.mesh and q.mesh==r.mesh

# Keep the same width and maturity so that only the identity seed and fit differ.
var shapes:seq[seq[Point[Local]]]
for actor in studyCast:
  let a=bindDentition(actor.role.withMaturity(0.5),bite).pose()
  let front=a.pieces[4]
  doAssert front.mesh.vertices notin shapes
  shapes.add front.mesh.vertices
  doAssert front.edgeHeight < a.pieces[2].edgeHeight
  doAssert front.finish.base!=a.pieces[0].finish.base
  for row in 0..1:
    var prev= -Inf.float32
    for i in 0..5:
      var left=Inf.float32
      var right= -Inf.float32
      for v in a.pieces[2*i+row].mesh.vertices:
        left=min(left,v.rawVec3[0])
        right=max(right,v.rawVec3[0])
      doAssert left>prev
      prev=right

let young=bindDentition(speaker.withMaturity(0),bite).pose().pieces[4]
let worn=bindDentition(speaker.withMaturity(1),bite).pose().pieces[4]
doAssert worn.edgeHeight>young.edgeHeight+0.0006
doAssert worn.finish.base[2]<young.finish.base[2]
var rim=SurfaceResponse(dye:young.finish.base,opacity:1)
var centre=rim
young.finish.shader(ShadingPoint(v:0.03,facing:1),rim)
young.finish.shader(ShadingPoint(v:0.42,facing:1),centre)
doAssert rim.opacity<centre.opacity and rim.sss>centre.sss
for bad in [-0.1'f32,1.1,NaN.float32]:
  var caught=false
  try:discard rig.pose(0.2,TonguePose(back:bad))
  except ValueError:caught=true
  doAssert caught
echo "PASS cast-specific arches, age, enamel, spacing, rigid crowns and independent tongue"

const
  sounds=[(0,"_"),(4800,"l"),(14400,"k"),(24000,"D"),(33600,"m"),(38400,"a"),(48000,"_")]
  spoken=expressiveSpeech(sounds,57600).phrase(9000,emphatic)
  soft=expressiveSpeech(sounds,57600,0.5).phrase(9000,emphatic)
static:
  doAssert spoken.deliver(9000).tongue.tip>0.96
  doAssert spoken.deliver(19000).tongue.back>0.96
  doAssert spoken.deliver(28000).tongue.advance>0.96
  doAssert spoken.deliver(33600).tongue==TonguePose()
  doAssert spoken.deliver(54000).tongue==TonguePose()

var replay:seq[TonguePose]
for t in countup(0,57600,48):
  let drive=spoken.deliver(t).tongue
  for x,y in fields(drive,soft.deliver(t).tongue):
    doAssert x>=0 and x<=1 and abs(y-0.5*x)<1e-6
  replay.add drive
for i in countdown(replay.high,0):doAssert spoken.deliver(i*48).tongue==replay[i]
var reading=PerformanceSample(speech:spoken.deliver(9000))
let moved=ActingPose().carrySpeech(reading)
doAssert moved.body.tongue==reading.speech.tongue
doAssert moved.body.face==expression()

proc interior(i,tick:int):tuple[mouth,tongue,gums:int] =
  let s=spoken.deliver(tick)
  proc shot(t:Tick):Exposure =
    result=studyShot(i,t,s.face,true,s.tongue)
    result.light=atelier()
    result.light.aperture=0
  let scene=shot(Tick(0))
  for piece in scene.art.pieces:
    if piece.id.string.endsWith("/gingiva"):inc result.gums
  let frame=expose(shot,0,take(240,1,4,height=238))
  for id in frame.image.labels:
    if id==0:continue
    let label=frame.names[id.int-1].string
    if "/mouth/" in label:inc result.mouth
    if label.endsWith("/tongue"):inc result.tongue

let stock=studyShot(0,Tick(0),expression(),true,stock=true)
var count=0
for piece in stock.art.pieces:
  if "/mouth/" in piece.id.string:inc count
doAssert count==14

for i,name in studyNames:
  let closed=interior(i,33600)
  let vowel=interior(i,43000)
  echo name," closed / open mouth pixels ",closed.mouth," / ",vowel.mouth," tongue ",vowel.tongue
  doAssert closed.gums==2 and closed.mouth<10
  doAssert vowel.mouth>40 and vowel.tongue>0
