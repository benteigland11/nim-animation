## The links, pressure shoes and grit release sockets share these frames.
import ./foundry
from sculpt/asset_craft import AssetCraftSpec, machinedSleeveMesh

let collar=machinedSleeveMesh(AssetCraftSpec(flutes:16),0.032,0.054,0.009,0.0016,0.0025)

func digitPose*(s,f,open,plant:float32,i:int,stroke:float32,kit:bool):array[3,Pose] =
  let grip=phase(f,136+s*6,145+s*6)-0.78*pulse(f,166,183,216)
  let brace=phase(plant,0.09,0.84)
  let v=i.float32-1.5
  let lead=[1.7'f32,0,0.86,2.52][i]
  let curl=if kit and s>0:pulse(f,89.7+lead,95+lead,107+lead) else:0'f32
  let fan=if kit and s>0:pulse(f,68+lead,73+lead*0.5,76) else:0'f32
  let a=lerp(68-61*open+45*grip,-44.18,brace)+6*stroke+9*fan-12*curl
  result[0]=moveBy(v*0.151,-0.012,-0.194)*ry(-v*(8-6*grip))*rx(a)
  for j in 0..1:
    let swing=if j==0: -15*stroke+14*curl else:23*stroke+19*curl-8*fan
    result[j+1]=result[j]*moveBy(0,0,-0.196)*
      rx(lerp(18+58*grip+42*(1-open),if j==0:12'f32 else:32.18'f32,brace)+swing)

proc tendon*(a:var Sculpture,m:Mount,j:int,stroke:float32) =
  ## A bell crank lifts the dorsal shell and draws out a pair of rods.
  let u=phase(stroke,j.float32*0.16,0.59+j.float32*0.19)
  let housing=m.child("fulcrum",moveBy(0,0.082,-0.032))
  a.dial(housing,brass,0,0,0,0.023,0.132,ry(90))
  let lidPose=rx(5+32*u)
  let lid=housing.child("rocker",lidPose)
  a.casework(lid,fairing,if j==0:ember else:alloy,0,0.012,-0.069,0.125,0.045,0.144)
  a.bar(lid,carbon,0,0.034,-0.071,0.047,0.008,0.084)
  for side in [-1'f32,1]:
    let x=side*0.043
    a.bar(lid,brass,x,0.034,-0.089,0.009,0.006,0.055)
    let eye=lidPose.apply(localPoint(x,0,-0.122)).rawVec3
    a.piston(housing,vec3(x,0,-0.061),eye,0.009)
    a.part(m,collar,if j==1:brass else:joint,moveBy(0.067*side,0,0)*rz(90))
    a.dial(m,nickel,0.069*side,0,0,0.027,0.008,ry(90))
  let latch=lid.child("catch",moveBy(0,0.039,-0.045-0.063*phase(u,0.42,1)))
  a.panel(latch,if j==0:chalk else:brass,0,0,0,0.051,0.015,0.024)
  if j==2:
    let shoe=m.child("shoe",moveBy(0,0,-0.2-0.037*u)*rx(8+18*u))
    a.casework(shoe,cowl,joint,0,0,-0.028,0.121,0.132,0.061)
    for k in -1..1:
      a.bar(shoe,alloy,k.float32*0.034,-0.018,-0.066,0.024,0.064,0.012)

proc toeRatchet*(a:var Sculpture,m:Mount,u:float32) =
  let drive=m.child("ratchet",moveBy(0,0.058,0.021)*rx(4+49*u))
  a.dial(drive,brass,0,0,0,0.021,0.154,ry(90))
  a.casework(drive,shieldStock,alloy,0,-0.063,0.012,0.136,0.138,0.033)
  let catch=drive.child("catch",moveBy(0,-0.054-0.027*u,0.031))
  a.panel(catch,carbon,0,0,0,0.091,0.044,0.022)
  for side in [-1'f32,1]:
    a.stud(catch,brass,side*0.026,0,0.012,0.009)

import sculpt/gearwork
const equalizer=gearCrank(26,18,0.008,0.044,0.196)
let
  carrierGear=spurRim(26,0.008,0.059,0.026,0.00044,bevel=0.00082)
  pilotGear=spurRim(18,0.008,0.026,0.026,0.00044,bevel=0.00082)

proc equalize*(a:var Sculpture,m:Mount,loads:array[4,float32],open,plant,s:float32) =
  # Line up the hydraulic spool as the claw unfolds. The pads then work
  # the same shaft under load. The crank pin and piston share the solution.
  let u=(loads[0]+loads[1]+loads[2]+loads[3])*0.25
  let angle=1.76*open+2.13*plant-2.36*u
  let train=equalizer.crankAt(angle,0,0)
  let b=m.child("equalizer",moveBy(s*0.32,-0.067,s*0.074)*ry(s*90))
  a.casework(b,shieldStock,carbon,0.066,0.045,0.008,0.438,0.516,0.031)
  for i in 0..1:
    let x=train.centre[0].float32*float32(i)
    let rot=if i==0:angle else:train.rotation.float32
    let g=b.child("wheel" & $i,moveBy(x,0,0.051)*roll(radians(rot)))
    a.part(g,if i==0:carrierGear else:pilotGear,if i==0:joint else:brass,rx(0))
    a.dial(g,carbon,0,0,0,if i==0:0.064 else:0.031,0.023)
    a.dial(g,nickel,0,0,0.012,0.022,0.016)
    for j in 0..<6:
      let vane=g.child("web" & $j,rz(60*j.float32))
      a.bar(vane,if j==0:ember else:alloy,0,0.048,0.015,0.012,0.037,0.006)
      a.stud(vane,carbon,0,0.046,0.019,0.005)
  let pin=vec3(train.pin[0].float32,train.pin[1].float32,0.092)
  let spool=vec3(train.slider[0].float32,train.slider[1].float32,0.092)
  let link=b.child("connectingRod",strutFrame(pin,spool))
  a.panel(link,alloy,0,0.5,0,0.027,1,0.016)
  a.strip(link,carbon,0,0.5,0.009,0.011,0.64,0.003)
  a.panel(b,ember,spool[0],spool[1],0.06,0.118,0.051,0.028)
  for p in [pin,spool]:
    a.dial(b,joint,p[0],p[1],0.084,0.022,0.049)
    a.stud(b,brass,p[0],p[1],0.111,0.015)
  for off in [-1'f32,1]:
    let x=spool[0]+off*0.048
    a.beam(b,nickel,vec3(x,0.101,0.061),vec3(x,0.291,0.061),0.007)
    a.beam(b,brass,vec3(x,0.106,0.061),vec3(x,0.124,0.061),0.013)
    a.beam(b,carbon,vec3(x,0.269,0.061),vec3(x,0.293,0.061),0.013)
