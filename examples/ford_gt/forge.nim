## Stamped alloy, blackened castings and edge-worn red outer skins.
import std/math
from ./heatshield import vents
import sculpt/[compose,auto_body,industrial]
from ../breakwater/foundry import bar,strip,dial,line,stud,beam,part,casework,
  carbon,joint,alloy,nickel,dark,rx,ry,rz
from ./circuit import phase
from ./timing import cooling,pumpDegrees

template stamp(outline:untyped, relief:static[float32]):Mesh =
  facetedPlate(outline,metres(1),inset=0.074,land=0.135,crown=relief)
let
  blade* = stamp([[-0.5'f32,0.21],[-0.27,-0.5],[0.30,-0.45],[0.50,0.20],
                  [0.35,0.5],[-0.33,0.45]],0.24)
  spur* = stamp([[-0.48'f32,0.33],[-0.13,-0.50],[0.28,-0.29],[0.50,0.50],[-0.32,0.48]],0.31)
  wedge* = stamp([[-0.5'f32,-0.06],[-0.32,-0.50],[0.45,-0.30],[0.50,0.39],
                  [0.26,0.50],[-0.44,0.32]],0.1)
  spar* = stamp([[-0.49'f32,-0.29],[-0.30,-0.50],[0.38,-0.47],[0.50,-0.28],
                 [0.45,0.38],[0.28,0.50],[-0.38,0.43],[-0.5,0.18]],0.025)
  scaleMail* = enamelHex("#921E15",0.46,0.31,coat=0.68,coatRoughness=0.13).chippedPaint
  mill* = enamelHex("#A4A29C",0.83,0.29).turnedSteel
  iron* = enamelHex("#45474A",0.66,0.43).sandCast
  steel* = enamelHex("#747D81",0.85,0.302).brushedStock
  burnt* = enamelHex("#956540",0.83,0.34).turnedSteel
  recess* = enamelHex("#141818",0.51,0.41)
  hex=revolve(@[(0'f32,-0.5'f32),(1.0,-0.5),(1.0,0.19),(0.81,0.50),(0,0.50)],6)

proc socket*(a:var Sculpture,m:Mount,x,y,z,r:float32) =
  a.dial(m,recess,x,y,z,r*1.32,r*0.32)
  a.part(m,hex,mill,moveBy(x,y,z+0.25*r)*rx(90)*stretch(r,r*0.68,r))
  a.part(m,hex,dark,moveBy(x,y,z+0.59*r)*rx(90)*stretch(r*0.48,r*0.071,r*0.48))

proc archLocks*(a:var Sculpture,site:Mount,s:float32,rear:bool) =
  let tag=if s>0:"R" else:"L"
  let m=site.child((if rear:"ford_gt_rear_quarter_" else:"ford_gt_front_fender_") & tag,ry(90*s))
  for i in 0..10:
    let theta=0.12'f32+(PI.float32-0.24)*i.float32/10
    let r=if rear:0.426'f32 else:0.380'f32
    let y=if rear:0.366'f32 else:0.334'f32
    let z=if rear: -1.35'f32 else:1.36'f32
    let x=if rear:0.976'f32 else:0.949'f32
    a.socket(m,-s*(z-r*cos(theta)),y+r*sin(theta),x,0.010)

proc extractor*(a:var Sculpture,site:Mount,s,t:float32) =
  ## Mount each flap on the actual curved top of the front wheel arch.
  let m=site.child("ford_gt_front_fender_" & (if s>0:"R" else:"L"),moveBy(0,0,0))
  for i in 0..5:
    let j=i.float32
    let u=0.625'f32
    let v=0.176'f32+0.058*j
    let p=fordGtFenderPoint(s,u,v)
    let next=fordGtFenderPoint(s,u,v+0.01)
    let slope=arctan2(next[1]-p[1],next[2]-p[2])*180/PI.float32
    let sweep=phase(t-0.044*s,2.88+0.063*j,3.22+0.081*j)
    let catch=phase(t,4.17+0.041*j,4.42+0.039*j)
    let shock=phase(t,4.75,4.87+0.007*j)*(1-phase(t,4.96,5.48+0.048*j))
    let seat=moveBy(p[0],p[1]-0.009,p[2])*rx(-slope)
    let width=0.173+0.009*j
    a.casework(m,spar,recess,0,0,0,width+0.026,0.048,0.083,seat*moveBy(0,-0.012,0))
    let flap=m.child("gill" & $i,seat*moveBy(0,0.007,0.032)*rx(9+61*sweep-19*catch-24*shock-33*cooling(t,0.074*j+0.13*s)))
    a.casework(flap,wedge,if i mod 3==0:steel else:iron,0,0,-0.037,width,0.016,0.079)
    a.strip(flap,alloy,0,0.008,-0.065,width*0.81,0.004,0.006)
    a.dial(flap,burnt,0,0,0,0.009,width+0.008,ry(90))
    for k in [-1'f32,1]:
      a.bar(flap,carbon,k*width*0.38,-0.008,-0.037,0.012,0.015,0.072)

proc gearFace*(a:var Sculpture,m:Mount,r:float32,teeth:static[int]) =
  ## Castellated drive disc with a dark annular race and hexagonal centre.
  a.dial(m,iron,0,0,0,r,0.28*r)
  a.dial(m,mill,0,0,0.14*r,r*0.87,0.08*r)
  a.dial(m,recess,0,0,0.19*r,r*0.76,0.08*r)
  a.line(m,burnt,0,0,0.232*r,r*0.57)
  for i in 0..<teeth:
    let tooth=m.child("dogTooth" & $i,rz(i.float32*360/teeth.float32))
    a.bar(tooth,steel,0,r*0.872,r*0.181,2.38*r/teeth.float32,r*0.27,r*0.17)
    if i mod 2==0:a.stud(tooth,mill,0,r*0.655,r*0.239,r*0.051)
  a.socket(m,0,0,r*0.242,r*0.37)

proc skull*(a:var Sculpture,m,collar:Mount,t,wake,lock:float32) =
  let optic=enamelHex("#78DFFF",0.46,0.14,glow=vec3(0.11,3.55,7.1)*wake)
  let pilot=enamelHex("#99F4FF",0.1,0.16,glow=vec3(2.5,12,15)*wake)
  a.casework(m,blade,iron,0,0.018,-0.015,0.402,0.425,0.32)
  a.casework(m,wedge,recess,0,-0.006,0.113,0.343,0.315,0.162)
  a.casework(m,spur,iron,0,-0.108,0.154,0.247,0.202,0.134,rx(-13))
  # Central bridge and forward keel between the two banks of brow plates.
  a.casework(m,blade,steel,0,0.174,0.103,0.123,0.224,0.212,rx(-24))
  a.casework(m,spur,scaleMail,0,0.171,0.181,0.096,0.235,0.115,rx(-27))
  a.casework(m,spur,mill,0,0.082,0.232,0.051,0.166,0.057,rx(-14))
  a.socket(m,0,0.113,0.258,0.009)
  a.casework(m,blade,steel,0,-0.029,0.232,0.076,0.128,0.071,rx(13))
  a.casework(m,blade,recess,0,-0.122,0.218,0.147,0.162,0.062,rx(-14))
  for j in 0..5:
    let k=j.float32
    a.casework(m,wedge,if j mod 2==0:steel else:mill,0,-0.065-k*0.019,
      0.264-k*0.004,0.087-k*0.006,0.012,0.025,rx(-18+32*cooling(t,0.053*k)))
  a.casework(m,blade,mill,0,-0.189,0.198,0.123,0.072,0.074,rx(-22))
  a.casework(m,blade,iron,0,-0.192,0.229,0.072,0.039,0.026)
  for s in [-1'f32,1]:
    let q=m.child("orbit" & $s,moveBy(0,0,0))
    a.casework(q,blade,scaleMail,s*0.126,0.148,0.046,0.153,0.215,0.231,ry(s*22)*rz(s*18))
    a.casework(q,spur,steel,s*0.174,0.11,-0.064,0.081,0.291,0.159,rx(-28)*rz(-s*21))
    let fin=q.child("crest0",moveBy(s*0.191,0.134,-0.03)*rz(-s*(12+15*(1-lock)))*rx(-24))
    a.casework(fin,spur,iron,0,0,0,0.079,0.289,0.108)
    a.casework(fin,spur,steel,s*0.008,0.017,0.041,0.043,0.24,0.057)
    a.casework(fin,spar,recess,s*0.004,0.041,0.067,0.015,0.151,0.014)
    a.socket(fin,0,-0.05,0.063,0.014)
    a.vents(fin,moveBy(s*0.004,0.055,0.074),0.027,0.134,0.009,t,4.58+0.092*s,56+ord(s>0),true)
    a.gearFace(q.child("temple",moveBy(s*0.207,0.02,0.012)*ry(s*80)*rz(s*0.82*pumpDegrees(t))),0.094,16)
    a.casework(q,spur,iron,s*0.181,-0.046,0.087,0.097,0.225,0.149,rz(-s*21))
    a.casework(q,spur,scaleMail,s*0.175,-0.065,0.159,0.049,0.198,0.065,ry(s*17)*rz(-s*24))
    let eye=q.child("barrel",moveBy(s*0.077,0.023,0.206)*ry(s*19)*rz(s*21))
    a.casework(eye,spar,recess,0,0,0,0.158,0.091,0.061)
    a.dial(eye,steel,-s*0.009,0,0.034,0.034,0.017)
    a.dial(eye,dark,-s*0.009,0,0.044,0.029,0.012)
    a.line(eye,optic,-s*0.009,0,0.052,0.014)
    a.dial(eye,pilot,-s*0.009,0,0.054,0.007,0.008)
    for j in 0..2:
      a.bar(eye,optic,s*(0.021+0.013*j.float32),0,0.036,0.01,0.021-0.004*j.float32,0.012)
    let focus=phase(t,8.59+s*0.035,8.79+s*0.035)*(1-phase(t,8.82,9.16))
    let lid=eye.child("brow0",rz(s*(7*focus-5*cooling(t,0.067*s)))*moveBy(0,0.027-0.009*focus+0.011*(1-lock),0.025)*rx(12+19*lock))
    a.casework(lid,blade,scaleMail,0,0.009,-0.009,0.178,0.078,0.086)
    a.casework(lid,spar,mill,0,-0.024,0.021,0.169,0.017,0.038)
    a.casework(lid,wedge,steel,s*0.014,0.052,-0.022,0.151,0.032,0.07)
    a.socket(lid,s*0.056,0.008,0.029,0.009)
    a.casework(eye,blade,mill,0,-0.035,0.021,0.148,0.021,0.046,rx(-17))
    for j in 0..3:
      let u=j.float32
      let delay=0.093*u+0.038*s
      let open=0.38*cooling(t,delay)+phase(t,4.28+delay,4.71+delay)*(1-phase(t,5.65+delay,6.06+delay))
      let cheek=q.child("cheek" & $j,moveBy(s*(0.107-0.012*u+0.042*open),
        -0.048-0.032*u-0.015*open,0.224-0.007*u)*ry(s*27)*rz(s*(32-33*open)))
      a.casework(cheek,spur,if j==0:mill else:steel,0,0,0,0.111-0.009*u,0.043,0.049)
      a.strip(cheek,alloy,0,0.011,0.019,0.065-0.008*u,0.006,0.008)
      a.socket(cheek,s*0.027,0,0.019,0.006)
      a.vents(cheek,moveBy(-s*0.009,0,0.025)*rz(s*90),0.028,0.042,0.006,t,4.35+delay,48+j+4*ord(s>0))
    a.beam(q,burnt,vec3(s*0.169,0.008,0.135),vec3(s*0.097,-0.161,0.195),0.014)
    a.beam(q,mill,vec3(s*0.098,-0.16,0.193),vec3(s*0.055,-0.19,0.211),0.011)
    for j in 0..2:
      let u=j.float32
      a.beam(collar,if j==0:mill else:iron,vec3(s*(0.158+0.031*u),-0.354,0.101-0.04*u),
        vec3(s*(0.078+0.024*u),-0.128,0.095-0.038*u),0.017)

proc shoulder*(a:var Sculpture,site:Mount,s,t:float32) =
  if t<=2.71:return
  let m=site.child("ford_gt_front_fender_" & (if s>0:"R" else:"L"),moveBy(0,0,0))
  for side in [-1'f32,1]:
    let outer=side>0
    let u=if outer:0.923'f32 else:0.206'f32
    let deploy=phase(t-0.076*s,2.71,3.42)
    for i in 0..3:
      let j=i.float32
      let v=0.112+0.146*j
      let p=fordGtFenderPoint(s,u,v)
      let rise=phase(t,2.8+0.112*j,3.41+0.14*j)
      let seat=phase(t,4.18+0.05*j,4.55+0.021*j)
      let angle=s*side*(17+42*rise-26*seat+11*cooling(t,0.1*j+0.14*s))
      let mount=moveBy(p[0],p[1]+0.019-0.012*(1-deploy),p[2])*
        rz(-angle)*rx(-90)*rz(s*side*11)
      let plate=m.child("pauldron" & $i & $side,mount*moveBy(s*side*(0.068*rise-0.024*seat),0,0))
      a.casework(plate,wedge,iron,0,0,0,0.153,0.243,0.063)
      a.casework(plate,spur,if i==1:steel else:scaleMail,0,0.017,0.027,0.14,0.248,0.057,rz(-s*side*9))
      a.casework(plate,spar,mill,-s*side*0.038,0.015,0.049,0.018,0.164,0.017,rz(-s*side*6))
      a.socket(plate,s*side*0.021,0.072,0.051,0.013)
      a.vents(plate,moveBy(s*side*0.013,-0.026,0.055)*rz(-s*side*9),0.074,0.124,0.016,t,2.86+0.139*j+0.087*s+0.052*side,24+i+4*ord(side>0)+8*ord(s>0),true)
      a.beam(m,steel,p,posePoint(mount,vec3(s*side*0.054,0.032,-0.016)),0.022)
  let p=fordGtFenderPoint(s,0.59,0.59)
  let open=phase(t,3.09,3.92)
  let boss=m.child("spindle",moveBy(p[0],p[1]+0.014-0.061*(1-open),p[2])*rx(-74)*rz(s*(144*open+0.81*pumpDegrees(t))))
  a.gearFace(boss,0.108,18)

proc lockChin*(a:var Sculpture,site:Mount,t:float32) =
  if t<3.12:return
  let m=site.child("ford_gt_nose",moveBy(0,0,0))
  for s in [-1'f32,1]:
    let deploy=phase(t,3.25+s*0.095,4.26+s*0.12)
    let shock=phase(t,4.75,4.96)*(1-phase(t,5.07,5.62))
    let guide=m.child("chevron0" & $s,moveBy(s*0.48,0.249,2.152+0.11*deploy+0.027*shock)*
      ry(s*12)*rz(-s*(9+23*(1-deploy))))
    a.casework(guide,wedge,iron,0,0,0,0.116,0.252,0.073)
    a.casework(guide,spur,mill,0,0,0.035,0.093,0.241,0.052)
    a.casework(guide,blade,carbon,0,0,0.057,0.048,0.212,0.023)
    for k in [-1'f32,1]:a.socket(guide,0,k*0.062,0.071,0.014)
    let beam=m.child("guard0" & $s,moveBy(s*0.27,0.135,2.147+0.123*deploy)*
      rz(s*(19*(1-deploy)+6-5*shock)))
    a.casework(beam,wedge,iron,0,0,0,0.431,0.057,0.076)
    a.casework(beam,blade,steel,0,-0.016,0.028,0.406,0.041,0.039)
    for j in 0..4:
      a.socket(beam,-0.142+0.071*j.float32,-0.008,0.045,0.009)
    for j in 0..3:
      let f=j.float32
      let slat=m.child("jaw" & $j & $s,moveBy(s*(0.083+0.091*f),0.252,
        2.229+0.084*phase(t,3.67+0.092*f,4.19+0.097*f))*rz(s*(-32+29*shock+27*cooling(t,0.121*f+0.18*s))))
      a.casework(slat,wedge,steel,0,0,0,0.034,0.195,0.029)
      a.strip(slat,carbon,0,0,0.013,0.015,0.142,0.008)
      a.stud(slat,burnt,0,0.071,0.017,0.009)
      a.vents(slat,moveBy(0,-0.009,0.017),0.024,0.117,0.008,t,3.79+0.111*f+0.08*s,60+j+4*ord(s>0),true)
    let fog=m.child("bezel" & $s,moveBy(s*0.625,0.268,2.09+0.148*deploy)*ry(s*32))
    a.line(fog,steel,0,0,0,0.083)
    a.line(fog,burnt,0,0,0,0.069)
    for j in 0..7:
      let l=fog.child("nut" & $j,rz(45*j.float32))
      a.stud(l,nickel,0,0.083,0.002,0.006)

proc radiatorBack*(a:var Sculpture,tub:Mount,t:float32) =
  if t<3.65:return
  let m=tub.child("ford_gt_cockpit",moveBy(0,0.177,0.457)*rx(90))
  let rise=phase(t,3.68,4.36)
  for s in [-1'f32,1]:
    let q=m.child("duct" & $s,moveBy(s*0.313,0,-0.06+0.076*rise))
    a.casework(q,spar,iron,0,0,0,0.593,0.626,0.058)
    a.casework(q,wedge,recess,0,0,0.026,0.531,0.562,0.045)
    for j in 0..11:
      let f=j.float32
      a.bar(q,steel,0,0.227-f*0.042,0.057,0.442,0.016,0.032,rx(36))
    for k in [-1'f32,1]:
      a.casework(q,spar,mill,k*0.17,0,0.084,0.034,0.529,0.038,rz(9*s))
      a.socket(q,k*0.138,0.203,0.105,0.014)
    let fan=q.child("rotor",moveBy(0,0.04,0.084)*rz(s*(286*rise+1.35*pumpDegrees(t))))
    a.gearFace(fan,0.144,18)
    a.vents(q,moveBy(0,-0.186,0.082),0.353,0.105,0.021,t,3.83+0.18*s,71+ord(s>0),true)

proc sleeve*(a:var Sculpture,m:Mount,root,tip:Vec3,s,t:float32) =
  ## Open truss about the shoulder's telescoping piston. The band and its
  ## locking cleats ride on the outer cylinder, carrying the exposed ram.
  let f=m.child("yoke" & $s,strutFrame(root,tip))
  a.dial(f,iron,0,0.381,0,0.163,0.356,rx(90))
  a.dial(f,steel,0,0.527,0,0.172,0.037,rx(90))
  a.dial(f,recess,0,0.254,0,0.166,0.048,rx(90))
  let pulse=phase(t,4.75,4.91)*(1-phase(t,5.06,5.81))
  for i in 0..9:
    let j=i.float32
    let open=phase(t,3.0+0.086*j,3.74+0.067*j)
    let r=f.child("truss" & $i,ry(j*36+(19*open+9*cooling(t,0.17*s))*s)*moveBy(0,0.397+0.104*open-0.086*pulse+0.04*cooling(t,0.17*s),0.159))
    a.casework(r,wedge,if i mod 3==0:scaleMail else:steel,0,0,0,0.077,0.32,0.043)
    a.casework(r,blade,recess,0,0.019,0.018,0.051,0.232,0.019)
    a.bar(r,mill,0,0.013,0.029,0.012,0.174,0.009)
    a.socket(r,0,-0.102,0.021,0.011)
    a.vents(r,moveBy(0,0.022,0.031),0.044,0.158,0.012,t,3.13+0.078*j+0.091*s,i+10*ord(s>0))
    if i mod 2==0:
      let strut=f.child("track" & $i,ry(36*j+18))
      a.beam(strut,steel,vec3(0,0.47,0.155),vec3(0,0.912,0.11),0.018)
      a.beam(strut,burnt,vec3(0,0.49,0.152),vec3(0,0.62,0.14),0.024)

proc splints*(a:var Sculpture,m:Mount,leg:bool) =
  let p=if leg:0.415'f32 else:0.203'f32
  let reach=if leg:0.128'f32 else:0.113'f32
  for s in [-1'f32,1]:
    let post=m.child("splint" & $s,moveBy(reach*s,if leg:0.019'f32 else: -0.046'f32,p-0.063)*ry(s*22))
    a.casework(post,spur,iron,0,0,0,0.078,0.311,0.086,rz(-s*9))
    a.casework(post,wedge,mill,0,0.016,0.039,0.036,0.263,0.037,rz(-s*9))
    for j in [-1'f32,1]:
      a.socket(post,s*0.015*j,0.09*j,0.054,0.015)
    if leg:
      a.casework(m,spur,steel,0.053*s,-0.028,p+0.012,0.087,0.18,0.056,rz(-s*26))
      a.casework(m,wedge,carbon,0.054*s,-0.011,p+0.038,0.037,0.098,0.014,rz(-s*26))
    else:
      a.casework(m,wedge,steel,s*0.047,-0.179,0.193,0.071,0.115,0.042,rz(-s*19))

proc manifolds*(a:var Sculpture,site:Mount,t:float32) =
  ## Rigid fittings turn with the flexible feeds beneath the split chin.
  if t<3.84:return
  let m=site.child("ford_gt_nose",moveBy(0,0,0))
  for s in [-1'f32,1]:
    let open=phase(t-0.037*s,3.88,4.56)
    let jolt=phase(t,4.75,4.94)*(1-phase(t,4.95,5.38))
    let rail=m.child("circuit" & $s,moveBy(s*0.482,0.12,2.185+open*0.104)*ry(s*12))
    a.casework(rail,blade,iron,0,0,0,0.148,0.126,0.091,rz(-s*12))
    a.gearFace(rail.child("cam",moveBy(0,0,0.047)*rz(s*(72*open-27*jolt-pumpDegrees(t)))),0.059,12)
    for i in 0..2:
      let j=i.float32
      let p=vec3(-s*0.053,-0.024*j,0.023-0.019*j)
      let q=vec3(-s*(0.351-0.018*j),-0.018-0.016*j-0.025*open+0.019*jolt,-0.025-0.018*j)
      let hose=serviceHose(p,q,vec3(0,-1,0.24),0.323-0.018*j,0.011)
      a.part(rail,hose.hoseMesh(if i==1:0 else:14),if i==1:burnt else:carbon,moveBy(0,0,0))
      for outlet in [true,false]:
        let f=hose.fittingFrame(outlet)
        a.part(rail,hex,steel,f*moveBy(0,0.016,0)*stretch(0.021,0.039,0.021))
        a.part(rail,hex,alloy,f*moveBy(0,0.037,0)*stretch(0.016,0.008,0.016))
    # A fixed stamped gusset ties the fog lamp back to the corner of the beam.
    let tab=rail.child("strap",moveBy(s*0.17,0.018,-0.084)*ry(22*s)*rz(s*6))
    a.casework(tab,spar,iron,0,0,0,0.276,0.053,0.049)
    a.strip(tab,steel,0,0.011,0.024,0.22,0.006,0.007)
    for j in -1..1:a.socket(tab,j.float32*0.086,-0.006,0.026,0.011)
