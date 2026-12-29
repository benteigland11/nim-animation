## Dawn stalls on the pass. Ground level is zero, along the XZ plane.
import std/math
import sculpt/[cinema,wicker,stride]
import ./produce, ./launch
from ./lane import sheaf,stone,clay
from ../outskirts/walkers import actor
from ../bell/bell import temple

let
  blockUnit=blockMesh(vec3(1,1,1),metres(0.033),1)
  timber=enamel(vec3(0.107,0.051,0.019),0,0.72).coated(shader=oak)
  paleWood=enamel(vec3(0.235,0.113,0.047),0,0.59).coated(shader=oak)
  rope=enamel(vec3(0.411,0.29,0.139),0,0.89,sheen=0.16)
  iron=enamel(vec3(0.052,0.049,0.045),0.68,0.51)
  rail* = sweep(proc(t:float32):Point[Local]=
    localPoint(poleStart+(poleEnd-poleStart)*t,poleHeight,0),poleRadius,1,36)
  pottery=revolve(@[(0'f32,0'f32),(0.067,0.002),(0.079,0.026),(0.104,0.1),
        (0.102,0.148),(0.082,0.188),(0.043,0.211),(0.044,0.231),(0.053,0.235),
        (0.051,0.25),(0.039,0.25),(0.037,0.214),(0.073,0.183),(0.09,0.137),
        (0.079,0.08),(0.056,0.023),(0,0.023)],48)
  crock=enamel(vec3(0.32,0.136,0.043),0,0.47,coat=0.115).coated(shader=clay)

proc board(s:var Sculpture,m:Mount,name:string,mat:Finish,x,y,z,w,h,d:float32) =
  s.put(m,name,blockUnit,mat,moveBy(x,y,z)*stretch(w,h,d))

proc trestle(s:var Sculpture,m:Mount,w,d,h:float32,top=true) =
  for i in 0..3:
    let x=(w*0.5-0.089)*float32(2*(i mod 2)-1)
    let z=(d*0.5-0.085)*float32(2*(i div 2)-1)
    s.board(m,"foot" & $i,timber,x,-h/2,z,0.083,h,0.085)
  for i in [-1,1]:
    s.board(m,"brace" & $i,timber,0,-0.119,(d/2-0.085)*i.float32,w-0.07,0.118,0.063)
  if top:
    for i in 0..5:
      let dz=d/6
      s.board(m,"board" & $i,paleWood,0,-0.033,(i.float32-2.5)*dz,w,0.066,dz-0.002)

proc rugs(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let a=p.u*Turn
  let v=p.v
  let w=abs((a*0.84)-round(a*0.84))
  let t=abs(v*5-round(v*5))
  let grain=valueNoise3(p.position.rawVec3*517,34)
  let dist=abs(w+t-0.37)
  let motif=dist<0.051 or dist>0.816 or w+t<0.104
  let band=v<0.077 or v>0.923 or abs(v-0.13)<0.012 or abs(v-0.87)<0.012
  if motif or band:s.dye=if dist<0.017:vec3(0.296,0.045,0.012) else:vec3(0.71,0.447,0.195)
  s.dye=s.dye*(0.76+0.54*grain)

proc bolt(s:var Sculpture,m:Mount,i:int,x,z,h:float32,dye:Vec3) =
  let mesh=patch(52,34,proc(u,v:float32):Point[Local]=
    let a=u*Turn
    let r=0.094+0.006*cos(4*a)+0.002*sin(v*13+a*7)
    localPoint(r*cos(a),h*v+0.006*sin(a*4),r*sin(a)),true)
  s.put(m,"bolt" & $i,mesh,enamel(dye,0,0.92,sheen=0.28).coated(shader=rugs),moveBy(x,0,z))
  for j in 0..6:
    s.put(m,"roll" & $i & "_" & $j,torus(0.022+0.011*j.float32,0.0058,32,6),rope,moveBy(x,h,z))

proc handcart(s:var Sculpture,m:Mount) =
  let green=enamel(vec3(0.036,0.147,0.117),0,0.8).coated(shader=oak)
  for i in 0..5:
    s.board(m,"slat" & $i,green,0,0.345+i.float32*0.092,0,1.62,0.089,0.69)
  for i in [-1,1]:
    let side=i.float32
    s.board(m,"edge" & $i,timber,side*0.725,0.579,0.36,0.069,0.587,0.046)
    let wheel=m.child("wheel" & $i,moveBy(0,0.386,side*0.433))
    s.put(wheel,"rim",torus(0.36,0.026,48,8),timber,pitch(radians(Turn/4)))
    s.put(wheel,"band",torus(0.379,0.007,48,6),iron,pitch(radians(Turn/4)))
    s.put(wheel,"axle",ball(0.071,16,8),iron,stretch(1,1,1.52))
    for j in 0..6:
      s.put(wheel,"spoke" & $j,blockUnit,paleWood,roll(radians(Turn*j.float32/14))*stretch(0.027,0.715,0.034))
  for i in 0..3:
    let scale=if i==0:1.27'f32 else:1.41-0.19*i.float32
    s.put(m,"jar" & $i,pottery,crock,moveBy(-0.344+i.float32*0.282,0.85,0.132*sin(4.52*i.float32))*stretch(scale,scale,scale))

const
  counterHeight=0.843'f32
  stepLength* = 0.525'f32
  pace* = 0.986'f32
  phaseOffset* = 0.26'f32

let counter=root().child("citrus",moveBy(0.741,counterHeight,0.435)*yaw(radians(0.28)))
var square:Sculpture
proc dressSquare*(cliff=false,trimmed=false) =
  square=dress(counter,post=false,stagger=(if trimmed:0.013 else:0.2))
  # Folded striped blankets beside the produce.
  let folded=blockMesh(vec3(0.364,0.041,0.429),metres(0.018),4)
  for i,dye in [vec3(0.013,0.034,0.041),vec3(0.216,0.042,0.011),vec3(0.024,0.086,0.096)]:
    let tr=moveBy(-0.527+0.011*i.float32,0.021+0.041*i.float32,-0.158)*yaw(radians(0.087*sin(12.3*i.float32)))
    square.put(counter,"blanket" & $i,folded,enamel(dye,0,0.88,sheen=0.28).coated(shader=rugs),tr)
    for j in 0..45:
      let v=variation(157,j+46*i)
      let drop=v.draw(0,0.01,0.028)
      let dx=v.draw(1,-0.012,0.012)
      let x=0.0076*j.float32-0.171
      let tassel=sweep(proc(t:float32):Point[Local]=localPoint(x+dx*t,-drop*t*t,0.208+t*0.04),0.0019,4,5)
      square.put(counter,"fringe" & $i & "_" & $j,tassel,rope,tr)
  square.trestle(counter,1.76,1.024,counterHeight,false)
  let a=root().child("wool",moveBy(-1.462,0.874,0.66)*yaw(radians(-0.27)))
  square.trestle(a,1.155,0.854,0.874)
  square.sheaf(a.child("harvest",moveBy(0.319,0,0.098)))
  square.bolt(a,0,0.156,-0.234,0.815,vec3(0.015,0.051,0.084))
  square.bolt(a,1,-0.055,-0.2,1.091,vec3(0.17,0.014,0.006))
  square.bolt(a,2,-0.235,-0.033,0.772,vec3(0.056,0.093,0.039))
  let display=root().child("rack",moveBy(0,0,0))
  square.put(display,"rail",rail,timber)
  square.put(display,"post",sweep(proc(u:float32):Point[Local]=
    localPoint(poleStart,1.847*u,0),0.043,1,23),timber)
  for i in 0..10:
    square.put(display,"knot" & $i,torus(0.046,0.0035,29,6),rope,
      moveBy(poleStart,1.615+i.float32*0.007,0)*roll(radians(0.06*cos(i.float32))))
  let pavement=root().child("paving",moveBy(0,0,0))
  if cliff:
    square.board(pavement,"under",stone(0.22),0,-2.617,-2.8,12.48,5.194,10)
  else:
    square.board(pavement,"under",stone(0.22),0,-0.24,-2.8,19,0.44,12)
  let slab=blockMesh(vec3(1,1,1),metres(0.048),2)
  for j in 0..24:
    var x= -5.2'f32
    for i in 0..25:
      let b=variation(459,j*50+i)
      if cliff and x>=6.24:break
      var w=b.draw(0,0.315,0.685)
      if cliff and x+w>6.09:w=6.24-x
      square.put(pavement,"tile" & $j & "_" & $i,slab,stone(b.draw(1,0.32,0.98)),
        moveBy(x+w/2,-0.064,1.89-0.352*j.float32)*stretch(w-0.006,0.128,0.345))
      x+=w
  for i in 0..30:
    let b=variation(97,i)
    let x=0.51*i.float32-5.6
    if cliff and x>5.84:break
    for j in 0..2:
      square.put(pavement,"wall" & $i & "_" & $j,slab,stone(b.draw(j.uint32,0.46,0.93)),
        moveBy(x+float32(j mod 2)*0.254,0.112+0.226*j.float32,-6.63)*stretch(0.506,0.224,0.47))
  square.handcart(root().child("cart",moveBy(1.035,0,-4.34)*yaw(radians(0.21))))
  let b=root().child("wares",moveBy(3,0.989,-3.61)*yaw(radians(0.44)))
  square.trestle(b,2.12,0.92,0.989)
  square.sheaf(b.child("straw",moveBy(0.62,0,-0.124)))
  for i in 0..3:
    let size=1.66-0.19*i.float32
    square.put(b,"pot" & $i,pottery,crock,moveBy(-0.815+0.364*i.float32,0,0.093)*stretch(size,size,size))
  # Loose leaves from the fruit stand and clumps in the wall joints.
  for i in 0..345:
    let v=variation(1927,i)
    let near=i<64
    let x=if near:v.draw(0,-0.57,1.86) else:v.draw(0,-3,4.5)
    let z=if near:v.draw(1,-1.82,-0.28) else:v.draw(1,-6.274,-5.91)
    let scale=if near:v.draw(2,0.51,1.07) else:v.draw(2,0.9,4.7)
    let tilt=if near:0.113'f32 else:v.draw(3,0.42,1.82)
    let dye=lerp(vec3(0.073,0.115,0.013),vec3(0.434,0.206,0.038),v.draw(4))
    square.put(pavement,"leaf" & $i,petal,enamel(dye,0,0.76).backlit(0.36).coated(shader=leafVeins),
      moveBy(x,0.001,z)*yaw(radians(v.draw(5,0,Turn)))*stretch(scale,if near:0.24 else:scale,scale)*roll(radians(tilt)))
  if cliff:
    for j in 0..24:
      var z=2.26'f32
      for i in 0..25:
        let b=variation(104,j*40+i)
        let w=b.draw(0,0.38,0.72)
        square.put(pavement,"cliff" & $j & "_" & $i,slab,stone(b.draw(2,0.32,0.98)),
          moveBy(6.24+b.draw(1,-0.023,0.016),-0.104-0.212*j.float32,z-w/2)*
          stretch(0.238,0.21,w-0.003))
        z-=w
    return
  square.temple(root().child("templeHill",moveBy(30,-2.54,0)*stretch(4,4,4)))

func traveller*(t:Tick,offset=vec3(0,0,0)):tuple[site:Pose,pose:WalkPose] =
  let d=t.clock*pace
  let tr=moveBy(-0.824+offset[0],offset[1],-1.91+offset[2])*yaw(radians(-1.232))*moveBy(0,0,-d)
  (tr,walking(d,stepLength,phaseOffset))

proc placeSquare*(s:var Sculpture,t:Tick,empty=false,offset=vec3(0,0,0)) =
  let cam=s.camera
  s=square
  s.camera=cam
  s.tick=t
  let now=motionTick(t)
  let u=now.clock
  s.sprigs(0.055*sin(u*7.63)+0.116*ease(0.61,1.2,u),counter)
  if empty:return
  let a=traveller(now,offset)
  let head=s.actor(root().child("visitor",a.site),a.pose,true,0.46*ease(0.26,1.03,u))
  let indigo=enamel(vec3(0.012,0.041,0.055),0,0.87,sheen=0.19)
  let wool=revolve(@[(0.075'f32,-0.088'f32),(0.099,-0.092),(0.101,-0.066),
    (0.094,-0.058),(0.091,-0.016),(0.079,0.009),(0.044,0.021),(0,0.024)],38)
  let fit=moveBy(0,0,0.006)*roll(radians(0.124))*stretch(1,1,1.24)
  s.put(head,"hat",wool,indigo,fit)
  s.put(head,"braid",torus(0.099,0.003,38,6),rope,fit*moveBy(0,-0.071,0))
  var pose=walking(0,0.395,0.50)
  pose.twist+=0.21*sin(2*u)
  pose.tilt+=0.036*sin(4*u)
  s.actor(root().child("trader",moveBy(1.38,0,-3.23)*yaw(radians(0.82))*stretch(1.02,0.951,1.02)),
    pose,false,-0.33*ease(0.41,1.21,u))
