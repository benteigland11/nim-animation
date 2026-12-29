## Kestrel. A folded inspection pod on a test stand.
import sculpt/rigid

const
  frameCount* = 168
  forward=vec3(0,0,1)
  podRig* = rigidPlan(Tick(frameCount*2000),r):
    r.rigidBox("core",vec3(0,0.197,0),vec3(0.182,0.216,0.146))
    r.rigidBox("sensor",vec3(0,0.246,-0.123),vec3(0.152,0.096,0.079),0.21)
    r.hingeAt("core","sensor",vec3(0,0.308,-0.106),vec3(1,0,0))
    mirroredRig(side):
      let wing=side.sided("wing")
      r.panel(side,"core","wing",vec3(0.116,0.194,0),vec3(0.032,0.193,0.135),
        vec3(0.116,0.296,0),forward,0.13)
      r.panel(side,wing,"tip",vec3(0.157,0.182,0),vec3(0.029,0.164,0.117),
        vec3(0.1365,0.095,0),forward,0.064)
      r.panel(side,"core","guard",vec3(0.047,0.198,0.103),vec3(0.088,0.211,0.029),
        vec3(0.091,0.093,0.103),forward,0.085)
      r.driveHinge(side.sided("guard"),Tick(14400),Tick(48000),-148,1.5)
      r.driveHinge(wing,Tick(40800),Tick(91200),111,2.8)
      r.driveHinge(side.sided("tip"),Tick(68400),Tick(112800),-154,1.1)
      r.driveHinge(wing,Tick(141600),Tick(163200),96,2.8)
      r.driveHinge(wing,Tick(194400),Tick(237600),111,2.8)
      r.driveHinge(side.sided("tip"),Tick(218400),Tick(262800),0,1.1)
      r.driveHinge(wing,Tick(242400),Tick(292800),0,2.8)
      r.driveHinge(side.sided("guard"),Tick(280800),Tick(316800),0,1.5)
    r.driveHinge("sensor",Tick(84000),Tick(129600),172,1.8)
    r.driveHinge("sensor",Tick(196800),Tick(236400),0,1.8)

when isMainModule:
  import std/os
  podRig.writePlan(paramStr(1))
