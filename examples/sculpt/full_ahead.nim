## Full Ahead. A motor, a guide and a controller determine the edit.
import std/math
import sculpt/[effects, breakup]
from ./passage import weather, margin, brine, rime
from ./answer import trawler
from ./telegraph import wheelhouse

type
  Crossing* = tuple[bay:Basin, trip:Transit]
  Angle = enum alongside, prow, escape, pullback, witness

func channel(d:Metres): Course = course(-13+d.toFloat32,0)
func orders*(t:Tick, s:RunningState):float32 =
  # Ramp the lever after a sustained stop. Hold the new setting until clear.
  if s.distance > metres(21) and s.throttle > 0.125: return max(0.26'f32,s.throttle-0.009'f32)
  if s.stoppedFor >= seconds(1.04) or s.throttle > 0.125:
    return min(1'f32,s.throttle+0.013'f32)
  0.125'f32

func idle*(t:Tick, s:RunningState):float32 = 0.125'f32

proc voyage*(control:Throttle = orders,strength=80000'f32):Crossing =
  let engine = motor(massKg=4600,maxThrustN=24000,dragAtOneMpsN=187.5,initialMps=4,control=control)
  result.bay = basin(weather(),worldPoint(-28,0,-18),465,289,metres(0.125),
                     metres(0.85),preroll=seconds(1.25))
  result.trip = result.bay.crossIce(channel,engine,metres(7.45),metres(2.47),metres(0.35),
    worldPoint(0,0,0),metres(14),metres(25),metres(0.17),17,31,seconds(8.25),
    resistanceJm3=strength,compression=metres(1.25),mask=margin,bubbles=1.23)

func twilight(eye:Point[World],ray:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let p = ray.rawVec3
  let u = p[0]
  let h = max(0'f32,p[1])
  let n = noise3(vec3(u*5,h*13,1.9))+0.45'f32*noise3(vec3(u*11,h*34,2.7))
  let glow = exp(-abs(u+0.39'f32)*3.2'f32)*exp(-h*8)
  let horizon = exp(-h*6)
  let clouds = 0.35'f32+0.71'f32*n
  let r = sqrt((u+0.385'f32)*(u+0.385'f32)+(h-0.182'f32)*(h-0.182'f32))
  let moon = ease(0.025,0.024,r)+0.068'f32*exp(-r*22)
  vec3(0.009,0.023,0.064)+vec3(0.09,0.19,0.28)*(clouds*horizon)+
    vec3(0.56,0.155,0.04)*(clouds*glow)+vec3(4.8,2.95,1.55)*moon

func shale(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q = p.position.rawVec3
  let a = noise3(q*1.23)
  let b = noise3(q*5.44)
  let y = q[1]+1.4'f32*a
  let snow = ease(2.1,4.7,y)*ease(0.25,0.79,p.normal.rawVec3[1]+0.36'f32*b)
  s.dye = vec3(0.028,0.054,0.077)+vec3(0.47,0.57,0.63)*snow
  s.emission = vec3(0.015,0.037,0.061)*(1+snow)

proc coast(offset:float32):Mesh =
  patch(380,42,proc(u,v:float32):Point[Local] =
    let x = (u-0.5'f32)*169
    let z = -22-20*v-offset*20
    let p = vec3(x,z,offset*11.6)
    let f = noise3(p*0.065)+0.42'f32*noise3(p*0.23)+0.21'f32*noise3(p*0.64)+0.09'f32*noise3(p*1.5)
    let height = (f*9.6'f32-3+offset*2)*sin(v*Turn*0.5'f32)-0.69'f32
    localPoint(x,height,z))

func steamExit(motion:Journey, at:Tick): Vent =
  let power = motion.at(at)
  let p = motion.position(at)
  let boat = weather().at(at).afloat(p.x,p.z,metres(7.45),metres(2.47),p.heading,metres(0.11))
  let stack = apply(boat,localPoint(-1.30,2.97,-0.32))
  let vibration = 0.92'f32+0.08'f32*sin(float32(int64(at))*0.00073'f32)
  Vent(source:Point[World](stack.rawVec3),velocity:vec3(0.38*power.speedMps,2.65+2.45*power.throttle,0),
       rate:vibration*(0.14'f32+0.91'f32*power.throttle))

proc filmEdit*(world:Crossing, comparison=false): Edit =
  let (bay,trip) = world
  let (ship,ice,motion) = trip
  observe cues,motion.states,p:
    firstLoad = p.iceLoadN > 1400
    stalled = sustained(seconds(0.19),p.speedMps <= 0.03)
    full = p.throttle > 0.97
    free = p.distance > metres(14.5)
  let ridge = coast(0)
  let farRidge = coast(1)

  proc outside(t:Tick,angle:Angle): Exposure =
    let time = float32(int64(t))/48000
    let sea = bay.at(t)
    let boat = ship.pose(sea,metres(0.11))
    let x = ship.at(t).x
    let state = motion.at(t)
    let boost = state.throttle
    var eye, target:Point[World]
    var fov = degrees(30)
    case angle
    of alongside:
      eye = worldPoint(x+5.1,2.12+0.23*time,16.4-1.22*time)
      target = worldPoint(x+1.33,2.18,0)
    of prow:
      let age = cues.firstLoad.beat.age(t).toFloat32
      eye = worldPoint(x+7.62,0.99+0.22*age,4.23+age*0.81)
      target = worldPoint(x+2.13,0.89,0.09)
      fov = degrees(29)
    of escape:
      let age = cues.full.beat.age(t).toFloat32
      eye = worldPoint(x-3.76+age*1.55,2.72+age*0.65,12.63)
      target = worldPoint(x+0.4,1.92,0)
      fov = degrees(33)
    of pullback:
      let age = cues.free.beat.age(t).toFloat32
      eye = worldPoint(9.7-1.75*age,9.4+3.57*age,12.6)
      target = worldPoint(1.57+age*4.7,0.34,0)
      fov = degrees(39)
    of witness:
      eye = worldPoint(2,19.4,12.4)
      target = worldPoint(2,0,0)
      fov = degrees(45)
    result = composeShot(t,eye,target,fov,far=metres(138))
    template light:untyped = result.light
    light.environment = twilight
    light.keyDir = unit(vec3(0.65,0.66,0.51))
    light.key = vec3(0.10,0.19,0.29)
    light.fill = vec3(0.088,0.14,0.26)
    light.rimDir = unit(vec3(-0.41,0.26,-0.86))
    light.rim = vec3(0.67,0.75,0.86)
    light.vignette = 0.46
    light.bloom = 0.136
    light.shadeReflections = true
    light.extinction = vec3(0.018,0.024,0.027)
    light.hazeStart = if angle in {pullback,witness}: 34 else: 18
    light.air = mist(worldPoint(x-34,-1,-6),worldPoint(x+10,11,6),
                     (if angle in {pullback,witness}: 0.0 else: 0.016),
                     vec3(0.049,0.079,0.114),[184,66,64],metres(0.27))
    light.air.plume(t,proc(born:Tick):Vent = steamExit(motion,born),metres(0.39),seconds(2.9),
                    wind=vec3(-2.91,0.84,-0.46),density=0.91,spread=0.78)
    let hull = root().child("practicals",boat)
    let cold = vec3(0.56,0.85,1)
    let housing = enamel(vec3(0.041,0.057,0.069))
    let arc = enamel(vec3(0,0,0),glow=cold*19)
    let bulb = ball(0.098,16,10)
    for j in 0..1:
      let z = 1.38'f32*j.float32-0.69'f32
      let lamp = apply(boat,localPoint(1.82,2.49,z))
      let aim = apply(boat,localPoint(6.5,0,1.8*z))
      light.air.spotlight(Point[World](lamp.rawVec3),Point[World](aim.rawVec3),
                          cold*(87+56*boost),degrees(18),0.49,metres(0.24))
      assembly result.art,hull:
        group "beacon" & $j,moveBy(1.73,2.51,z):
          part "case",blockMesh(vec3(0.24,0.24,0.27),metres(0.042)),housing
          part "lens",bulb,arc,moveBy(0.13,-0.02,0)*stretch(0.39,1,1)
    let cabin = apply(boat,localPoint(0.19,1.77,1.25))
    light.air.pointLight(Point[World](cabin.rawVec3),vec3(3.3,1.05,0.18),metres(0.55))
    let surface = enamel(vec3(0.012,0.046,0.082)).coated(shader=brine)
    let frozen = enamel(vec3(0.34,0.52,0.59),metal=0.06).coated(shader=rime)
    let rock = enamel(vec3(0.035,0.061,0.085),metal=0.04,roughness=0.77).coated(shader=shale)
    let mesh = sea.waterMesh(metres(16),metres(-54),metres(63),metres(134),591,384)
    assembly result.art,root():
      part "sea",mesh,surface
      part "coast",ridge,rock
      part "islands",farRidge,rock
    result.art.floatSheet("pack",ice,sea,frozen)
    result.art.trawler(boat,0.35+boost*0.46,true)
    result.art.spray("spray",ice,sea,33)
    result.art.splinters("chips",ice,sea,frozen)

  proc start(t:Tick):Exposure = outside(t,alongside)
  proc bow(t:Tick):Exposure = outside(t,prow)
  proc lever(t:Tick):Exposure = wheelhouse(t,motion.at(t),cues.stalled.beat.age(t).toFloat32)
  proc fight(t:Tick):Exposure = outside(t,escape)
  proc wide(t:Tick):Exposure = outside(t,pullback)
  proc fixed(t:Tick):Exposure = outside(t,witness)
  if comparison: return edit(fixed)
  edit(start,cues.firstLoad.cut(bow),cues.stalled.cut(lever),cues.full.after(seconds(0.24)).cut(fight),
       cues.free.cut(wide))

when isMainModule: film(filmEdit(voyage()))
