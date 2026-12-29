## Cache kilometre-scale relief separately from a changing near-field set.
## All distances are metres. +Y is up. The grid extends away along -Z.
import std/math
import ./surface, ./trace
import ../../cg/modeling_drainage_incision_nim/src/drainage_incision_lib
from ../../cg/modeling_height_haze_nim/src/height_haze_lib import columnLength
export surface

type
  Massif* = object
    terrain: WorldMesh
  Uplift* = proc(x,depth:float32):float32 {.closure.}
  AlpineLight* = object
    sun*, irradiance*, sky*, haze*: Vec3
    snowline*, extinction*: float32

proc close*(m:var Massif) = m.terrain.close()
proc `=copy`(dst:var Massif,src:Massif) {.error: "A massif owns an Embree scene. Pass by reference.".}
proc `=destroy`(m:var Massif) =
  m.close()
  `=destroy`(m.terrain)

proc carveRange*(x0,depth0,spacing:float32, nx,nz:int, relief:Uplift,
                 steps=5, incision=0.42'f32):Massif =
  ## nx and nz count cells. Each step rebuilds the downhill flow graph.
  if nx notin 1..65536 or nz notin 1..65536 or (nx+1)*(nz+1)>2_000_000 or
      relief==nil or steps<0 or not (isFinite(spacing) and spacing>0 and
      isFinite(incision) and incision>=0 and isFinite(x0) and isFinite(depth0)):
    raise newException(ValueError,"Invalid mountain grid")
  let w = nx+1
  var h = newSeq[float32](w*(nz+1))
  for j in 0..nz:
    for i in 0..nx:
      h[j*w+i] = relief(x0+i.float32*spacing,depth0+j.float32*spacing)
  for iteration in 0..<steps:
    var g = incise(h,w,incision)
    h = move(g.elevation)
  let mesh = patch(nx,nz,proc(u,v:float32):Point[Local] =
    let i = int(round(u*nx.float32))
    let j = int(round(v*nz.float32))
    localPoint(x0+i.float32*spacing,h[j*w+i],-depth0-j.float32*spacing))
  var art:Sculpture
  art.put(root(),"mountains",mesh,enamel(vec3(1,1,1)))
  result.terrain = art.build()

proc probe*(m:ptr Massif, origin, direction:Vec3): Hit {.raises:[].} =
  ## Unit length direction. The distance is measured along the ray.
  try: result = trace(addr m.terrain,origin,direction,0.01,1.0e6)
  except ValueError: result = Hit(piece: -1)

func airlight*(surface, haze:Vec3, opticalDepth:float32):Vec3 =
  lerp(haze,surface,exp(-max(opticalDepth,0'f32)))

type ValleyAir* = object
  base,scale:float32
  extinction,source:Vec3

func valleyAir*(base,scale:float32,extinction,source:Vec3):ValleyAir =
  ## Base elevation and exponential scale in metres, RGB extinction per metre,
  ## linear in-scattered radiance at infinite optical depth.
  if not isFinite(base) or not isFinite(scale) or scale<=0 or
      not isFinite(extinction) or not isFinite(source):
    raise newException(ValueError,"Invalid valley air")
  for k in 0..2:
    if extinction[k]<0 or source[k]<0:raise newException(ValueError,"Negative valley air")
  ValleyAir(base:base,scale:scale,extinction:extinction,source:source)

func throughValley*(air:ValleyAir, surface:Vec3, originY,endY,distance:float32):Vec3 {.raises:[].} =
  ## Apply once in linear space. Leave AlpineLight.extinction at zero.
  ## The default, unconfigured volume is vacuum.
  if air.scale==0:return surface
  var path:float32
  try:path=columnLength(distance,originY-air.base,endY-air.base,air.scale)
  except ValueError:return surface
  for k in 0..2:
    let direct=exp(-air.extinction[k]*path)
    result[k]=direct*surface[k]+(1-direct)*air.source[k]

type GroundCover* = proc(p,normal,rock:Vec3):Vec3 {.nimcall,gcsafe,raises:[].}

proc slopeLight*(m:ptr Massif, h:Hit, light:AlpineLight, cover:GroundCover=nil):Vec3 {.raises:[].} =
  ## Linear diffuse response with occlusion against the actual ridgeline.
  let p = h.pos
  let n = h.normal
  let seam = valueNoise3(p*0.057,42)
  let grit = valueNoise3(p*0.68,928)
  let layer = valueNoise3(vec3(p[0]*0.017,p[1]*0.112+p[0]*0.042+p[2]*0.022,p[2]*0.025),70)
  let talus = 0.74*valueNoise3(p*0.019,18) + layer*0.34
  let height = p[1] - light.snowline + talus*90 + seam*21
  let snow = smoothstep(-100,160,height)*smoothstep(0.48,0.67,
    n[1]+seam*0.13+grit*0.095+min(0.19'f32,height*0.00035))
  let rock = lerp(vec3(0.076,0.083,0.102),vec3(0.19,0.168,0.146),0.54+0.44*talus)
  let ice = lerp(vec3(0.6,0.73,0.94),vec3(0.98,0.975,0.96),0.5+0.4*seam)
  let ground=if cover==nil:rock else:cover(p,n,rock)
  let albedo = lerp(ground,ice,snow)*(0.93+0.19*seam+0.20*grit+0.18*layer)
  var cosSun = max(0'f32,dot(n,light.sun))
  if cosSun > 0 and (dot(h.geomNormal,light.sun)<=0 or
      blocked(addr m.terrain,p+h.geomNormal*0.05,light.sun,50000)): cosSun = 0
  let e = light.irradiance*cosSun+light.sky*max(0'f32,0.48+0.52*n[1])
  for k in 0..2: result[k] = albedo[k]*e[k]/PI.float32
  result = airlight(result,light.haze,h.dist*light.extinction)
