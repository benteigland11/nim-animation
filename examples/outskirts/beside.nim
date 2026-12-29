## Act III. The first time in sixteen years they fall into step.
import std/math
import sculpt/[cinema,stride]
import ./basin, ./canopy, ./ridge, ./burn, ./walkers
when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise

const
  grade = -6.74'f32
  bearing = -0.38'f32
  solar = vec3(-0.213,0.099,-1)
  iron = enamel(vec3(0.044,0.048,0.046),0.68,0.49)
  stone = enamel(vec3(0.217,0.192,0.151),0,0.84)

func evening(p:Point[World],ray:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let d = ray.rawVec3
  const axis = unit(solar)
  let h = max(0'f32,d[1])
  let n = noise3(vec3(9*d[0],43*d[1],d[2]*3+secs(t)*0.01))
  let edge = exp(-13*h)
  let glow = exp(-length(d-axis)*6.3)
  vec3(0.157,0.215,0.302)*(1+0.43*n)+vec3(1,0.391,0.092)*
    (0.71*edge+glow*2.27)*(0.47+0.91*n)+vec3(1.6,0.76,0.24)*glow^6

func path(x,z:float32):Vec3 =
  vec3(x*cos(bearing)+z*sin(bearing),grade,46+z*cos(bearing)-x*sin(bearing))
func lane():Mount =
  root().child("promenade",moveBy(0,grade,46)*yaw(radians(bearing)))

func aggregate(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.position.rawVec3
  let x = q[0]*cos(bearing)-(q[2]-46)*sin(bearing)
  let a = noise3(q*1.1)
  let b = noise3(q*7.4)
  let grit = noise3(q*103)
  let c = noise3(q*57)
  let verge = ease(1,1.82,abs(x)+0.4*(b-0.5))
  s.dye = s.dye*(0.17+a*0.42+0.53*b+0.82*grit*grit)*(1-0.63*verge)
  s.normal = Normal[World](vec3((grit-0.5)*0.62,1,(c-0.5)*0.62))

proc trail(art:var Sculpture) =
  let track = lane()
  let ground = enamel(vec3(0.231,0.156,0.092),0,0.9).coated(shader=aggregate)
  let coping = blockMesh(vec3(0.31,0.18,0.893),metres(0.014))
  let post = revolve(@[(0.053'f32,0'f32),(0.053'f32,0.062'f32),(0.036'f32,0.072'f32),
    (0.028'f32,0.21'f32),(0.021'f32,0.88'f32),(0.038'f32,0.902'f32),
    (0.032'f32,0.936'f32),(0.027'f32,0.95'f32),(0.027'f32,1.02'f32)],12)
  assembly art,track:
    part "path",box,ground,fit(0,-0.63,-12,3.65,1.26,46)
    part "bank",box,stone,fit(6,-5,-13,16,9.94,48)
    repeatAlong "edge",2,i,moveBy((i.float32*2-1)*1.82,0,0):
      repeatAlong "kerb",47,k,moveBy(0,-0.043,7-k.float32*0.9):
        part "ashlar",coping,stone
    group "fence",moveBy(-1.84,0.04,0):
      repeatAlong "bay",23,i,moveBy(0,0,7-i.float32*1.8):
        part "iron",post,iron
        part "collar",box,iron,fit(0,0.98,0,0.089,0.046,0.094)
        repeatAlong "rod",2,j,moveBy(0,0.4+j.float32*0.29,-0.9):
          part "rail",box,iron,stretch(0.024,0.029,1.8)
      part "grip",sweep(proc(u:float32):Point[Local]=localPoint(0,1.02,7-41.4*u),0.034,1,12),iron

func progress*(t:Tick,corin:bool):float32 =
  let s = secs(t)
  s*0.945'f32+(if corin: 0.535'f32 else: 0.535'f32*ease(0.28,4.55,s))


# Garden and parapet dressing.
let
  fallen = patch(3,5,proc(u,v:float32):Point[Local]=
    localPoint((u-0.5)*(0.12+0.67*sin(Turn*0.5*v)),0.14*v*v+0.16*abs(u-0.5),v-0.5))
  litter = [vec3(0.259,0.029,0.01),vec3(0.314,0.089,0.014),vec3(0.138,0.085,0.017),
            vec3(0.377,0.151,0.028),vec3(0.126,0.027,0.006)]

func litGlass(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  s.emission = vec3(9.7,4.13,1.15)

proc verge(art:var Sculpture,t:Tick) =
  let garden = lane().child("garden",moveBy(0,0,0))
  let turf = enamel(vec3(0.094,0.103,0.021),0,0.91).coated(shader=aggregate)
  let base = revolve(@[(0.129'f32,0'f32),(0.129'f32,0.092'f32),(0.101'f32,0.114'f32),
    (0.096'f32,0.39'f32),(0.068'f32,0.47'f32),(0.047'f32,0.57'f32),
    (0.031'f32,2.76'f32),(0.082'f32,2.8'f32),(0.088'f32,2.87'f32)],16)
  let amber = enamel(coal).coated(shader=litGlass)
  let roof = revolve(@[(0.264'f32,0'f32),(0.267'f32,0.025'f32),(0.054'f32,0.177'f32),(0.03'f32,0.225'f32)],8)
  let lantern = revolve(@[(0.126'f32,0'f32),(0.186'f32,0.337'f32),(0.191'f32,0.389'f32)],8)
  assembly art,garden:
    part "yard",box,turf,fit(8,-0.124,-11,12,0.224,43)
    part "quad",box,turf,fit(1,-0.21,-35,26,0.36,17)
    repeatAlong "lamp",5,i,moveBy(2.24,0,-1-i.float32*7.3):
      part "shaft",base,iron
      part "skirt",box,iron,fit(0,2.88,0,0.269,0.066,0.269)
      part "flame",lantern,amber,moveBy(0,2.9,0)
      part "hood",roof,iron,moveBy(0,3.29,0)
      repeatAlong "stud",4,k,yaw(radians(k.float32*Turn/4)):
        part "stripe",box,iron,moveBy(0,3.1,0.154)*pitch(radians(0.16))*stretch(0.024,0.438,0.024)
  for i in scatter(1280,723):
    let z = i.draw(1,-19,3)
    let side = if i.index mod 2==0: 1'f32 else: -1'f32
    let x = side*(1.68-i.draw(2)^4*1.73)
    let r = i.draw(3,0.037,0.123)
    let leaf = enamel(litter[i.index mod litter.len]*i.draw(4,0.32,1.48),0,0.79)
    let puff = ease(1.72,3.77,secs(t)+z*0.14+i.draw(7))
    let gust = if i.index mod 11==0: 1'f32 else: 0'f32
    let hop = abs(sin(10*puff))*sin(Turn*puff*0.5)*gust
    let pose = moveBy(x-0.61*gust*puff,0.002+0.069*hop,z-0.81*puff*gust)*
      yaw(radians(i.draw(6)*Turn+gust*puff*7))*pitch(radians(hop*8))*stretch(r,r,r)
    assembly art,garden:
      part "leaf" & $i.index,fallen,leaf,pose
  for i in scatter(18,351):
    let x = i.draw(1,3.3,7.9)
    let z = 1.2-i.index.float32*1.79
    let p = path(x,z)
    art.crown("linden" & $i.index,p+vec3(0,i.draw(4,1.48,3.89),0),i.draw(5,1.77,3.52),743+i.index.uint32,t,14)
  for i in 0..4:
    let v = i.float32
    let p = path(-5.14-v*0.31,-2.7-6.6*v)
    art.crown("slope" & $i,p+vec3(0,if i==0:2.54'f32 else: -1.4'f32,0),2.54,uint32(124+i),t,20)

proc beside*(t:Tick):Exposure =
  let s = secs(t)
  let dolly = s*0.974
  let eye = path(0.31+0.29*ease(0,6,s),5.65-dolly)
  let target = path(-0.485,-0.62-dolly)
  result = composeShot(t,Point[World](eye+vec3(0,1.32,0)),
    Point[World](target+vec3(0,1.034,0)),far=metres(5400))
  result.photograph(lens(32,15,7.1),metres(5.4))
  template sky:untyped = result.light
  sky.illuminate(sunlight(Direction[World](solar),vec3(6.94,3.16,1.17),degrees(1.25)),evening,2)
  sky.extinction = vec3(0.00049,0.00063,0.00078)
  sky.hazeStart = 9
  sky.bloom = 0.078
  sky.exposure = 0.92
  sky.vignette = 0.41
  for i in 0..1:
    let light = path(2.24,-1-i.float32*7.3)+vec3(0,3.09,0)
    sky.air.pointLight(Point[World](light),vec3(6.48,2.79,1.01),metres(0.34))
  template art:untyped = result.art
  art.districts(quiet)
  art.testStand()
  art.commute(26-14.4*s,true)
  art.college(root().child("college",moveBy(26.5,-1.71,15)*yaw(radians(-0.65))*stretch(0.55,0.55,0.55)))
  art.trail()
  art.verge(t)
  for corin in [true,false]:
    let d = progress(t,corin)
    let x = if corin: -0.45'f32 else: 0.28'f32
    let stature = if corin: 1.037'f32 else: 0.979'f32
    let site = lane().child(if corin:"Corin" else:"Vale",moveBy(x,0,-d)*stretch(1,stature,1))
    let walk = walking(d,0.574,if corin:0.16'f32 else:0.318'f32)
    let glance = if corin: -0.12*ease(3.4,5.1,s) else: 0.47*(1-ease(0.43,2.31,s))+0.21*ease(4,5.6,s)
    art.actor(site,walk,corin,glance)

proc overlook*(t:Tick):Exposure =
  ## Second camera on the very same take, focused through the pair at the basin.
  result = beside(t)
  let spacing = progress(t,true)-progress(t,false)
  let eye = path(0.459+0.68*spacing,0.83-progress(t,false))+vec3(0,1.621,0)
  let axis = vec3(-0.074,0.067,-1)
  result.art.camera = composeShot(t,Point[World](eye),Point[World](eye+axis),
      near=metres(0.012),far=metres(5400)).art.camera
  result.photograph(lens(40,15,3.2),metres(130))

when isMainModule:
  let shot:Composition = if getEnv("OVERLOOK")=="1": overlook else: beside
  let a = commandLineParams()
  if a.len!=6: quit "beside out first end width samples workers",1
  let width = parseInt(a[3])
  let cfg = take(width,parseInt(a[4]),parseInt(a[5]),height=width*5 div 12)
  createDir(a[0])
  for frame in parseInt(a[1])..<parseInt(a[2]):
    let finish:LinearFinish = proc(image:var Image,g:Guides) =
      for c in image.rgba.mitems:
        for k in 0..2: c[k]=min(16'f32,c[k])
      image.denoise(g)
    let picture = expose(shot,frame,cfg,finish=finish)
    picture.writeFrame(a[0]/align($frame,4,'0'))
    echo frame," ",picture.faces," triangles"
