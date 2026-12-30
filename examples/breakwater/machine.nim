## Breakwater. Each chain is baked about its bearing, before the ground solve.
from ../transformers/cast_strength import Machine, physicalModel
const rescueStrength* = physicalModel(Machine.breakwater)
import sculpt/rigid
const
  frameCount* = 252
  axle = vec3(1,0,0)
  total* = Tick(frameCount*2000)

func slew(r:var Recipe,name:string,a,b:int,degrees,torque:float32) =
  r.driveHinge(name,Tick(a*2000),Tick(b*2000),degrees,torque,frequency=36)

const machine* = rigidPlan(total,r):
  r.rigidBox("keel",vec3(0,0,0),vec3(0.58,0.54,0.55))
  r.rigidBox("boom",vec3(0,0,0.85),vec3(0.34,0.34,1.40),160)
  r.hingeAt("keel","boom",vec3(0,0,0),axle)
  r.slew("boom",63,87,-13,16000)
  r.slew("boom",89,126,-96,16000)
  r.slew("boom",126,145,-81,16000)
  r.slew("boom",145,165,-88,16000)
  r.slew("boom",181,206,-79,16000)
  r.slew("boom",208,239,-87,16000)
  mirroredRig(s):
    let hip=s.sided("femur")
    let knee=s.sided("shin")
    let shoulder=s.sided("arm")
    let elbow=s.sided("gauntlet")
    let delay=if s==port:0 else:4
    r.panel(s,"keel","femur",vec3(0.72,0,-0.81),vec3(0.46,0.45,1.46),
      vec3(0.72,0,0),axle,142)
    r.panel(s,hip,"shin",vec3(0.72,0,-2.39),vec3(0.48,0.48,1.32),
      vec3(0.72,0,-1.62),axle,148)
    r.slew(hip,79,120,-114,48000)
    r.slew(knee,79,120,50,24000)
    r.slew(hip,120,144,-96,48000)
    r.slew(knee,120,144,16,24000)
    r.slew(hip,144,155,-103,48000)
    r.slew(knee,144,155,26,24000)
    r.slew(hip,155,177,-99,48000)
    r.slew(knee,155,177,20,24000)
    # An independent pair of trunnions on the elevating cab.
    r.panel(s,"keel","arm",vec3(1.65,0,0.91),vec3(0.39,0.42,1.08),
      vec3(1.65,0,1.56),axle,115)
    r.panel(s,shoulder,"gauntlet",vec3(1.65,0,-0.33),vec3(0.38,0.38,1.0),
      vec3(1.65,0,0.26),axle,86)
    r.slew(shoulder,65+delay,110+delay,-61,20000)
    r.slew(elbow,70+delay,105+delay,-65,12000)
    r.slew(shoulder,110+delay,135+delay,-76,20000)
    r.slew(elbow,109+delay,136+delay,-25,12000)
    r.slew(shoulder,137+delay,159+delay,-54,20000)
    r.slew(elbow,139+delay,160+delay,-41,12000)
    r.slew(shoulder,162+delay,196+delay,if s==port: -83 else: -56,20000)
    r.slew(elbow,165+delay,200+delay,if s==port: -59 else: -26,12000)
    r.slew(shoulder,200+delay,240+delay,-75,20000)
    r.slew(elbow,200+delay,241+delay,-35,12000)
when isMainModule:
  import std/os
  machine.writePlan(paramStr(1))
