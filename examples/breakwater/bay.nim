## A workshop crane's fluorescent strip, warm doorway and black reflection flags.
import std/math
import sculpt/industrial
from sculpt/asset_craft import cylinderMesh, machinedSleeveMesh, AssetCraftSpec, hexBoltMesh
from ./hardware import fasten, rib, seal
import ./[foundry,powerclock]
export industrial

func yard(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let v=d.rawVec3
  let dusk=lerp(vec3(0.081,0.097,0.108),vec3(0.32,0.446,0.58),smoothstep(0,0.65,v[1]))
  let window=smoothstep(0.37,0.405,v[0])*(1-smoothstep(0.77,0.79,v[0]))*
    smoothstep(-0.15,0.02,v[1])*(1-smoothstep(0.36,0.42,v[1]))
  dusk+vec3(1.67,1.14,0.72)*window

proc inspectBay*(shot:var Exposure,cab:Pose) =
  shot.light.illuminate(sunlight(worldDirection(-0.73,0.64,0.52),
    vec3(4.23,3.32,2.53),degrees(4.5)),yard,3)
  shot.light.exposure=0.985
  shot.light.film=fmAgX
  shot.light.bloom=0.095
  shot.light.halation=0.012
  shot.light.grain=0.015
  let m=root().child("gantry",cab*pumpOrigin.shift)
  shot.art.stripSoftbox(m,"skylight",moveBy(-0.34,1.14,1.09)*rx(47)*rz(90),
    0.52,2.24,vec3(4.85,6.23,8.9),3)
  shot.art.stripSoftbox(m,"door",moveBy(1.51,0.15,0.98)*ry(57),0.49,1.72,
    vec3(13.1,7.65,3.79),2)
  shot.art.stripSoftbox(m,"rim",moveBy(-1.42,0.12,0.76)*ry(-65),0.16,1.48,
    vec3(11.61,15.65,19.98))
  shot.art.lightPanel(m,"bounce",metres(1.21),metres(0.31),vec3(0.93,0.78,0.66),
    moveBy(0,-0.84,1.35)*rx(-43))

let
  iron* = enamel(vec3(0.122,0.143,0.148),0.68,0.397).sandCast
  gunmetal* = enamel(vec3(0.297,0.304,0.313),0.88,0.242).turnedSteel
  paper* = enamel(vec3(0.634,0.576,0.461),0.06,0.43,coat=0.36)
  ochre* = enamel(vec3(0.406,0.253,0.127),0.89,0.296).turnedSteel
  bright* = enamel(vec3(0.50,0.53,0.55),0.91,0.231).turnedSteel
  parker* = enamel(vec3(0.122,0.146,0.155),0.79,0.285).turnedSteel
  signal* = enamel(vec3(0.164,0.029,0.012),0.13,0.342,coat=0.76).chippedPaint
  stencil* = enamel(vec3(0.588,0.544,0.399),0.08,0.45,coat=0.23).chippedPaint
  iceLens* = enamel(vec3(0.031,0.047,0.041),0.55,0.19,glow=vec3(0.094,0.124,0.081),coat=0.74)
  cableJacket = enamel(vec3(0.021,0.026,0.027),0.18,0.44,coat=0.21)
  collar = cylinderMesh(0.020,0.034,24)
  hex = cylinderMesh(0.023,0.014,8)
  crimp = cylinderMesh(0.021,0.003,24)
  drop = ball(1,9,5)
  condensate = enamel(vec3(0.24,0.19,0.13),0.21,0.107,coat=1,coatRoughness=0.052)

proc returnLine*(a:var Sculpture,m:Mount,s,y:float32) =
  let h=serviceHose(vec3(s*0.579,-0.224,0.166),vec3(s*0.467,y,0.175),
    vec3(s,0,0.33),0.571,0.014,0.088)
  let bank=m.child("feed",rx(0))
  a.put(bank,"hose",h.hoseMesh(43),cableJacket)
  for outlet in [false,true]:
    let endcap=bank.child($outlet,h.fittingFrame(outlet))
    a.put(endcap,"ferrule",collar,bright,moveBy(0,0.018,0))
    a.put(endcap,"nut",hex,ochre)
    for i in 0..2:a.put(endcap,"crimp" & $i,crimp,parker,moveBy(0,0.015+i.float32*0.008,0))
  a.bar(bank,iron,s*0.574,-0.235,0.104,0.087,0.073,0.164)
  a.dial(bank,bright,s*0.575,-0.235,0.193,0.024,0.019)
  a.fasten(bank,s*0.575,-0.235,0.202,0.42)

proc dew*(a:var Sculpture,m:Mount,s:float32) =
  for i in 0..<100:
    let f=i.float32
    let x=sin(f*89.41+s)*0.135
    let y=cos(f*26.7+s*8.12)*0.192
    let r=0.00084+0.0022*pow(abs(sin(f*27.23)),9)
    a.put(m,"bead" & $i,drop,condensate,
      moveBy(x-s*0.151,y,0.120)*stretch(r,r*(1.05+r*119),r*0.47))

proc gaugeScale*(a:var Sculpture,m:Mount) =
  for i in 0..5:
    let ang=(120-i.float32*48)*Turn/360
    let marker=m.child("scale" & $i,moveBy(-sin(ang)*0.034,cos(ang)*0.034,0.0425))
    a.stampNumber(marker,i*2,0.009,seal)
  a.strip(m,seal,0,-0.026,0.043,0.024,0.002,0.001)
  a.strip(m,signal,0,-0.031,0.043,0.013,0.003,0.001)

proc hatchTrim*(a:var Sculpture,m:Mount,s:float32) =
  # A countersunk fastener line and the witness marks from the latch throw.
  for side in [-1'f32,1'f32]:
    a.bar(m,parker,s*(-0.152+side*0.138),0,0.126,0.016,0.409,0.014)
    for i in -1..1:
      a.fasten(m,s*(-0.152+side*0.138),i.float32*0.173,0.133,0.29)
  for j in 0..3:
    a.strip(m,if j==0:stencil else:carbon,-s*0.151,0.093+j.float32*0.02,0.121,
      0.235,0.014,0.001)
  if s<0:
    let plate=m.child("tag",moveBy(-s*0.151,-0.039,0.123))
    a.bar(plate,parker,0,0,0,0.191,0.09,0.007)
    a.bar(plate,bright,0,0,0.004,0.18,0.082,0.003)
    a.stampNumber(plate.child("rating",moveBy(0,0.01,0.006)),240,0.032,seal)
    for i in -12..12:
      let h=if i mod 4==0:0.003 else:0.0015
      a.strip(plate,carbon,i.float32*0.0049,-0.022,0.006,h,0.013,0.0005)
    for sign in [-1'f32,1'f32]:a.fasten(plate,0.076*sign,0,0.006,0.24)
  else:
    for j in -2..2:
      a.rib(m,carbon,-s*0.15,j.float32*0.039-0.04,0.125,0.194,0.02,0.013,rz(-13))
  for i in 0..4:
    a.strip(m,stencil,-s*0.153+(i.float32-2)*0.044,-0.171,0.121,0.023,0.044,0.001,rz(27*s))

let
  web=blockMesh(vec3(0.011,0.147,0.038),metres(0.003),2)
  bearingCase=machinedSleeveMesh(AssetCraftSpec(flutes:32),0.10,0.159,0.028,0.005,0.003)
  servicePlug=hexBoltMesh(0.039,0.012,0.034,0.007)
  bendMesh=torus(0.028,0.005,32,8)

proc crankCase*(a:var Sculpture,m:Mount) =
  let base=m.child("casting",rx(0))
  for side in [-1'f32,1'f32]:
    let b=base.child($side,moveBy(side*0.378,0,0))
    a.put(b,"seat",bearingCase,iron,moveBy(0,0,0.029)*rx(90))
    for j in 0..6:
      let pose=rz((j.float32-3)*19)
      a.put(b,"rib" & $j,web,iron,pose*moveBy(0,0.182,0.034))
      a.put(b,"lower" & $j,web,iron,pose*moveBy(0,-0.182,0.034))
    for i in -1..1:
      let u=i.float32
      let y= -0.189+u*0.017
      let bank=base.child("pipe" & $side & $i,moveBy(0,y,0.097))
      a.beam(bank,if i==0:bright else:ochre,vec3(side*0.245,0,0),vec3(side*0.521,0,0),0.006)
      for k in [0.285'f32,0.383,0.493]:
        a.beam(bank,parker,vec3(side*(k-0.008),0,0),vec3(side*(k+0.008),0,0),0.009)
    a.bar(b,iron,0.037*side,-0.208,0.07,0.108,0.109,0.089)
    a.put(b,"plug",servicePlug,bright,moveBy(0.037*side,-0.208,0.115)*rx(90))
    a.put(b,"seal",bendMesh,seal,moveBy(0.037*side,-0.208,0.125)*rx(90))
    for j in 0..2:
      let angle=rz(side*(j.float32*14+24))
      a.put(b,"web" & $j,web,bright,moveBy(-side*0.082,0.064,0.004)*angle*moveBy(0,0.13,0.034))
    a.bar(b,parker,0.024*side,0.36,0.044,0.245,0.086,0.048)
    for k in -1..1:
      a.fasten(b,k.float32*0.092,0.357,0.064,0.58)

proc manifold*(a:var Sculpture,m:Mount,s,power:float32) =
  let mount=m.child("valves",moveBy(s*0.546,0.039,0.123))
  a.bar(mount,iron,0,0,0,0.097,0.347,0.047)
  for k in -2..2:
    let y=k.float32*0.064
    a.dial(mount,seal,0,y,0.024,0.029,0.017)
    a.dial(mount,bright,0,y,0.036,0.022,0.016)
    a.dial(mount,parker,0,y,0.046,0.019,0.006)
    a.fasten(mount,0,y,0.047,0.56,rz(k.float32*37))
    a.beam(mount,ochre,vec3(0,y,0),vec3(s*0.077,y,0),0.012)
  let work=if power>0.63:iceLens else:seal
  a.bar(mount,work,0,0.193,0.031,0.024,0.009,0.006)

let
  groove=torus(1,0.0135,96,5)
  sleeve=machinedSleeveMesh(AssetCraftSpec(flutes:16),0.018,0.032,0.012,0.002,0.002)
  pinBore=cylinderMesh(0.006,0.001,18)
  polished=enamel(vec3(0.61,0.62,0.58),0.94,0.171).turnedSteel
  dropLight=enamel(vec3(0.56,0.652,0.686),0.58,0.097,coat=0.7,
    glow=vec3(0.107,0.123,0.142))

proc cutFace*(a:var Sculpture,m:Mount,big:bool) =
  let hub=m.child("retainer",rx(90))
  let r=if big:0.221'f32 else:0.098'f32
  for i in -1..1:
    let radius=r+i.float32*(if big:0.012'f32 else:0.005'f32)
    a.put(hub,"channel" & $i,groove,if i==0:polished else:parker,
      moveBy(0,0.0314,0)*stretch(radius,radius,radius))
  let count=if big:12 else:6
  for j in 0..<count:
    let seat=m.child("oil" & $j,rz((j.float32+0.5)*360/count.float32))
    a.put(seat,"bore",pinBore,seal,moveBy(0,r,0.0326)*rx(90))
    a.line(seat,bright,0,r,0.033,0.006)
    if big:
      let clamp=seat.child("key",moveBy(0,0.198,0.037))
      a.bar(clamp,iron,0,0,0,0.021,0.036,0.011)
      a.fasten(clamp,0,0.006,0.006,0.25)

proc rodEye*(a:var Sculpture,m:Mount,p:Vec3) =
  let b=m.child(if p[1]<0.1:"littleEnd" else:"crosshead",moveBy(p[0],p[1],p[2]))
  a.put(b,"cup",sleeve,gunmetal,moveBy(0,0,0.024)*rx(90))
  a.line(b,polished,0,0,0.036,0.027)
  a.line(b,seal,0,0,0.036,0.02)
  a.fasten(b,0,0,0.034,0.63)

proc thrownWater*(a:var Sculpture,m:Mount,s,f:float32) =
  # Leading-edge drops flick off as the doors arrest. Keep the take seekable.
  for i in 0..<72:
    let k=i.float32
    let t=(f-85-s*1.5-2.3*sin(k*137.4))/24
    if t<=0 or t>0.62:continue
    let vx= -0.93+sin(k*52.7)*0.87
    let vy=0.89+sin(k*119.23)*1.4
    let p=vec3(s*(0.85+t*vx),0.09+sin(k*26.67)*0.32+vy*t-4.905*t*t,
      0.29+t*(0.69+0.52*cos(k*87.21)))
    let r=0.00052+0.00138*abs(cos(k*58.3))
    a.put(m,"spray" & $i,drop,dropLight,moveBy(p[0],p[1],p[2])*stretch(r,r*1.26,r))

proc gantry*(a:var Sculpture,cab:Pose) =
  let m=root().child("backdrop",cab*pumpOrigin.shift)
  let warm=enamel(vec3(0.195,0.078,0.016),0.2,0.34,glow=vec3(8.82,3.26,0.74))
  for j in -3..1:
    let x=j.float32*3.1
    a.bar(m,parker,x,0.5,-7,0.362,10,0.4)
    a.bar(m,iron,x,1.75,-7,0.17,5.5,0.17,rz(-41))
    for k in 0..1:
      a.dial(m,warm,x+0.57+k.float32*0.38,2.48,-6.6,0.098,0.134)
  a.bar(m,iron,-4,2.25,-7,19,0.37,0.49)
