## Secondary action. Emit from the contact at birth, independent of the camera.
import std/math
import sculpt/[effects,motion]
import ./foundry
let
  bead=ball(1,6,4)
  water=enamel(vec3(0.34,0.49,0.65),0.59,0.12,glow=vec3(0.025,0.041,0.049),coat=0.81)

proc runoff*(e:var Exposure,motion:RigidTake,p:Deployment,f:float32)=
  for side in RigSide:
    let s=signOf(side)
    if f>=72 and f<=93:
      let origin=motion.deploy(Tick(72*2000))
      let start=origin.pos(origin.sides[side].wheels[0])+vec3(s*0.09,0.24,0.22)
      e.sparks("lock" & $side,Beat(name:"catch",tick:Tick(72*2000)),
        proc(age:Seconds):Point[World]=Point[World](start),seconds(0.14),
        vec3(10,3.8,0.71),velocity=vec3(s*2.65,1.41,0.43),spread=2.7,
        life=seconds(0.51),radius=metres(0.006),count=62)
    if f>=118 and f<136:
      let stance=motion.deploy(Tick(119*2000))
      let contact=stance.pos(stance.sides[side].foot)
      let start=vec3(contact[0]+s*0.512,0.045,contact[2]+0.64)
      e.sparks("shoe" & $side,Beat(name:"skid",tick:Tick(118*2000)),
        proc(age:Seconds):Point[World]=Point[World](start),seconds(0.13),
        vec3(9.1,3.4,0.47),velocity=vec3(s*3.14,1.8,1.56),spread=1.53,
        life=seconds(0.39),radius=metres(0.008),count=43)
    let touch=int64(outrigger.touch).float32/2000
    let brace=f>=touch and f<touch+14
    if f>60 and f<181 and not brace:continue
    let splash=f>=181 or brace
    if splash and side==port:continue
    let n=if brace:245 elif splash:390 else:176
    let frame=if brace:touch elif splash:196'f32 else:f
    let source=if splash and not brace:motion.deploy(Tick(197*2000)) else:p
    let center=if brace:outrigger.mark+vec3(0.19,0,0.03) else:source.pos(source.sides[side].foot)
    let mount=root().child("spray" & $side,moveBy(0,0,0))
    for i in 0..<n:
      let item=variation(765'u32,i)
      let t=if splash:(f-frame)/24-item.draw(1,0,0.065) else:
        (f/24+item.draw(1,0,0.5)) mod 0.50
      if t<0 or t>0.58:continue
      let rise=item.draw(2,0.62,if brace:2.34 elif splash:3.75 else:2.05)
      let gain=if splash:1'f32 else:1-phase(f,16,60)
      let y=0.016+t*(gain*rise-4.905*t)
      if y<0.012:continue
      let theta=item.draw(3,0,Turn)
      let v=item.draw(4,0.9,4.6)
      let x=if brace:center[0]+cos(theta)*(0.49+v*t) elif splash:center[0]+cos(theta)*(0.46+v*t) else:s*(1.65+v*0.54*t)
      let z=if brace:center[2]+sin(theta)*(0.28+v*t) elif splash:center[2]+0.3+sin(theta)*(0.61+v*t) else:
        road(f-t*24)+(if i mod 2==0:1.66'f32 else: -2.94)-1.53*t
      let r=item.draw(5,0.003,0.014)
      e.art.part(mount,bead,water,moveBy(x,y,z)*rz(s*57)*stretch(r,r*2.22,r))
