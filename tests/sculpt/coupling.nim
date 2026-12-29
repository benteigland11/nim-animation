## Matched exposures. Compare only the extra motion from the cheek attachments.
import std/strutils
import sculpt/[cheeks,cinema]
import ../../examples/outskirts/cheek_study

const isolated=facialCoupling(0,0,0)
static:
  doAssert isolated==default(FacialCoupling)
  doAssert not compiles(block:
    const bad=facialCoupling(lids= -1)
    discard bad)
for v in [NaN.float32,1.501'f32,-0.001'f32]:
  try:
    discard facialCoupling(folds=v)
    doAssert false
  except ValueError:discard

func piece(stage:Exposure,suffix:string):Mesh =
  for item in stage.art.pieces:
    if item.id.string.endsWith("/" & suffix):return item.mesh
  raise newException(ValueError,suffix)

type Travel=object
  lid,ridge,trough,corner,peak,seal:float32

proc measured(fit:ref FaceAnatomy,control,posed:Mesh):array[2,Travel] =
  doAssert control.varying==posed.varying and control.triangles==posed.triangles
  for i,p in posed.vertices:
    let d=(p-control.vertices[i]).rawVec3*1000
    let q=posed.varying[i]
    let side=ord(q[0]>fit.mouth[0])
    let s=fit.side[side]
    let lip=s.lipSection(q[0])
    let below=s.lidSection(q[0]).lower-q[1]
    let arc=s.smileFold(q[1])
    let outside=abs(q[0])-arc.x
    template r:untyped=result[side]
    r.peak=max(r.peak,length(d))
    if abs(q[1]-lip.centre)<0.002:
      if lip.extent<0.56:r.seal=max(r.seal,length(d))
      if lip.extent in 0.95'f32..1.05'f32:r.corner=max(r.corner,d[1])
    if below in 0.002'f32..0.010'f32 and abs(q[0]-s.eye[0])<0.009:
      r.lid=max(r.lid,d[1])
    if arc.extent in 0.1'f32..0.6'f32:
      if outside in 0.002'f32..0.008'f32:r.ridge=max(r.ridge,d[2])
      if abs(outside)<0.002:r.trough=min(r.trough,d[2])
  for tri in posed.triangles:
    template area(m:Mesh):Vec3 =
      cross((m.vertices[tri[1]]-m.vertices[tri[0]]).rawVec3,
            (m.vertices[tri[2]]-m.vertices[tri[0]]).rawVec3)
    doAssert dot(area(control),area(posed))>0

proc verify(actor:CastFace,who:int) =
  let take=actor.performance
  let previous=actor.performance(feedForwardCheeks)
  let fit=actor.role.anatomy
  var worstSeal,peak,difference:float32
  for f in 0..59:
    when not defined(allCoupledFrames):
      if f notin [0,7,12,14,30,59]:continue
    let t=Tick(2000*f)
    let a=take.study(t,coupling=isolated)
    let b=take.study(t)
    let oldTake=previous.study(t)
    doAssert a.art.camera==b.art.camera
    for id in ["tear0","tear1","eye0","eye1","lashes"]:
      let old=a.piece(id)
      let fresh=b.piece(id)
      doAssert old.vertices==fresh.vertices and old.varying==fresh.varying
      let original=oldTake.piece(id)
      doAssert original.vertices==fresh.vertices and original.varying==fresh.varying
    let control=a.piece("face")
    let face=b.piece("face")
    let change=measured(fit,oldTake.piece("face"),face)
    for r in change:
      difference=max(difference,r.peak)
      doAssert r.seal<0.001 and r.peak<1.5
      if f in [0,59]:doAssert r.peak<0.002
      if f in [12,30]:doAssert r.peak>0.15
    if f in [12,30]:
      echo names[who]," frame ",f," feedback difference (mm) ",max(change[0].peak,change[1].peak)
    let regions=measured(fit,control,face)
    for side,r in regions:
      worstSeal=max(worstSeal,r.seal)
      peak=max(peak,r.peak)
      doAssert r.seal<0.001 and r.peak<1.5
      if f in [0,59]:doAssert r.peak<0.002
      if f==12:doAssert r.peak>0.18
      if f==30:
        echo names[who]," side ",side," (mm) ",r
        doAssert r.lid>0.4 and r.corner>0.35 and r.ridge>0.28 and r.trough < -0.12
    if f==30:
      doAssert face.strain!=control.strain and face.metrics!=control.metrics
      let muted=take.study(t,coupling=facialCoupling(lids=0)).piece("face")
      for r in measured(fit,control,muted):
        doAssert r.lid<0.001 and r.corner>0.35 and r.ridge>0.28
      doAssert take.study(t,false).piece("face").vertices==
        take.study(t,false,isolated).piece("face").vertices
  echo "PASS ",names[who]," maximum travel ",peak," mm, central lip ",worstSeal,
    " mm, feedback difference ",difference," mm"

  # A single corner can load the ipsilateral cheek with the head fixed.
  # Suppress both activation paths to isolate a passive, stationary rig.
  func oneSide(t:Tick):ActingPose =
    attention(actor.role,Tick(0)).mouthCorners(1,0)
  let held=actor.bakeCheeks(oneSide,Tick(0),Tick(18000))
  let passive=actor.bakeCheeks(oneSide,Tick(0),Tick(18000),cheekMaterial(liftMm=0,skinDrive=0))
  let t=Tick(17013)
  let face=held.study(t).piece("face")
  let q=measured(fit,held.study(t,coupling=isolated).piece("face"),face)
  doAssert q[0].peak<0.002 and q[1].lid>0.25 and q[1].corner>0.22 and q[1].ridge>0.21
  for r in measured(fit,passive.study(t,coupling=isolated).piece("face"),passive.study(t).piece("face")):
    doAssert r.peak<0.002
  discard held.study(Tick(100))
  doAssert face.vertices==held.study(t).piece("face").vertices
  echo "PASS unilateral hold, lift disabled and out-of-order reads"

for who,actor in players:verify(actor,who)
