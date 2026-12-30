## The cab, layered face, split fenders and articulated rescue claws.
import std/math
import ./deck, ./services
from sculpt/industrial import stampNumber,strokeWindow
from ./deployment import socketAt,drives,ankleLock,throwAt,kick
import ./[rockers,foundry,scales,hardware,gearbox,carriages,fascia,appliance]
from sculpt/asset_craft import machinedSleeveMesh, AssetCraftSpec

let bezelRing=machinedSleeveMesh(AssetCraftSpec(flutes:26),0.089,0.116,0.068,0.006,0.003)
export foundry

proc helmet(a:var Sculpture,m:Mount,f:float32) =
  let wake=phase(f,135,141)
  let eye=enamel(vec3(0.01,0.1,0.17),0.34,0.17,glow=vec3(0.79,1.23,1.34)*wake)
  a.casework(m,fairing,carbon,0,0,-0.01,1.13,1.19,0.9)
  a.casework(m,cowl,joint,0,-0.04,0.273,1.10,1.02,0.46)
  a.panel(m,dark,0,0.055,0.502,1.01,0.38,0.17)
  a.panel(m,glass,0,0.09,0.598,0.94,0.225,0.073)
  a.casework(m,casque,red,0,0.413,0,1.05,0.54,1.07)
  a.casework(m,cowl,wine,0,0.294,0.475,1.10,0.24,0.23)
  a.panel(m,joint,0,0.519,0.35,0.25,0.39,0.54,rx(-11))
  let badge=m.child("plate",moveBy(0,0.474,0.639)*rx(-11))
  a.bar(badge,alloy,0,0,0,0.224,0.124,0.016)
  a.stampNumber(badge.child("serial",moveBy(0,0,0.009)),240,0.071,seal)
  for s in [-1'f32,1'f32]:
    a.stud(badge,nickel,s*0.094,0,0.01,0.009)
  for k in 0..3:
    a.bar(badge,steel,0,0.083+0.029*k.float32,0,0.176,0.014,0.029,rx(19))
  a.casework(m,shieldStock,carbon,0,-0.357,0.43,0.69,0.525,0.435,rx(-10))
  a.faceRig(m,f)
  a.panel(m,joint,0,-0.096,0.646,0.122,0.22,0.115,rx(-16))
  for s in [-1'f32,1'f32]:
    for j in 0..2:
      a.bar(m,joint,s*(0.262+0.072*j.float32),0.388,0.549,0.023,0.165,0.026,rz(-s*17))
      a.stud(m,nickel,s*(0.266+0.061*j.float32),0.26+0.011*j.float32,0.68,0.019)
      a.bar(m,carbon,0.395*s,-0.27-j.float32*0.052,0.632,0.101,0.016,0.015,rz(-s*18))
    a.boss(m.child("temple" & $s,moveBy(s*0.713,0.007,-0.04)*ry(90*s)),0.96,s*52*wake,alloy)
    a.casework(m,cowl,red,0.302*s,0.258,0.59,0.598,0.18,0.17,rz(10*s))
    a.casework(m,fairing,alloy,0.382*s,-0.267,0.50,0.184,0.566,0.237,rz(-24*s))
    a.panel(m,joint,0.446*s,-0.15,0.576,0.124,0.372,0.118,rz(-24*s))
    a.bar(m,brass,0.448*s,-0.134,0.641,0.032,0.13,0.012,rz(-24*s))
    let side=if s<0:port else:starboard
    for i,stroke in gills[ord(side)]:
      let y=0.269+i.float32*0.068
      let gill=m.child("gill" & $side & $i,moveBy(0.456*s,y,0.27)*ry(57*s*stroke.flap(f)))
      a.bar(gill,steel,0.109*s,0,0.021,0.21,0.058,0.476)
      a.bar(gill,red,0.202*s,0,0.023,0.044,0.063,0.466)
      a.stud(gill,brass,0.176*s,0,0.266,0.016)
    let ear=m.child("comms" & $s,moveBy(0.568*s,0.009,-0.053)*ry(90*s))
    a.dial(ear,carbon,0,0,0,0.36,0.23)
    a.dial(ear,alloy,0,0,0.117,0.297,0.038)
    a.dial(ear,red,0,0,0.142,0.236,0.06)
    a.line(ear,brass,0,0,0.178,0.149)
    a.stud(ear,carbon,0,0,0.178,0.082)
    for i in 0..9:
      let mark=ear.child("rim" & $i,rz(i.float32*36))
      a.stud(mark,carbon,0,0.257,0.144,0.019)
    let mast=ear.child("mast",moveBy(0.12,0.20,0.032)*rz(79-61*phase(f,139,157)))
    a.panel(mast,joint,0,0.318,0,0.102,0.659,0.074)
    a.bar(mast,ember,0,0.496,0.037,0.085,0.207,0.034)
    a.bar(mast,eye,0,0.627,0,0.063,0.048,0.073)

proc cab(a:var Sculpture,m:Mount,f,screen:float32) =
  # Open elevator well. Front bulkhead, lower crossmember and two
  # jambs replace the solid cab blocks that bisected the stowed pilot.
  a.panel(m,carbon,0,-0.12,0.735,2.27,1.47,0.44)
  let well=m.child("well",rx(0))
  a.panel(well,wine,0,0.39,0.681,2.24,0.90,0.288)
  a.panel(well,carbon,0,-0.696,-0.025,2.27,0.318,1.08)
  for s in [-1'f32,1'f32]:
    a.bar(well,carbon,1.026*s,-0.04,-0.02,0.218,1.34,1.067)
    a.bar(well,wine,1.01*s,0.71,0.044,0.227,0.26,0.978)
    a.bar(well,steel,0.929*s,0.84,0.044,0.073,0.042,0.946)
  a.panel(m,joint,0,-0.647,0.84,2.17,0.677,0.57)
  a.casework(m,cowl,red,0,0.084,0.843,2.46,0.41,0.62)
  a.liftBay(m,screen)
  a.booster(m,f,screen)
  a.panel(m,carbon,0,-0.768,1.12,1.60,0.271,0.391)
  a.bar(m,joint,0,-0.769,1.318,0.62,0.154,0.08)
  for i in -2..2:a.bar(m,alloy,0.079*i.float32,-0.764,1.362,0.035,0.101,0.018)
  for side in RigSide:
    let s=side.signOf
    let move=conversion(f,side)
    a.cabOver(m,s,f)
    let fold=phase(f+5*s,84,122)
    let shell=m.child("windscreen" & $s,move.glass.pose)
    for j in [-1'f32,1'f32]:
      a.piston(m,vec3(s*0.52+0.32*j,0.41,0.587),
        move.glass.pose.socketAt(j*0.324,0.066,-0.083),0.055)
    a.drawIntake(shell,f,s)
    a.cabGlass(shell,s,f)
    a.bar(shell,carbon,0,-0.318,0.21,0.619,0.032,0.037,rz(s*5))
    a.beam(shell,joint,vec3(0.272*s,-0.435,0.2),vec3(0,-0.31,0.218),0.019)
    a.bar(shell,chalk,0,0.468,0.1,0.708,0.05,0.054)
    for k in [innerPane,outerPane]:
      let x=if k==innerPane: -s*0.548 else:s*0.548
      let wing=side.piece(k).atFrame(screen)*moveBy(x,0,0)
      let pane=shell.child($k,wing)
      a.panel(pane,dark,0,0,0,0.196,0.991,0.206)
      a.panel(pane,seal,0,0,0.115,0.192,0.907,0.077)
      a.panel(pane,glass,0,0,0.171,0.166,0.829,0.038)
      for q in [-1'f32,1'f32]:
        a.piston(shell,vec3(x*0.61,q*0.336,-0.061),wing.socketAt(0,q*0.336,-0.066),0.029)
        a.fasten(pane,0,q*0.448,0.153,0.41)
    let track=shell.child("screen",moveBy(0,0.429,0.236)*rz(180))
    a.scales(track,shutter,shutterAt(screen,f,s),joint,alloy,7,
      vent=max(pulse(f-3*s,154,176,197),chestDraw.reliefAt(f-4,s)))
    let lamp=move.lamp.pose
    let fender=m.child("fender" & $s,lamp)
    let pivot=vec3(s*1.088,-0.161,0.41)
    let seat=lamp.socketAt(0,0.068,-0.388)
    let elbow=lerp(pivot,seat,0.52)+vec3(s*0.046,-0.239-0.48*sin(move.lamp.progress*Turn/2),0.073)
    a.piston(m,pivot,elbow,0.103)
    a.piston(m,elbow,seat,0.093)
    a.dial(m,joint,elbow[0],elbow[1],elbow[2],0.151,0.215)
    a.dial(m,brass,elbow[0],elbow[1],elbow[2]+0.114,0.091,0.025)
    a.lineSet(m,pivot+vec3(0,0.098,0),seat+vec3(0,0.103,0),1.04)
    # Only the crosshead follows the main rail rigidly. The painted
    # skins, optics and amber apron telescope out of it in separate beats.
    a.panel(fender,carbon,0,0.058,-0.238,0.49,0.341,0.333)
    a.bar(fender,steel,0,0.055,-0.057,0.56,0.116,0.129)
    a.dial(fender,brass,0,0.06,0.019,0.079,0.061)
    template driveSkin(k:NosePart,anchor,mate:Vec3,r:float32):Mount =
      block:
        let pose=side.piece(k).atFrame(screen)
        a.piston(fender,anchor,pose.socketAt(mate[0],mate[1],mate[2]),r)
        fender.child($k,pose)
    let hood=driveSkin(brow,vec3(0,0.139,-0.238),vec3(0,0.314,0.035),0.049)
    a.casework(hood,cowl,paint,0,0.355,-0.068,0.683,0.25,0.615)
    a.bar(hood,steel,0,0.221,0.202,0.619,0.102,0.156)
    a.bar(hood,ice,0,0.229,0.3,0.555,0.042,0.046)
    let flank=driveSkin(cheek,vec3(0.203*s,0.042,-0.283),vec3(0.32*s,0.03,-0.031),0.046)
    a.casework(flank,cowl,wine,s*0.35,0.012,-0.017,0.093,0.415,0.49)
    a.bar(flank,paint,s*0.395,0.014,-0.112,0.063,0.482,0.786)
    a.bar(flank,dark,s*0.433,0.061,-0.042,0.031,0.191,0.689)
    a.bar(flank,ice,s*0.45,0.119,0.146,0.013,0.026,0.291)
    for k in [inboard,outboard]:
      let x=if k==inboard: -s*0.13 else:s*0.13
      let scan=pulse(f,211+3*s,226+3*s,248+3*s)
      let optic=side.piece(k).atFrame(screen)*moveBy(x,0.053,0.227)*ry(-s*27*scan)
      let pod=fender.child($k,optic)
      a.piston(fender,vec3(x,0.054,-0.06),optic.socketAt(0,0,-0.074),0.069)
      a.dial(pod,carbon,0,0,-0.028,0.123,0.178)
      a.part(pod,bezelRing,alloy,moveBy(0,0,0.081)*rx(90))
      a.dial(pod,glass,0,0,0.115,0.087,0.026)
      a.dial(pod,ice,0,0,0.139,0.061,0.024)
      a.line(pod,nickel,0,0,0.127,0.081)
    # One smoked fascia slides down and opens the paired search lamps.
    let unveil=phase(f,if side==port:64 else:56,if side==port:80 else:68)
    let lensCover=fender.child("daylight",moveBy(0,0.039-0.315*unveil,0.418+0.056*unveil)*rx(62*unveil))
    a.bar(lensCover,dark,0,0,0,0.791,0.322,0.064)
    a.bar(lensCover,ice,0,0.08,0.036,0.724,0.038,0.014)
    a.bar(lensCover,glass,0,-0.051,0.034,0.71,0.146,0.012)
    for k in 0..2:
      a.bar(lensCover,white,s*(0.088+k.float32*0.092),-0.044,0.044,0.071,0.048,0.013)
    let chin=driveSkin(apron,vec3(0,-0.058,-0.225),vec3(0,-0.256,0.033),0.056)
    a.casework(chin,cowl,paint,0,-0.294,-0.08,0.586,0.284,0.611)
    a.bar(chin,chalk,0,-0.157,0.251,0.617,0.075,0.033)
    a.bar(chin,amber,0.212*s,-0.315,0.258,0.123,0.053,0.035)
    for j in 0..3:
      a.strip(chin,joint,s*(-0.224+j.float32*0.062),-0.312,0.262,0.032,0.128,0.049,rz(-s*31))
    # The black bumper shoes leave the lamp behind and flank the winch.
    let shoe=side.piece(corner).atFrame(screen)*moveBy(s*1.13,-0.84,1.073)
    let latch=m.child("bumper" & $side,shoe)
    a.piston(m,vec3(s*0.715,-0.643,0.842),shoe.socketAt(0,0,-0.113),0.068)
    a.casework(latch,cowl,bright,0,0,0,0.707,0.247,0.427)
    a.bar(latch,alloy,s*0.037,-0.08,0.262,0.942,0.206,0.346)
    a.bar(latch,carbon,s*0.078,0.139,0.206,0.721,0.192,0.284)
    a.bar(latch,bright,s*0.093,0.142,0.351,0.631,0.039,0.016)
    a.bar(latch,rubber,s*0.033,-0.029,0.44,0.935,0.043,0.035)
    a.bar(latch,alloy,0,0.042,0.164,0.826,0.119,0.455)
    a.bar(latch,rubber,s*0.431,-0.078,0.184,0.137,0.203,0.424)
    a.panel(latch,ember,-0.14*s,-0.012,0.222,0.234,0.147,0.065)
    for j in [-1,1]:a.stud(latch,nickel,j.float32*0.242,0,0.227,0.024)
    let vault=pulse(f+5*s,79,97,120)
    let roof=m.child("roof" & $s,moveBy(s*(0.609+1.005*fold+0.18*vault),
      1.247+0.196*fold+0.514*vault,-0.017-0.63*vault-0.175*fold)*rz(-s*fold*24)*rx(29*vault))
    # The six roof panels hinge on the inboard spine. The shoes drive
    # opposite the outer edge, exposing the bronze rams during the lift.
    a.bar(roof,carbon,-s*0.515,0,-0.03,0.154,0.182,1.52)
    a.bar(roof,steel,0.11*s,-0.08,0.52,0.97,0.062,0.17)
    for i,stroke in canopy[ord(side)]:
      let z=0.656-i.float32*0.262
      let angle=(38+4*i.float32)*stroke.flap(f)
      let hinge=moveBy(-0.50*s,0,z)*rz(s*angle)
      let slat=roof.child("canopy" & $i,hinge)
      a.casework(slat,roofSkin,if i==1:ember else:red,0.553*s,0,0,1.078,0.137,0.247)
      a.bar(slat,steel,0.546*s,-0.073,0,0.911,0.043,0.158)
      a.bar(slat,chalk,0.898*s,0.072,0,0.083,0.012,0.234)
      a.bar(slat,joint,1.039*s,0.028,0,0.092,0.102,0.238)
      a.dial(slat,alloy,0,0,0,0.083,0.246)
      a.piston(roof,vec3(-0.352*s,-0.181,z),hinge.socketAt(0.73*s,-0.071,0),0.041)
      a.coolerCore(slat.child("vent",moveBy(s*0.524,-0.094,0)*rx(90)),service,0.672,0.132,0.022,pulse(f-2*i.float32-4*s,84,108,150))
    a.bar(roof,carbon,0,0.131,0.449,1.112,0.098,0.259)
    for j in 0..5:
      let flash=if sin(f*0.69+s*1.52)>0.07:amber else:ember
      a.bar(roof,if j in 2..4:ice else:flash,-0.416+0.167*j.float32,0.14,0.581,0.139,0.061,0.045)
    a.bar(roof,carbon,0.552*s,-0.23,0.076,0.12,0.481,0.68)
    let close=phase(f,42+2*s,58+2*s)
    let cabSlide=phase(f,42+2*s,54+2*s)
    let parked=moveBy(s*0.904*(1-cabSlide)-min(s,0'f32)*0.115*pulse(f,107,111,117),-0.011*(1-close),0.224*(1-close)-0.073*close+0.073*move.hatch.progress)
    let mount=parked*move.hatch.pose
    let hatch=m.child("door" & $s,mount)
    for j in [-1'f32,1'f32]:
      a.piston(m,vec3(s*0.948,-0.428+j*0.212,0.572),mount.socketAt(0,j*0.219,-0.016),0.048)
    a.cabDoor(hatch,s,close,0.816,false)
    let step=m.child("cabStep" & $s,moveBy(1.682*s,-0.411,0.799)*ry(s*90)*rx(91*phase(f,56,73)))
    a.bar(step,paint,0,0.074,-0.271,0.842,0.981,0.409)
    a.bar(step,paint,0,0,-0.126,0.674,1.025,0.448)
    a.bar(step,alloy,0,0.232,0.104,0.63,0.028,0.044)
    a.bar(step,paint,0,0.378,0.088,0.636,0.244,0.09)
    a.bar(step,carbon,0,0.382,0.139,0.616,0.162,0.012)
    for k in 0..1:
      let h= -0.393+0.267*k.float32
      a.bar(step,rubber,0,h+0.082,0.109,0.518,0.167,0.054)
      a.bar(step,bright,0,h,0.147,0.553,0.041,0.159)
    a.circuit(step.child("pressure",moveBy(0,0.341,0.149)),0.56,s*f*9)
    a.bar(step,amber,0,0.085,0.109,0.122,0.052,0.033)
    a.bar(roof,paint,0.056*s,0.059,0.018,1.242,0.136,1.517)
    a.bar(roof,carbon,0,0.19,0.423,1.182,0.085,0.351)
    for k in 0..7:
      a.bar(roof,if k in [3,4]:white else:tail,(k.float32-3.5)*0.142,0.266,0.457,0.137,0.102,0.275)
    a.bar(roof,glass,0.616*s,-0.23,0.076,0.016,0.454,0.582)
    a.beam(m,carbon,vec3(1.1*s,0.53,0.429),vec3(1.484*s,0.70,0.368),0.032)
    a.panel(m,joint,1.51*s,0.704,0.368,0.173,0.358,0.124)
    a.bar(m,amber,1.51*s,0.734,0.436,0.144,0.044,0.016)
    for k in 0..2:
      a.beam(m,alloy,vec3(s*0.73,0.016+k.float32*0.061,1.179),vec3(s*0.978,0.016+k.float32*0.061,1.143),0.013)
    let spine=m.child("collar" & $s,moveBy(0.96*s,0.8,-0.506)*rz(-s*fold*33)*ry(s*15))
    a.scales(spine,collar,phase(f,107+3*s,139+3*s)-0.58*pulse(f+5*s,154,167,189),wine,ember,
      vent=pulse(f-5*s,128,150,194))
    let stack=m.child("exhaust" & $s,moveBy(1.06*s,0.18,-0.803)*rz(s*fold*(-23)))
    for j in 0..1:
      let h=0.78+j.float32*0.15+fold*0.72
      let x=(j.float32-0.5)*0.24
      a.beam(stack,alloy,vec3(x,-0.51,0),vec3(x,h,0),0.101)
      a.beam(stack,dark,vec3(x,h,0),vec3(x,h+0.012,0),0.079)
      for k in 0..4:
        let stroke=drives[side].collars[j][k].throwAt(f)
        let y=h-0.175-k.float32*0.071+(0.139-0.024*k.float32)*stroke
        let band=stack.child("band" & $j & "_" & $k,moveBy(x,y,0))
        a.dial(band,if k==0:brass else:carbon,0,0,0,0.111,0.034,rx(90))
        a.dial(band,joint,0,0.011,0,0.113,0.007,rx(90))

proc claw(a:var Sculpture,m:Mount,l:Limb,s,f,open,plant:float32,digitOffsets:array[4,float32])=
  let grip=phase(f,136+s*6,145+s*6)-0.78*pulse(f,166,183,216)
  a.panel(m,carbon,0,0,-0.013,0.64,0.615,0.49)
  a.panel(m,red,0,-0.277,-0.005,0.629,0.149,0.451)
  let palm=m.child("metacarpal",rx(0))
  if l.contactKit:
    a.equalize(palm,l.fingerLoad,open,plant,s)
    a.casework(palm,shieldStock,wine,0,0.02,0.238,0.608,0.474,0.073)
    for i,u in l.fingerLoad:
      let x=(i.float32-1.5)*0.142
      let rail=palm.child("guide" & $i,moveBy(x,0,0.295))
      a.panel(rail,carbon,0,0,0,0.117,0.393,0.059)
      let ram=rail.child("rack",moveBy(0,0.094-0.196*u,0.041))
      a.casework(ram,cowl,alloy,0,0,0,0.095,0.186,0.032)
      for k in -2..2:a.bar(ram,brass,0,0.029*k.float32,0.021,0.073,0.009,0.011)
      for q in [-1'f32,1]:
        a.beam(rail,nickel,vec3(0.048*q,-0.18,0.031),vec3(0.048*q,0.18,0.031),0.008)
  for i,u in l.fingerLoad:
    let finger=m.child("digit" & $i,rx(0))
    for j,at in digitPose(s,f+digitOffsets[i],open,plant,i,u,l.contactKit):
      let b=finger.child("link" & $j,at)
      a.dial(b,alloy,0,0,0,0.082,0.137,ry(90))
      a.panel(b,if j==0:joint else:carbon,0,0,-0.109,0.129,0.162,0.182)
      a.bar(b,if j==0:alloy else:joint,0,-0.079,-0.096,0.11,0.039,0.112)
      if l.contactKit:a.tendon(b,j,u)
  let thumb=m.child("thumb",moveBy(-s*0.294,0.052,0.046)*ry(s*(40-25*grip))*rx(51))
  a.panel(thumb,alloy,0,0,-0.092,0.186,0.205,0.28)
  a.panel(thumb,joint,0,0,-0.31,0.165,0.185,0.245,ry(-32*s))

func socket*(p:Pose,x,y,z:float32):Vec3=apply(p,localPoint(x,y,z)).rawVec3

proc leg(a:var Sculpture,m:Mount,l:Limb,s,f:float32) =
  let drive=drives[if s<0:port else:starboard]
  let thigh=m.child("thigh",l.thigh)
  a.casework(thigh,fairing,carbon,0,0,0,0.73,0.74,1.315)
  a.casework(thigh,shieldStock,joint,0,-0.35,0.132,0.805,0.187,0.998)
  a.casework(thigh,shieldStock,red,0,-0.443,0.102,0.628,0.12,0.87)
  a.bar(thigh,chalk,0,-0.505,0.113,0.116,0.015,0.826)
  a.dial(thigh,joint,0,-0.235,-0.629,0.312,0.943,ry(s*90))
  a.piston(m,vec3(0.75*s,0,0),l.thigh.socket(0,0,0.21),0.255)
  for i in [-1'f32,1'f32]:
    let (top,low)=(l.thigh.socket(i*0.396,0.03,0.459),l.shin.socket(i*0.396,0.045,0.26))
    if not l.severed:a.piston(m,top,low,0.083)
    else: # The leg has come off. Each half of the ram stays with its own end.
      a.piston(m,top,l.thigh.socket(i*0.41,0.12,-0.42),0.083)
      a.piston(m,low,l.shin.socket(i*0.37,-0.06,0.93),0.06)
    a.piston(m,vec3(0.29*s,0.288,i*0.14),l.thigh.socket(0,-0.264*i,0.294),0.122)
  let plate=thigh.child("hydraulics",moveBy(0,-0.524,0.03)*rx(90))
  for q in [-1'f32,1'f32]:
    a.piston(plate,vec3(q*0.286,-0.53,-0.068),vec3(q*0.29,0.481,-0.028),0.061)
    a.rib(plate,steel,q*0.214,0.073,0.054,0.162,0.575,0.081,rz(9*q))
    a.fasten(plate,q*0.205,0.151,0.103,0.84)
  a.circuit(plate.child("feed",moveBy(0,0.215,0.132)),0.562,s*(f*8+67*drive.knee.throwAt(f)))
  a.pumpRotor(plate.child("brake",moveBy(0,-0.14,0.138)),service,0.363,s*(f*3+228*drive.knee.throwAt(f)))
  a.boss(plate.child("knee",moveBy(0,-0.533,-0.019)),1.16,64*drive.knee.throwAt(f),red)
  let k=m.child("shin",l.shin)
  a.casework(k,fairing,joint,0,0,0,0.78,0.805,1.32)
  a.casework(k,shieldStock,red,0,-0.321,-0.045,0.955,0.43,1.37)
  a.casework(k,shieldStock,carbon,0,-0.531,-0.063,0.718,0.129,1.03)
  a.casework(k,fairing,alloy,0,-0.599,-0.148,0.517,0.116,0.815)
  let shank=k.child("shinPlates",moveBy(0,-0.669,-0.611)*rx(90))
  let tuck=if s>0:phase(f,167,184)-ankleLock.throwAt(f) else:0'f32
  a.scales(shank,greave,drive.shin.throwAt(f)-0.49*tuck,red,alloy,6,
    vent=max(pulse(f-3*s,115,130,155),pulse(f+6*s,185,200,223)))
  for q in [-1'f32,1]:
    a.circuit(shank.child("feed" & $q,moveBy(q*0.379,0.436,0.034)*rz(-90*q)),0.381,s*(f*9+q*76))
  for q in [-1'f32,1'f32]:
    a.beam(shank,joint,vec3(q*0.374,-0.02,-0.065),vec3(q*0.432,0.893,-0.088),0.051)
    for j in 0..3:
      let slide=drive.guards[ord(q>0)][j].throwAt(f)
      let y=0.092+j.float32*0.225
      let reach=0.143*slide
      let guide=shank.child("guide" & $q & $j,moveBy(q*0.403,y,-0.034))
      a.piston(guide,vec3(-q*0.049,0,0),vec3(q*(0.022+reach),0,0),0.034)
      let cover=guide.child("edge",moveBy(q*reach,0,0)*ry(q*(27+36*slide)))
      a.rib(cover,if j==0:alloy else:wine,0,0,0,0.146,0.174,0.111,rz(q*17))
      a.fasten(cover,0,0,0.06,0.7)
    if s<0 and l.contactKit:
      # Paired ankle slides drive the shoe ahead while the shin folds.
      a.piston(m,l.shin.socket(q*0.30,-0.24,-0.55),l.foot.socket(q*0.30,-0.17,-0.12),0.205)
      a.piston(m,l.shin.socket(q*0.21,-0.42,-0.19),l.foot.socket(q*0.21,-0.66,-0.12),0.126)
    a.lineSet(m,l.shin.socket(q*0.344,-0.503,-0.491),l.foot.socket(q*0.386,-0.742,-0.05),0.986)
  a.casework(k,shieldStock,red,0,-0.531,0.616,0.77,0.312,0.514,rx(14))
  a.bar(k,chalk,0,-0.685,0.625,0.626,0.035,0.113,rx(14))
  a.bar(k,amber,0,-0.699,0.582,0.346,0.026,0.045)
  a.dial(k,alloy,0,0,-0.67,0.232,0.94,ry(90))
  for i in 0..1:
    let b=if i==0:thigh else:k
    let side=if s<0:port else:starboard
    let carriage=conversion(f-7*i.float32,side).tank
    let stagger=(1-2*i.float32)*0.285*carriage.progress
    let tank=moveBy(0,0,stagger)*carriage.pose
    let slot=b.child("tank",tank)
    for j in [-1'f32,1'f32]:
      a.piston(b,vec3(0.136*s,0.199,j*0.38),tank.socketAt(0,-0.137,j*0.412),0.072)
    a.casework(slot,fairing,if i==0:red else:wine,0,0,0,0.784,0.354,1.059)
    a.casework(slot,cowl,carbon,0,0.175,0,0.715,0.091,1.022)
    let vent=slot.child("cooling",moveBy(0,0.231,0.553)*rx(-90))
    let delay=i.float32*7+2*s
    a.scales(vent,radiator,phase(f,57+delay,94+delay)-0.65*phase(f,148,184),steel,alloy,
      vent=pulse(f-delay,82,118,155))
    a.bar(slot,chalk,s*0.382,0.028,0,0.042,0.114,0.794)
  let boot=m.child("boot",l.foot)
  a.panel(boot,rubber,0,-0.29,-0.55,soleSize[0],soleSize[1],soleSize[2])
  a.panel(boot,joint,0,-0.29,-0.36,1.104,1.49,0.181)
  a.boss(boot.child("ankle",moveBy(s*0.568,-0.248,-0.26)*ry(s*90)),1.06,61*(if s>0:ankleLock.throwAt(f) else:phase(f,164,197)),steel)
  a.casework(boot,cowl,red,0,-0.444,-0.182,1.064,1.106,0.31,rx(5))
  a.casework(boot,cowl,carbon,0,-0.886,-0.23,1.111,0.291,0.24)
  # Replaceable steel toe guard. Leave the bottom rubber in contact.
  a.bar(boot,steel,0,-1.002,-0.263,0.966,0.044,0.21)
  # The toe teeth stay flush with the rubber until the leg lifts.
  let gear=gather[if s<0:port else:starboard]
  let extent=gear.rollAt(Tick(round(f*2000).int64)).approach
  for j in -2..2:
    let shoe=boot.child("cap" & $j,moveBy(j.float32*0.161,-1.012-0.038*extent,-0.535)*rx(90))
    a.bar(shoe,carbon,0,0,0,0.155,0.138,0.031)
    a.bar(shoe,steel,0,0.062,0.016,0.142,0.016,0.025,rx(-27))
    a.fasten(shoe,0,0.003,0.016,0.62)
    if l.contactKit:a.toeRatchet(shoe,l.toeLoad[j+2])
  for i in -3..3:
    a.bar(boot,alloy,i.float32*0.119,-1.027,-0.262,0.057,0.031,0.185)
  for j in -2..2:
    let t=j.float32
    a.panel(boot,steel,0.208*t,-1.001,-0.452,0.192,0.067,0.158)
    a.fasten(boot,0.208*t,-1.016,-0.456,0.83,rx(90))
  a.bar(boot,ice,0,-1.015,-0.142,0.78,0.037,0.033)
  for j in [-1,1]:
    a.bar(boot,tail,j.float32*0.36,0.122,-0.649,0.18,0.072,0.019)
    a.beam(boot,joint,vec3(j.float32*0.372,0.193,-0.326),vec3(j.float32*0.372,0.139,0.064),0.122)

func mantlePhase(side:RigSide,f:float32):float32 =
  let s=side.signOf
  let deploy=0.64*phase(f,71+s*4,116+s*4)+0.36*drives[side].mantle.throwAt(f)
  deploy-0.39*shoulderRelief.reliefAt(f,s)-0.54*pulse(f-5*s,187,200,226)

# A leaf still closing in the opposite direction cancels the visible
# impact on its carrier. Hold the leading leaf through the rebound.
static:
  for side in RigSide:
    let seat=drives[side].mantle.strokeWindow.seat*24
    for offset in -1..1:
      doAssert mantle.foldAt(mantlePhase(side,seat+offset.float32))[0].progress==1,
        $side & " mantle lead plate must seat before the shoulder strikes"

proc arm(a:var Sculpture,m:Mount,l:Limb,s,f,open,plant,clawFrame:float32,digitOffsets:array[4,float32])=
  let side=if s<0:port else:starboard
  let drive=drives[side]
  let upper=m.child("upper",l.arm)
  a.casework(upper,fairing,carbon,0,0,0.367,0.533,0.558,0.616)
  a.dial(upper,joint,0,0,-0.249,0.202,0.75)
  a.dial(upper,brass,0,0,-0.256,0.226,0.068)
  a.dial(upper,alloy,0,0,-0.61,0.293,0.796,ry(90))
  a.casework(upper,casque,red,0,0.12,0.484,0.897,0.833,0.779)
  a.casework(upper,cowl,ember,0,-0.237,0.448,0.831,0.204,0.755)
  a.panel(upper,chalk,0,0.0,0.881,0.803,0.163,0.042)
  let bearing=upper.child("trunnion",moveBy(0.411*s,0.102,0.387)*ry(90*s))
  a.dial(bearing,wine,0,0,-0.028,0.319,0.124)
  a.line(bearing,alloy,0,0,0.036,0.294)
  a.pumpRotor(bearing.child("swing",moveBy(0,0,0.159)),service,0.499,s*(f*5+103*open-24*plant))
  a.circuit(upper.child("lift",moveBy(s*0.049,-0.341,0.426)*rx(90)*rz(180)),0.534,s*(f*6+289*open))
  a.boss(bearing,1.20,103*open-24*plant,brass)
  # Pack the shoulder leaves above the fender until its slide clears.
  let stow=1-phase(f,70-s*4,82-s*4)
  # The mantle kicks against the trunnion without pulling the arm.
  let flare=phase(f,125,139)-drive.mantle.throwAt(f)-0.55*drive.mantle.kick(f)
  let shoulder=upper.child("mantle",moveBy(0,-0.526+0.435*stow,0.839)*rx(90+19*flare)*rz(180))
  a.scales(shoulder,mantle,mantlePhase(side,f),
    red,ember,5,vent=max(shoulderRelief.reliefAt(f-8,s),pulse(f+4*s,199,215,235)))
  for j in [-1'f32,1'f32]:
    a.damper(m,l.arm.socket(j*0.298,-0.334,0.287),l.fore.socket(j*0.276,-0.319,0.309),0.96)
    a.lineSet(m,l.arm.socket(j*0.401,-0.17,0.29),l.fore.socket(j*0.416,-0.28,0.046),0.92)
  let b=m.child("grip",l.fore)
  a.dial(b,carbon,0,0,-0.628,0.3,0.588)
  a.dial(b,joint,0,0,0.404,0.211,0.391)
  a.dial(b,brass,0,0,0.419,0.245,0.062)
  a.casework(b,fairing,wine,0,0,-0.06,0.805,0.77,0.756)
  a.casework(b,shieldStock,red,0,-0.242,-0.043,0.837,0.48,0.808)
  a.casework(b,cowl,chalk,0,-0.481,-0.062,0.827,0.042,0.248)
  a.panel(b,carbon,0,-0.51,0.279,0.587,0.057,0.411)
  for j in -2..2:
    a.bar(b,alloy,j.float32*0.095,-0.546,0.28,0.046,0.028,0.319)
  # Telescoping teeth emerge from the solid top of the wrist. The tips
  # rest below the housing so the closed silhouette stays continuous.
  for i,stroke in cuffs[ord(side)]:
    let u=stroke.flap(f)
    let z=0.455-i.float32*0.13
    let shoe=b.child("cuff" & $i,moveBy(0.039*s,0.318+0.286*u,z)*rz(-s*19*u))
    a.bar(shoe,steel,0,-0.113,0,0.464,0.266,0.094)
    a.bar(shoe,if i mod 3==1:chalk else:ember,0,0.017,0,0.588,0.047,0.118)
    a.bar(shoe,brass,s*0.196,-0.094,0,0.036,0.179,0.098)
  let plate=b.child("vents",moveBy(0.405*s,0,0)*ry(s*90))
  a.casework(plate,cowl,carbon,0,0,0,1.04,0.54,0.097)
  let cover=a.wristDrive(plate,f,s)
  let stock=cover.child("vanes",moveBy(-0.49,0,0.024)*rz(-90))
  let sleeve=phase(f,62+s*3,99+s*3)-0.68*drive.sleeve.throwAt(f)
  a.scales(stock,bracer,sleeve-0.46*pulse(f-3*s,99,112,127)+0.61*pulse(f+4*s,170,197,221),
    alloy,brass,vent=wristRelief.reliefAt(f,s))
  let wrist=b.child("wrist",moveBy(0,-0.517+0.131*(1-phase(f,66,77)),-0.324)*rx(90))
  a.pumpRotor(wrist.child("drive",moveBy(0,0,0.024)),service,0.38,s*(97*phase(f,95,167)+180*plant+f*3))
  a.circuit(b.child("gripFeed",moveBy(0,-0.555,0.232)*rx(90)),0.481,s*(f*8+166*plant))
  a.dial(wrist,steel,0,0,-0.015,0.207,0.073)
  for q in [-1'f32,1'f32]:
    let flap=b.child("blade" & $q,moveBy(0.372*q,-0.464+0.126*(1-phase(f,66,77)),-0.184)*rx(90)*
      ry(q*(6+30*phase(f,86,146)))*rz(q*(2+14*phase(f,72,119))))
    a.rib(flap,steel,0,0,0,0.203,0.871,0.11)
    a.rib(flap,red,0,0,0.068,0.142,0.668,0.055)
    a.fasten(flap,0,0.121,0.092)
  a.claw(m.child("claw",l.fist),l,s,clawFrame,open,plant,digitOffsets)


# Retract the stub axle onto the frame rail. The arm has its own drive.
proc axleDrive(a:var Sculpture,b:Mount,cab,w:Pose,s:float32) =
  let carrier=b.child("axleDrive",rx(0))
  let root=cab.socket(s*0.79,-0.18,-0.81)
  a.beam(carrier,joint,cab.socket(s*0.85,-0.25,-0.42),root,0.145)
  let bearing=carrier.child("trunnion",root.shift*ry(s*90))
  a.dial(bearing,carbon,0,0,0,0.215,0.224)
  a.dial(bearing,brass,0,0,0.115,0.159,0.038)
  a.stud(bearing,joint,0,0,0.146,0.091)
  let journal=w.socket(-s*0.205,0,0)
  a.piston(carrier,root,journal,0.164)
  for q in [-1'f32,1'f32]:
    a.piston(carrier,root+vec3(0,0.166*q,0),w.socket(-s*0.195,0.203*q,0),0.059)

proc dress*(a:var Sculpture,p:Deployment,f,screen:float32,starboardClawFrame= -1'f32,
            starboardOffsets=default(array[4,float32]))=
  let base=root().child("rescue",p.body)
  a.rescueDeck(base,f)
  a.casework(base,cowl,carbon,0,0,0,1.755,0.92,1.124)
  a.panel(base,joint,0,-0.124,0.49,1.47,0.739,0.337)
  a.casework(base,cowl,red,0,-0.172,0.642,0.765,0.467,0.16)
  a.chevrons(base,0,-0.132,0.734,0.7,chalk)
  let chest=base.child("cab",p.cab)
  a.cab(chest,f,screen)
  a.outriggers(chest,f)
  a.thorax(base,p,f)
  for s in [-1'f32,1]:
    a.circuit(chest.child("feed" & $s,moveBy(s*0.464,-0.675,1.313)),0.752,s*(screen*8+210*p.lift))
  a.helmet(base.child("pilot",p.helmet),f)
  a.piston(base.child("neck",rx(0)),p.cab.socket(0,-0.53,-0.415),p.helmet.socket(0,-0.46,0),0.223)
  a.beam(base,carbon,vec3(0,-0.18,0),p.cab.socket(0,-0.77,0.08),0.215)
  for j in [-1,1]:
    let x=0.34*j.float32
    a.piston(base,vec3(x,-0.21,0.398),p.cab.socket(x,-0.66,0.387),0.089)
  for i in 0..5:
    a.panel(base,joint,0,0.249+0.196*i.float32*p.lift,0.418-0.082*i.float32*(1-p.lift),1.21-0.031*i.float32,0.14,0.293,rx(-9))
  for side in RigSide:
    let s=side.signOf
    let b=base.child($side,identity[Local,Local]())
    let l=p.sides[side]
    let harness=b.child("pauldron",l.arm*moveBy(0,0,0.47))
    for j in 0..3:
      a.bar(harness,alloy,0.42*s,-0.116+j.float32*0.098,0.464,0.083,0.043,0.018)
    let fwd=b.child("storage",l.thigh*moveBy(0,0.731,0))
    for k in [-1'f32,1'f32]:
      a.beam(fwd,alloy,vec3(0.478*k,0.133,-0.65),vec3(0.478*k,0.133,0.65),0.028)
      for j in [-1,1]:
        a.beam(fwd,carbon,vec3(0.478*k,0.125,j.float32*0.601),vec3(0.478*k,-0.04,j.float32*0.601),0.043)
    a.bodywork(b,side,l,f)
    a.leg(b,l,s,f)
    a.arm(b,l,s,f,p.open,(if side==starboard:p.brace.engaged else:0),
      (if side==starboard and starboardClawFrame>=0:starboardClawFrame else:f),
      (if side==starboard:starboardOffsets else:default(array[4,float32])))
    a.piston(b,vec3(s*0.57,-0.26,0.298),p.cab.socket(s*0.68,-0.54,0.379),0.129)
    a.piston(b.child("shoulderDrive",rx(0)),p.cab.socket(s*1.055,0.225,-0.12),l.arm.socket(0,0,0.51),0.243)
    for j,w in l.wheels:
      if j==0:
        a.axleDrive(b,p.cab,w,s)
      else:
        let axle=if j==1:l.thigh.socket(0,0,-0.67+0.17*p.lift) else:l.shin.socket(0,0,-0.55+0.13*p.lift)
        a.beam(b.child("rearDrive" & $j,rx(0)),joint,axle,w.translationPart,0.162)
      let hub=b.child("wheel" & $j,w)
      let spin=p.roadState.wheelTravel(s*1.625)/tireR
      a.wheel(hub,s,spin)
      let windup=wheelPhase(f,s,j)
      let hubcap=hub.child("iris",ry(90*s)*moveBy(0,0,0.242+0.033*windup)*rz(s*windup*43))
      a.dial(hubcap,carbon,0,0,-0.028,0.285+0.132*windup,0.052)
      a.scales(hubcap,shield,windup,if j==0:carbon else:joint,if j==0:alloy else:brass,
        vent=wheelPhase(f-9,s,j)-wheelPhase(f-43,s,j))
      a.line(hubcap,red,0,0,0.016,0.147+0.021*windup)
      a.dial(hubcap,carbon,0,0,0.018,0.117,0.044)
      a.pumpRotor(hubcap.child("reducer",moveBy(0,0,0.044)),service,0.225,s*(windup*137+spin*30))
      let wheelFace=hub.child("wheelFace",pitch(radians(spin))*ry(90*s)*moveBy(0,0,0.301-0.126*windup))
      a.dial(wheelFace,joint,0,0,0,0.356,0.054)
      a.line(wheelFace,alloy,0,0,0.03,0.343)
      a.dial(wheelFace,alloy,0,0,0.019,0.168,0.091)
      a.dial(wheelFace,carbon,0,0,0.057,0.091,0.08)
      for k in 0..9:
        let hole=wheelFace.child("lug" & $k,rz(36*k.float32))
        a.dial(hole,carbon,0,0.262,0.029,0.049,0.012)
        a.stud(hole,joint,0,0.123,0.071,0.021)
      let clearance=[-21'f32,19'f32,-34'f32][j]*p.lift
      let guard=hub.child("guard",rx(clearance+windup*9))
      a.mudguard(guard,s)
