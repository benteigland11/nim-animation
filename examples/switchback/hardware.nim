## Greased multi-stage links and iris shutters. All hardware is mounted
## in the local coordinates of its bearing or the two ends it joins.
import std/math
import ./[metal,clockwork,machinery]
export metal,clockwork
let
  iris=enamelHex("#FF9B2A",0.21,0.16,glow=vec3(8.6,2.88,0.28))
  filament=enamelHex("#FFE4AC",0.16,0.09,glow=vec3(10,6.1,1.5))

proc bearing*(a:var Sculpture,m:Mount,r,spin:float32) =
  a.dial(m,iron,0,0,0,r,0.71*r)
  a.dial(m,joint,0,0,r*0.33,r*0.88,0.15*r)
  a.line(m,nickel,0,0,r*0.41,r*0.84)
  a.gearFace(m.child("drive",moveBy(0,0,r*0.46)*rz(spin)),0.68*r,12)

proc link*(a:var Sculpture,m:Mount,p,q:Vec3,r,stroke:float32,paint:Finish,t=0'f32,forelimb=false) =
  let l=length(q-p)
  if l<0.001:return
  let arm=m.child("cylinder",strutFrame(p,q)*stretch(1,1/l,1))
  a.casework(arm,spar,iron,0,l*0.5,0,1.72*r,l*0.87,1.63*r)
  a.casework(arm,wedge,deep,0,l*0.51,0.64*r,1.82*r,l*0.82,0.73*r)
  for s in [-1'f32,1]:
    a.piston(arm,vec3(0.86*s*r,l*0.065,0.17*r),vec3(0.57*s*r,l*0.96,0.66*r),r*0.214)
    a.beam(arm,burnt,vec3(s*r*0.89,l*0.16,-0.52*r),vec3(s*r*0.66,l*0.84,-0.45*r),r*0.107)
    a.casework(arm,blade,mill,s*r*0.68,l*0.61,-r*0.43,0.59*r,l*0.58,r*0.62,rz(-7*s))
    if r<0.25:
      a.supply(arm,vec3(s*r*0.73,l*0.14,r*0.08),vec3(s*r*0.58,l*0.87,r*0.26),
        vec3(s*r*0.67,0,-r*0.42),r*0.12,if s>0:burnt else:steel)
      a.damper(arm,vec3(s*r*0.7,l*0.14,-r*0.37),vec3(s*r*0.98,l*0.84,-r*0.27),r*0.213)
  for i in 0..4:
    let k=i.float32
    let local=seconds(t)
    let e=if forelimb:bracers.opening(i,local) else:shins.opening(i,local)
    let power=e+recover.opening(if forelimb:i else:4-i,local)
    let y=l*(0.25+0.119*k+0.044*stroke)
    let z=r*(1.08+0.05*k+power*(0.62+0.16*k))
    let lid=arm.child("shingle" & $i,moveBy(0,y,z)*rx(-18+stroke*8-49*power))
    for side in [-1'f32,1]:
      let x=side*r*0.43
      a.beam(arm,nickel,vec3(x,y,0.75*r),vec3(x,y,z),0.013)
    a.casework(lid,wedge,if i==4:paint elif i mod 2==0:steel else:iron,
      0,0,0,r*(1.27+0.137*k),l*0.175,0.24*r)
    a.casework(lid,spar,satin,0,l*0.058,0.117*r,r*(0.79+0.14*k),0.012,0.018)
    for side in [-1'f32,1]:a.stud(lid,burnt,side*0.5*r,0,0.13*r,0.041*r)

proc faceplate*(a:var Sculpture,m:Mount,t:float32) =
  let seek=ph(t,4.6,5.47)
  let locks=cheeks.cascadeAt(seconds(t),0,1)
  a.casework(m,casque,deep,0,0,-0.035,0.534,0.511,0.394)
  a.casework(m,blade,iron,0,0.002,0.064,0.481,0.474,0.316)
  a.casework(m,spur,recess,0,-0.107,0.177,0.296,0.29,0.146)
  a.casework(m,spar,steel,0,-0.223,0.178,0.178,0.097,0.178,rx(-17))
  a.casework(m,wedge,ink,0,-0.218,0.243,0.173,0.068,0.074,rx(-23))
  a.casework(m,wedge,iron,0,-0.231,0.269,0.132,0.045,0.048,rx(-14))
  for k in -2..2:
    a.strip(m,mill,k.float32*0.018,-0.227,0.293,0.008,0.025,0.009,rx(-14))
  for i in 0..6:
    let k=i.float32
    a.casework(m,blade,if i mod 2==0:mill else:iron,0,-0.065-k*0.022,
      0.255+0.015*sin(k/2),0.132-0.008*k,0.017,0.036,rx(-23+14*locks[min(4,i)]))
  a.casework(m,spur,mill,0,0.096,0.215,0.097,0.274,0.08,rx(-13))
  a.casework(m,blade,ink,0,0.184,0.13,0.132,0.234,0.181,rx(-25))
  for s in [-1'f32,1]:
    let side=m.child("cheek" & $s,rx(0))
    let ear=side.child("bearing",moveBy(0.252*s,0.005,-0.032)*ry(90*s))
    a.bearing(ear,0.111,s*(t*62+locks[4]*43))
    let crest=crown.cascadeAt(seconds(t-sideLag(-s)),0,1)
    a.casework(side,spur,ink,s*0.181,0.147,0.033,0.209,0.244,0.298,rz(-19*s)*ry(19*s))
    a.casework(side,blade,satin,s*0.214,0.204,0.01,0.066,0.231,0.125,rz(-22*s)*rx(-27))
    for j in 0..3:
      let k=j.float32
      let vane=side.child("crest" & $j,moveBy(s*(0.074+0.033*k),
        0.228-k*0.017,-0.026)*ry(s*6)*rz(-s*21)*rx(-12-31*(1-crest[j])))
      a.casework(vane,spur,if j mod 2==0:ink else:deep,0,0,0,0.069,0.14,0.332)
      a.casework(vane,blade,steel,0,0.065,0.025,0.019,0.016,0.154)
      a.socket(vane,0,0.026,0.162,0.009)
    let visor=side.child("lens",moveBy(s*0.117,0.045,0.222)*ry(19*s)*rz(16*s))
    a.casework(visor,spar,dark,0,0,0,0.214,0.109,0.046)
    a.casework(visor,wedge,burnt,0,0,0.023,0.202,0.053,0.018)
    a.casework(visor,spar,iris,0,0,0.035,0.167,0.026*seek+0.001,0.009)
    for k in -1..1:
      a.dial(visor,filament,0.034*k.float32+0.01*sin(t*4),0,0.041,0.011,0.005)
    a.casework(visor,wedge,satin,0,0.049-0.014*locks[4],0.028,0.263,0.057,0.071,rx(7))
    a.casework(visor,spur,ink,0.009*s,0.103,0.005,0.23,0.108,0.112,rx(-28))
    a.brow(visor,s,locks[4],t)
    a.supply(side,vec3(s*0.233,-0.035,0.115),vec3(s*0.075,-0.221,0.231),
      vec3(s*0.035,-0.018,0.067),0.009,burnt)
    a.piston(side,vec3(s*0.081,-0.177,0.255),vec3(s*0.114,-0.018,0.275),0.014)
    a.casework(side,spur,joint,s*0.041,0.116,0.251,0.041,0.118,0.051,rz(s*19))
    a.socket(side,s*0.044,0.128,0.282,0.01)
    for i in 0..4:
      let k=i.float32
      let plate=side.child("gill" & $i,moveBy(s*(0.145+0.014*k+0.096*(1-locks[i])),
        -0.15+0.029*k,0.191-0.009*k)*rz(s*(31+34*(1-locks[i])))*ry(s*23))
      a.casework(plate,spur,if i mod 2==0:satin else:steel,0,0,0,0.18,0.051,0.084)
      a.casework(plate,wedge,iron,0.006*s,0.001,0.039,0.083,0.017,0.016)
      a.strip(plate,alloy,0.001*s,0.007,0.047,0.061,0.005,0.003)
      a.socket(plate,0.051*s,0,0.04,0.009)
    a.casework(side,blade,ink,s*0.102,-0.124,0.226,0.062,0.209,0.059,rz(-s*19)*ry(s*24))
    a.beam(side,brass,vec3(s*0.19,-0.141,0.119),vec3(s*0.084,-0.244,0.097),0.011)

proc hand*(a:var Sculpture,m:Mount,s,t,contactWeight:float32) =
  let curls=knuckles.cascadeAt(seconds(t),0,1)
  a.casework(m,cowl,iron,0,0,0,0.397,0.295,0.212)
  a.casework(m,blade,ink,0,0.01,0.092,0.376,0.284,0.116)
  a.casework(m,wedge,carbon,0,-0.11,-0.009,0.39,0.077,0.229)
  for i in 0..3:
    let x=(i.float32-1.5)*0.092
    let curl=(1-contactWeight)*(22+39*curls[i]+7*sin(4*t+i.float32))
    a.piston(m,vec3(x*0.57,0.132,0.15),vec3(x,-0.083,0.137),0.016)
    var knuckle=m.child("finger" & $i,moveBy(x,-0.105,0)*rz(28*x))
    for j in 0..2:
      let length=0.104-j.float32*0.011
      knuckle=knuckle.child("link" & $j,rx(if j==0:curl else:curl*0.92))
      a.dial(knuckle,alloy,0,0,0,0.038,0.084,ry(90))
      a.dial(knuckle,brass,0,0,0,0.022,0.089,ry(90))
      a.casework(knuckle,cowl,if j==2:steel else:joint,0,-length/2,0,0.078,length,0.094)
      a.casework(knuckle,blade,if j==0:ink else:satin,0,-length/2,0.045,0.071,length*0.8,0.02)
      knuckle=knuckle.child("end",moveBy(0,-length,0))
  let thumb=m.child("thumb",moveBy(-s*0.176,0.047,-0.053)*rz(-s*45)*rx(36))
  a.dial(thumb,iron,0,0,0,0.064,0.113,ry(90))
  a.casework(thumb,wedge,mill,0,-0.093,0,0.112,0.163,0.105)
  a.casework(thumb,blade,joint,0,-0.19,-0.05,0.109,0.134,0.089,rx(42))
