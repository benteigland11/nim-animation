## Machined parts share the sockets and timing of the moving structure.
import std/math
import sculpt/asset_craft
import ./[metal,clockwork]

assetCraft switchTool:
  fasteners = 6
  flutes = 12
  springCoils = 5
  seed = 261

const tooling=switchTool()
let
  race=machinedSleeveMesh(tooling,0.77,1,0.28,0.045,0.048)
  gland=machinedSleeveMesh(tooling,0.64,1,0.56,0.064,0.11)
  coil=helicalSpringMesh(1,0.156,4.2,tooling.springCoils.float32,12,6)
  copper=enamelHex("#BC6231",0.82,0.27).turnedSteel
  ceramic=enamelHex("#29282A",0.26,0.37)
  gun=enamelHex("#374351",0.79,0.29).sandCast

proc supply*(a:var Sculpture,m:Mount,p,q,bow:Vec3,r:float32,mat:Finish) =
  ## Compression leaves a service loop. Swaged ferrules follow both tangents.
  let path:Curve=proc(u:float32):Point[Local] =
    let v=lerp(p,q,u)+bow*(4*u*(1-u))
    localPoint(v[0],v[1],v[2])
  a.part(m,braidedCableMesh(path,r,4,22,8),mat,rx(0))
  for endAt in [0'f32,1]:
    let base=path(endAt).rawVec3
    let axis=unit(path(lerp(0.04'f32,0.96'f32,endAt)).rawVec3-base)*r
    a.beam(m,steel,base,base+axis*3.6,r*1.42)
    a.beam(m,burnt,base+axis*2.1,base+axis*2.76,r*1.56)

proc damper*(a:var Sculpture,m:Mount,p,q:Vec3,r:float32) =
  let span=length(p-q)
  let site=m.child("shock" & $a.pieces.len,strutFrame(p,q)*stretch(1,1/span,1))
  a.piston(site,vec3(0,0,0),vec3(0,span,0),r*0.69)
  a.part(site,coil,nickel,moveBy(0,span*0.17,0)*stretch(r,span*0.59/4.2,r))
  for y in [0.14'f32,0.76]:
    a.part(site,gland,if y<0.5:steel else:copper,
      moveBy(0,y*span-0.23*r,0)*stretch(r*1.24,r,r*1.24))

proc reduction*(a:var Sculpture,m:Mount,r,phase:float32) =
  ## Carrier rotates inside its stationary fluted outer race. Counter-rotate
  ## three planet hubs and rivet the pair of overlapping webs to each one.
  let seat=m.child("hub",stretch(r,r,r))
  a.dial(seat,carbon,0,0,-0.07,1.015,0.157)
  a.part(seat,race,mill,rx(90))
  a.line(seat,burnt,0,0,0.248,0.77)
  for j in 0..<tooling.fastenerCount:
    let foot=seat.child("anchor" & $j,rz(j.float32*360/tooling.fastenerCount.float32))
    a.socket(foot,0,0.875,0.275,0.065)
  let spider=seat.child("carrier",rz(phase))
  a.dial(spider,gun,0,0,0.169,0.724,0.136)
  for i in 0..2:
    let leg=spider.child("spoke" & $i,rz(120*i.float32))
    a.casework(leg,blade,steel,0,0.351,0.27,0.32,0.76,0.118,rz(18))
    a.casework(leg,spur,alloy,0.108,0.254,0.34,0.14,0.5,0.066,rz(-28))
    let axle=leg.child("planet",moveBy(0,0.504,0.325)*rz(-phase*3.5))
    a.dial(axle,burnt,0,0,0,0.197,0.078)
    a.socket(axle,0,0,0.042,0.107)
    a.strip(axle,nickel,0.122,0,0.082,0.119,0.046,0.028)
  a.dial(spider,iron,0,0,0.336,0.31,0.19)
  a.line(spider,nickel,0,0,0.44,0.282)
  a.socket(spider,0,0,0.421,0.164)

proc sternum*(a:var Sculpture,m:Mount,t,deploy:float32) =
  let drive=m.child("drive",moveBy(0,0.061,0.337+0.087*deploy)*rx(-6))
  a.reduction(drive,0.15,129*t+82*wave(t,5.68,6.34,8.9))
  for s in [-1'f32,1]:
    let root=m.child("bank" & $s,rx(0))
    let wheel=root.child("pinion",moveBy(0.214*s,0.182,0.38)*ry(s*21))
    a.gearFace(wheel.child("gear",rz(-t*192)),0.089,13)
    a.damper(root,vec3(s*0.061,-0.205,0.404),vec3(s*0.233,0.126,0.396+deploy*0.041),0.033)
    a.supply(root,vec3(s*0.068,-0.196,0.387),vec3(s*0.35,0.195,0.25),
      vec3(s*0.079,0.011,0.063),0.019,copper)
    for j in 0..2:
      let k=j.float32
      let jaw=root.child("latch" & $j,moveBy(s*(0.086+k*0.058),0.238,0.271-k*0.014)*
        rz(s*(-32+12*deploy))*rx(-19+11*wave(t,8.2+k*0.09,8.45+k*0.09,9.1)))
      a.casework(jaw,wedge,if j==1:steel else:gun,0,0,0,0.074,0.149,0.081)
      a.strip(jaw,satin,0,0.032,0.043,0.033,0.07,0.009)
      a.stud(jaw,brass,0,-0.035,0.043,0.015)

proc neckLines*(a:var Sculpture,m:Mount,spine,head:Pose,s,open:float32) =
  # Separate the hose bundle around the rotating spindle.
  let site=m.child("lines" & $s,rx(0))
  for j in 0..3:
    let k=j.float32
    let p=spine.pointOn(s*(0.165+0.045*k),0.18,0.18-k*0.053)
    let q=head.pointOn(s*(0.125+k*0.033),-0.126,0.127-k*0.05)
    let curve=vec3(s*(0.06+0.044*k)*open,-0.055,0.052+0.013*k)
    a.supply(site,p,q,curve,if j==2:0.021 else:0.015,
      [copper,steel,ceramic,alloy][j])
  a.damper(site,spine.pointOn(s*0.31,0.139,0.073),head.pointOn(s*0.169,-0.158,0.057),0.033)

proc jointFork*(a:var Sculpture,m:Mount,r,spin:float32) =
  let base=m.child("fork",moveBy(0,0,r*0.58))
  a.reduction(base,0.79*r,spin)
  for s in [-1'f32,1]:
    let fork=base.child("side" & $s,moveBy(s*r*0.913,0,-0.25*r)*rz(s*14))
    a.casework(fork,spar,gun,0,0,0,r*0.48,r*1.96,r*0.61)
    a.casework(fork,spur,satin,0,0,0.34*r,r*0.374,r*1.57,r*0.11)
    for k in [-1'f32,1]:a.socket(fork,0,k*0.52*r,0.37*r,r*0.104)

proc brow*(a:var Sculpture,m:Mount,s,lock,t:float32) =
  let pod=m.child("focus",moveBy(0,0,0.045))
  for i in [-1'f32,1]:
    let rail=pod.child("guide" & $i,moveBy(0,0.019*i,0)*rz(i*2*s))
    a.casework(rail,wedge,joint,0,0,0,0.187,0.012,0.011)
    for x in [-0.079'f32,0.079]:a.stud(rail,alloy,x,0,0.009,0.005)
  let focus=pod.child("ring",moveBy(0.01*sin(4*t),0,0.003)*rz(110*t*s))
  a.part(focus,race,steel,rx(90)*stretch(0.023,0.013,0.023))
  for i in 0..3:
    let k=i.float32
    let hood=pod.child("scale" & $i,moveBy(s*(0.007+0.049*k),0.066+0.011*k,0.009-0.007*k)*
      rz(s*(-33+lock*11))*ry(16*s)*rx(-17))
    a.casework(hood,spur,if i==3:gun else:ink,0,0.022,0,0.073,0.117,0.041)
    a.casework(hood,blade,if i mod 2==0:steel else:iron,0,0.019,0.021,0.023,0.084,0.009)
    a.socket(hood,0,-0.011,0.031,0.006)
