## Sunset straight down the avenue. The sun sits between the towers behind
## Breakwater, so every body facing us is a silhouette with a burning edge.
import std/math
import sculpt/compose
from sculpt/surface import fbm3,smoothstep

const
  sunward* = unit(vec3(0.05,0.62,-1))
  ember = vec3(3.1,1.42,0.52)
  rose = vec3(0.92,0.60,0.56)
  high = vec3(0.17,0.29,0.56)

proc duskSky(eye:Point[World],ray:Direction[World],tick:Tick):Vec3 {.nimcall,gcsafe,raises:[].} =
  let d=ray.rawVec3
  let h=d[1]
  if h<0:return lerp(vec3(0.62,0.40,0.30),vec3(0.07,0.075,0.09),smoothstep(0,0.09,-h))
  let a=max(0'f32,dot(d,sunward))
  let west=smoothstep(-0.55,0.95,-d[2])
  let low=lerp(rose,ember,west*west)
  let clear=lerp(high,low,exp(-h*(5.4'f32-1.9'f32*west)))
  let p=(d+eye.rawVec3*(1'f32/5200))*(1.5'f32/(h+0.17'f32))
  let veil=smoothstep(0.02,0.42,fbm3(vec3(p[0]*0.7,p[1]*1.3,p[2]*2.4),5,57))
  let lit=lerp(vec3(0.95,0.52,0.47),vec3(3.6,1.62,0.66),pow(a,3))
  lerp(clear,lit,veil*0.62*smoothstep(0.04,0.3,h))+vec3(1.0,0.60,0.27)*(1.5*pow(a,7)+4.2*pow(a,44))

proc duskAvenue*():SceneLook =
  var day=defaultEnvClimate()
  day.sunDir=sunward
  day.sunColor=vec3(17.5,9.1,3.9)
  day.sunDiameterDeg=1.1
  day.sunKelvin=3500
  day.skyHorizon=rose
  day.skyZenith=high
  day.bounces=3
  day.film=fmAgX
  day.exposure=1.75
  day.bloom=0.052
  day.halation=0.012
  day.grain=0
  day.vignette=0.16
  day.contactRange=0.72
  day.extinction=vec3(0.0021,0.0026,0.0034)
  day.hazeStart=14
  SceneLook(name:"Dusk avenue",climate:checkedClimate(day),sky:duskSky)

proc towerGlint*(a:var Sculpture) =
  ## The glass tower across the junction throws the sunset back at the fight.
  ## This is the key light on every face turned to camera. It stays out of frame.
  let at=vec3(40.6,21,25)
  let to=unit(vec3(0,3.5,9)-at)
  let site=root().child("glint",moveBy(at[0],at[1],at[2])*yaw(radians(arctan2(to[0],to[2])))*
    pitch(radians(-arcsin(to[1]))))
  a.lightPanel(site,"west_face",metres(24),metres(27),vec3(20,12.6,7.0))
