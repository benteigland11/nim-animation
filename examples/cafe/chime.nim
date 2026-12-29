## Closing time. A single marble starts the entire machine.
import std/math
import sculpt/rigid

const
  tileCount* = 11
  frames* = 144
  duration* = Tick(frames*2000)

func ramp(r:var Recipe,name:string,x,y,run,fall:float32) =
  let angle=arctan2(fall,run)
  r.rigidBox(name,vec3(x+run/2-0.012*sin(angle),y-fall/2-0.012*cos(angle),0),
    vec3(hypot(run,fall),0.024,0.121),rotation=vec3(0,0,-angle))

const machine* = rigidPlan(duration,r):
  r.ramp("start",-1.03,0.083,0.53,0.083)
  r.rigidBox("deck",vec3(-0.1475,-0.012,0),vec3(0.705,0.024,0.121))
  r.ramp("chute",0.205,0,0.415,0.21)
  r.rigidBox("runout",vec3(0.87,-0.222,0),vec3(0.5,0.024,0.121))
  r.rigidBox("stop",vec3(1.11,-0.16,0),vec3(0.02,0.1,0.12))
  r.rigidBox("beam",vec3(0.864,0.115,0),vec3(0.046,0.028,0.2))
  r.rigidBall("starter",vec3(-0.97,0.107,0),0.032,0.145)
  for i in 0..<tileCount:
    r.rigidBox("key" & $i,vec3(-0.39+0.051*i.float32,0.05,0),
      vec3(0.018,0.10,0.048),mass=0.07,friction=0.65)
  r.rigidBall("striker",vec3(0.192,0.032,0),0.032,0.060,friction=0.15,rebound=0.6)
  r.rigidBox("gong",vec3(0.864,-0.129,0),vec3(0.016,0.146,0.146),mass=0.124,rebound=0.35)
  r.hingeAt("beam","gong",vec3(0.864,0.115,0),vec3(0,0,1))

when isMainModule:
  import std/os
  if paramCount()!=1:quit "chime PLAN.json"
  machine.writePlan(paramStr(1))
