## Race armor. The same pressed dies, bearings and piston stocks as Breakwater.
import sculpt/[compose,auto_body]
from ./heatshield import vents
from ../breakwater/foundry import bar,strip,casework,
  carbon,alloy,joint,brass,nickel,dark,rx,ry,rz,dial,line,stud,piston,beam
import ./[circuit,pressure,forge,timing]
import sculpt/socketrail
from ./apex_gt import apexHeadSlide
let
  lacquer* = enamel(vec3(0.31,0.009,0.004),0.28,0.18,coat=1,coatRoughness=0.052)
  signal = enamel(vec3(0.024,0.57,0.94),0.21,0.19,glow=vec3(0.18,3.2,6.9))

proc hub(a:var Sculpture,m:Mount,r:float32) =
  a.dial(m,carbon,0,0,0,r,0.75*r)
  a.dial(m,alloy,0,0,0.36*r,0.81*r,0.11*r)
  a.dial(m,dark,0,0,0.44*r,0.66*r,0.10*r)
  a.line(m,brass,0,0,0.50*r,0.58*r)
  a.stud(m,joint,0,0,0.5*r,0.41*r)
  for i in 0..5:
    a.stud(m.child("bolt" & $i,rz(i.float32*60)),nickel,0,0.87*r,0.37*r,0.075*r)

proc helmet*(a:var Sculpture,torso:Mount,t,s:float32) =
  if t<3.06:return
  let wake=phase(t,3.71,3.92)
  let lock=phase(s,5.14,5.97)
  let socket=makeBox([0'f32,-0.105,0.22],[0.32'f32,0.22,0.32],"neck")
  let (travel,box,_)=a.emitFaceSlide(torso,socket,facePosZ,apexHeadSlide,seconds(t),
    vec3(0.29,0.28,0.32),nickel,brass,name="throat")
  let p=box.center
  let collar=travel.child("collar",moveBy(p[0],p[1]+0.234*(1-phase(t,3.12,3.43)),p[2]-0.17*(1-phase(t,3.06,3.46)))*rx(84))
  a.dial(collar,joint,0,-0.19,0,0.142,0.30,rx(90))
  for j in 0..4:a.dial(collar,carbon,0,-0.15-j.float32*0.039,0,0.155,0.024,rx(90))
  # Follow the camera past the shoulder, then lift the chin and meet it.
  let follow=8*phase(s,6.35,7.36)-10*phase(s,7.34,9.13)
  let lift= -5*phase(s,6.57,7.64)+5*phase(s,8.17,9.46)
  let scan=phase(s,6.41,6.97)*(1-phase(s,7.23,7.88))
  let sight=phase(s,8.47,8.82)*(1-phase(s,8.89,9.39))
  let m=collar.child("helm",rz(-4*scan+2.3*sight)*ry(9*scan-4*sight-23+38*lock-9*phase(s,5.99,6.48)+follow)*rx(20-22*lock+6*phase(s,6.05,6.52)+lift+4.1*sight-2.3*cooling(s,0.18)))
  a.skull(m,collar,s,wake,lock)

import ./transmission

proc lockPins(a:var Sculpture,slat:Mount,pins:ShuttleBank[2],t:Seconds,width,depth:float32) =
  # Opposed bolts withdraw into the centre of each slat before seating.
  for k in 0..1:
    let side=k.float32*2-1
    let shift=pins.opening(k,t)
    let bolt=slat.child("lockPin" & $k,moveBy(side*width*(0.33-0.19*shift),-0.006,depth))
    a.dial(bolt,mill,0,0,0,0.006,0.22*width,ry(90))
    a.dial(bolt,burnt,0.082*width*side,0,0,0.008,0.05*width,ry(90))
    a.dial(bolt,iron,-0.08*width*side,0,0,0.007,0.04*width,ry(90))

proc treadBlocks(a:var Sculpture,foot:Mount) =
  for j in 0..6:
    let tread=foot.child("tread" & $j,moveBy(0,-0.088,0.386-j.float32*0.096))
    for d in [-1'f32,1]:
      a.bar(tread,carbon,d*0.105,0,0,0.207,0.024,0.059,ry(d*10))
      a.strip(tread,joint,d*0.105,-0.0116,0,0.155,0.0006,0.011,ry(d*10))

# Query the same bevels that are drawn. The off-axis tread blocks make
# a bounding box inaccurate when only the leading edge bears the load.
let solePoints=block:
  var tread:Sculpture
  var points:seq[Vec3]
  tread.treadBlocks(root())
  for piece in tread.pieces:
    for v in piece.mesh.vertices:points.add apply(piece.toWorld,v).rawVec3
  points

proc toeRoll*(boot:Pose,degrees:float32):Pose =
  let pivot=boot.translationPart+vec3(0,-0.10,0.43)
  let rolled=moveBy(pivot[0],pivot[1],pivot[2])*rx(degrees)*moveBy(-pivot[0],-pivot[1],-pivot[2])*boot
  let shoe=rolled*rx(180)
  var low=Inf.float32
  for v in solePoints:low=min(low,posePoint(shoe,v)[1])
  moveBy(0,boot.translationPart[1]-0.1-low,0)*rolled

proc greave*(a:var Sculpture,leg,boot:Mount,sgn,k,t:float32) =
  if k<0.06:return
  let m=leg.child("kneecap",rx(90))
  a.casework(m,wedge,carbon,0,0.038,0.12,0.376,0.45,0.438)
  a.casework(m,blade,scaleMail,0,0.036,0.336,0.325,0.383,0.176,rx(-12))
  a.casework(m,spar,alloy,0,0.118,0.399,0.256,0.082,0.081,rx(-18))
  a.casework(m,blade,joint,0,-0.288,0.19,0.291,0.414,0.26,rx(7))
  a.casework(m,blade,scaleMail,0,-0.291,0.314,0.21,0.35,0.097,rx(7))
  a.splints(m,true)
  for j in 0..4:
    let pulse=shinLocks.opening(j,seconds(t-0.058*sgn))
    let vent=m.child("shinLock" & $j,moveBy(0,-0.211-0.05*j.float32,0.386+0.067*pulse)*rx(23+59*pulse))
    a.bar(vent,carbon,0,0,0,0.194,0.029,0.075)
    a.strip(vent,nickel,0,0.014,0.024,0.159,0.008,0.02)
    a.lockPins(vent,shinPins[j],seconds(t-0.058*sgn),0.194,0.043)
    for d in [-1'f32,1]:
      a.dial(vent,brass,d*0.092,0,0.02,0.012,0.038,ry(90))
  for side in [-1'f32,1]:
    a.hub(m.child("pivot" & $side,moveBy(side*0.179,0.043,0.156)*ry(side*90)),0.108)
    a.piston(m,vec3(side*0.116,0.62,0.006),vec3(side*0.132,0.121,0.208),0.041)
    a.piston(m,vec3(side*0.129,-0.141,0.21),vec3(side*0.142,-0.62,0.17),0.032)
  a.casework(m,blade,joint,0,0.388,0.16,0.275,0.42,0.195,rx(-21))
  a.casework(m,spar,alloy,0,0.37,0.222,0.178,0.33,0.095,rx(-21))
  let foot=boot.child("sabot",rx(180))
  a.bar(foot,dark,0,-0.058,0.098,0.433,0.047,0.69)
  let load=pressureAt(t-(if sgn>0:float32(catchToe-touch) else:0'f32))
  let seat=1-phase(t,5.71,5.91)
  for i in 0..5:
    let j=i.float32
    let ready=phase(t,3.62+0.08*j,4.28+0.046*j)
    let pad=foot.child("damper" & $i,moveBy(sgn*0.217,0.041+0.041*ready-0.077*load[i]*seat,
      0.34-0.084*j)*rz(sgn*(18+45*load[i]*seat)))
    a.bar(pad,joint,0,0,0,0.045,0.136,0.075)
    a.strip(pad,alloy,sgn*0.026,0,0,0.014,0.097,0.042)
    a.dial(pad,brass,sgn*0.029,-0.042,0,0.022,0.019,ry(90))
    a.vents(pad,moveBy(sgn*0.031,0.019,0)*ry(90*sgn),0.051,0.066,0.012,t,3.98+0.094*j+0.072*sgn,i+6*ord(sgn>0),true)
  a.treadBlocks(foot)
  a.casework(foot,spar,scaleMail,0,0.028,0.205,0.435,0.18,0.475,rx(10))
  a.casework(foot,blade,carbon,0,0.092,0.071,0.314,0.21,0.316,rx(14))
  for j in 0..2:
    a.bar(foot,joint,0,0.115+0.028*j.float32,0.317-0.066*j.float32,0.328,0.036,0.068,rx(19))
  a.hub(foot.child("ankle",moveBy(0.18*sgn,0.071,0)*ry(sgn*90)),0.111)

proc gauntlet*(a:var Sculpture,fore:Mount,sgn,grip,t:float32) =
  let m=fore.child("cuff",rx(90))
  a.casework(m,wedge,joint,0,-0.037,0,0.301,0.465,0.278)
  for x in [-1'f32,1]:
    a.piston(m,vec3(x*0.129,0.198,0.084),vec3(x*0.104,-0.22,0.111),0.029)
  a.casework(m,blade,scaleMail,0,-0.039,0.115,0.247,0.441,0.183,rx(9))
  a.splints(m,false)
  for i in 0..4:
    let swing=cuffLocks.opening(i,seconds(t+sgn*0.078))
    let slat=m.child("cuffLock" & $i,moveBy(0,0.161-i.float32*0.052,0.236-i.float32*0.014+0.047*swing)*rx(26+62*swing))
    a.bar(slat,carbon,0,0,0,0.174-i.float32*0.014,0.029,0.085)
    a.strip(slat,alloy,0,0.008,0.042,0.142-i.float32*0.014,0.01,0.009)
    a.lockPins(slat,cuffPins[i],seconds(t+sgn*0.078),0.174-i.float32*0.014,0.048)
  a.hub(m.child("knuckle",moveBy(sgn*0.15,0.195,0)*ry(sgn*90)),0.131)
  let fist=m.child("fist",moveBy(0,-0.32,0)*ry(22*sgn))
  a.dial(fist,carbon,0,0.041,0,0.129,0.115,rx(90))
  a.casework(fist,spar,joint,0,-0.075,0,0.19,0.191,0.262)
  a.casework(fist,spar,scaleMail,sgn*0.087,-0.06,0,0.077,0.173,0.255)
  for j in 0..3:
    let squeeze=grip-0.49*phase(t-0.065*j.float32-0.22*sgn,6.01,6.43)*(1-phase(t-0.05*j.float32-0.17*sgn,6.59,7.23))
    var finger=fist.child("digit" & $j,moveBy(sgn*0.044,-0.142,(1.5-j.float32)*0.065))
    for i in 0..2:
      let size=0.087-i.float32*0.015
      finger=finger.child("link",rz(-sgn*(if i==0:10+squeeze*22 else:28+squeeze*46)))
      a.dial(finger,brass,0,0,0,0.029,0.06)
      a.bar(finger,if i==1:carbon else:alloy,0,-size*0.52,0,0.061,size,0.053)
      finger=finger.child("pin",moveBy(0,-size,0))
  a.bar(fist,joint,-sgn*0.093,-0.085,0.115,0.091,0.178,0.085,rz(-sgn*31))
  a.bar(fist,alloy,-sgn*0.125,-0.159,0.081,0.077,0.088,0.135,rx(-23))

proc breast*(a:var Sculpture,torso:Mount,k,t:float32) =
  if k<0.05:return
  let m=torso.child("mantle",rx(84))
  a.casework(m,blade,carbon,0,0.099,0.014,1.08,0.704,0.474)
  a.casework(m,spar,joint,0,0.299,0.099,1.25,0.27,0.476)
  for s in [-1'f32,1]:
    let half=m.child("pec" & $s,moveBy(0,0,0))
    a.casework(half,spar,carbon,0.367*s,0.464,-0.044,0.349,0.256,0.365,rz(s*17))
    for j in 0..4:
      a.bar(half,joint,(0.244+0.054*j.float32)*s,0.489+j.float32*0.014,0.132,0.039,0.165,0.049,rz(-s*19))
      a.stud(half,nickel,(0.244+0.054*j.float32)*s,0.516+j.float32*0.014,0.161,0.009)
    a.casework(half,wedge,scaleMail,s*0.36,0.38,0.086,0.36,0.255,0.496,rz(22*s))
    a.casework(half,blade,carbon,s*0.41,0.26,0.211,0.43,0.32,0.233,rz(s*24))
    for j in 0..4:
      a.bar(half,alloy,s*(0.262+0.059*j.float32),0.303+0.012*j.float32,0.249,0.029,0.093,0.067,rz(-s*26))
    a.beam(half,joint,vec3(s*0.19,0.03,0.20),vec3(s*0.64,0.24,0.21),0.073)
    a.piston(half,vec3(s*0.19,-0.56,0.018),vec3(s*0.545,0.081,0.186),0.051)
    for j in 0..3:
      let lift=0.18*cooling(t,0.08*j.float32+0.077*s)+ribLocks.opening(3-j,seconds(t-0.084*s))
      let rib=half.child("rib" & $j,moveBy(s*(0.128+0.022*j.float32+0.16*lift),
        -0.462+0.112*j.float32-0.056*lift,0.212+0.044*j.float32+0.036*lift)*
        rz(s*(18-29*lift))*ry(-s*25*lift))
      a.casework(rib,spar,if j mod 2==0:joint else:carbon,0,0,0,0.296+0.054*j.float32,0.112,0.24)
      a.bar(rib,alloy,0,0.026,0.119,0.242+0.054*j.float32,0.017,0.024)
      a.stud(rib,brass,s*0.089,0,0.133,0.015)
      a.vents(rib,moveBy(0,0,-0.117)*ry(180),0.226+0.038*j.float32,0.077,0.024,t,3.73+0.137*j.float32+0.102*s,73+j+4*ord(s>0))
      for k in 0..2:
        let jolt=scales[3-j].opening(k,seconds(t-0.084*s))
        let gap=0.078+0.013*j.float32
        let bleed=cooling(t,0.11*s+0.07*j.float32+0.17*k.float32)
        let shoe=rib.child("ribScale" & $k,moveBy((k.float32-1)*gap,
          -0.021,0.13+0.035*jolt+0.013*bleed)*rx(26*jolt+11*bleed))
        a.casework(shoe,spur,if k==1:scaleMail else:steel,0,0,0,0.92*gap,0.058,0.015)
        a.strip(shoe,mill,0,0,0.009,0.54*gap,0.006,0.003)
        a.dial(shoe,burnt,0,0.014,0.009,0.006,0.004)
    a.casework(half,blade,carbon,s*0.42,-0.246,0.131,0.184,0.558,0.253,rz(s*21))
    a.piston(half,vec3(s*0.299,-0.539,0.206),vec3(s*0.567,0.11,0.344),0.037)
    for j in 0..2:
      a.strip(half,brass,s*(0.34+0.031*j.float32),-0.225,0.324,0.011,0.208,0.027,rz(-s*21))
  let seat=phase(t,4.45,5.47)
  let core=m.child("compressor",moveBy(0,-0.133,0.477)*rz(245*seat-0.38*pumpDegrees(t)))
  a.gearFace(core,0.16,24)
  for j in 0..11:
    let iris=core.child("iris" & $j,rz(30*j.float32)*moveBy(0,0.165+0.018*cooling(t,0.04*j.float32)+0.086*(1-seat),0.063)*rz(56-36*seat))
    a.bar(iris,joint,0,0,0,0.069,0.034,0.051)
    a.strip(iris,brass,0,0,0.027,0.043,0.009,0.006)
  a.line(core,burnt,0,0,0.086,0.103)
  for j in 0..17:
    let fin=core.child("turbine" & $j,rz(20*j.float32+1.45*pumpDegrees(t)+183*phase(t,4.79,6.49))*moveBy(0,0.086,0.08)*rz(-34))
    a.casework(fin,spur,if j mod 3==0:mill else:steel,0,0,0,0.025,0.069,0.026,ry(28))
    if j mod 3==0:a.bar(fin,signal,0,0.019,0.013,0.004,0.015,0.005)
  a.dial(core,iron,0,0,0.095,0.059,0.029)
  a.line(core,steel,0,0,0.104,0.094)
  for s in [-1'f32,1]:
    for j in 0..3:
      let bolt=m.child("belt" & $j & $s,moveBy(s*(0.16+0.047*j.float32),-0.255+0.023*j.float32,0.444)*rz(-s*25))
      a.casework(bolt,wedge,steel,0,0,0,0.041,0.185,0.066)
      a.socket(bolt,0,0.041,0.031,0.011)
  a.socket(core,0,0,0.115,0.032)

proc sillMark*(a:var Sculpture,door:Mount,side:float32) =
  # Stencil on the rocker. Read left-to-right on both sides of the car.
  const glyphs=["11111000111010001000","11111001100110011111","11101001111010101001",
                "11101001100110011110","00000000000000000000","11111000101110011111","11110100010001000100"]
  let m=door.child("rocker",moveBy(side*0.904,0.208,0.45)*ry(side*90)*rx(-6))
  for i,glyph in glyphs:
    for row in 0..4:
      for col in 0..3:
        if glyph[row*4+col]=='1':
          a.strip(m,scaleMail,(i.float32*5+col.float32-16.5)*0.0106,
            (2-row.float32)*0.009,0,0.0108,0.0092,0.002)
