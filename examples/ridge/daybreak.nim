## A windward cirque at sunrise. Coordinates in metres from the animal.
import std/math
import sculpt/[cinema,alpine]

const dawnKey = AlpineLight(sun:unit(vec3(-0.72,0.34,-0.66)),
  irradiance:vec3(12.8,9.83,6.92),sky:vec3(0.66,0.96,1.21),snowline:274)
var lighting:AlpineLight
let key=addr lighting
let mountainAir=valleyAir(-60,483,vec3(0.000062,0.000080,0.000095),vec3(0.69,0.812,0.92))
var activeAir:ValleyAir
let layer=addr activeAir
var ranges:Massif
let land=addr ranges
var stratus,cumulus:LightGrid
let low=addr stratus
let high=addr cumulus

func cirque(x,d:float32):float32 =
  let p=vec3(x,0,d)
  let a=fbm3(p*0.0013,5,410)
  let b=fbm3(p*0.0018,4,114)
  let r=d+145*a
  let w=x-0.295*d+136*b
  func ridge(dx,dz,k,slope,top:float32):float32 =
    top-sqrt(dx*dx+k*dz*dz)*slope
  let top=max(max(ridge(w+200,r-5080,0.8,0.764,1010),ridge(w+1640,r-5850,1.36,0.61,548)),
              max(ridge(w-1140,r-6160,1.42,0.65,583),ridge(w-2130,r-5200,1.16,0.75,670)))
  let flanks=max(ridge(w-1460,r-3180,0.59,0.49,381),ridge(w+1540,r-3630,0.78,0.43,186))
  let shoulder=max(ridge(w-873,r-1680,0.34,0.52,11),ridge(w+830,r-1870,0.84,0.47,-116))
  let detail=ridged3(vec3(w*0.002,a*0.76,d*0.0017),7,54,2.07,0.53)
  max(top,max(flanks,shoulder))+a*88+86*b+(detail-0.61)*179+
    32*fbm3(p*0.009,5,623)+9*fbm3(p*0.043,3,28)

func scrub(p,n,rock:Vec3):Vec3 {.raises:[].} =
  let canopy=fbm3(p*0.013,4,131)
  let lichen=fbm3(p*0.056,3,423)
  let grass=lerp(vec3(0.039,0.052,0.021),vec3(0.114,0.121,0.053),saturate(0.4+canopy+0.35*lichen))
  let mask=ease(0.47,0.82,n[1]+0.36*canopy+0.19*lichen)*ease(261,-138,p[1]+87*canopy)
  lerp(rock*(0.62+0.23*lichen),grass,mask)

func bank(p:Point[World],t:Tick):float32 =
  let u=p.rawVec3
  let bias=fbm3(u*0.0011,3,481)
  let q=vec3(p.x*0.0018,p.y*0.0083,p.z*0.0029)
  let v=(p.y-89-176*bias)/108
  ease(0.075,0.46,fbm3(q,6,311,2.07,0.61)+bias*0.27-0.244*v*v)

func highCloud(p:Point[World],t:Tick):float32 =
  let u=vec3(p.x*0.00085,p.y*0.00138,p.z*0.0014)
  let flow=fbm3(u,4,137)
  let q=u+vec3(flow*0.89,flow*0.49,0)
  ease(0.187,0.553,fbm3(q,6,170,2.12,0.59)+0.39*flow)*ease(410,1420,p.y)*ease(3460,2460,p.y)

func westPass(x,d:float32):float32 =
  # Extend the valley around the western side of the market for reverse angles.
  let p=vec3(x,0,d)
  let a=fbm3(p*0.0012,5,921)
  let b=fbm3(p*0.0019,5,212)
  let w=x+164*a+0.39*d
  let r=d+186*b
  func crag(dx,dz,h,k:float32):float32=h-k*sqrt(dx*dx+0.83*dz*dz)
  let high=max(crag(w+2380,r-3970,830,0.695),crag(w+3360,r-2760,652,0.55))
  let near=max(crag(w+1860,r-2220,213,0.58),crag(w+2640,r-1380,48,0.59))
  max(cirque(x,d),max(high,near)+93*a+78*b+
    156*(ridged3(p*0.0019,7,403,2.07,0.53)-0.64)+26*fbm3(p*0.011,4,967))

proc prepareDawn*(width=1200,clear=false,sunAxis=dawnKey.sun,west=false) =
  lighting=dawnKey
  if sunAxis!=dawnKey.sun:lighting.sun=unit(sunAxis)
  activeAir=if clear:default(ValleyAir) else:mountainAir
  if west:
    let extra=width*54 div 100
    let spacing=7800'f32/width.float32
    ranges=carveRange(-2220-extra.float32*spacing,456,spacing,width+extra,width*9 div 10,westPass,4,0.109)
  else:
    ranges=carveRange(-2220,456,7800'f32/width.float32,width,width*9 div 10,cirque,4,0.109)
  stratus=mist(worldPoint(-3200,-265,-4530),worldPoint(3700,450,-1830),
    0.0017,vec3(0.57,0.74,0.97),[404,69,106],metres(81),modulation=bank).bake(nil,Tick(0))
  stratus.lightFromSun(Direction[World](key.sun),vec3(1.46,1.32,1.01))
  cumulus=mist(worldPoint(-6000,400,-11200),worldPoint(6500,3500,-6700),
    0.0011,vec3(0.73,0.9,1.07),[402,117,98],metres(130),modulation=highCloud).bake(nil,Tick(0))
  cumulus.lightFromSun(Direction[World](key.sun),vec3(2.67,2.47,2.02))

proc sky(eye:Point[World],ray:Direction[World],t:Tick):Vec3 {.gcsafe,raises:[].} =
  let v=ray.rawVec3
  let h=land.probe(eye.rawVec3,v)
  let seconds=int64(t).float32/48000
  if h.piece>=0:
    result=layer[].throughValley(land.slopeLight(h,key[],scrub),eye.y,h.pos[1],h.dist)
  else:
    result=lerp(vec3(1.16,1.24,1.34),vec3(0.121,0.327,0.557),ease(-0.082,0.318,v[1]))
    let cloud=high[].integrate(eye.rawVec3-vec3(14,0,1)*seconds,v,0,18000)
    result=result*cloud.transmission+cloud.radiance
  let fog=low[].integrate(eye.rawVec3-vec3(12,0,-1.5)*seconds,v,0,if h.piece>=0:h.dist else:18000'f32)
  result=result*fog.transmission+fog.radiance

proc sunrise*(studio:var Studio) =
  studio.illuminate(sunlight(Direction[World](key.sun),key.irradiance,degrees(0.97)),sky,1)
  studio.exposure=1.01
  studio.film=fmAgXPunchy
  studio.vignette=0.24
  studio.halation=0.046
  studio.bloom=0.022
