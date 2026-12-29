## Night shift. Rain on the apron at a container terminal.
import std/math
import ./[foundry,patina]
from sculpt/industrial import stripSoftbox

let
  pavement=enamel(vec3(0.053,0.068,0.087),0.18,0.37,coat=0.61,coatRoughness=0.148).wet
  matte=enamel(vec3(0.078,0.079,0.084),0.02,0.76)
  lamp=enamel(vec3(1,0.63,0.3),0.2,0.2,glow=vec3(9,4.12,1.48))
  ochre=enamel(vec3(0.61,0.286,0.038),0.26,0.42)
  carbon = enamel(vec3(0.019,0.029,0.038),0.53,0.31).used
  joint = enamel(vec3(0.059,0.078,0.095),0.74,0.32).used
  alloy = enamel(vec3(0.248,0.275,0.284),0.84,0.25).used
  bins=[enamel(vec3(0.045,0.128,0.163),0.23,0.47),enamel(vec3(0.296,0.077,0.031),0.22,0.44),matte,carbon]

proc boxcar(a:var Sculpture,m:Mount,id:int) =
  let mat=bins[id mod bins.len]
  a.strip(m,mat,0,1.3,0,6.09,2.565,2.38)
  for j in 0..20:
    a.strip(m,mat,j.float32*0.286-2.86,1.316,1.212,0.119,2.37,0.064)
  for j in [-1,1]:
    a.strip(m,joint,j.float32*3,1.31,1.217,0.119,2.6,0.084)
    a.strip(m,joint,0,1.3+1.22*j.float32,1.206,6.12,0.128,0.076)
  a.strip(m,chalk,2.45,1.96,1.259,0.47,0.282,0.02)
  a.strip(m,ochre,2.45,1.57,1.259,0.47,0.28,0.02)
  for i in 0..2:a.strip(m,dark,2.45,1.905+i.float32*0.055,1.276,0.366,0.023,0.01)

proc crane(a:var Sculpture,site:Mount) =
  for s in [-1'f32,1'f32]:
    a.beam(site,joint,vec3(4*s,0,0),vec3(1.1*s,14,0),0.57)
    a.beam(site,joint,vec3(s,14,0),vec3(0,21,0),0.21)
    a.beam(site,joint,vec3(0,21,0),vec3(12*s,13.9,0),0.056)
    a.bar(site,tail,12*s,14.6,0,0.36,0.28,0.29)
    a.bar(site,amber,3*s,4.2,0.6,0.135,0.25,0.135)
  a.strip(site,joint,0,14,0,29,0.62,1.8)
  a.strip(site,joint,0,12.2,0,29,0.26,1.06)
  for i in -8..8:
    a.strip(site,carbon,i.float32*1.65,13,0,0.23,2.3,0.21,rz(if i mod 2==0:44 else: -44))
  a.bar(site,tail,0,21.1,0,0.31,0.4,0.32)
  a.bar(site,carbon,-3.8,11.7,0,2,2,2.4)
  a.bar(site,lamp,-3.8,11.61,1.219,1.74,0.545,0.043)
  for i in 0..3:
    a.strip(site,carbon,6+i.float32*0.52,9,0,0.026,6.7,0.026)
  a.bar(site,ochre,6.75,5.66,0,2.86,0.47,0.893)

let portSet* = staticSet(a):
  let b=root()
  a.strip(b,pavement,0,-0.06,-6,188,0.12,160)
  for i in -6..6:
    a.strip(b,carbon,5.2*i.float32,-0.003,-6,0.032,0.011,58)
    a.strip(b,carbon,0,-0.003,4.98*i.float32-5,69,0.011,0.027)
  for sign in [-1'f32,1'f32]:
    a.strip(b,ochre,sign*3.27,0.003,-3,0.127,0.006,51)
    a.strip(b,ochre,sign*3.55,0.003,-3,0.04,0.006,51)
    for i in -5..4:
      a.strip(b,matte,sign*4.34,0.003,i.float32*3.6,1.25,0.006,0.182,ry(sign*24))
      a.strip(b,chalk,sign*2.91,0.003,3.6*i.float32,0.113,0.006,1.64)
    for i in -3..2:
      if sign>0 and i in [-1,0,1]:continue
      for layer in 0..((i+4) mod 3):
        let site=b.child("bin" & $sign & $i & $layer,
          moveBy(16*sign,layer.float32*2.61,i.float32*6.19-6)*ry(-90*sign))
        a.boxcar(site,i+4+2*layer+int(sign))
    for i in 0..2:
      let site=b.child("tower" & $sign & $i,moveBy(10.6*sign,0,3-i.float32*12))
      let h=7.48+1.94*i.float32
      a.bar(site,joint,0,h/2,0,0.19,h,0.19)
      a.bar(site,carbon,0,h,0,1.81,0.819,0.312,ry(-sign*24))
      for j in -1..1:
        a.bar(site,if sign>0:ice else:lamp,j.float32*0.531,h,0.232+sign*j.float32*0.232,0.408,0.487,0.061,ry(-sign*24))
      a.bar(site,amber,0,2.15,0,0.29,0.18,0.29)
      for j in -2..2:
        let z=2.17*j.float32
        a.strip(site,matte,0,0.433,z,0.67,0.86,2.12)
        a.strip(site,ochre,-0.34*sign,0.67,z,0.018,0.16,1.88)
        a.strip(site,lamp,-0.358*sign,0.67,z,0.018,0.093,0.31)
  for i in -2..2:
    a.crane(b.child("crane" & $i,moveBy(22*i.float32,0,-38+float32(i mod 2)*5)*ry(i.float32*25)))
  for i in -34..34:
    let h=5+5.4*abs(sin(i.float32*23.43))+4.2*abs(cos(i.float32*11.4))
    let tower=b.child("building" & $i,moveBy(i.float32*4.9,0,-52+4*cos(i.float32)))
    a.strip(tower,joint,0,h/2,0,4.73,h,3.6)
    for k in 0..5:
      if (k+i) mod 3==0:continue
      a.strip(tower,if (i+k) mod 4==1:lamp else:alloy,
        sin(i.float32*13+k.float32)*1.23,h-0.97-k.float32*0.743,1.81,1.54,0.17,0.081)
  for i in -7..7:
    let h=2.0+sin(i.float32*65)*1.4
    a.strip(b,carbon,i.float32*6,1.45,-26,5.96,h+3,4.1)
    for j in 0..4:
      a.strip(b,if (5*i+3*j) mod 7==0:lamp else:glass,i.float32*6+j.float32-2,1.8,-23.936,0.132,0.075,0.036)
  # The loading shed opposite the apron, behind the long lens. Leave
  # negative space between doors so highlights travel across turned parts.
  for i in -2..2:
    let x=i.float32*6.4
    let cold=vec3(3.1,4.36,5.2)
    let warm=vec3(6.4,3.78,1.64)
    let door=b.child("loading" & $i,moveBy(x,0,19))
    a.stripSoftbox(door,"clerestory",moveBy(0,8.6,0)*rz(90),1.38,5.75,
      if i==1:warm else:cold,2,0.16)
    if i!=0:
      a.stripSoftbox(door,"jamb",moveBy(-2.64,3.4,0),0.68,6.32,
        if i<0:cold else:warm,2,0.11)
  # Frame the opposite row of windows. The camera sees this building
  # past the shoulder on the return angle and in the truck glazing.
  for i in 0..3:
    let wall=b.child("siding" & $i,moveBy(13.82,0,-5.2-i.float32*6.45)*ry(-90))
    a.strip(wall,carbon,0,3.11,-0.46,6.44,6.22,0.71)
    a.bar(wall,joint,0,6.19,0,6.44,0.11,0.54)
    a.strip(wall,joint,3.13,3.02,0,0.166,6.04,0.30)
    a.strip(wall,matte,0,2.0,0,5.87,4.0,0.064)
    for k in 0..17:
      a.strip(wall,carbon,0,0.14+0.216*k.float32,0.05,5.86,0.033,0.06)
    for k in 0..5:
      let px=0.949*k.float32-2.372
      let pane=if (k+i*3) mod 5==1:vec3(0.094,0.13,0.16)
               elif i==2:vec3(2.83,1.77,0.78)
               else:vec3(1.13,1.79,2.1)
      a.stripSoftbox(wall,"window" & $k,moveBy(px,4.86,0)*rz(90),0.92,0.861,pane,2,0.063)
    a.bar(wall,lamp,-2.82,3.85,0.081,0.093,0.21,0.074)
  # Raking light across the axle and the toe plates from the near gate.
  let gate=b.child("gate",moveBy(10.8,0,12.2)*ry(43))
  a.stripSoftbox(gate,"work",moveBy(0,2.39,0),1.05,4.52,vec3(7.0,10.2,12.0),2,0.13)
  a.stripSoftbox(gate,"rail",moveBy(-2.1,1.22,0)*rz(90),0.23,2.75,vec3(6.1,4.1,2.35))
  a.lightPanel(b,"soft",metres(10),metres(5),vec3(2.34,3.11,3.63),
    moveBy(-2,11.9,4)*rx(112))
  a.lightPanel(b,"edge",metres(7),metres(2.1),vec3(15.9,10.82,5.75),
    moveBy(-5.8,16,-3.6)*ry(24)*rx(68))

func nightSky*(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let v=d.rawVec3
  let low=vec3(0.115,0.15,0.159)
  let high=vec3(0.009,0.026,0.044)
  lerp(low,high,smoothstep(-0.045,0.36,v[1]))+
    vec3(0.016,0.027,0.033)*fbm3(vec3(5*v[0],18*v[1],5*v[2]),4,seed=24)
