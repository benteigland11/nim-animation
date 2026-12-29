## Compile-time controls, optical table, fitted shading and cast integration.
import std/strutils
import sculpt/[casting,cinema]
import ../../examples/outskirts/[binding,skin_study]

const matte=DermisProfile(pigment:1,vessels:1,relief:1,oil:0,depth:1)
skinProgram drySkin,matte
bodySkinProgram dryBody,matte
static:
  doAssert compiles(block:
    skinProgram validProfile,naturalDermis)
  doAssert not compiles(block:
    skinProgram badGain,DermisProfile(relief:3,depth:1))
  doAssert not compiles(block:
    skinProgram badDepth,DermisProfile(depth:0))
  doAssert not compiles(block:
    bodySkinProgram badBody,DermisProfile(depth:0))

block optics:
  for m in 0..48:
    for h in 0..20:
      let mel=m.float32/200
      let hb=h.float32/200
      let lut=skinOpticsAt(mel,hb)
      for k,w in [623'f32,552,460]:
        let c=skinOpticalCoeffs(mel,hb,0.75,nm(w))
        doAssert abs(lut.transport[k]/c.mfpM-1)<0.0001
        doAssert abs(lut.absorption[k]/c.sigmaA-1)<0.0001
  doAssert skinOpticsAt(-1,2)==skinOpticsAt(0,0.10)
  echo "PASS independently sampled pigment and blood against spectral coefficients"

func point(q:Vec3,actor:CastFace):ShadingPoint =
  ShadingPoint(anatomy:addr actor.role.anatomy[],varying:q,
    worldToLocal:identity[World,Local](),normal:Normal[World](vec3(0,0,1)),
    facing:1,pixelSpan:0.00018,u:0.5,v:0.5)

func base():SurfaceResponse =
  SurfaceResponse(dye:vec3(0.41,0.21,0.13),roughness:0.55,sss:0.31,
    normal:Normal[World](vec3(0,0,1)))

block body:
  var p=point(vec3(0.12,1.33,0.07),company[1])
  p.u=0.03
  p.v=0.75
  var a=base()
  var b=a
  var c=a
  photographicBody(p,a)
  dryBody(p,b)
  doAssert a.sssRadius[0]>a.sssRadius[1] and a.skinGrain>0
  doAssert a.melanin>0 and a.hemoglobin>0 and b.roughness>a.roughness
  p.position=worldPoint(3,2,1)
  p.tick=Tick(99000)
  photographicBody(p,c)
  doAssert a==c
  p.u=0.97
  c=base()
  photographicBody(p,c)
  doAssert c.hemoglobin>a.hemoglobin
  echo "PASS body scattering, oil, perfusion masks and stable rest grain"

block neck:
  # Sample opposite sides of the join with different source pigment.
  # It must survive the GPU's deferred-grain path and leave the cheek alone.
  for actor in company:
    let fit=actor.role.anatomy
    var p=point(fit.side[1].eye-vec3(0,0.14,fit.side[1].eye[2]),actor)
    p.deferGrain=true
    p.neckDye=vec3(0.41,0.21,0.13)
    var head=base()
    head.dye=vec3(0.57,0.33,0.21)
    head.coat=0.3
    photographicSkin(p,head)
    var torso=base()
    p.u= -1
    p.varying=vec3(0,1.44,0.05)
    photographicBody(p,torso)
    doAssert head.dye==p.neckDye and head.dye==torso.dye
    doAssert head.sss==torso.sss and head.sssRadius==torso.sssRadius
    doAssert head.shallowShare==torso.shallowShare and head.coat==torso.coat
    doAssert head.roughness==torso.roughness and head.skinGrain==torso.skinGrain
    var face=base()
    var control=base()
    p.varying=fit.side[1].cheek
    photographicSkin(p,face)
    p.neckDye=default(Vec3)
    photographicSkin(p,control)
    doAssert face==control
  echo "PASS matched neck across independent materials, unchanged cheek"

block programs:
  var p=point(company[1].role.anatomy.nose,company[1])
  var a=base()
  var b=a
  var c=a
  p.applyDermis(a,matte)
  drySkin(p,b)
  photographicSkin(p,c)
  doAssert a==b and b.dye==c.dye and b.roughness>c.roughness
  var invalid=matte
  invalid.depth=2
  var caught=false
  try:p.applyDermis(a,invalid)
  except ValueError:caught=true
  doAssert caught
  p.anatomy=nil
  photographicSkin(p,b)
  doAssert a==b
  echo "PASS generated and plain program agree, invalid bounds and unfitted fallback"

block fields:
  for actor in company:
    let fit=actor.role.anatomy
    var changed=false
    for side in fit.side:
      for step in -40..40:
        var p=point(side.cheek+vec3(step.float32*0.00026,0,0),actor)
        var a=base()
        var b=a
        var dry=a
        var pale=a
        var settings=naturalDermis
        settings.vessels=0
        p.applyDermis(dry,settings)
        settings=naturalDermis
        settings.pigment=0
        p.applyDermis(pale,settings)
        photographicSkin(p,a)
        doAssert dry.melanin==a.melanin and dry.hemoglobin==0.036'f32
        doAssert pale.hemoglobin==a.hemoglobin and pale.melanin>0
        doAssert a.hemoglobin in 0'f32..0.10'f32 and a.melanin in 0'f32..0.24'f32
        doAssert isFinite(a.dye) and isFinite(a.normal.rawVec3)
        doAssert a.roughness in 0'f32..1'f32 and a.sss in 0'f32..1'f32
        let shallow=a.scatterProfile(0)
        let deep=a.scatterProfile(0.999999)
        let f=a.shallowShare
        let prob=(f[0]+f[1]+f[2])/3
        doAssert length(shallow.gain*prob+deep.gain*(1-prob)-vec3(1,1,1))<1e-6
        for k in 0..2:doAssert shallow.radius[k]>0 and shallow.radius[k]<deep.radius[k]
        p.tick=Tick(99000)
        p.position=worldPoint(3,2,1)
        photographicSkin(p,b)
        doAssert a==b
        p.pixelSpan=0.003
        b=base()
        photographicSkin(p,b)
        doAssert b.normal.rawVec3==p.normal.rawVec3
        if length(a.normal.rawVec3-b.normal.rawVec3)>0.001:changed=true
      var cheek=base()
      var lip=base()
      photographicSkin(point(side.cheek,actor),cheek)
      photographicSkin(point(side.seam[1],actor),lip)
      doAssert lip.shallowShare[0]<cheek.shallowShare[0]
      doAssert lip.sss>cheek.sss
    doAssert changed
  echo "PASS all five identities, separated fields, rest coordinates, filtering and energy"

block castBinding:
  for actor in company:
    let before=actor.withDermis(nil)
    let control=before.portrait(Tick(0),overcast)
    let shot=actor.portrait(Tick(0),overcast)
    var faces=0
    doAssert control.art.pieces.len==shot.art.pieces.len
    for i,part in shot.art.pieces:
      let old=control.art.pieces[i]
      doAssert part.id.string==old.id.string and part.toWorld==old.toWorld
      if not part.id.string.endsWith("/face"):
        doAssert part.finish.dermis==nil
        continue
      inc faces
      doAssert part.finish.dermis==photographicSkin and old.finish.dermis==nil
      doAssert part.mesh.vertices==old.mesh.vertices and part.finish.shader==old.finish.shader
      for q in [part.anatomy.nose,part.anatomy.side[0].cheek,part.anatomy.side[1].wing]:
        let p=point(q,actor)
        var a=base()
        part.finish.shader(p,a)
        part.finish.dermis(p,a)
        doAssert a.melanin>0 and a.shallowShare[0]>0 and a.specularFromIor
    doAssert faces==1
  echo "PASS material-only control, unchanged geometry and original identity shader"
