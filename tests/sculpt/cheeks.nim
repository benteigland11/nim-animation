## Independent checks on solver history and the actual render mesh.
import std/strutils
import sculpt/[cheeks,cinema,living]
import ../../examples/outskirts/cheek_study

template rejected(operation:untyped) =
  block:
    var caught=false
    try:discard operation
    except ValueError:caught=true
    doAssert caught

static:
  doAssert not compiles(block:
    const bad=cheekMaterial(stiffness= -1)
    discard bad)
  doAssert not compiles(players[0].cheekPerformance(attention,Tick(0),Tick(0)))
rejected:cheekMaterial(damping=NaN)
rejected:cheekMaterial(iterations=0)
rejected:cheekMaterial(bulk=0)

let moduleTake=players[0].cheekPerformance(attention,Tick(0),Tick(501))
doAssert moduleTake.cheekStats(Tick(501))[0].travelMm<0.005
rejected:moduleTake.cheekStats(Tick(502))

proc piece(stage:Exposure,suffix:string):Mesh =
  for item in stage.art.pieces:
    if item.id.string.endsWith("/" & suffix):return item.mesh
  raise newException(ValueError,suffix)

proc stationary() =
  let subject=players[0]
  let role=subject.role
  func glide(t:Tick):ActingPose =
    result=attention(role,Tick(0))
    result.body.head=moveBy(0.15*int64(t).float32/48000,0,0)*result.body.head
  let take=subject.bakeCheeks(glide,Tick(0),Tick(24000))
  for frame in 0..12:
    for s in take.cheekStats(Tick(frame*2000)):
      doAssert s.travelMm<0.005
  rejected:take.cheekStats(Tick(-1))
  rejected:take.cheekStats(Tick(24001))
  rejected:subject.bakeCheeks(glide,Tick(1),Tick(1))
  rejected:subject.bakeCheeks(glide,Tick(1),Tick(2),default(CheekMaterial))
  echo "PASS constant head velocity, out-of-bounds seeks and material validation"

stationary()

proc verify(who:int,actor:CastFace) =
  # Keep the original cheek-only baseline free of both directions of transfer.
  let take=actor.performance(feedForwardCheeks)
  let opening=take.cheekStats(Tick(0))
  let acceleration=take.cheekStats(Tick(14000))
  let stopped=take.cheekStats(Tick(24000))
  let released=take.cheekStats(Tick(38000))
  let smile=take.cheekStats(Tick(60000))
  let endPose=take.cheekStats(Tick(118000))
  for side in 0..1:
    doAssert opening[side].travelMm<0.005
    doAssert acceleration[side].centreMm[0]>0.3
    doAssert stopped[side].centreMm[0] < -0.3
    doAssert released[side].travelMm<0.09
    doAssert smile[side].centreMm[1]>0.45
    doAssert endPose[side].travelMm<0.01
  var high,peak,drift:float32
  var low=1'f32
  for i in 0..600:
    for pad in take.cheekStats(Tick(i*200)):
      low=min(low,pad.minRatio)
      high=max(high,pad.maxRatio)
      drift=max(drift,abs(pad.totalRatio-1))
      peak=max(peak,pad.travelMm)
  echo names[who]," cell ratios ",low,"..",high," pad drift ",drift," node mm ",peak
  doAssert low>0.94 and high<1.06 and drift<0.002 and peak<3.5
  doAssert stopped==take.cheekStats(Tick(24000))
  func direction(t:Tick):ActingPose=attention(actor.role,t)
  let repeat=actor.bakeCheeks(direction,Tick(-2000),Tick(120000),feedForwardCheeks)
  doAssert repeat.cheekStats(Tick(24517))==take.cheekStats(Tick(24517))
  let passive=actor.bakeCheeks(direction,Tick(-2000),Tick(120000),cheekMaterial(liftMm=0,skinMassGrams=0))
  doAssert passive.cheekStats(Tick(24000))==stopped
  doAssert passive.cheekStats(Tick(62000))[0].travelMm<0.03

  for f in [12,30]:
    let t=Tick(2000*f)
    let a=study(take,t,false)
    let b=study(take,t,coupling=default(FacialCoupling)) # Pad in isolation.
    let control=a.piece("face")
    let face=b.piece("face")
    let map=travelMap(control,face,metres(0.002))
    doAssert a.art.camera==b.art.camera
    doAssert face.varying==control.varying and face.uv==control.uv
    doAssert face.strain!=control.strain and face.metrics!=control.metrics
    for id in ["tear0","tear1","eye0","eye1"]:
      doAssert a.piece(id).vertices==b.piece(id).vertices
      doAssert a.piece(id).varying==b.piece(id).varying
    var maxMm:float32
    var changed:int
    for i,p in face.vertices:
      let mm=length(p-control.vertices[i])*1000
      doAssert abs(length(map.varying[i])*2-mm)<1e-5
      maxMm=max(maxMm,mm)
      if mm>0.05:inc changed
      let q=face.varying[i]
      let fit=actor.role.anatomy
      let s=fit.side[ord(q[0]>fit.mouth[0])]
      let lip=s.lipSection(q[0])
      if lip.extent<0.95 and abs(q[1]-lip.centre)<0.002:doAssert mm<0.001
    for tri in face.triangles:
      template area(m:Mesh):Vec3 =
        cross((m.vertices[tri[1]]-m.vertices[tri[0]]).rawVec3,
              (m.vertices[tri[2]]-m.vertices[tri[0]]).rawVec3)
      doAssert dot(area(control),area(face))>0
    echo names[who]," frame ",f," peak skin mm ",maxMm," vertices above 0.05 mm ",changed
    doAssert maxMm>0.45 and maxMm<3.5 and changed>100
    rejected:travelMap(control,face,metres(0))
  echo "PASS ",names[who]," inertia, contraction, release, stable contacts and replay"

for who,actor in players:verify(who,actor)
