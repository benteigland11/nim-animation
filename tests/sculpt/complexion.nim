## Material controls on the adult rig, plus a linear-light reflectance check.
import sculpt/[cinema,acting,effects]
import ../../examples/outskirts/recognition

block skin:
  func region(x,y,z:float32):float32 =
    let q = vec3(x,y-0.103625,z)
    var p = ShadingPoint(varying:q)
    var middle = SurfaceResponse(roughness:0.5)
    var full = middle
    regionalSkin(p,middle,regions=0)
    let variation = 0.086*(noise3(q*126)-0.5)+0.052*(noise3(q*372)-0.5)
    let t = ease(0.035,0.009,abs(x))*ease(0.048,0.081,z)
    doAssert abs(middle.roughness-(0.5+0.13*(1-0.14*t)+variation))<1e-6
    regionalSkin(p,full)
    p.local = localPoint(0.04,-0.02,0.01)
    var moved = SurfaceResponse(roughness:0.5)
    regionalSkin(p,moved)
    doAssert moved.roughness==full.roughness
    full.roughness-middle.roughness
  for side in [-1'f32,1'f32]:
    doAssert region(side*0.039,-0.032,0.084)>0.04
    doAssert region(side*0.029,-0.014,0.084)>0.03
    doAssert region(side*0.029,0,0.084) < -0.02
    doAssert region(side*0.058,0.012,0.044)>0.015
  doAssert region(0,-0.035,0.102) < -0.03
  doAssert region(0,-0.011,0.095) < -0.02
  doAssert region(0,0.041,0.084) < -0.009
  doAssert region(0,-0.088,0.084)>0.018
  var lip = SurfaceResponse(roughness:0.4,coat:0.24)
  regionalSkin(ShadingPoint(varying:vec3(0,-0.16,0.087)),lip)
  doAssert lip.coat==0.24'f32 and lip.roughness in 0.4'f32..0.42'f32
  echo "PASS middle finish, regional balance, stable coordinates and lip moisture"

block eyeResponse:
  var p = ShadingPoint(normal:Normal[World](vec3(0,0,1)),view:worldDirection(0,0,1),
    worldToLocal:identity[World,Local](),varying:vec3(0.005,0.004,1))
  for x in [0'f32,0.003,0.008]:
    p.local = localPoint(x,0,0.01431)
    var clear = SurfaceResponse(dye:vec3(0.081,0.041,0.018),ior:1.5)
    var soft = clear
    shadeEye(p,clear,1)
    shadeEye(p,soft,1,softFilm)
    doAssert soft.dye==clear.dye and soft.emission==vec3(0,0,0)
    doAssert soft.specularFromIor and not clear.specularFromIor
    doAssert soft.roughness>clear.roughness and soft.coatRoughness>clear.coatRoughness
    doAssert soft.coat>0 and soft.coat<clear.coat
  var eyes,tears = 0
  for piece in recognition(Tick(80000)).art.pieces:
    case piece.id.string
    of "/cast/eye0","/cast/eye1":
      var s = SurfaceResponse(dye:piece.finish.base)
      piece.finish.shader(p,s)
      doAssert s.specularFromIor and s.ior==1.336'f32
      inc eyes
    of "/cast/tear0","/cast/tear1":
      doAssert piece.finish.coat==0.23'f32
      inc tears
    else: discard
  doAssert eyes==2 and tears==2
  echo "PASS projected eyes, pigment, catchlight and both lower lid finishes"

block reflectance:
  func useIor(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
    s.specularFromIor = true
  proc measure(derive:bool):float32 =
    let card = patch(1,1,proc(u,v:float32):Point[Local] = localPoint(4*u-2,4*v-2,0))
    var shot = composeShot(Tick(0),worldPoint(0,0,3),worldPoint(0,0,0),degrees(1))
    var surface = enamel(vec3(0,0,0),0,1,ior=1.336)
    if derive: surface = surface.coated(shader=useIor)
    assembly shot.art,root():
      part "receiver",card,surface
    shot.light = meshLights(0)
    shot.light.sun = sunlight(worldDirection(0,0,1),vec3(1,1,1),degrees(0.5))
    render(shot.art,3,3,shot.light,128,1,true).rgba[4][0]
  let ratio = 0.336/2.336
  doAssert abs(measure(true)/measure(false)-ratio*ratio/0.04)<0.001
  echo "PASS normal incidence reflection from the tear film index"
