## Radiometric checks use linear pixels. The optional OIDN checks run separately.
import std/math
import sculpt/cinema
import sculpt/meter
import ../../examples/outskirts/[light,office]
when defined(checkOidn):
  import sculpt/denoise

template rejects(expr:untyped) =
  block:
    var caught = false
    try: expr
    except ValueError: caught = true
    doAssert caught

const
  white = vec3(1,1,1)
  black = vec3(0,0,0)
  normal = worldDirection(0,0,1)
  matte = enamel(vec3(0.64,0.64,0.64),0,1)
let card = patch(1,1,proc(u,v:float32):Point[Local] = localPoint(4*u-2,4*v-2,0))
func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} = vec3(0.25,0.5,1)

proc receiver(t:Tick):Exposure =
  result = composeShot(t,worldPoint(0,0,3),worldPoint(0,0,0),degrees(1))
  assembly result.art,root():
    part "matte",card,matte
  result.light = meshLights(0)

block energy:
  proc meter(level,angle:float32):float32 =
    var s = receiver(Tick(0))
    s.light.sun = sunlight(normal,white*level,degrees(angle))
    render(s.art,3,3,s.light,1024,1,true).rgba[4][0]
  let sharp = meter(1,0.5)
  let soft = meter(1,12)
  # Normal incidence, roughness one. Lambert and the GGX specular lobe.
  doAssert abs(sharp-(0.64*0.96+0.01)/PI)<0.0001
  doAssert abs(soft/sharp-1)<0.005
  doAssert abs(meter(2,0.5)-2*sharp)<1e-6
  doAssert meter(0,0.5)==0
  echo "PASS normal radiance, 0.5 and 12 degrees ",sharp," ",soft

block shadows:
  proc flag(opacity,diameter:float32):Image =
    var s = receiver(Tick(0))
    s.light.sun = sunlight(worldDirection(0.4,0,1),white,degrees(diameter))
    assembly s.art,root():
      part "flag",card,matte.coated(opacity),moveBy(2.4,0,1)
    render(s.art,17,3,s.light,512,3,true)
  let clear = flag(0,0.5)
  let sharp = flag(1,0.5)
  let soft = flag(1,12)
  let half = flag(0.5,0.5)
  const i = 25
  doAssert sharp.rgba[i+2][0]==0 and sharp.rgba[i-2][0]>0.1
  doAssert soft.rgba[i+2][0]>0.01 and soft.rgba[i-2][0]<sharp.rgba[i-2][0]*0.94
  doAssert abs(half.rgba[i+2][0]/clear.rgba[i+2][0]-0.5)<0.0001
  echo "PASS penumbra and partial visibility"

block bounce:
  var s = receiver(Tick(0))
  s.light.environment = sky
  doAssert render(s.art,1,1,s.light,16,1,true).rgba[0][0]==0
  s.light.illuminate(default(Sun),sky,1)
  let color = render(s.art,1,1,s.light,1024,1,true).rgba[0]
  doAssert color[2]>0.55 and color[2]<0.7 and color[0]*4==color[2]
  assembly s.art,root():
    part "red",card,enamel(vec3(0.94,0.009,0.009),0,0.9),
        moveBy(-0.52,0,1.03)*yaw(radians(Turn/4))*stretch(0.5,1,1)
  s.light = meshLights(0)
  s.light.sun = sunlight(worldDirection(0.8,0,1),white,degrees(1))
  let a = render(s.art,3,3,s.light,1024,1,true).rgba[4]
  s.light.diffuseBounces = 1
  let b = render(s.art,3,3,s.light,1024,1,true).rgba[4]
  doAssert b[0]>a[0]+0.015 and b[0]-a[0]>8*(b[1]-a[1])
  echo "PASS environment on escape, red wall direct ",a[0]," with one bounce ",b[0]

block validation:
  var s = receiver(Tick(0))
  rejects: discard sunlight(normal,white,degrees(0))
  rejects: discard sunlight(normal,vec3(-1,1,1),degrees(0.5))
  rejects: discard sunlight(worldDirection(0,0,0),white,degrees(1))
  rejects: s.light.illuminate(default(Sun),nil,2)
  rejects: s.light.illuminate(default(Sun),sky,0)
  static: doAssert not compiles(sunlight(worldPoint(0,0,1),white,degrees(1)))
  s.light = atelier()
  s.light.sun = sunlight(normal,white,degrees(1))
  rejects: discard render(s.art,1,1,s.light)
  echo "PASS units and invalid configuration"

block integration:
  proc moving(t:Tick):Exposure =
    result = receiver(t)
    if int64(t)<0:
      result.art.pieces[0].finish = enamel(vec3(1,0,0),0,1)
    else:
      result.art.pieces[0].finish = enamel(vec3(0,1,0),0,1)
    result.light.illuminate(default(Sun),sky,1)
    result.photograph(lens(50,24,2),metres(3))
  var calls = 0
  let inspect:LinearFinish = proc(image:var Image,g:Guides) =
    inc calls
    doAssert g.albedo[40]==vec3(0.5,0.5,0)
    doAssert g.normal[40]==vec3(0,0,1)
  let cfg = take(9,4,3,2,height=9)
  let guided = expose(moving,0,cfg,true,inspect)
  let plain = expose(moving,0,cfg,true)
  doAssert calls==1 and guided.image.rgba==plain.image.rgba
  echo "PASS guides cover both shutter samples without changing the image"

for morning in [false,true]:
  let old:Composition = if morning: officeShot else: coda
  let frame = if morning: 121 else: 60
  let before = expose(old,frame,take(192,1,1,height=80),true)
  let shot = litOffice(morning)
  var once = expose(shot,frame,take(192,3,1,height=80),true)
  let many = expose(shot,frame,take(192,3,5,height=80),true)
  doAssert once.image.rgba==many.image.rgba and once.image.rgba!=before.image.rgba
  doAssert once.image.depthM==before.image.depthM and once.image.labels==before.image.labels
  doAssert once.faces==before.faces and once.names.len==before.names.len
  for i,id in once.names: doAssert string(id)==string(before.names[i])
  when defined(checkOidn):
    let clean = expose(shot,frame,take(192,3,3,height=80),true,denoise.denoise)
    doAssert clean.image.labels==before.image.labels and clean.image.depthM==before.image.depthM
    doAssert clean.image.rgba!=once.image.rgba
    for c in clean.image.rgba:
      doAssert c[3]==1 and isFinite(c)
    rejects: once.image.denoise(default(Guides))
  echo "PASS original staging, depth, IDs, worker repeatability at frame ",frame

block continuity:
  for frame in [0,121]:
    let time = Tick(frame*2000) # 48 kHz clock at 24 fps
    let original = officeShot(time).light
    let relit = litOffice(true)(time).light
    doAssert original.air != default(Atmosphere)
    doAssert relit.air == original.air
    doAssert relit.filterRay == original.filterRay
    doAssert relit.aperture == original.aperture and relit.focus == original.focus
  echo "PASS relighting keeps steam, celebration, glazing and focus"

block metering:
  proc lit(t:Tick):Exposure =
    result = receiver(t)
    result.light.sun = sunlight(normal,white,degrees(0.5))
    assembly result.art,root():
      part "matte2",card,matte,moveBy(10,0,0)
  let cfg = take(5,16,2,height=5)
  let readings = lit.meter(0,cfg,["/","/matte","/matte2"],0.18)
  let r = readings[1]
  doAssert r.pixels==25 and r.clipped==25 and readings[0].median==r.median
  doAssert r.p10<=r.median and r.median<=r.p90 and readings[2].pixels==0
  doAssert abs(r.stopsTo(2*r.median)-1)<1e-5
  rejects: discard readings[2].stopsTo()
  rejects: discard lit.meter(0,cfg,["/matt"],1)
  echo "PASS metering by path, sensor clipping and one-stop gain"
