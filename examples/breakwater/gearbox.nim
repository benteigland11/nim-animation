## Split armour, twin reciprocating pressure pumps and a through-shaft rotor.
from std/math import sin
import sculpt/asset_craft
import ./crosshead
import ./[hardware,foundry,scales,powerclock,bay,fascia]
export powerclock

assetCraft pumpTooling:
  fasteners = 8
  flutes = 24
  springCoils = 4
  seed = 519

const
  tool = pumpTooling()
  seat = 0.392'f32
  wire = 0.0044'f32
  shoe = 0.038'f32
static:
  doAssert seat-shoe-drive.rod-drive.eccentric > wire*(2 + 2.4*tool.springCoils.float32)

let
  bronze=ochre
  brushed=bright
  cap=machinedSleeveMesh(tool,0.034,0.060,0.060,0.006,0.005)
  washer=machinedSleeveMesh(tool,0.033,0.058,0.010,0.0017,0)
  bezel=machinedSleeveMesh(tool,0.061,0.076,0.029,0.003,0.002)
  locknut=machinedSleeveMesh(tool,0.011,0.028,0.014,0.002,0.002)
  flange=machinedSleeveMesh(tool,0.045,0.089,0.045,0.004,0.004)
  race=machinedSleeveMesh(tool,0.151,0.180,0.018,0.003,0.002)
  wheel=spurRim(drive.driver,drive.pitchModule.float32,0.192,0.064,0.00058,bevel=0.00143)
  pinion=spurRim(drive.follower,drive.pitchModule.float32,0.083,0.064,0.00058,bevel=0.00143)

proc rim(a:var Sculpture,m:Mount,big:bool) =
  let mat=if big:gunmetal else:bright
  a.part(m,if big:wheel else:pinion,mat,rx(0))
  a.cutFace(m,big)
  let n=if big:12 else:6
  let r=if big:0.212'f32 else:0.096'f32
  a.line(m,if big:bright else:parker,0,0,0.031,r*0.93)
  for j in 0..<n:
    let p=m.child("web" & $j,rz(360*j.float32/n.float32))
    a.bar(p,if big:steel else:alloy,0,r*0.556,0,r*0.204,r*0.794,0.042,rz(9))
    a.strip(p,carbon,-0.005,r*0.596,0.023,r*0.077,r*0.492,0.006,rz(9))
    a.fasten(p,0,r,0.034,if big:0.368 else:0.227)
    if j==0:
      a.strip(p,if big:chalk else:ember,0,r*0.776,0.033,r*0.123,r*0.218,0.012)
  a.dial(m,steel,0,0,0,r*0.429,0.082)
  a.line(m,brass,0,0,0.041,r*0.336)

proc ram(a:var Sculpture,m:Mount,s,angle:float32) =
  let k=pumpStroke(angle,s)
  let x=k.centre[0].float32
  let y=k.slider[1].float32
  let z=0.175'f32
  let low=vec3(k.pin[0].float32,k.pin[1].float32,z)
  let high=vec3(x,y,z)
  let b=m.child("pinion",moveBy(x,0,0.096)*roll(radians(k.rotation.float32)))
  a.rim(b,false)
  a.dial(m,seal,x,0,0.036,0.117,0.036)
  let crank=m.child("throw",moveBy(x,0,0.145)*roll(radians(k.crank.float32)))
  a.bar(crank,parker,0.024,0,0,0.127,0.042,0.018)
  a.dial(crank,brushed,0,0,0.007,0.029,0.018)
  a.dial(m,brass,low[0],low[1],0.152,0.024,0.057)
  let rod=m.child("link",strutFrame(low,high))
  a.panel(rod,gunmetal,0,0.5,0,0.046,0.994,0.034)
  a.panel(rod,parker,0,0.5,0.018,0.024,0.63,0.009)
  for q in [-1'f32,1'f32]:
    a.bar(rod.child("rib" & $q,rx(0)),brushed,q*0.016,0.5,0.019,0.006,0.708,0.009)
  for p in [low,high]:
    a.dial(m,gunmetal,p[0],p[1],z,0.037,0.048)
    a.dial(m,carbon,p[0],p[1],z+0.024,0.028,0.012)
    a.rodEye(m,p)
  for side in [-1'f32,1'f32]:
    let rail=x+side*0.071
    a.beam(m,brushed,vec3(rail,0.128,z),vec3(rail,0.432,z),0.009)
    a.beam(m,parker,vec3(rail,0.116,z),vec3(rail,0.14,z),0.015)
    a.beam(m,bronze,vec3(rail,0.118,z),vec3(rail,0.124,z),0.016)
    a.beam(m,gunmetal,vec3(rail,y-0.033,z),vec3(rail,y+0.033,z),0.013)
    a.bar(m,iron,rail,y,z,0.032,0.048,0.043)
    a.fasten(m,rail,y,z+0.022,0.362)
  a.returnLine(m,s,y)
  a.panel(m,alloy,x,y,z-0.031,0.158,0.042,0.039)
  let cylinder=m.child("cylinder",moveBy(x,0,z))
  a.beam(cylinder,nickel,vec3(0,y,0),vec3(0,seat+0.051,0),0.032)
  a.put(cylinder,"gland",cap,brushed,moveBy(0,seat+0.010,0))
  a.put(cylinder,"stop",washer,bronze,moveBy(0,seat,0))
  a.put(cylinder,"shoe",washer,bronze,moveBy(0,y+shoe-0.010,0))
  # Change the pitch at every shutter sample, preserving wire diameter.
  let gap=seat-y-shoe
  let spring=helicalSpringMesh(0.047,wire,gap-2*wire,tool.springCoils.float32,24,8)
  a.put(cylinder,"return",spring,gunmetal,moveBy(0,y+shoe+wire,0))
  a.lineSet(m,vec3(x,0.423,0.089),vec3(x+s*0.185,0.205,0.062),0.63)
  a.lineSet(m,vec3(x,-0.093,0.069),vec3(s*0.13,-0.195,0.081),0.37)

proc door(a:var Sculpture,m:Mount,s,f:float32) =
  let open=gateOpen(f,s)+gateKick(f,s)
  let unlock=phase(f,55,61)
  let lift=phase(f,57,66)
  let panel=m.child("hatch",gatePose(f,s))
  let side=if s<0:port else:starboard
  a.panel(panel,carbon,-s*0.146,0,0,0.35,0.424,0.077)
  a.panel(panel,steel,-s*0.151,0,0.042,0.329,0.407,0.058)
  a.dew(panel,s)
  a.panel(panel,signal,-s*0.151,0,0.094,0.305,0.407,0.052)
  a.hatchTrim(panel,s)
  for j in 0..1:
    let i=2*j.float32-1
    let cap=side.grilleLock(j).atFrame(f)
    let shoe=panel.child("latchShoe" & $j,cap)
    a.panel(shoe,steel,-s*0.151,i*0.274,0.037,0.316,0.13,0.139)
    a.bar(shoe,signal,-s*0.151,i*0.274,0.108,0.305,0.119,0.021)
    a.piston(panel,vec3(-s*0.154,i*0.157,-0.038),
      cap.apply(localPoint(-s*0.152,i*0.296,-0.02)).rawVec3,0.022)
    let dog=shoe.child("dog",moveBy(s*(-0.237+0.179*unlock),i*0.264,0.137))
    a.bar(dog,steel,0,0,0,0.18,0.071,0.052)
    a.put(dog,"locknut",locknut,bronze,moveBy(0,0,0.025)*rx(90)*ry(s*unlock*120))
    a.fasten(dog,0,0,0.036,0.53)
    for q in [-1'f32,1'f32]:
      a.bar(shoe,steel,-s*0.151,i*0.264+q*0.043,0.125,0.298,0.009,0.012)
      a.fasten(shoe,-s*0.285,i*0.264+q*0.043,0.131,0.24)
    a.bar(dog,if unlock>0.85:iceLens else:amber,-s*0.062,0,0.028,0.019,0.047,0.008)
  a.bar(panel,bronze,s*0.039,0,-0.005,0.038,0.621,0.047)
  for j in 0..7:
    let y=(j.float32-3.5)*0.072
    let leaf=side.grilleFin(j).atFrame(f)
    let fin=panel.child("fin" & $j,leaf*moveBy(s*0.16,y,0.06))
    a.piston(panel,vec3(s*0.037,y,0),leaf.apply(localPoint(s*0.154,y,0.044)).rawVec3,0.012)
    a.bar(fin,seal,0,0,0,0.25,0.061,0.038)
    a.bar(fin,alloy,0,0,0.054,0.217,0.032,0.057,rx(-31))
    a.fasten(fin,s*0.11,0,0.017,0.23)
  for j in [-1'f32,1'f32]:
    a.piston(m,vec3(s*0.601,0.073+j*0.291,0.133),
      vec3(s*(0.407+0.71*open),0.067+j*0.28,0.242+0.112*lift),0.023)

proc liftBay*(a:var Sculpture,cab:Mount,f:float32) =
  let m=cab.child("pump",pumpOrigin.shift)
  a.crosshead(m,f)
  for side in RigSide:
    let mount=m.child($side,rx(0))
    a.door(mount,side.signOf,f)
    a.thrownWater(mount,side.signOf,f)

proc pump*(a:var Sculpture,cab:Mount,f:float32) =
  let phase=driveAngle(f)
  let power=smoothstep(64'f32,84'f32,f)
  let m=cab.child("pump",pumpOrigin.shift)
  a.panel(m,joint,0,0.061,0,1.405,0.856,0.047)
  a.crankCase(m)
  let glow=enamel(vec3(0.016,0.11,0.163),0.39,0.21,glow=vec3(0.008,0.171,0.23)*power)
  for j in -1..1:
    let y=0.081+j.float32*0.344
    a.bar(m,steel,0,y,0.026,1.274,0.046,0.036)
    for i in -7..7:
      a.fasten(m,i.float32*0.081,y,0.044,0.494)
  # Finned exchanger flanked by two analogue pressure dials.
  for j in -5..5:
    a.bar(m,steel,j.float32*0.024,0.348,0.072,0.013,0.114,0.074)
  for y in [0.293'f32,0.399]:
    a.bar(m,bronze,0,y,0.085,0.297,0.019,0.029)
  for s in [-1'f32,1'f32]:
    let dial=m.child("pressure" & $s,moveBy(s*0.204,0.331,0.098))
    a.dial(dial,bronze,0,0,0,0.073,0.071)
    a.dial(dial,paper,0,0,0.035,0.062,0.014)
    let caseMount=dial.child("case",moveBy(0,0,0.021)*rx(90))
    a.put(caseMount,"bezel",bezel,brushed)
    a.addBoltRing(caseMount,0.068,0.029,tool.fastenerCount,
      0.006,0.003,bronze,seed=tool.seed)
    a.line(dial,parker,0,0,0.047,0.061)
    a.gaugeScale(dial)
    for i in -20..20:
      if i mod 4==0:continue
      let mark=dial.child("division" & $i,rz(i.float32*6))
      a.strip(mark,seal,0,0.052,0.044,0.0018,0.006,0.003)
    for i in -5..5:
      let tick=dial.child("tick" & $i,rz(i.float32*24))
      a.strip(tick,if i < -3:signal else:seal,0,0.046,0.044,0.006,0.011,0.004)
    let level=power*(0.73+0.027*sin(phase*2+s)+0.008*sin(phase*7+s)+s*0.061)
    let needle=dial.child("needle",rz(120-240*level))
    a.strip(needle,ember,0,0.017,0.048,0.008,0.066,0.006)
    a.fasten(needle,0,0,0.052,0.214)
    a.lineSet(m,vec3(s*0.23,0.295,0.078),vec3(s*0.297,0.152,0.052),0.45)
  let bull=m.child("shaft",moveBy(0,0,0.096)*roll(radians(phase)))
  a.rim(bull,true)
  a.scales(bull.child("fan",moveBy(0,0,0.039)*stretch(0.736,0.736,0.736)),rotor,power,alloy,bronze)
  # The outer hoop rides on the gear, clear of the tilting fan.
  let rotorCap=bull.child("impeller",rx(90))
  a.put(rotorCap,"race",race,gunmetal,moveBy(0,0.126,0))
  a.addBoltRing(rotorCap,0.166,0.144,tool.fastenerCount*2,0.012,0.006,steel,seed=tool.seed)
  a.line(bull,parker,0,0,0.142,0.150)
  a.dial(bull,carbon,0,0,0.073,0.087,0.067)
  a.put(rotorCap,"flange",flange,parker,moveBy(0,0.090,0))
  a.addBoltRing(rotorCap.child("cap",rx(0)),0.067,0.135,tool.fastenerCount,
    0.014,0.009,brushed,seed=tool.seed)
  a.dial(bull,parker,0,0,0.119,0.044,0.029)
  a.dial(bull,bright,0,0,0.136,0.031,0.008)
  a.dial(bull,seal,0,0,0.141,0.025,0.006)
  a.line(bull,glow,0,0,0.144,0.024)
  a.fasten(bull,0,0,0.144,0.71)
  a.line(bull,brushed,0,0,0.135,0.047)
  for j in 0..<tool.fastenerCount:
    let spoke=bull.child("clutch" & $j,rz(360*j.float32/tool.fastenerCount.float32))
    a.strip(spoke,if j==0:stencil else:parker,0,0.179,0.148,0.021,0.054,0.009)
    a.dial(spoke,steel,0,0.190,0.088,0.012,0.114)
    a.fasten(spoke,0,0.190,0.152,0.289)
  for side in RigSide:
    let s=signOf(side)
    let mount=m.child($side,rx(0))
    a.ram(mount,s,phase)
    a.door(mount,s,f)
    a.thrownWater(mount,s,f)
    for j in 0..3:
      let x=s*(0.537+j.float32*0.034)
      let col=if j mod 2==0:bronze else:steel
      a.beam(m,col,vec3(x,-0.242,0.094),vec3(x,0.343,0.094),0.014)
      for y in [-0.193'f32,0.067,0.301]:
        a.beam(m,brushed,vec3(x,y,0.094),vec3(x,y+0.023,0.094),0.018)
    a.manifold(mount,s,power)

proc wristDrive*(a:var Sculpture,m:Mount,f,s:float32):Mount =
  ## A hinged grille uncovers the reduction train during the arm swing.
  let open=phase(f,42+s,61+s)-0.83*phase(f,119,147)
  let angle=s*Turn*(0.52*phase(f,42,65)+1.75*phase(f,63,119)-0.42*pulse(f,151,183,215))
  let axle=m.child("reducer",moveBy(0,0,0.094)*stretch(0.814,0.814,0.814))
  a.rim(axle.child("shaft",roll(radians(angle))),true)
  for i in [-1'f32,1'f32]:
    let k=pumpStroke(angle,i)
    let x=k.centre[0].float32
    a.rim(axle.child("idler" & $i,moveBy(x,0,0)*roll(radians(k.rotation.float32))),false)
    a.fasten(axle,x,0,0.043,0.799)
    a.bar(m,steel,i*0.497,0.005,0.087,0.037,0.506,0.089)
    a.dial(m,brass,i*0.475,0.245,0.161,0.038,0.097,ry(90))
  a.dial(axle,brass,0,0,0.051,0.063,0.023)
  result=m.child("cover",moveBy(0,0.245,0.161)*rx(-86*open)*moveBy(0,-0.245,0))
  a.bar(result,ember,0,0.149,0,0.95,0.078,0.036)
  for i in [-1'f32,1'f32]:
    a.bar(result,steel,0,i*0.234,0,0.942,0.032,0.036)
