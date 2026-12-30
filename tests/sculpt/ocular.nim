import std/strutils
import sculpt/[cinema,casting,ocular]
import ../../examples/outskirts/[principals,eye_study]

block adaptation:
  static:doAssert pupilResponse(LightReading())==1
  let dark=pupilResponse(LightReading(valid:true))
  let bright=pupilResponse(LightReading(valid:true,level:8))
  doAssert dark>1 and bright<0.8
  var p=ShadingPoint(worldToLocal:identity[World,Local](),
    local:localPoint(0.0023,0,0.014),normal:Normal[World](vec3(0,0,1)),
    view:worldDirection(0,0,1),varying:vec3(0.006,0.004,1),u:0.4)
  func sample(p:ShadingPoint,scale:float32):Vec3 =
    var s=SurfaceResponse(dye:vec3(0.07,0.13,0.1))
    shadeEye(p,s,scale,softFilm)
    doAssert isFinite(s.dye) and s.emission==default(Vec3)
    s.dye
  doAssert sample(p,dark)==default(Vec3) and length(sample(p,bright))>0.02
  p.local=localPoint(0.004,0,0.013)
  p.light=LightReading(valid:true,moment:vec3(-0.6,0,0.8))
  let first=sample(p,1)
  p.light.moment[0]=0.6
  doAssert length(first)>length(sample(p,1))
  p.light.moment[0]= -0.6
  p.u=0.87
  doAssert first!=sample(p,1)
  echo "PASS daylight constriction, directional iris response, stationary pigment and no emission"

block meter:
  func report(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
    s.dye=vec3(p.light.level/10,pupilResponse(p.light)/2,if p.light.valid:1 else:0)
  proc measure(strength,exposure:float32,workers:int,occluded=false,panel=false):Vec3 =
    var scene=composeShot(Tick(0),worldPoint(0,0,1),worldPoint(0,0,0),degrees(3))
    scene.art.put(root(),"receiver",blockMesh(),enamel(vec3(1,1,1),0,0.5).coated(shader=report),
      moveBy(0,0,-0.51))
    scene.art.pieces[^1].meter=LightMeter(position:worldPoint(0,0,0),forward:worldDirection(0,0,1))
    if occluded:
      scene.art.put(root(),"flag",blockMesh(),enamel(vec3(0,0,0)),
        moveBy(0.3,0,0.4)*stretch(0.1,0.2,0.04))
    scene.light=meshLights(1)
    if panel:
      scene.art.lightPanel(root(),"window",metres(0.12),metres(0.18),
        vec3(1,1,1)*strength,moveBy(0.6,0,0.8))
    else:
      scene.light.sun=sunlight(worldDirection(0.6,0,0.8),vec3(1,1,1)*strength,degrees(2))
    scene.light.exposure=exposure
    var guides:Guides
    discard render(scene.art,3,3,scene.light,2,workers,true,guides=addr guides)
    guides.albedo[4]
  let bright=measure(5,1,1)
  let dim=measure(0.5,10,3)
  doAssert abs(bright[0]-0.4)<1e-6 and abs(dim[0]-0.04)<1e-6
  doAssert bright[1]<dim[1] and bright[2]==1
  doAssert measure(5,10,3)==bright
  doAssert measure(5,1,1,true)[0]==0
  echo "PASS same pupil across camera exposures and workers, cosine falloff and blocked sun"
  let window=measure(50,1,1,panel=true)
  let reduced=measure(3.125,16,2,panel=true)
  doAssert window[0]>0.05 and abs(window[0]-16*reduced[0])<1e-6
  doAssert window[1]<reduced[1] and measure(50,1,1,true,true)[0]==0
  echo "PASS window power, matched exposure and shadow on the probe"

proc piece(s:Exposure,name:string):Piece =
  for item in s.art.pieces:
    if item.id.string.endsWith("/" & name):return item
  raise newException(ValueError,name)

block direction:
  func heldPupil(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
    shadeEye(p,s,0.8,softFilm)
  var take=composeShot(Tick(0),worldPoint(0,0,1),worldPoint(0,0,0))
  take.art.addPerformance(root(),castList[edrinVale].role,expression(),
    vec3(0,0,1),enamel(vec3(1,1,1)),eyeShader=heldPupil)
  for eye in [take.piece("eye0"),take.piece("eye1")]:
    doAssert eye.meter==default(LightMeter)
    var p=ShadingPoint(worldToLocal:identity[World,Local](),
      local:localPoint(0.0023,0,0.014),normal:Normal[World](vec3(0,0,1)),
      view:worldDirection(0,0,1))
    var a=SurfaceResponse(dye:eye.finish.base)
    var b=a
    eye.finish.shader(p,a)
    p.u=0.75
    eye.finish.shader(p,b)
    doAssert a.dye==b.dye and length(a.dye)>0 and a.specularFromIor
  echo "PASS directed pupil size and stable pigment with the original globe UVs"

block assembly:
  for who in Player:
    let actor=castList[who]
    let open=studyEyes(actor,daylight,Tick(0))
    let turn=studyEyes(actor,glance,Tick(0))
    let a=open.piece("eye0")
    let b=open.piece("eye1")
    doAssert a.meter==b.meter and a.meter.forward.rawVec3!=default(Vec3)
    doAssert a.mesh.uv[0][0]!=b.mesh.uv[0][0]
    doAssert a.mesh.uv==turn.piece("eye0").mesh.uv
    doAssert a.toWorld!=turn.piece("eye0").toWorld
    doAssert a.meter==turn.piece("eye0").meter
    var shut=composeShot(Tick(0),worldPoint(0,0,1),worldPoint(0,0,0))
    shut.art.stillFaces=true
    shut.art.addCastHead(root(),actor,expression(blink=1),worldPoint(0,0,1))
    let lashes=open.piece("lashes").mesh
    doAssert lashes.curveVertices!=shut.piece("lashes").mesh.curveVertices
    doAssert lashes.varying==shut.piece("lashes").mesh.varying
    var roots,tips:int
    for k,v in lashes.varying:
      if v[1]==0:inc roots
      if v[1]==1:
        doAssert lashes.curveVertices[k][3]<0.00002
        inc tips
    doAssert roots==tips and roots>200
    for i in 0..1:
      let id="corner" & $i
      proc height(p:Piece):float32 =
        length(apply(p.toWorld,localPoint(0,1,0))-apply(p.toWorld,localPoint(0,-1,0)))
      doAssert height(shut.piece(id))<height(open.piece(id))
      doAssert open.piece("tear" & $i).mesh.vertices!=shut.piece("tear" & $i).mesh.vertices
    echo "PASS ",who," matched binocular meter, gaze, tapered lashes and closing inner corners"

# The GPU gets a translation of the eye shader. A vector constant would vanish
# from it and send every shot with a person back to the CPU.
from sculpt/hit_program import hitBody
func vectorConst(x:float32):Vec3 {.raises:[].} =
  const tint=vec3(1,0.5,0.25)
  tint*x
func vectorLet(x:float32):Vec3 {.raises:[].} =
  let tint=vec3(1,0.5,0.25)
  tint*x
doAssert not compiles(hitBody(vectorConst))
doAssert hitBody(vectorLet).len>0 and hitBody(shadeEye).len>0
echo "PASS the eye shader translates for the GPU"
