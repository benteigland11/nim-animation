## Rest-space pigment, pore filtering and transfer to the actual cast.
import std/strutils
import sculpt/[skinfinish,surface,cinema]
import ../../examples/outskirts/binding

block pores:
  var hits=0
  for i in -100..100:
    let q=vec3(i.float32*0.00018,-0.004,0.003)
    let site=voronoi3(q*1010,0.97,531)
    doAssert abs(length(site.toSite)-site.dist)<1e-6
    let flat=poreResponse(q,0.001)
    doAssert flat.cavity==0 and flat.slope==vec3(0,0,0)
    # Fine layer is invisible here. Verify the coarse slope by measuring
    # the change of cavity depth over a small fraction of its radius.
    let sample=poreResponse(q,0.0006)
    doAssert sample.cavity<=poreResponse(q,0).cavity
    if sample.cavity<=0.005 or site.edgeDist<0.01:continue
    inc hits
    let r=0.33*(0.72+0.48*site.cellId)/1010
    for k in 0..2:
      var step:Vec3
      step[k]=r*0.004
      let delta=poreResponse(q+step,0.0006).cavity-poreResponse(q-step,0.0006).cavity
      doAssert abs(sample.slope[k]-delta/0.008)<0.003
  doAssert hits>5
  echo "PASS pore relief, analytical slope and distance filtering"

func point(q:Vec3):ShadingPoint =
  ShadingPoint(varying:q,local:Point[Local](q),normal:Normal[World](vec3(0,0,1)),
    view:worldDirection(0,0,1),worldToLocal:identity[World,Local](),
    pixelSpan:0.0002,facing:1,u:0.5,v:0.5)

block rotation:
  let dye=vec3(0.38,0.22,0.15)
  var p=point(vec3(0.039,-0.126,0.081))
  var a,b:SurfaceResponse
  skinFinish(dye,p,a,mottling=0.8)
  p.position=worldPoint(4,-2,3)
  p.worldToLocal.cols[0]=[0'f32,-1,0,0]
  p.worldToLocal.cols[1]=[1'f32,0,0,0]
  skinFinish(dye,p,b,mottling=0.8)
  let n=a.normal.rawVec3
  doAssert length(b.normal.rawVec3-vec3(-n[1],n[0],n[2]))<1e-6
  doAssert a.dye==b.dye and a.roughness==b.roughness
  echo "PASS unfitted fallback, fixed pigment and rotating microstructure"

block skinIdentity:
  let dye=vec3(0.41,0.24,0.15)
  let pattern=SkinPattern(seed:721,freckles:0.88,weathering:0.5,flush:0.23)
  var alternate=pattern
  alternate.seed=922
  var bare=pattern
  bare.freckles=0
  bare.weathering=0
  var changes,marks:int
  for i in 0..<400:
    var p=point(vec3(0.029+float32(i mod 20)*0.00067,-0.13+float32(i div 20)*0.00051,0.08))
    var a,b,c,d:SurfaceResponse
    skinFinish(dye,p,a,pattern=pattern)
    p.position=worldPoint(-6,9,14)
    skinFinish(dye,p,b,pattern=pattern)
    skinFinish(dye,p,c,pattern=alternate)
    skinFinish(dye,p,d,pattern=bare)
    doAssert a.dye==b.dye and a.normal.rawVec3==b.normal.rawVec3
    if length(a.dye-c.dye)>0.002:inc changes
    if length(a.dye-d.dye)>0.005:inc marks
    p.pixelSpan=0.003
    var distant,filtered:SurfaceResponse
    skinFinish(dye,p,distant,pattern=pattern)
    skinFinish(dye,p,filtered,pattern=bare)
    doAssert distant.dye==filtered.dye
  doAssert changes>300 and marks>4 and marks<350
  echo "PASS rest-space patterns, independent seeds and subpixel filtering"

block castCheck:
  for i,name in labels:
    var found=false
    for part in fittingShot(i,Tick(0),true).art.pieces:
      if not part.id.string.endsWith("/face"):continue
      found=true
      let fit=part.anatomy
      for side in fit.side:
        for q in [side.lower[3],side.lower[5]-vec3(0,0.002,0),side.cheek,
                  side.seam[1],side.wing,fit.nose,fit.chin]:
          var p=point(q)
          p.anatomy=addr fit[]
          var s=SurfaceResponse(dye:part.finish.base)
          part.finish.shader(p,s)
          doAssert isFinite(s.dye) and isFinite(s.normal.rawVec3)
          doAssert s.roughness in 0'f32..1'f32 and s.coat in 0'f32..1'f32
          if name!="tovin":
            doAssert s.coatRoughness>=0.39'f32
            doAssert s.sss in 0.268'f32..0.365'f32
      if name!="tovin":
        var changed=false
        for k in -24..24:
          var p=point(fit.side[0].cheek+vec3(k.float32*0.0003,0,0))
          p.anatomy=addr fit[]
          var a,b:SurfaceResponse
          part.finish.shader(p,a)
          p.pixelSpan=0.002
          part.finish.shader(p,b)
          doAssert a.sss==b.sss
          if length(a.normal.rawVec3-b.normal.rawVec3)>0.001:changed=true
        doAssert changed, name & " lacks filtered cheek relief"
    doAssert found
  echo "PASS both sides of the principal cast and newFace"

block generatedRelief:
  static:
    doAssert not compiles(block:
      discard restRelief(vec3(0,0,0),0):
        band "bad",0,1: rest[0])
    doAssert not compiles(block:
      discard restRelief(vec3(0,0,0),0):
        band "repeated",0.001,1: rest[0]
        band "repeated",0.002,1: rest[1])
    doAssert not compiles(block:
      material badBeard:
        finish skinLayer(default(PigmentMap),beard=1.2'f32))
    doAssert not compiles(block:
      material duplicate:
        finish skinLayer(default(PigmentMap))
        finish skinLayer(default(PigmentMap)))
  # Test a field independent of any face. A quadratic has an exact central
  # difference. Moving the pixel footprint past each width removes just that band.
  func relief(span:float32):tuple[height:float32,slope:Vec3] =
    let q=vec3(0.012,0.004,-0.001)
    restRelief(q,span):
      band "large",0.005,1: rest[0]*rest[0]+rest[1]*0.15
      band "fine",0.0005,0.5: rest[2]*0.6
  doAssert length(relief(0).slope-vec3(-0.024,-0.15,-0.3))<1e-5
  doAssert length(relief(0.001).slope-vec3(-0.024,-0.15,0))<1e-5
  doAssert relief(0.011).slope==vec3(0,0,0) and relief(0.011).height==0
  echo "PASS compiler errors, generated slopes and band filtering"

# One ungraded program must respond to moving the anatomy alone.
material ungraded:
  finish skinLayer(default(PigmentMap))

block refit:
  var fit=company[1].role.anatomy[]
  let q=fit.side[0].cheek
  var p=point(q)
  p.anatomy=addr fit
  var a,b,c:SurfaceResponse
  ungradedShader(p,a)
  fit.side[0].cheek[0]-=0.025
  ungradedShader(p,b)
  doAssert a.sss>b.sss and a.sssRadius!=b.sssRadius
  fit=company[1].role.anatomy[]
  ungradedShader(p,c)
  doAssert a.dye==c.dye and a.normal.rawVec3==c.normal.rawVec3
  echo "PASS one generated shader follows the fitted cheek without any overrides"

block optics:
  for i in 0..100:
    let blood=i.float32*0.001
    var skin=SurfaceResponse(dye:vec3(0.5,0.25,0.2))
    skin.tissueResponse(blood,1)
    let a=skin.scatterProfile(0)
    let b=skin.scatterProfile(0.999999)
    let f=skin.shallowShare
    let probability=(f[0]+f[1]+f[2])/3
    doAssert a.radius==skin.shallowRadius and b.radius==skin.sssRadius
    doAssert length(a.gain*probability+b.gain*(1-probability)-vec3(1,1,1))<1e-6
    for k,w in [623'f32,552,460]:
      let direct=skinOpticalCoeffs(0.04,blood,0.75,nm(w))
      doAssert abs(a.radius[k]/direct.mfpM-1)<0.001
      doAssert abs(3*direct.sigmaA*b.radius[k]*b.radius[k]/direct.mfpM-1)<0.002
      doAssert a.radius[k]<b.radius[k]
  echo "PASS baked optics versus direct evaluation and per-channel energy split"

block backlit:
  # Same slab with long, short and equally mixed path lengths. Its backlit
  # transmission must agree with the mixture in both transport modes.
  proc through(share:float32,spectral:bool):float32 =
    var shot=composeShot(Tick(0),worldPoint(0,0,1),worldPoint(0,0,0),degrees(0.15))
    shot.light=meshLights(0)
    shot.light.spectral=spectral
    shot.light.sun=sunlight(worldDirection(0,0,-1),vec3(1,1,1),degrees(1))
    func layer(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
      s.shallowRadius=vec3(0.00025,0.00025,0.00025)
      s.shallowShare=vec3(s.dye[0],s.dye[0],s.dye[0])
      s.dye=vec3(0.35,0.35,0.35)
    let finish=enamel(vec3(share,0,0),sss=1,sssRadius=vec3(0.003,0.003,0.003)).coated(shader=layer)
    assembly shot.art,root():
      part "slab",blockMesh(vec3(0.1,0.1,0.0015)),finish
    let img=render(shot.art,8,8,shot.light,512,4,true)
    for c in img.rgba:result+=c[1]/64
  for spectral in [false,true]:
    let deep=through(0,spectral)
    let shallow=through(1,spectral)
    let mixed=through(0.5,spectral)
    echo "Transmission deep/mixed/shallow ",deep," ",mixed," ",shallow
    doAssert deep>shallow*2 and shallow>=0
    doAssert abs(mixed-0.5*(deep+shallow))<0.04*deep
  echo "PASS RGB and spectral random walks through backlit tissue"
