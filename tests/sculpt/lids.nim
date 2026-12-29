## Rest geometry, expression response and transfer across independent rigs.
import std/strutils
import sculpt/[portraitcast,cinema]
import ../../examples/outskirts/[binding,adult,lid_study]

template rejected(body:untyped) =
  block:
    var caught=false
    try:body
    except ValueError:caught=true
    doAssert caught

static:
  doAssert lidProfile(0,0)==default(LidProfile)
  doAssert lidProfile()==naturalLids
  doAssert not compiles(block:
    const excessive=lidProfile(upper=1.51)
    discard excessive)
rejected:discard lidProfile(lower=NaN)
rejected:discard lidProfile(upper= -0.1)

proc part(e:Exposure,name:string):Mesh =
  for piece in e.art.pieces:
    if piece.id.string.endsWith("/" & name):return piece.mesh
  raise newException(ValueError,name)

proc checkMesh(neutral,a,b:Mesh,fit:ref FaceAnatomy):array[2,array[2,float32]] =
  doAssert a.varying==b.varying and a.uv==b.uv
  doAssert neutral.vertices.len==a.vertices.len and a.vertices.len==b.vertices.len
  for k,v in neutral.vertices:
    let i=ord(v.x>fit.mouth[0])
    let s=fit.side[i]
    let rim=s.lidSection(v.x)
    let delta=length(a.vertices[k]-b.vertices[k])
    doAssert isFinite(delta) and delta<0.0018
    # Test in material coordinates even when the eyelid is closed.
    if v.y>=rim.lower-0.00067 and v.y<=rim.upper+0.00067:
      doAssert delta==0
    let j=ord(v.y<rim.lower)
    result[i][j]=max(result[i][j],delta)
  # The raw subdivision picks a diagonal by length. The cast pins both
  # meshes to the neutral triangles for the groom and the final render.
  for f in neutral.triangles:
    template area(m:Mesh):Vec3 =
      cross(m.vertices[f[1]].rawVec3-m.vertices[f[0]].rawVec3,
            m.vertices[f[2]].rawVec3-m.vertices[f[0]].rawVec3)
    doAssert dot(area(a),area(b))>0

block independent:
  for index,actor in company:
    let role=actor.role
    let rest=role.perform(expression())
    let lids=role.bindLids()
    let tissue=role.bindTissue()
    proc measure(e:Expression):array[2,array[2,float32]] =
      let base=role.perform(e,tissue=tissue)
      let moved=role.perform(e,tissue=tissue,lids=lids)
      checkMesh(rest,base,moved,role.anatomy)
    let initial=measure(expression())
    var blink=expression()
    blink[closeR]=1
    blink[wideR]=1
    let closed=measure(blink)
    var squeeze=expression()
    squeeze[narrowL]=1
    let tension=measure(squeeze)
    doAssert initial[0][0]>0.00025 and initial[1][1]>0.00008
    doAssert closed[0][0]<0.30*initial[0][0] and closed[1]==initial[1]
    doAssert tension[1][1]>1.4*initial[1][1] and tension[0]==initial[0]
    discard measure(expression(blink=0.53,smile=0.2))
    doAssert initial==measure(expression())
    rejected:discard role.perform(expression(),levels=0,lids=lids)
    echo "PASS ",labels[index]," upper / lower relief mm ",initial[0][0]*1000," / ",initial[0][1]*1000

block balance:
  let role=company[1].role
  let mesh=role.perform(expression())
  let fit=role.anatomy
  for profile in [lidProfile(1,0),lidProfile(0,1)]:
    let binding=mesh.bindLids(fit,profile)
    var points=mesh.vertices
    var drive:array[2,LidDrive]
    drive[1].squeeze=0.81
    drive[0].blink=0.47
    binding.applyLids(fit,points,drive)
    var net,total:array[2,float64]
    for f in mesh.triangles:
      let a=mesh.vertices[f[0]]
      let surface=cross((mesh.vertices[f[1]]-a).rawVec3,(mesh.vertices[f[2]]-a).rawVec3)
      for k in f:
        let i=ord(mesh.vertices[k].x>fit.mouth[0])
        let d=dot(surface,(points[k]-mesh.vertices[k]).rawVec3)
        net[i]+=d
        total[i]+=abs(d)
    for i in 0..1:doAssert total[i]>1e-10 and abs(net[i])<0.0001*total[i]
    rejected:binding.applyLids(company[0].role.anatomy,points)
    drive[1].blink=NaN
    rejected:binding.applyLids(fit,points,drive)
  echo "PASS bilateral rest volume derivative, ownership and invalid drives"

block transfer:
  let model=castPortrait(adultBasis,FaceShape(),levels=2,hairs=64)
  let plain=castPortrait(adultBasis,FaceShape(),levels=2,hairs=64,lids=default(LidProfile))
  let e=expression()
  let base=plain.perform(e)
  let moved=model.perform(e)
  let peak=checkMesh(base,base,moved,model.anatomy)
  doAssert peak[0][0]>0.0001 and peak[1][1]>0.00005
  echo "PASS independent procedural portrait topology"

block continuity:
  let actor=company[1]
  let plain=actor.withLids(default(LidProfile))
  let restored=plain.withLids(naturalLids)
  for frame in [0,19,39,40,42,59]:
    let tick=Tick(frame*2000)
    let a=plain.lidStudy(tick)
    let b=actor.lidStudy(tick)
    let c=restored.lidStudy(tick)
    doAssert a.art.camera==b.art.camera
    doAssert a.part("face").vertices!=b.part("face").vertices
    doAssert a.part("face").triangles==b.part("face").triangles
    doAssert b.part("face").vertices==c.part("face").vertices
    for id in ["tear0","tear1","corner0","corner1","eye0","eye1"]:
      doAssert a.part(id).vertices==b.part(id).vertices
      doAssert a.part(id).varying==b.part(id).varying
    doAssert a.part("lashes").curveVertices==b.part("lashes").curveVertices
  echo "PASS tear lines, lashes, aperture, overrides and replay through blink"
