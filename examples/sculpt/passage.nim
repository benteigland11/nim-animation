## Through thin ice. A tracking shot and a high view share one water timeline.
import std/math
import sculpt/[effects, breakup]
from ./answer import trawler

score story:
  overhead = seconds(2.25)

func route*(t: Tick): Course =
  let x = -15'f32+float32(int64(t))*(5.6'f32/48000)
  course(x,1.1*sin(x*0.21),radians(-arctan(0.231*sin(x*0.21+Turn/4))).toDegrees)

func weather*(): Sea =
  result.swell(metres(8),metres(0.077),degrees(105))
  result.swell(metres(4.3),metres(0.063),degrees(50))
  for item in scatter(8,223):
    let l = item.draw(1,0.53,2.6)
    result.swell(metres(l),metres(0.006*l),degrees(item.draw(3,0,170)),radians(Turn*item.draw(4)))

func dawn(eye: Point[World],ray: Direction[World],t: Tick): Vec3 {.raises: [].} =
  let p = ray.rawVec3
  let sun = exp(-abs(p[0]+0.47'f32)*3.1'f32)
  let v = vec3(p[0]*3,p[1]*16,2.2)
  let n = noise3(v)*0.66'f32+noise3(v*2.4'f32)*0.34'f32
  let gradient = exp(-max(0'f32,p[1])*6)
  vec3(0.051,0.132,0.23)+vec3(0.47,0.35,0.2)*(gradient*(0.14'f32+n))+
    vec3(1.65,0.6,0.12)*(sun*gradient*(0.68'f32+n))

func brine*(p: ShadingPoint,s: var SurfaceResponse) {.raises: [].} =
  let q = p.position.rawVec3
  let elapsed = int64(p.tick).float32/48000
  let coord = vec3(q[0]-0.32*elapsed,q[2]-0.23*elapsed,0.61*elapsed)
  let a = noise3(coord*5)-0.5'f32
  let b = noise3(coord*11)-0.5'f32
  let c = noise3(coord*22)-0.5'f32
  let f = p.varying[0]*(0.62'f32+noise3(coord*1.54)*0.46'f32)
  let foam = ease(0.17,0.97,f*(0.96'f32+1.17'f32*a+0.74'f32*b+0.84'f32*c))
  let n = p.normal.rawVec3
  s.normal = Normal[World](n+vec3(a,0,b)*(0.21'f32+0.29'f32*foam))
  s.dye = s.dye+vec3(0.42,0.53,0.59)*foam
  s.emission = vec3(0.11,0.16,0.19)*foam
  s.roughness = 0.25'f32+0.48'f32*foam
  s.metal = 0.13'f32*(1-foam)

func rime*(p: ShadingPoint,s: var SurfaceResponse) {.raises: [].} =
  let q = p.varying
  let broad = noise3(q*1.41+vec3(13.2,0,0))
  let grain = noise3(q*26)
  let snow = ease(0.22,0.77,broad*0.52'f32+grain*0.31'f32+noise3(q*5.6)*0.17'f32)
  let cap = ease(0.2,0.8,abs(p.normal.rawVec3[1]))
  s.dye = vec3(0.073,0.25,0.29)+vec3(0.44,0.46,0.49)*(snow*cap)
  s.roughness = 0.14'f32+0.56'f32*snow
  s.coat = (1-snow)*0.64'f32

func margin*(x,z: float32): bool =
  let grain = noise3(vec3(x*1.05,z*1.05,17.3))
  let strength = 1-ease(2,6.4,abs(x-1.32*sin(z*0.73)))
  strength*ease(12.4,9.3,abs(z)) > 0.82*grain+0.04

proc crossing*(pilot: Pilot = route): tuple[bay: Basin, ship: Hull, ice: Breakup] =
  let bay = basin(weather(),worldPoint(-28,0,-20),449,321,metres(0.125),metres(0.85),preroll=seconds(0.94))
  let ship = bay.displace(pilot,metres(7.45),metres(2.47),metres(0.35),bubbles=1.23)
  let ice = bay.breakIce(ship,worldPoint(0,0,0),metres(14),metres(25),metres(0.17),17,31,seconds(7),mask=margin)

  (bay,ship,ice)

proc passage*(pilot: Pilot = route): Edit =
  let (bay,ship,ice) = crossing(pilot)
  proc view(t: Tick, high: bool): Exposure =
    let secs = int64(t).float32/48000
    let sea = bay.at(t)
    let track = ship.at(t)
    let boat = ship.pose(sea,metres(0.11))
    let sinceCut = secs-int64(story.overhead.tick).float32/48000
    let target = if high: worldPoint(0.27+0.38*sinceCut,0,0)
                 else: worldPoint(track.x+0.8,1.65,track.z)
    let eye = if high: worldPoint(-4.6+1.31*sinceCut,15.0+1.37*sinceCut,9.4-1.24*sinceCut)
              else: worldPoint(track.x+7.8-0.83*secs,4.43+0.48*secs,12.8)
    result = composeShot(t,eye,target,degrees(if high: 41 else: 33),far=metres(140))
    template light: untyped = result.light
    light.environment = dawn
    light.keyDir = unit(vec3(0.44,0.71,0.3))
    light.key = vec3(0.27,0.37,0.45)
    light.fill = vec3(0.27,0.49,0.61)
    light.rimDir = unit(vec3(-0.53,0.28,-0.78))
    light.rim = vec3(1.4,0.72,0.34)
    light.extinction = vec3(0.035,0.041,0.049)
    light.hazeStart = if high: 30 else: 14
    light.bloom = 0.082
    light.vignette = 0.45
    light.shadeReflections = true
    let surface = enamel(vec3(0.007,0.063,0.079)).coated(shader=brine)
    let frozen = enamel(vec3(0.34,0.52,0.59),metal=0.06).coated(shader=rime)
    let center = if high: 0'f32 else: -8'f32
    let mesh = if high: sea.waterMesh(metres(16),metres(-21),metres(40),metres(47),420,335)
               else: sea.waterMesh(metres(11),metres(-53),metres(37),metres(166),515,340,metres(center))
    assembly result.art,root():
      part "water",mesh,surface
    result.art.floatSheet("ice",ice,sea,frozen)
    result.art.trawler(boat,0.63,true)
    result.art.spray("spindrift",ice,sea,42)
    result.art.splinters("chips",ice,sea,frozen)
    let cabin = apply(boat,localPoint(0.27,1.89,1.19))
    light.air.pointLight(Point[World](cabin.rawVec3),vec3(2.4,0.6,0.15),metres(0.5))

  proc low(t: Tick): Exposure = view(t,false)
  proc aerial(t: Tick): Exposure = view(t,true)
  edit(low,story.overhead.cut(aerial))

when isMainModule: film(passage())
