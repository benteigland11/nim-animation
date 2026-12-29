## Rescue-yard materials and the common fabricator for the hard-surface kit.
import std/math
import sculpt/[cinema,surface,industrial]
import ./blocking
export cinema,surface,blocking

dualSurface roadFilm:
  let dust=ease(0.24,0.89,noise(21*x,25*y,23*z)+0.42*noise(140*x,169*y,132*z))
  red=red+0.024*dust
  green=green+0.02*dust
  blue=blue+0.016*dust
  roughness=0.49+0.22*dust

let
  red* = enamel(vec3(0.201,0.024,0.012),0.24,0.219,coat=0.96,coatRoughness=0.097).coachPaint
  ember* = enamel(vec3(0.317,0.063,0.012),0.26,0.24,coat=0.88,coatRoughness=0.118).coachPaint
  wine* = enamel(vec3(0.083,0.012,0.007),0.31,0.228,coat=0.87,coatRoughness=0.126).coachPaint
  chalk* = enamel(vec3(0.571,0.508,0.389),0.12,0.41,coat=0.23).chippedPaint
  carbon* = enamel(vec3(0.051,0.065,0.078),0.84,0.241).brushedStock
  joint* = enamel(vec3(0.154,0.181,0.197),0.94,0.204).brushedStock
  alloy* = enamel(vec3(0.48,0.503,0.51),0.965,0.173).brushedStock
  nickel* = enamel(vec3(0.695,0.714,0.71),0.98,0.121)
  brass* = enamel(vec3(0.562,0.304,0.109),0.955,0.192).brushedStock
  rubber* = enamel(vec3(0.014,0.017,0.019),0.018,0.61).withSurface(roadFilm)
  tread* = enamel(vec3(0.023,0.028,0.032),0.035,0.6).withSurface(roadFilm)
  dark* = enamel(vec3(0.004,0.009,0.012),0.25,0.39)
  glass* = enamel(vec3(0.008,0.042,0.062),0.57,0.104,coat=0.94)
  ice* = enamel(vec3(0.62,0.91,1),0.3,0.17,glow=vec3(3.91,4.78,5.22))
  cyan* = enamel(vec3(0.02,0.56,0.91),0.25,0.23,glow=vec3(0.10,4.2,8.8))
  amber* = enamel(vec3(1,0.38,0.064),0.14,0.28,glow=vec3(4.73,1.51,0.247))
  tail* = enamel(vec3(0.95,0.056,0.023),0.17,0.22,glow=vec3(3.1,0.108,0.013))
  simple=blockMesh()
  rimSpoke=blockMesh(bevel=metres(0.112),segments=1)
  cube=blockMesh(bevel=metres(0.048),segments=1)
  plate=extrude(@[[-0.5'f32,-0.34'f32],[-0.38,-0.5],[0.38,-0.5],[0.5,-0.34],[0.5,0.34],[0.38,0.5],[-0.38,0.5],[-0.5,0.34]],metres(1))
  drum=revolve(@[(0'f32,-0.5'f32),(0.9,-0.5),(1.0,-0.44),(1.0,0.44),(0.9,0.5),(0,0.5)],24)
  pin=revolve(@[(0'f32,-0.5'f32),(1.0,-0.5),(1.0,0.5),(0.0,0.5)],8)
  hoop=torus(1,0.043,40,6)
  tire=revolve(@[(0.33'f32,-0.231'f32),(0.49,-0.23),(0.563,-0.21),(0.59,-0.164),(0.59,0.164),(0.563,0.21),(0.49,0.23),(0.33,0.231),(0.33,-0.231)],48)
  # IDs use insertion order, including lights, so topology stays invariant between frames.
proc part*(a:var Sculpture,m:Mount,shape:Mesh,mat:Finish,p:Pose) =
  a.put(m,"p" & $a.pieces.len,shape,mat,p)
proc bar*(a:var Sculpture,m:Mount,mat:Finish,x,y,z,w,h,d:float32,rot=identity[Local,Local]()) =
  a.part(m,cube,mat,moveBy(x,y,z)*rot*stretch(w,h,d))
proc strip*(a:var Sculpture,m:Mount,mat:Finish,x,y,z,w,h,d:float32,rot=identity[Local,Local]()) =
  a.part(m,simple,mat,moveBy(x,y,z)*rot*stretch(w,h,d))
proc panel*(a:var Sculpture,m:Mount,mat:Finish,x,y,z,w,h,d:float32,rot=identity[Local,Local]()) =
  a.part(m,plate,mat,moveBy(x,y,z)*rot*stretch(w,h,d)*moveBy(0,0,-0.5))
proc dial*(a:var Sculpture,m:Mount,mat:Finish,x,y,z,r,d:float32,rot=identity[Local,Local]()) =
  a.part(m,drum,mat,moveBy(x,y,z)*rot*rx(90)*stretch(r,d,r))
proc stud*(a:var Sculpture,m:Mount,mat:Finish,x,y,z,r:float32) =
  a.part(m,pin,mat,moveBy(x,y,z)*rx(90)*stretch(r,r*0.58,r))
proc line*(a:var Sculpture,m:Mount,mat:Finish,x,y,z,r:float32) =
  a.part(m,hoop,mat,moveBy(x,y,z)*rx(90)*stretch(r,r,r))
proc beam*(a:var Sculpture,m:Mount,mat:Finish,p,q:Vec3,r:float32) =
  a.part(m,pin,mat,strutFrame(p,q)*moveBy(0,0.5,0)*stretch(r,1,r))
proc piston*(a:var Sculpture,m:Mount,p,q:Vec3,r:float32)=
  let axis=strutFrame(p,q)
  a.part(m,pin,nickel,axis*moveBy(0,0.5,0)*stretch(r*0.68,1,r*0.68))
  a.part(m,drum,joint,axis*moveBy(0,0.28,0)*stretch(r,0.56,r))
  for u in [0.06'f32,0.51,0.93]:
    a.part(m,pin,brass,axis*moveBy(0,u,0)*stretch(1.13*r,0.05,1.13*r))
proc chevrons*(a:var Sculpture,m:Mount,x,y,z,scale:float32,mat:Finish) =
  for s in [-1'f32,1'f32]:
    for i in 0..1:
      a.strip(m,mat,x+s*scale*0.155,y+scale*(i.float32*0.138-0.092),z,0.343*scale,0.071*scale,0.012,rz(s*24))

proc wheel*(a:var Sculpture,m:Mount,s:float32,spin:float32)=
  let rim=m.child("hub",pitch(radians(spin))*ry(s*90))
  a.part(rim,tire,rubber,rx(90))
  for i in 0..<40:
    let p=rz(i.float32*9)
    for j in [-1'f32,1'f32]:
      a.part(rim,simple,tread,p*moveBy(0,0.602,j*0.102)*ry(j*14)*stretch(0.071,0.05,0.218))
  a.dial(rim,joint,0,0,0,0.363,0.436)
  a.dial(rim,carbon,0,0,0.21,0.321,0.03)
  a.line(rim,alloy,0,0,0.214,0.35)
  a.line(rim,red,0,0,0.226,0.314)
  a.line(rim,tread,0,0,0.229,0.467)
  for i in 0..9:
    let mark=rim.child("spoke" & $i,rz(i.float32*36))
    a.part(mark,rimSpoke,joint,moveBy(0,0.21,0.227)*rz(11)*stretch(0.078,0.172,0.04))
    a.stud(mark,nickel,0,0.108,0.277,0.018)
    a.strip(mark,tread,0,0.505,0.226,0.124,0.028,0.008)
  a.dial(rim,alloy,0,0,0.24,0.146,0.065)
  a.dial(rim,red,0,0,0.274,0.084,0.027)
  a.stud(rim,carbon,0,0,0.302,0.054)

# Compile each die once and reuse its mesh across both sides and all samples.
template die(heel,nose,roundness,rim,crown:static[float32]):Mesh =
  block:
    const form=pressProfile(heel,nose,roundness,rim,crown)
    pressedShell(form)

let
  shieldStock* = die(0.55,0.93,0.47,0.13,0.17)
  fairing* = die(0.69,0.66,0.68,0.18,0.16)
  cowl* = die(0.81,0.95,0.42,0.09,0.07)
  casque* = die(0.48,0.94,0.61,0.17,0.27)
  roofSkin* = cowl.deform(proc(p:Point[Local],u,v:float32):Point[Local]=ry(90).apply(p))

proc casework*(a:var Sculpture,m:Mount,stock:Mesh,mat:Finish,x,y,z,w,h,d:float32,rot=rx(0)) =
  a.part(m,stock,mat,moveBy(x,y,z)*rot*stretch(w,h,d))

proc arch(width,inner,outer,arc:float32):Mesh =
  # Two rolled shoulders, radial return on the underside, capped ends.
  const section=[(-0.5'f32,0.28'f32),(-0.46,0.06),(-0.39,0.0),(0.39,0.0),
    (0.46,0.06),(0.5,0.28),(0.5,0.60),(0.46,0.88),(0.39,0.99),
    (0.25,1.0),(-0.25,1.0),(-0.39,0.99),(-0.46,0.88),(-0.5,0.60)]
  const steps=36
  patch(section.len,steps+2,proc(u,v:float32):Point[Local]=
    let (x,h)=section[round(u*section.len.float32).int]
    let i=round(v*float32(steps+2)).int-1
    let k=if i<0 or i>steps:0'f32 else:1'f32
    let t=arc*(2*clamp(i,0,steps).float32/steps.float32-1)
    let r=inner+(outer-inner)*(0.5+k*(h-0.5))
    localPoint(k*width*x,cos(t)*r,sin(t)*r),true)

const well=0.657'f32
static:doAssert well*cos(1.22/36)>tireR+0.02
let
  archSkin=arch(0.568,well+0.026,0.771,1.18)
  archLip=arch(0.592,well,well+0.033,1.22)
  archTrim=arch(0.027,0.697,0.731,1.04)
proc mudguard*(a:var Sculpture,m:Mount,s:float32) =
  a.part(m,archSkin,carbon,rx(0))
  a.part(m,archLip,carbon,rx(0))
  a.part(m,archTrim,rubber,moveBy(s*0.283,0,0))
