## Fabricated parts shared by the outriggers, power train, head and legs.
import std/math
from sculpt/asset_craft import helicalSpringMesh, hexBoltMesh, braidedCableMesh
from sculpt/asset_craft import machinedSleeveMesh, AssetCraftSpec
import sculpt/industrial
import ./[foundry,deployment,services]

let
  opticRing=machinedSleeveMesh(AssetCraftSpec(flutes:28),0.062,0.083,0.033,0.002,0.0025)
  opticalBlack=enamel(vec3(0.136,0.162,0.17),0.81,0.273).turnedSteel
  bolt=hexBoltMesh(0.046,0.019,0.032,0.007,0.025)
  coil=helicalSpringMesh(0.105,0.019,1,6,13,6)
  brassWire=braidedCableMesh(proc(t:float32):Point[Local]=
    localPoint(0.033*sin(Turn*t/2),t,0.081*sin(Turn*t/2)),0.021,6,28,7)
  blade=extrude(@[[-0.48'f32,-0.46'f32],[-0.25,-0.50],[0.45,-0.46],[0.5,-0.34],
    [0.31,0.395],[-0.08,0.5],[-0.39,0.29],[-0.5,-0.18]],metres(1))
  steel* = enamel(vec3(0.255,0.295,0.329),0.96,0.171).brushedStock
  gold* = enamel(vec3(0.524,0.227,0.046),0.96,0.193).brushedStock
  seal* = enamel(vec3(0.007,0.013,0.019),0.33,0.268)

proc fasten*(a:var Sculpture,m:Mount,x,y,z:float32,k=1'f32,rot=rx(0)) =
  a.part(m,bolt,nickel,moveBy(x,y,z)*rot*rx(90)*stretch(k,k,k))

proc rib*(a:var Sculpture,m:Mount,mat:Finish,x,y,z,w,h,d:float32,rot=rx(0)) =
  a.part(m,blade,mat,moveBy(x,y,z)*rot*stretch(w,h,d)*moveBy(0,0,-0.5))

proc lineSet*(a:var Sculpture,m:Mount,u,v:Vec3,r:float32) =
  let p=strutFrame(u,v)
  for j in -1..1:
    a.part(m,brassWire,if j==1:gold else:carbon,p*moveBy(0.041*r*j.float32,0,0)*stretch(r,1,r))
  for k in [0.07'f32,0.93'f32]:
    a.part(m,bolt,alloy,p*moveBy(0,k,0)*stretch(2.3*r,1.5,2.3*r))

proc damper*(a:var Sculpture,m:Mount,u,v:Vec3,r:float32) =
  a.piston(m,u,v,0.079*r)
  a.part(m,coil,steel,strutFrame(u,v)*moveBy(0,0.11,0)*stretch(r,0.778,r))

proc boss*(a:var Sculpture,m:Mount,k,turn:float32,mat:Finish) =
  let b=m.child("race",rz(turn)*stretch(k,k,k))
  a.dial(b,carbon,0,0,0,0.211,0.091)
  a.dial(b,steel,0,0,0.048,0.193,0.055)
  a.line(b,nickel,0,0,0.073,0.174)
  a.dial(b,seal,0,0,0.076,0.124,0.023)
  a.line(b,brass,0,0,0.092,0.108)
  a.dial(b,mat,0,0,0.093,0.071,0.03)
  for j in 0..7:
    let p=b.child("catch" & $j,rz(j.float32*45))
    a.fasten(p,0,0.145,0.076,0.54)
    a.strip(p,alloy,0,0.193,0.07,0.072,0.018,0.023)

proc outriggers*(a:var Sculpture,m:Mount,f:float32) =
  for side in RigSide:
    let s=signOf(side)
    let d=derrick(f,side)
    let p=m.child("derrick" & $side,d.rail)
    a.dial(p,carbon,0,0,0,0.287,0.89,ry(90))
    a.boss(p.child("bearing",moveBy(s*0.46,0,0)*ry(90*s)),1.28,d.draw*91,brass)
    a.panel(p,steel,0,-0.076,-0.67,0.735,0.304,1.573)
    for q in [-1'f32,1'f32]:
      let start=vec3(s*0.966,-0.114,-0.503+q*0.204)
      let stop=d.rail.socketAt(q*0.313,-0.147,-0.84)
      a.damper(m,start,stop,0.98)
      a.lineSet(m,start+vec3(s*0.118,0,0),stop+vec3(s*0.151,0,0),0.74)
    for i,xf in d.stages:
      let j=i.float32
      let w=0.882-0.138*j
      let stage=m.child("boom" & $side & $i,xf)
      let panel=stage.child("armour",rx(90))
      a.panel(panel,carbon,0,0,0,w+0.041,1.275,0.143)
      a.rib(panel,if i==1:steel else:red,0,0,0.091,w,1.305,0.116)
      a.rib(panel,if i==2:ember else:wine,0,0.062,0.157,w*0.79,0.871,0.047)
      a.strip(panel,chalk,0,-0.271,0.187,w*0.765,0.085,0.02)
      a.strip(panel,steel,0,0.124,0.19,w*0.515,0.427,0.046)
      for l in 0..5:
        a.strip(panel,if l==0:gold else:carbon,0,0.28-l.float32*0.062,0.22,w*0.46,0.042,0.058,rx(26))
      for x in [-1'f32,1'f32]:
        a.beam(panel,nickel,vec3(x*w*0.486,-0.595,-0.02),vec3(x*w*0.486,0.565,-0.02),0.029)
        a.fasten(panel,x*w*0.343,-0.403,0.134,0.87)
        a.bar(panel,amber,x*w*0.394,-0.386,0.128,0.028,0.132,0.027)
      let fascia=stage.child("outer",moveBy(s*(w*0.5+0.028),0,0)*ry(90*s))
      a.panel(fascia,if i==1:chalk else:red,0,0,0,1.231,0.219,0.075)
      for l in 0..7:
        a.strip(fascia,if i==1:wine else:carbon,-0.448+0.127*l.float32,0,0.042,0.052,0.151,0.012,rz(-32*s))
      if i>0:
        for q in [-1'f32,1'f32]:
          a.piston(m,d.stages[i-1].socketAt(q*w*0.45,-0.06,-0.09),xf.socketAt(q*w*0.45,-0.06,0.14),0.054)
    let tip=m.child("nozzle" & $side,d.stages[2]*moveBy(0,0,-0.669)*rx(180+148*d.tip))
    a.dial(tip,steel,0,0,0.066,0.241,0.234)
    a.line(tip,red,0,0,0.169,0.237)
    a.boss(tip.child("cap",moveBy(0,0,0.126)),1,97*d.tip,if d.tip>0.9:ice else:glass)

proc faceRig*(a:var Sculpture,m:Mount,f:float32) =
  let lock=phase(f,128,149)
  let focus=visorLift.throwAt(f)
  let track=0.042*(opticIndex[0].throwAt(f)-opticIndex[1].throwAt(f))-
            0.051*(opticIndex[2].throwAt(f)-opticIndex[3].throwAt(f))
  let lens=enamel(vec3(0.008,0.063,0.092),0.6,0.15,glow=vec3(0.016,0.033,0.049)*focus)
  let iris=enamel(vec3(0.02,0.21,0.29),0.25,0.12,glow=vec3(1.34,2.78,3.14)*focus)
  let jaw=m.child("mask",moveBy(0,-0.38-0.199*(1-lock),0.684-0.12*(1-lock))*rx(-9+17*(1-lock)))
  a.casework(jaw,cowl,steel,0,-0.014,0.002,0.486,0.409,0.097)
  a.rib(jaw,seal,0,0.031,0.061,0.374,0.253,0.031)
  for i in 0..5:
    let j=i.float32
    a.bar(jaw,if i==0:nickel else:alloy,0,-0.072+j*0.038,0.082,0.23+0.022*j,0.014,0.023,rx(24))
  for x in -6..6:
    a.strip(jaw,joint,x.float32*0.021,0.02,0.079,0.009,0.193,0.004)
  for s in [-1'f32,1'f32]:
    let id= $s
    a.fasten(jaw,s*0.191,-0.098,0.048,0.51)
    a.piston(m,vec3(s*0.512,-0.108,0.588),vec3(s*0.212,-0.466-0.199*(1-lock),0.654-0.12*(1-lock)),0.031)
    let spread=1-phase(f,125+s*2,146+s*2)
    let plate=m.child("mandible" & id,moveBy(s*(0.294+0.163*spread),-0.311-0.07*spread,0.654-0.114*spread)*
      rz(-s*(21+23*spread))*ry(15*s))
    a.rib(plate,carbon,0,0,0,0.19,0.577,0.126)
    a.casework(plate,cowl,alloy,0.013*s,0.047,0.061,0.15,0.446,0.052)
    a.rib(plate,wine,0,0.067,0.092,0.105,0.335,0.032)
    a.fasten(plate,0,-0.141,0.084,0.84)
    a.strip(plate,carbon,0,0.095,0.117,0.075,0.232,0.012)
    for j in 0..6:
      a.strip(plate,if j==6:brass else:alloy,0,0.006+0.03*j.float32,0.128,0.064,0.014,0.021,rx(-27))
    a.fasten(plate,0,-0.053,0.113,0.54)
    a.lineSet(m,vec3(s*0.488,-0.054,0.414),vec3(s*0.294,-0.529,0.601),0.58)
    let brow=m.child("orbit" & id,moveBy(s*0.232,0.064,0.657)*rz(s*(9+4*lock)))
    a.rib(brow,seal,0,0,0,0.467,0.217,0.049)
    a.panel(brow,lens,0,0,0.036,0.385,0.096,0.023)
    let scan=brow.child("optic",moveBy(track,0,0.065)*rz(s*focus*44))
    a.dial(scan,steel,0,0,0,0.088,0.022)
    a.part(scan,opticRing,opticalBlack,moveBy(0,0,0.01)*rx(90))
    a.line(scan,nickel,0,0,0.044,0.062)
    a.dial(scan,glass,0,0,0.033,0.059,0.019)
    a.line(scan,iris,0,0,0.044,0.046)
    a.dial(scan,iris,0,0,0.045,0.027,0.008)
    a.dial(scan,seal,0,0,0.051,0.012+0.011*(1-focus),0.006)
    a.line(scan,iris,0,0,0.052,0.022)
    for k in 0..7:
      let b=scan.child("index" & $k,rz(k.float32*45))
      a.strip(b,alloy,0,0.069,0.046,0.008,0.014,0.009)
    let cap=brow.child("visor",moveBy(0,0.009+focus*0.101-0.018*pulse(f,143,150,167),0.167)*rx(-22*focus))
    a.casework(cap,cowl,joint,0,0,0,0.551,0.134,0.079)
    a.bar(cap,alloy,0,-0.056,0.039,0.459,0.013,0.025)
    for i in [-1,1]:a.fasten(cap,i.float32*0.165,0.004,0.038,0.46)
    for k in -3..3:
      a.bar(cap,carbon,0.031*k.float32,0.012,0.043,0.018,0.049,0.011,rz(-19*s)*ry(28*s))
    let fin=m.child("crest" & id,moveBy(s*0.428,0.386,0.323)*rz(-s*(45-25*lock))*ry(s*19))
    a.rib(fin,wine,0,0,0.044,0.241,0.664,0.391)
    a.rib(fin,red,0,0.012,0.24,0.205,0.593,0.049)
    for i in 0..4:
      a.strip(fin,steel,0,0.037+0.037*i.float32,0.267,0.134,0.018,0.027,rz(s*9))
    a.fasten(fin,0,-0.085,0.28,0.8)
    a.pumpRotor(fin.child("servo",moveBy(0,-0.105,0.297)),service,0.142,s*lock*173)

proc thorax*(a:var Sculpture,m:Mount,p:Deployment,f:float32) =
  let u=p.lift
  for side in RigSide:
    let s=side.signOf
    let (root,shoulder)=p.cab.ribRail(side)
    a.lineSet(m,root,shoulder,1.72)
    a.damper(m,root+vec3(s*0.127,-0.13,0.068),shoulder+vec3(s*0.127,0,0.035),1.21)
    for i in 0..3:
      let pivot=p.cab.ribPivot(side,i)
      let catch=drives[side].ribs[i]
      let seat=catch.throwAt(f)+0.38*catch.kick(f,5,14)
      let plate=m.child("rib" & $side & $i,pivot.shift*ry(s*(61-35*seat))*rz(s*(13+18*u))*rx(-11))
      a.rib(plate,if i mod 2==0:steel else:wine,-s*0.062,0,0.094,0.67,0.194,0.113)
      a.strip(plate,alloy,-s*0.062,0.032,0.15,0.428,0.019,0.02)
      a.fasten(plate,s*0.106,-0.031,0.149,0.72)
    let thigh=p.sides[side].thigh
    let socket=thigh.socketAt(0.32*s,-0.327,0.293)
    a.damper(m,vec3(s*0.788,0.029,0.25),socket,1.18)
    a.lineSet(m,vec3(s*0.633,0.061,0.335),socket+vec3(-s*0.107,0,0),1.23)
    let pelvic=m.child("hip" & $side,moveBy(s*(0.526+0.187*u),-0.231,0.668)*rz(s*(9+16*u))*ry(s*19))
    a.rib(pelvic,steel,0,0,0,0.624,0.621,0.12)
    a.rib(pelvic,wine,0,0,0.073,0.551,0.506,0.058)
    a.boss(pelvic.child("lock",moveBy(0,0,0.098)),0.76,u*120,gold)
