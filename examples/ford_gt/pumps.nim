## Paired scavenge pumps driven off the lower radiator carrier.
import std/math
import sculpt/[compose,gearwork]
import ./[forge,timing]
from ../breakwater/foundry import rz,rx,part,dial,casework,bar,beam,stud,strip

const drive = gearCrank(26,18,0.006,0.028,0.117)
let
  inputWheel=spurRim(26,0.006,0.056,0.026,0.00024,bevel=0.00077)
  drivenWheel=spurRim(18,0.006,0.036,0.026,0.00024,bevel=0.00077)

proc rotor(a:var Sculpture,m:Mount,big:bool) =
  let radius=if big:0.056'f32 else:0.036'f32
  a.part(m,if big:inputWheel else:drivenWheel,if big:iron else:steel,rz(0))
  a.dial(m,iron,0,0,0,0.019,0.031)
  for k in 0..4:
    let spoke=m.child("web" & $k,rz(k.float32*72))
    a.bar(spoke,if big:steel else:burnt,0,radius*0.59,0,0.013,radius,0.018,rz(8))
    a.strip(spoke,iron,0,radius*0.59,0.009,0.005,radius*0.52,0.002,rz(8))
    a.stud(spoke,if k==0:burnt else:iron,0,radius+0.006,0.014,0.0038)
  a.dial(m,burnt,0,0,0.016,0.016,0.005)
  a.socket(m,0,0,0.019,0.010)
  if big:
    for i in 0..9:
      a.stud(m.child("rivet" & $i,rz(i.float32*36+18)),mill,0,0.062,0.014,0.003)
    a.strip(m,scaleMail,0,0.041,0.011,0.009,0.02,0.002,rz(8))

proc scavengers*(a:var Sculpture,nose:Mount,t:float32) =
  if t<4.45:return
  for s in [-1'f32,1]:
    let u=clamp((t-4.85-0.046*s)/0.74,0'f32,1'f32)
    let extension=clamp((t-4.49-0.037*s)/0.32,0'f32,1'f32)
    let stow=1-extension*extension*(3-2*extension)
    let deploy=u*u*(3-2*u)
    # +Y points along the bumper. The guide rod runs outboard, clear
    # of the front faces of both hubs. Offset the cranks by a quarter turn.
    let base=nose.child("pump" & $s,moveBy(s*0.126,0.104+0.123*stow,2.308-0.191*stow)*rx(83*(1-deploy))*
      moveBy(0,0.022,0.077)*rz(-90*s))
    let degrees=s*pumpDegrees(t)
    let sample=drive.crankAt(degrees.float64*PI/180,PI/2,s.float64*PI/4)
    let cy=sample.centre[1].float32
    let pin=vec3(sample.pin[0].float32,sample.pin[1].float32,0.046)
    let endY=sample.slider[1].float32
    let wrist=vec3(0,endY,0.046)
    a.dial(base,steel,0,0.122,-0.079,0.026,0.367,rx(90))
    a.casework(base,spar,iron,0,0.131,-0.058,0.108,0.412,0.07)
    a.dial(base,recess,0,0,-0.029,0.085,0.023)
    a.dial(base,recess,0,cy,-0.029,0.059,0.023)
    a.rotor(base.child("sprocket0",rz(degrees)),true)
    a.rotor(base.child("sprocket1",moveBy(0,cy,0)*rz((sample.rotation*180/PI).float32)),false)
    a.dial(base,steel,pin[0],pin[1],0.026,0.010,0.044)
    a.beam(base,mill,pin,wrist,0.012)
    a.dial(base,burnt,pin[0],pin[1],0.046,0.016,0.017)
    a.socket(base,pin[0],pin[1],0.056,0.008)
    let ram=base.child("plunger0",moveBy(0,endY,0.046))
    a.dial(ram,mill,0,0.063,0,0.012,0.126,rx(90))
    a.dial(ram,steel,0,0,0,0.017,0.031)
    a.socket(ram,0,0,0.016,0.008)
    a.dial(base,iron,0,0.348,0.046,0.032,0.108,rx(90))
    for j in 0..3:
      a.dial(base,if j==0:burnt else:steel,0,0.299+j.float32*0.029,0.046,0.036,0.008,rx(90))
    a.casework(base,wedge,scaleMail,0,0.37,-0.007,0.086,0.115,0.082)
