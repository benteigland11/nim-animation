## Independent signed volume derivative, protected contacts and replay.
import std/strutils
import sculpt/[casting,cinema]
import ../../examples/outskirts/[binding,window]

template rejected(body:untyped) =
  block:
    var caught=false
    try:body
    except ValueError:caught=true
    doAssert caught

const softer=tissueProfile(lids=0.85,cheeks=0.7)
static:
  doAssert softer!=naturalTissue
  doAssert tissueProfile(0,0,0,0)==default(TissueProfile)
rejected:discard tissueProfile(lids=NaN)
rejected:discard tissueProfile(cheeks= -0.1)
rejected:discard tissueProfile(wings=1.51)

block compartments:
  for side in company[1].role.anatomy.side:
    var lean=side
    lean.fullness=0
    var full=side
    full.fullness=1
    let height=clamp(side.highCheek[1]-side.seam[5][1],0.032'f32,0.060'f32)
    var upper=side.highCheek
    upper[2]=side.cheek[2]
    upper[1]-=height*0.10
    let lower=upper-vec3(0,height*0.13,0)
    doAssert lean.cheekCompartments(upper,0).malar>lean.cheekCompartments(lower,0).malar
    doAssert lean.cheekCompartments(upper,1).malar<lean.cheekCompartments(lower,1).malar
    doAssert full.cheekCompartments(upper,0)==full.cheekCompartments(upper,1)
    let back=side.cheek-vec3(0,0,0.03)
    doAssert side.cheekCompartments(back,1)==(0'f32,0'f32,0'f32,0'f32)
  echo "PASS bilateral cheek descent, fullness and back-of-head exclusion"

block quadrature:
  let role=company[1].role
  let mesh=role.perform(expression())
  let fit=role.anatomy
  var initial:seq[Vec3]
  for p in mesh.vertices:initial.add p.rawVec3
  for region in TissueRegion:
    let profile=tissueProfile(float32(region==lowerLid),float32(region==cheekPad),
      float32(region==nasalWing),float32(region==lipCorner))
    let layer=mesh.bindTissue(fit,profile)
    var moved=initial
    var load:TissueLoad
    load[1][region]=0.63
    layer.applyTissue(fit,moved,load)
    var net,total:float64
    for f in mesh.triangles:
      let a=initial[f[0]]
      let surface=cross(initial[f[1]]-a,initial[f[2]]-a)
      for k in f:
        let v=dot(surface,moved[k]-initial[k])
        net+=v
        total+=abs(v)
    echo region," fractional residual ",abs(net)/total
    doAssert total>1e-10 and abs(net)<0.0001*total
    load[0][region]=NaN
    rejected:layer.applyTissue(fit,moved,load)
    rejected:layer.applyTissue(company[0].role.anatomy,moved)
    moved.setLen(0)
    rejected:layer.applyTissue(fit,moved)
  echo "PASS bilateral volume balance on nonuniform triangles and invalid bindings"

block expressionResponse:
  let role=company[1].role
  let lidsOnly=role.bindTissue(tissueProfile(1,0,0,0))
  let neutral=role.perform(expression())
  let natural=role.perform(expression(),tissue=lidsOnly)
  var squint=expression()
  squint[narrowR]=1
  let plain=role.perform(squint)
  let loaded=role.perform(squint,tissue=lidsOnly)
  var hits:array[2,int]
  for k,p in neutral.vertices:
    let atRest=natural.vertices[k].rawVec3-p.rawVec3
    if length(atRest)<0.0001:continue
    let i=ord(p.x>0)
    inc hits[i]
    let active=loaded.vertices[k].rawVec3-plain.vertices[k].rawVec3
    let expected=atRest*(if i==0:1.38'f32 else:1'f32)
    doAssert length(expected-active)<1e-7
  doAssert min(hits[0],hits[1])>20
  echo "PASS one-sided squint changes only the loaded pad"

block performance:
  for index,actor in company:
    let role=actor.role
    let fit=role.anatomy
    let layer=role.bindTissue()
    let still=role.perform(expression())
    let raised=role.perform(expression(),tissue=layer)
    doAssert raised.varying==still.varying and raised.uv==still.uv
    doAssert role.bindTissue(default(TissueProfile))==nil
    var peak=0'f32
    var changed,protected,flips:int
    for k,p in still.vertices:
      let d=length(raised.vertices[k].rawVec3-p.rawVec3)
      peak=max(peak,d)
      if d>0.0001:inc changed
      let side=fit.side[ord(p.x>fit.mouth[0])]
      let lip=side.lipSection(p.x)
      if p.y>=side.lidSection(p.x).lower-0.001 or
          (abs(p.y-lip.centre)<0.001 and lip.extent<1):
        inc protected
        doAssert d==0
    for f in still.triangles:
      template area(m:Mesh):Vec3 =
        cross(m.vertices[f[1]].rawVec3-m.vertices[f[0]].rawVec3,
              m.vertices[f[2]].rawVec3-m.vertices[f[0]].rawVec3)
      if dot(area(still),area(raised))<=0:inc flips
    echo labels[index]," peak mm ",peak*1000," changed ",changed," protected ",protected," flipped ",flips
    doAssert peak>0.00045 and peak<0.003 and changed>100 and protected>100 and flips==0
    let pose=expression(blink=1,press=0.3,smile=0.4)
    let action=role.perform(pose,tissue=layer)
    doAssert action.vertices!=raised.vertices
    doAssert role.perform(expression(),tissue=layer).vertices==raised.vertices
    doAssert role.perform(expression()).vertices==still.vertices
    rejected:discard role.perform(expression(),levels=0,tissue=layer)
  echo "PASS five casts, protected lid and lip margins, deterministic rebinding"

block preview:
  proc face(shot:Exposure):Mesh =
    for part in shot.art.pieces:
      if part.id.string.endsWith("/cast/face"):return part.mesh
    raise newException(ValueError,"Missing face")
  let actor=company[1]
  let plain=actor.withTissue(default(TissueProfile))
  let first=actor.windowShot(Tick(0))
  let shut=actor.windowShot(Tick(57*2000))
  let final=actor.windowShot(Tick(119*2000))
  doAssert first.art.camera==shut.art.camera and shut.art.camera==final.art.camera
  doAssert first.face.vertices!=plain.windowShot(Tick(0)).face.vertices
  doAssert first.face.vertices==plain.withTissue(naturalTissue).windowShot(Tick(0)).face.vertices
  doAssert first.face.vertices==actor.windowShot(Tick(0)).face.vertices
  doAssert first.face.triangles==final.face.triangles and first.face.vertices!=final.face.vertices
  echo "PASS matched window controls, camera lock, live take and replay"
