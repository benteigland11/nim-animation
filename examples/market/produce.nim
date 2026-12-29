## Market set shared by both shots.
import std/math
import sculpt/[cinema,wicker,rolling]

proc oak*(p:ShadingPoint,r:var SurfaceResponse) {.raises:[].} =
  var q = p.local.rawVec3
  if abs(q[1])>0.019:q=vec3(q[1],q[2],q[0])
  let warp = fbm3(vec3(q[0]*3,q[1]*21,q[2]*27),3,419)
  let g = vec3(q[0]*13,q[1]*170,q[2]*210+warp*3)
  let streak = fbm3(g,4,6)
  let splinter = valueNoise3(vec3(g[0]*7,g[1]*13,g[2]*14),9)
  let pores = valueNoise3(vec3(g[0]*2,g[1]*8,g[2]*4),10)
  let weather = smoothstep(-0.1,0.57,fbm3(vec3(q[0]*9,q[1]*32,q[2]*31),4,91)+0.14*splinter)
  let rings = sin(g[2]*2.4+streak*3.2+1.43*sin(q[0]*17+q[2]*15))
  r.dye = lerp(r.dye,vec3(0.27,0.231,0.194),weather)*
    max(0.09'f32,0.72+0.11*rings+0.55*streak+0.25*splinter+0.24*pores)
  r.roughness = 0.57 + 0.18*pores
  r.normal = Normal[World](normalize(p.normal.rawVec3 + vec3(0.036*splinter,0,0.092*rings+0.11*pores)).value)

proc rind(p:ShadingPoint,r:var SurfaceResponse) {.raises:[].} =
  let q = p.local.rawVec3
  let freckle = valueNoise3(q*49,51)
  let cloud = fbm3(q*4.6,4,5)
  let blemish = smoothstep(0.49,0.71,freckle+0.28*cloud)
  let blush = smoothstep(-0.48,0.51,cloud-0.21*q[1])
  let ripe = if r.dye[0]<0.4:vec3(0.057,0.142,0.011) else:vec3(0.684,0.091,0.006)
  r.dye = lerp(r.dye,ripe,blush)*(0.97+0.12*freckle-0.64*blemish)
  let pores = valueNoise3(q*87,74)
  r.roughness = 0.42+pores*0.13
  let g = vec3(pores,freckle,valueNoise3(q*95,85))
  r.normal = Normal[World](normalize(p.normal.rawVec3+g*0.17).value)

let sphere = ball(1,32,20)
let small = ball(1,8,4)
let peel = sphere.deform(proc(p:Point[Local],u,v:float32):Point[Local] =
  let q = p.rawVec3
  let d = smoothstep(0.956,1,abs(q[1]))
  Point[Local](q*(1+0.012*valueNoise3(q*3,77))-vec3(0,q[1]*d*0.064,0)))
let petal* = patch(16,6,proc(u,v:float32):Point[Local] =
  let c = 2*v-1
  let arch = sin(PI.float32*u)
  localPoint(0.071*u,0.013*arch-0.032*u*u+0.005*abs(c)*arch,c*(0.0006+0.014*arch)))
proc leafVeins*(p:ShadingPoint,r:var SurfaceResponse) {.raises:[].} =
  let v = abs(p.v-0.5)
  let rib = 1-smoothstep(0.008,0.039,v)
  let vein = pow(max(0'f32,cos(p.u*63-v*7)),14)
  r.dye = r.dye*(0.75+0.85*rib+0.33*vein+0.4*valueNoise3(p.local.rawVec3*254,14))

proc orange*(art:var Sculpture,m:Mount,k:int,leaves=false,greenFruit=false) =
  let item = variation(98,k)
  let dye = if greenFruit:vec3(item.draw(2,0.085,0.226),0.221,0.009) else:vec3(0.71,item.draw(2,0.154,0.253),0.009)
  let skin = enamel(dye,0,0.4,coat=0.13,coatRoughness=0.28).coated(shader=rind)
  art.put(m,"skin",peel,skin,stretch(0.036,0.036,0.036))
  let stem = enamel(vec3(0.071,0.078,0.019),0,0.84)
  art.put(m,"calyx",small,stem,moveBy(0,0.0338,0)*stretch(0.002,0.0015,0.002))
  for j in 0..4:
    let pose = moveBy(0,0.0343,0)*yaw(radians(1.2566*j.float32))*moveBy(0.002,0,0)
    art.put(m,"sepal" & $j,small,stem,pose*stretch(0.0024,0.00047,0.00094))
  if leaves:
    art.put(m,"stem",small,stem,moveBy(0,0.04,0)*stretch(0.0015,0.007,0.0015))
    for j in 0..1:
      let green = enamel(vec3(0.039,0.125,0.016),0,0.42).backlit(0.31).coated(shader=leafVeins)
      art.put(m,"leaf" & $j,petal,green,moveBy(0,0.044,0)*yaw(radians(item.draw(3,0,6)+j.float32*2.5))*pitch(radians(0.41)))

proc sprigs*(art:var Sculpture,wind:float32,stand=root()) =
  let m = stand.child("flowers",moveBy(0.066,0,-0.471))
  let glaze = enamel(vec3(0.058,0.146,0.134),0,0.41,coat=0.28,coatRoughness=0.22)
  let jar = revolve(@[(0'f32,0'f32),(0.048'f32,0'f32),(0.051'f32,0.006'f32),
    (0.069'f32,0.078'f32),(0.068'f32,0.096'f32),(0.062'f32,0.11'f32),
    (0.038'f32,0.127'f32),(0.035'f32,0.147'f32),(0.041'f32,0.151'f32),(0.041'f32,0.156'f32),
    (0.031'f32,0.156'f32),(0.031'f32,0.12'f32),(0'f32,0.1'f32)],64)
  art.put(m,"vase",jar,glaze)
  for j in 0..2:
    art.put(m,"gilt" & $j,torus(0.0682,0.0011,56,6),enamel(vec3(0.38,0.171,0.039),0.65,0.36),
      moveBy(0,0.079+j.float32*0.004,0))
  for i in 0..45:
    let v = variation(935,i)
    let bend = roll(radians(wind*v.draw(6,0.7,1.5)))
    let twig = m.child("sprig" & $i,moveBy(0,0.121,0)*bend*moveBy(0,-0.121,0)*yaw(radians(v.draw(0,0,Turn))))
    let dx = v.draw(1,0.012,0.156)
    let dy = v.draw(2,0.125,0.265)-dx*0.68
    let line:Curve = proc(u:float32):Point[Local] =
      localPoint(dx*u*u,0.121+dy*u,0.014*sin(4*u+i.float32))
    let green = enamel(vec3(0.071,0.097,0.019)*v.draw(5,0.5,1.7),0,0.81)
    art.put(twig,"stem",sweep(line,0.0012,7,5),green)
    for j in 0..3:
      let q = line(0.41+j.float32*0.152)
      art.put(twig,"leaf" & $j,petal,green.backlit(0.31),moveBy(q.x,q.y,q.z)*
        yaw(radians(1.3+3.14*j.float32))*roll(radians(0.87))*stretch(0.68,0.41,0.39))
    let q = line(1)
    let endPose = moveBy(q.x,q.y,q.z)*roll(radians(-dx*8))
    let yellow = enamel(lerp(vec3(0.92,0.53,0.026),vec3(0.94,0.81,0.58),v.draw(4)),0,0.68)
    art.put(twig,"disk",small,enamel(vec3(0.376,0.114,0.013),0,0.7),endPose*stretch(0.005,0.004,0.005))
    for j in 0..8:
      art.put(twig,"ray" & $j,small,yellow.backlit(0.31),endPose*yaw(radians(j.float32*Turn/9))*
        roll(radians(0.25+0.31*sin(10*j.float32)))*moveBy(0.007,0,0)*stretch(0.006,0.001,0.0027))

proc dress*(stand=root(),post=true,stagger=0.2'f32):Sculpture =
  let plank = blockMesh(vec3(1.9,0.037,0.137),metres(0.0016),2)
  for i in -4..3:
    let w = variation(50,i+4)
    result.put(stand,"board" & $i,plank,enamel(vec3(0.143,0.074,0.031)*w.draw(1,0.68,1.24),0,0.65).coated(shader=oak),
      moveBy(w.draw(2,-stagger,stagger),-0.0185,i.float32*0.139))
  if post:
    let support = blockMesh(vec3(0.056,1.2,0.06),metres(0.004),2)
    result.put(stand,"post",support,enamel(vec3(0.104,0.041,0.014),0,0.62).coated(shader=oak),moveBy(-0.448,0.31,-0.411))
    for i in 0..10:
      result.put(stand,"binding" & $i,torus(0.041,0.0025,34,6),enamel(vec3(0.49,0.298,0.156),0,0.86),
        moveBy(-0.448,0.256+0.0047*i.float32,-0.411)*roll(radians(0.05*cos(i.float32))))
  let fruit = stand.child("fruit",moveBy(-0.144,0,-0.116))
  result.basket(fruit,metres(0.111),metres(0.148),metres(0.146),21,44)
  let second = stand.child("limes",moveBy(0.266,0,-0.26))
  result.basket(second,metres(0.121),metres(0.161),metres(0.123),17,40,34,vec3(0.191,0.047,0.021))
  for kind in 0..1:
    let parent = if kind==0:fruit else:second
    let size = if kind==0:0.0276 else:0.03
    let height = if kind==0:0.116 else:0.095
    var id = kind*60
    for row,layer in closePack(size,2,height):
      if row>=4 or (kind==1 and row>=3):break
      for p in layer:
        if row==3 and p[0]>0:continue
        if kind==1 and row==2 and p[2]<0:continue
        let v = variation(748,id)
        let rot = yaw(radians(0.26+kind.float32*0.61))
        let pos = rot*moveBy(p[0].float32,p[1].float32,p[2].float32)
        let r = (size/0.036).float32
        let pose = pos*roll(radians(v.draw(2,-1.4,1.4)))*pitch(radians(v.draw(3,-0.46,1.48)))*stretch(r,r,r)
        let plant = parent.child("citrus" & $id,pose)
        result.orange(plant,id,row>=1 and (id mod 5==1 or row==3),kind==1)
        inc id
  let lining = enamel(vec3(0.095,0.042,0.014),0,0.92,sheen=0.1)
  for k in 0..1:
    let a = if k==0:0.107'f32 else:0.116'f32
    let b = if k==0:0.136'f32 else:0.147'f32
    let h = if k==0:0.117'f32 else:0.096'f32
    let burlap = revolve(@[(a,0.006'f32),(b,h),(0'f32,h)],64)
    result.put(if k==0:fruit else:second,"liner",burlap,lining)
  for i in 0..5:
    let v=variation(512,i)
    let x = v.draw(0,-0.28,0.33)
    let z = v.draw(1,0.006,0.066)
    let rz = v.draw(2,0.28,2.91)
    let scale = v.draw(3,0.52,1.05)
    let tr = moveBy(x,0.001,z)*yaw(radians(rz))*stretch(scale,scale*0.37,scale)*roll(radians(0.435))
    result.put(stand,"windfall" & $i,petal,enamel(vec3(0.051,0.091,0.015)*v.draw(4,0.45,1.8),0,0.63).coated(shader=leafVeins),tr)
