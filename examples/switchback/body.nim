import std/math
import ./[metal,clockwork]
from sculpt/surface_network import bodySkin
export metal

const
  shell* = coachLine([
    station(-2.10,0.828,0.808,0.787), station(-1.78,0.948,0.858,0.865),
    station(-1.23,0.961,0.87,0.945),station(-0.85,0.949,0.863,0.919),
    station(-0.58,0.901,0.86,0.877),station(0.0,0.88,0.85,0.862),
    station(0.74,0.91,0.815,0.86),station(1.22,0.929,0.731,0.89),
    station(1.62,0.916,0.646,0.822),station(1.94,0.87,0.58,0.657),
    station(2.10,0.773,0.55,0.545)],0.286,0.195)
  axleZ* = 1.225'f32
  seam=0.565'f32
  skirt=0.143'f32
func radius*(s:float32):float32=
  if s>0:0.339'f32 else:0.363'f32
func trackX*(s:float32):float32=
  if s>0:0.773'f32 else:0.785'f32
func flank(s,z,y:float32):Vec3 =
  let p=shell.deckPoint(s,z)
  let h=clamp((p[1]-y)/(p[1]-skirt),0'f32,1'f32)
  vec3(p[0]+s*(0.011*sin(h*5.1)-0.023*h*h),y,z)
func opening(z:float32):float32 =
  let r=radius(z)
  let dx=abs(abs(z)-axleZ)
  let clearance=r+0.041
  if dx<=clearance:return r+sqrt(max(0'f32,clearance*clearance-dx*dx))
  lerp(r,skirt,clamp((dx-clearance)/0.031,0'f32,1'f32))

proc sideSkin(a:var Sculpture,m:Mount,s,z0,z1:float32) =
  let n=if z0*z1<0:42 else:142
  a.part(m,bodySkin(n,15,proc(u,v:float32):Vec3 =
    let z=lerp(z0,z1,u)
    flank(s,z,lerp(opening(z),shell.deckPoint(s,z)[1],v)),s>0),ink,rx(0))
  a.part(m,bodySkin(n,3,proc(u,v:float32):Vec3 =
    let z=lerp(z0,z1,u)
    flank(s,z,opening(z))+vec3(-s*0.041*v,0,0),s<0),deep,rx(0))
  a.part(m,bodySkin(n,2,proc(u,v:float32):Vec3 =
    let z=lerp(z0,z1,u)
    flank(s,z,opening(z)+0.008*v)+vec3(0.001*s,0,0),s>0),carbon,rx(0))

func cabin(z,u,s:float32):Vec3 =

  let top=0.46*(1-ph(z,-0.42,0.936))
  let rise=if z< -0.42:lerp(0.45*ph(z,-1.71,-0.42),0.47*max(0'f32,1-pow(abs(z+0.42)/1.29,1.45)),0.48)
           else:lerp(top,0.467*max(0'f32,1-pow((z+0.42)/1.356,1.73)),0.55)
  let height=max(0'f32,rise-0.042*ph(-z,0.7,1.45))
  let q=clamp((u-0.735)/0.265,0'f32,1'f32)
  let h=1-0.10*u*u-0.90*pow(q,1.32)
  let root=shell.deckPoint(0.83*s*u,z)
  vec3(root[0],lerp(root[1],0.85+height-0.033*u*u,ph(height,0,0.08)*h)+0.002,z)

proc canopy*(a:var Sculpture,m:Mount,s,t:float32) =
  # Cut trim and glass at the same stations. Each hinge turns about local
  # Z, keeping the leaf inside its longitudinal lane even at full stroke.
  const stops=[-1.71'f32,-1.45,-1.135,-0.84,-0.39,0.205,0.558,0.936]
  for i in 0..6:
    let lo=stops[i]
    let hi=stops[i+1]
    let mid=(lo+hi)*0.5
    let hinge=cabin(mid,0.35,s)
    let open=canopyRails.opening(i,seconds(t-sideLag(s)))
    let reach=0.23+0.052*i.float32
    let slide=vec3(s*reach,0.142,0)*open
    let pose=(hinge+slide).shift*rz(s*open*(15+3*i.float32))*shift(hinge * -1)
    let rib=m.child("rib" & $i,pose)
    template band(x0,x1,z0,z1:float32,mat:Finish) =
      block:
        let l=max(lo,z0)
        let h=min(hi,z1)
        if h-l>0.00001:
          a.part(rib,bodySkin(22,max(4,ceil((h-l)*32).int),proc(u,v:float32):Vec3 =
            cabin(lerp(h,l,v),lerp(x0,x1,u),s),s<0),mat,rx(0))
    band(0,0.735,-1.71,-1.45,ink)
    band(0,0.735,-1.45,-0.84,window)
    band(0,0.735,-0.84,0.205,ink)
    band(0,0.735,0.205,0.873,window)
    band(0,0.735,0.873,0.936,deep)
    band(0.735,0.783,-1.71,0.936,ink)
    band(0.783,1,-1.71,-1.135,ink)
    band(0.783,1,-1.135,-0.664,window)
    band(0.783,1,-0.664,-0.612,dark)
    band(0.783,1,-0.612,0.727,window)
    band(0.783,1,0.727,0.936,ink)
    for j in 0..6:
      let l=max(-1.13'f32,lerp(lo,hi,j.float32/7))
      let h=min(0.718'f32,lerp(lo,hi,(j+1).float32/7))
      if h-l>0.00001:
        for x in [0.784'f32,0.994]:
          let off=vec3(0.004*s,0.004,0)
          a.beam(rib,satin,cabin(l,x,s)+off,cabin(h,x,s)+off,0.006)
    if i==0:
      for j in 0..7:
        let z= -1.49-j.float32*0.024
        a.beam(rib,carbon,cabin(z,0,s)+vec3(0,0.01,0),cabin(z,0.67,s)+vec3(0,0.01,0),0.009)
    if i in 1..5:
      let anchor=hinge-vec3(0,0.083,0)
      a.casework(rib,spar,steel,anchor[0],anchor[1],mid,0.41,0.067,0.078)
      for dz in [-0.048'f32,0.048]:
        let pin=anchor+vec3(0,0,dz)
        a.piston(m,pin-vec3(0.19*s,0.048,0),pose.pointOn(pin[0],pin[1],pin[2]),0.023)
    else:
      let foot=hinge-vec3(0,0.018,0)
      a.beam(m,steel,foot-vec3(s*0.13,0,0),foot+slide,0.014)

proc lensRing(a:var Sculpture,m:Mount,s:float32) =
  func at(x,y:float32,raiseBy:float32):Vec3 =
    let z=1.795-y*0.233
    let w=shell.section(z)[0]
    shell.deckPoint(s*(0.688+x*0.151)/w,z)+vec3(0,raiseBy,raiseBy*0.58)
  template ring(low,high,h:float32,mat:Finish) =
    a.part(m,bodySkin(52,5,proc(u,v:float32):Vec3 =
      let t=u*2*PI.float32
      let r=lerp(low,high,v)
      at(cos(t)*r,sin(t)*r,h+0.017*(1-r*r)),s>0),mat,rx(0))
  ring(0.002,1.06,0.002,dark)
  ring(0.91,1.01,0.007,alloy)
  ring(0.84,0.903,0.008,lamp)
  ring(0.33,0.43,0.009,steel)
  ring(0.002,0.30,0.01,window)
  for x in [-0.37'f32,0.37]:
    for y in [-0.39'f32,0.39]:
      let p=at(x,y,0.025)
      a.casework(m,cowl,lamp,p[0],p[1],p[2],0.043,0.016,0.035,rx(49))

proc face(a:var Sculpture,m:Mount,s,d,t:float32) =
  let front=d>0
  let z=2.1*d
  func pt(x,y,offset:float32):Vec3 =
    let p=shell.deckPoint(x*s,z)
    let v=(p[1]-y)/(p[1]-skirt)
    vec3(p[0]+s*x*(0.011*sin(v*5.1)-0.023*v*v),y,p[2]+d*(offset+0.017*sin(PI.float32*v)))
  template trim(x0,x1,y0,y1,depth:float32,mat:Finish,site:Mount=m) =
    a.part(site,bodySkin(20,5,proc(u,v:float32):Vec3 =
      pt(lerp(x0,x1,u),lerp(y0,y1,v),depth),s*d<0),mat,rx(0))
  a.part(m,bodySkin(42,15,proc(u,v:float32):Vec3 =
    pt(u,lerp(skirt,shell.deckPoint(u*s,z)[1],v),0),s*d<0),ink,rx(0))
  trim(0,1,0.112,0.161,0.011,carbon)
  trim(0,1,0.11,0.122,0.025,deep)
  if front:
    trim(0,0.488,0.164,0.332,0.012,dark)
    trim(0.548,0.964,0.163,0.396,0.013,dark)
    for i in 0..4:
      let y=0.172+i.float32*0.034
      let clock=seconds(t-sideLag(s))
      let lift=intake.opening(i,clock)
      let catchArm=bracers.opening(4-i,clock)
      let clear=0.144*lift+0.235*catchArm
      let socket=pt(0.754,y,0.022)
      let fin=m.child("gate" & $i,moveBy(0,0,clear))
      trim(0,0.478,y,y+0.009,0.019,joint,m.child("throat" & $i,moveBy(0,0,lift*0.074)))
      trim(0.555,0.945,y,y+0.014,0.022,carbon,fin)
      a.casework(fin,blade,steel,socket[0],y,socket[2]-0.073,0.283,0.026,0.129,ry(s*21))
      a.beam(m,nickel,socket-vec3(0,0,0.106),socket+vec3(0,0,clear-0.034),0.01)
    trim(0.553,0.957,0.331,0.354,0.025,satin)
    trim(0.578,0.936,0.339,0.351,0.028,lamp)
    trim(0.57,0.949,0.36,0.385,0.021,joint)
    for i in 0..3:
      let x=0.56+0.086*i.float32
      trim(x,x+0.018,0.166,0.33,0.025,carbon)
    trim(0.496,0.529,0.155,0.324,0.021,deep)
  else:
    # Reverse face of the diffuser is exposed as the skates separate.
    for i in 0..4:
      let x=0.076+0.117*i.float32
      let base=pt(x,0.177,-0.037)
      let top=pt(0.134+x*0.69,0.637,-0.052)
      a.beam(m,joint,base,top,0.033)
      a.beam(m,steel,base+vec3(0,0,0.023),top+vec3(0,0,0.023),0.016)
      for h in [0.17'f32,0.89]:
        let pin=lerp(base,top,h)
        a.socket(m,pin[0],pin[1],pin[2]+0.031,0.021)
    for y in [0.277'f32,0.561]:
      a.beam(m,iron,pt(0.014,y,-0.081),pt(0.628,y,-0.094),0.032)
    a.piston(m,pt(0.056,0.266,-0.12),pt(0.52,0.574,-0.149),0.042)
    trim(0,0.992,0.50,0.671,0.018,dark)
    trim(0.46,0.982,0.559,0.65,0.023,deep)
    trim(0,0.98,0.621,0.648,0.028,tail)
    trim(0.55,0.976,0.566,0.595,0.03,tail)
    for i in 0..13:
      let x=0.56+0.029*i.float32
      trim(x,x+0.009,0.57,0.626,0.032,carbon)
    trim(0.62,0.95,0.36,0.379,0.019,tail)
    trim(0,0.96,0.132,0.303,0.023,carbon)
    for i in 0..3:
      let x=i.float32*0.114+0.06
      trim(x,x+0.017,0.107,0.291,0.057,joint)
    a.addTwinExhaust(m.child("tips",pt(0.704,0.207,0.065).shift*ry(13*s)),"pipes",0.066,0.148,0.14,nickel,dark)

proc sheet*(a:var Sculpture,m:Mount,s,d:float32,frontSection:bool) =
  let z0=if d>0:0.776'f32 else: -2.10'f32
  let z1=if d>0:2.10'f32 else: -0.774'f32
  let k=if d>0:1.645'f32 else: -1.65'f32
  let lo=if frontSection==(d>0):k else:z0
  let hi=if frontSection==(d>0):z1 else:k
  a.part(m,shell.deckSkin(s,seam,1,lo,hi),ink,rx(0))
  a.sideSkin(m,s,lo,hi)
  if frontSection and d>0:
    a.lensRing(m,s)
    a.bar(m,amber,s*0.901,0.473,1.797,0.013,0.024,0.107,ry(-6*s))
  if not frontSection and d<0:
    let duct=m.child("scoop",moveBy(s*0.943,0.503,-0.804)*ry(15*s))
    a.casework(duct,spur,deep,0,0,0,0.082,0.39,0.151,rx(-8))
    a.casework(duct,wedge,dark,s*0.035,0.023,0.018,0.055,0.295,0.126,rx(-8))
    for i in 0..3:
      let z= -0.815-i.float32*0.042
      let v=flank(s,z,0.634)
      a.casework(m,blade,dark,v[0]+s*0.01,v[1],z,0.025,0.165-i.float32*0.017,0.043,rx(24))

proc door*(a:var Sculpture,m:Mount,s:float32) =
  a.part(m,shell.deckSkin(s,seam,1,-0.774,0.776),ink,rx(0))
  a.sideSkin(m,s,-0.774,0.776)
  for z in [-0.772'f32,0.774]:
    a.beam(m,dark,flank(s,z,0.16),shell.deckPoint(s,z),0.004)
  a.part(m,bodySkin(32,5,proc(u,v:float32):Vec3 =
    flank(s,lerp(-0.774,0.776,u),0.13+0.074*v)+vec3(s*0.032,0,0),s>0),deep,rx(0))
  for i in 0..1:
    a.part(m,bodySkin(32,1,proc(u,v:float32):Vec3 =
      flank(s,lerp(-0.74,0.72,u),0.212+0.017*v+0.025*i.float32)+vec3(s*0.006,0,0),s>0),satin,rx(0))
  a.casework(m,cowl,satin,s*0.913,0.697,-0.458,0.032,0.024,0.165)
  a.beam(m,carbon,vec3(s*0.84,0.813,0.55),vec3(s*0.982,0.921,0.43),0.023)
  let pod=m.child("mirror",moveBy(s*1.005,0.938,0.437)*ry(14*s))
  a.casework(pod,fairing,ink,0,0,0,0.197,0.107,0.151)
  a.casework(pod,cowl,nickel,0,0,-0.071,0.159,0.078,0.014)
  a.bar(pod,lamp,0,0,0.073,0.118,0.009,0.009)

proc deck*(a:var Sculpture,m:Mount,s,z0,z1:float32) =
  a.part(m,shell.deckSkin(s,0,seam,z0,z1),ink,rx(0))

proc hoodLeaves*(a:var Sculpture,m:Mount,s,t:float32) =
  # Eight contiguous cuts of the original loft. Each leaf travels on a
  # pair of rams, carrying its share of the silver pinstripe and vent.
  let clock=seconds(t-sideLag(s))
  let stops=bonnet.inward.cascadeAt(clock,0,1)
  # The rams stay rooted on a pair of rails even with every leaf raised.
  # Tuck the last clevis up into the nose to let the grille pass below.
  func recessAt(i:int):float32 = (if i==7:0.076'f32 else:0.12'f32)
  for x in [0.17'f32,0.4]:
    var last:Vec3
    for j in 0..7:
      let shoe=shell.deckPoint(x*s,0.776+1.324*(j.float32+0.5)/8)-vec3(0,recessAt(j),0)
      if j>0:a.beam(m,iron,last,shoe,if j==7:0.021 else:0.034)
      last=shoe
  for i in 0..7:
    let z0=lerp(0.776'f32,2.1'f32,i.float32/8)
    let z1=lerp(0.776'f32,2.1'f32,(i+1).float32/8)
    let z=(z0+z1)*0.5
    let p=shell.deckPoint(0.287*s,z)
    let u=bonnet.opening(i,clock)
    let vent=brakeVents.opening(7-i,clock)
    let cool=purge.opening(i,clock)
    let k=i.float32/7
    # Each return stroke indexes a different stop on the breastplate.
    # Preserve the continuous surface of the closed car.
    let dock=stops[i]
    let depth=[0.042'f32,0.124,0.067,0.113,0.049,0.119,0.081,0.03][i]
    let rake=[18'f32,38,26,44,28,39,27,16][i]
    let lift=(0.124+0.133*k)*u+0.077*vent+0.042*cool+depth*dock
    let offset=vec3(s*(0.107*u+0.059*vent+dock*(depth-0.048)),lift,0)
    let pose=(p+offset).shift*rz(s*(18*u+11*vent+6*cool-12*dock))*rx(-rake*dock)*shift(p * -1)
    let leaf=m.child("leaf" & $i,pose)
    a.part(leaf,shell.deckSkin(s,0,seam,z0,z1,22,6),ink,rx(0))
    a.part(leaf,bodySkin(2,6,proc(u,v:float32):Vec3 =
      shell.deckPoint((0.505+0.013*u)*s,lerp(z1,z0,v))+vec3(0,0.002,0),s<0),satin,rx(0))
    a.beam(leaf,deep,shell.deckPoint(seam*s,z0),shell.deckPoint(seam*s,z1),0.003)
    a.casework(leaf,spar,iron,p[0],p[1]-0.048,p[2],0.379,0.063,0.116,rx(9))
    let lip=shell.deckPoint(0.055*s,z0)
    let endLip=shell.deckPoint(0.491*s,z0)
    a.beam(leaf,steel,lip-vec3(0,0.011,0),endLip-vec3(0,0.011,0),0.011)
    for x in [0.059'f32,0.469]:
      let foot=shell.deckPoint(x*s,z)
      let lock=leaf.child("shoe" & $x,foot.shift*rx(-80))
      a.casework(lock,spur,joint,0,0,-0.014,0.057,0.133,0.033)
      a.socket(lock,0,0.032,0.003,0.015)
      a.strip(lock,burnt,0,-0.022,0.005,0.032,0.016,0.006)
    for x in [0.17'f32,0.4]:
      let pin=shell.deckPoint(x*s,z)-vec3(0,0.045,0)
      let anchor=pin-vec3(0,recessAt(i)-0.045,0)
      let radius=if i==7:0.017'f32 else:0.024'f32
      a.piston(m,anchor,pose.pointOn(pin[0],pin[1],pin[2]),radius)
      a.beam(m,burnt,anchor-vec3(0.049,0,0),anchor+vec3(0.049,0,0),radius*1.2)
    if i==7:a.casework(leaf,blade,brass,0.012*s,0.568,2.313,0.027,0.008,0.059,rx(12))
    let tilt=0.39*ph(t,release+1.2,catch)+0.84*u+0.67*vent+0.82*cool
    let flap=leaf.child("vane",p.shift*ry(-s*10)*rx(8+47*tilt))
    let width=0.335-0.113*k
    a.casework(flap,spar,recess,0,0.005,0,width+0.029,0.02,0.073)
    if i in [1,4,6]:
      let open=dock+0.42*vent+0.33*cool
      let hub=flap.child("cam",moveBy(0,0.018,0)*rx(-90)*rz(s*open*115))
      a.dial(hub,burnt,0,0,0,0.036,0.023)
      a.socket(hub,0,0,0.013,0.018)
      for side in [-1'f32,1]:
        let tab=flap.child("tab" & $side,moveBy(side*width*0.47,0.021,0)*rz(-side*open*30))
        a.casework(tab,wedge,mill,-side*width*0.178,0,0,width*0.37,0.027,0.061)
        a.strip(tab,carbon,-side*width*0.19,0.014,0,width*0.245,0.005,0.016)
        a.beam(tab,alloy,vec3(0,0,-0.036),vec3(0,0,0.036),0.013)
    else:
      a.casework(flap,wedge,if i mod 3==0:mill else:steel,0,0.027,0,width,0.022,0.065)
      a.bar(flap,satin,0,0.039,-0.012,width*0.88,0.005,0.011)
    for x in [-0.46'f32,0.46]:a.stud(flap,burnt,x*width,0.024,0.021,0.007)

proc bumper*(a:var Sculpture,m:Mount,s,d:float32,t=0'f32)=a.face(m,s,d,t)
proc spoiler*(a:var Sculpture,m:Mount,s,lift:float32) =
  for x in [0.41'f32,0.61]:
    a.piston(m,vec3(s*x,0.815,-1.89),vec3(s*x,0.894+0.163*lift,-1.91),0.023)
  let p=m.child("foil",moveBy(0,0.903+0.163*lift,-1.952)*rx(5+13*lift))
  a.casework(p,cowl,ink,s*0.398,0,0,0.804,0.052,0.256)
  a.bar(p,carbon,s*0.396,-0.017,-0.119,0.787,0.03,0.027)
  a.bar(p,tail,s*0.178,0,-0.134,0.35,0.012,0.012)
proc wheel*(a:var Sculpture,m:Mount,s,d,travel:float32) =
  let r=radius(d)
  a.addAutoWheel(m,"rim",r,if d>0:0.253 else:0.305,s,caliperMat=gold,
    wheelAngleRad=travel/r)

proc gills*(a:var Sculpture,m:Mount,s,z0,z1,lift:float32,count:static[int]) =
  ## Machined louvers lie flush on the same rest loft as the bonnet.
  for i in 0..<count:
    let u=i.float32/count.float32
    let z=lerp(z0,z1,u)
    let p=shell.deckPoint(0.287*s,z)
    let q=m.child("flute" & $i,p.shift*ry(-s*13)*rx(6+lift*(14+12*u)))
    let span=0.148+0.142*(1-u)
    a.casework(q,spar,recess,0,0.004,0,span+0.032,0.017,0.046)
    a.casework(q,wedge,if i==0:mill else:steel,0,0.017+0.018*lift,0,span,0.009,0.038)
    for x in [-0.46'f32,0.46]:a.stud(q,burnt,x*span,0.021,0.021,0.006)
