## A single sun and storm front in track coordinates. The same sky lights the
## cockpit, paints reflections in the clearcoat and sits behind the hills.
import std/math
import sculpt/compose
from sculpt/surface import fbm3

const
  azimuth {.intdefine.} = -119
  altitude {.intdefine.} = 24
  sun = sunFromAngles(azimuth,altitude)
  horizon = vec3(1.05,1.14,1.24)
  zenith = vec3(0.16,0.237,0.357)

proc trackSky(eye:Point[World], ray:Direction[World], tick:Tick):Vec3 {.nimcall,gcsafe,raises:[].} =
  let d=ray.rawVec3
  let h=d[1]
  if h<0:return lerp(vec3(0.41,0.42,0.45),vec3(0.035,0.039,0.043),smoothstep(0,0.11,-h))
  let a=max(0'f32,dot(d,sun))
  let view=lerp(zenith,horizon,exp(-h*5.8'f32))
  let p=(d+eye.rawVec3*(1'f32/2400))*(1.42'f32/(h+0.16'f32))
  let layer=fbm3(vec3(p[0],p[1]*2.5,p[2]*1.9),5,38)
  let bank=smoothstep(-0.15,0.16,layer)*smoothstep(0.025,0.22,h)
  let light=vec3(1.0,0.783,0.566)
  let haze=light*(0.46*a*a+1.05*pow(a,13)+4.4*pow(a,135))
  let silver=light*pow(a,6)*1.7
  let cloud=(vec3(0.98,1.026,1.12)+silver)*clamp(1-1.4*layer,0.28'f32,1.3'f32)
  lerp(view,cloud,bank)+haze*(1-0.6*bank)

proc trackLight*():SceneLook =
  var day=defaultEnvClimate()
  day.sunDir=sun
  day.sunColor=vec3(7.2,5.26,3.52)
  day.sunDiameterDeg=1.7
  day.sunKelvin=4480
  day.skyHorizon=horizon
  day.skyZenith=zenith
  day.bounces=3
  day.film=fmAgX
  day.exposure=1.04
  day.bloom=0.046
  day.halation=0.013
  day.grain=0
  day.vignette=0.225
  day.contactRange=0.72
  day.extinction=vec3(0.006,0.0068,0.0078)
  day.hazeStart=8.4
  SceneLook(name:"circuit",climate:checkedClimate(day),sky:trackSky)
