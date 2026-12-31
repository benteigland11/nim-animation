## The same street at five times: everything about the light that is a number. `light.nim` hangs
## it. `LIGHT=evening` picks one in a development build, `-d:hour=evening` in a finished one.
import std/os
import sculpt/[compose,sandwake]

type
  Hour* {.pure.} = enum lowSun,day,evening,rain,night
  Light* = object
    name*:string
    sun*:Vec3            ## Toward it. The avenue runs along z, and they leave toward -z.
    glare*:Vec3          ## Its light.
    width*,kelvin*:float32
    round*:Vec3          ## Sky round the sun: added wide and tight.
    halo*:array[2,float32]
    low*,high*:Vec3      ## Sky at the roofs and overhead.
    cloud*,burning*:Vec3 ## Cloud with its back to us, and near the sun.
    cover*:float32
    floor*:Vec3          ## What the horizon looks like from under it.
    exposure*,bloom*:float32
    haze*:float32
    air*:AirLight
    silk*:Vec3           ## The big soft light on the lens side.
    fill*:float32        ## How much of it.
    gain*:Vec3           ## The print.
    contrast*,colour*:float32
    soak*:float32        ## Extra water on the road, 0 to 1.
    walls*:float32       ## How pale the buildings are, on top of the dirt.
    lamps*:float32       ## Street lamps against how they burn by day.
    rooms*:float32       ## Share of windows with somebody still at work.

const
  sunset=Light(name:"Underdog, low sun",sun:unit(vec3(0.05,0.44,-1)),glare:vec3(30,17.4,8.6),width:0.9,kelvin:3900,
    round:vec3(5.2,2.7,1.15),halo:[0.55'f32,0.9],low:vec3(0.62,0.80,1.02),high:vec3(0.26,0.42,0.66),
    cloud:vec3(0.42,0.49,0.58),burning:vec3(4.4,2.4,1.15),cover:0.75,floor:vec3(0.16,0.15,0.15),
    exposure:1.25,bloom:0.06,haze:0.0026,
    air:AirLight(shade:vec3(0.11,0.145,0.185),sunlit:vec3(3.0,1.70,0.84),
      smokeShade:vec3(0.24,0.26,0.29),smokeSunlit:vec3(3.0,1.75,0.88),focus:11),
    silk:vec3(4.6,5.5,6.7),fill:1,gain:vec3(1.05,1.0,0.93),contrast:1.08,colour:0.86,walls:1,lamps:1)
  skies*:array[Hour,Light]=[
    sunset,
    # Late morning. High hard sun down the avenue from behind the lens: all of the paint, short
    # black shadows, and real blue in the shade.
    Light(name:"Underdog, bright day",sun:unit(vec3(0.03,1.0,1)),glare:vec3(9.6,8.5,6.8),width:0.6,kelvin:5400,
      round:vec3(2.6,2.4,2.1),halo:[0.35'f32,0.8],low:vec3(2.1,2.65,3.3),high:vec3(0.50,1.10,2.2),
      cloud:vec3(3.0,3.15,3.35),burning:vec3(4.2,4.0,3.7),cover:0.55,floor:vec3(0.30,0.29,0.27),
      exposure:1.32,bloom:0.03,haze:0.0014,
      air:AirLight(shade:vec3(0.75,0.95,1.2),sunlit:vec3(1.0,0.92,0.78),
        smokeShade:vec3(0.62,0.60,0.56),smokeSunlit:vec3(1.7,1.5,1.2),focus:6),
      silk:vec3(6.0,5.8,5.4),fill:0.8,gain:vec3(1.03,1.0,0.96),contrast:1.06,colour:1.0,walls:1.9,lamps:1),
    # The low sun from behind the lens. All the paint and both faces burn against a deep blue sky.
    Light(name:"Underdog, evening sun",sun:unit(vec3(0.01,0.42,1)),glare:vec3(13,8.7,4.8),width:0.8,kelvin:4300,
      round:vec3(4.6,3.0,1.6),halo:[0.45'f32,0.9],low:vec3(0.27,0.38,0.52),high:vec3(0.12,0.17,0.24),
      cloud:vec3(0.13,0.18,0.24),burning:vec3(3.6,2.4,1.35),cover:0.95,floor:vec3(0.07,0.075,0.08),
      exposure:1.05,bloom:0.05,haze:0.0022,
      air:AirLight(shade:vec3(0.13,0.18,0.24),sunlit:vec3(2.2,1.5,0.85),
        smokeShade:vec3(0.50,0.42,0.32),smokeSunlit:vec3(1.8,1.2,0.7),focus:8),
      silk:vec3(4.4,5.4,6.8),fill:0.5,gain:vec3(1.04,1.0,0.95),contrast:1.12,colour:0.96,walls:1.5,soak:0.25,lamps:3),
    # It has just stopped. One soft sheet of grey, brightest where the street opens, and a road
    # that shows all of it again. Lamps, sparks and paint are the only colour.
    Light(name:"Underdog, after the rain",sun:unit(vec3(0.05,0.9,-1)),glare:vec3(1.3,1.4,1.5),width:1.2,kelvin:6500,
      round:vec3(1.5,1.6,1.7),halo:[0.9'f32,0.2],low:vec3(1.15,1.28,1.42),high:vec3(0.55,0.63,0.72),
      cloud:vec3(0.62,0.70,0.79),burning:vec3(1.7,1.8,1.9),cover:0.85,floor:vec3(0.20,0.21,0.22),
      exposure:1.45,bloom:0.055,haze:0.0042,
      air:AirLight(shade:vec3(0.40,0.45,0.50),sunlit:vec3(0.75,0.80,0.84),
        smokeShade:vec3(0.44,0.46,0.48),smokeSunlit:vec3(0.55,0.58,0.60),focus:4),
      silk:vec3(5.0,5.4,5.9),fill:1.0,gain:vec3(0.97,1.0,1.03),contrast:1.18,colour:0.88,walls:1.15,soak:0.8,lamps:4,rooms:0.10),
    # Moonlight as a film crew makes it, a cold hard light high up behind them, and under it the
    # street's own lamps.
    Light(name:"Underdog, night",sun:unit(vec3(0.12,0.75,-1)),glare:vec3(2.7,4.1,6.6),width:1.0,kelvin:7500,
      round:vec3(0.10,0.15,0.24),halo:[0.5'f32,0.4],low:vec3(0.050,0.058,0.080),high:vec3(0.010,0.016,0.032),
      cloud:vec3(0.050,0.047,0.052),burning:vec3(0.16,0.21,0.30),cover:0.7,floor:vec3(0.02,0.02,0.025),
      exposure:1.5,bloom:0.075,haze:0.0030,
      air:AirLight(shade:vec3(0.018,0.024,0.038),sunlit:vec3(0.10,0.15,0.24),
        smokeShade:vec3(0.085,0.080,0.080),smokeSunlit:vec3(0.20,0.28,0.42),focus:6),
      silk:vec3(6.2,4.6,3.0),fill:1.1,gain:vec3(1.0,1.0,1.02),contrast:1.08,colour:0.95,walls:1.2,soak:0.6,lamps:16,rooms:0.22)]

const hour {.strdefine.}=when defined(busy):"day" else:"lowSun" ## Each cut has its own.
func named(s:string):Hour =
  for h in Hour:
    if $h==s:return h
  raise newException(ValueError,"No light called " & s)
let chosen*:Hour=named(when defined(sculptDevelopment):getEnv("LIGHT",hour) else:hour)
