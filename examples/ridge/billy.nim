## The lookout. Anatomical axes are +Y up, -X toward the muzzle, +Z left.
import std/math
import sculpt/[pelt,surface,cinema,effects]
export pelt,cinema

type
  Look* = object
    turn*,nod*,tilt*,ear*,blink*,gaze*,wind*,breath*:float32
    close*:bool
  Coat = object
    hide:Mesh
    fur:BoundPelt
  Billy* = ref object
    face,neck,goatee:Coat
    ears:array[2,Coat]
    horn,nose:Mesh
    russet:bool

func tuft(x:float32):float32 = exp(-x*x)
func velvet(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q=p.local.rawVec3
  let a=fbm3(q*82,3,343)
  let b=valueNoise3(q*640,53)
  s.dye=s.dye*(0.89+0.38*a+0.24*b)
  s.normal=Normal[World](p.normal.rawVec3+vec3(a,b,valueNoise3(q*823,7))*0.14)

func fleece(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let tone=p.varying[0]
  let u=p.varying[1]
  let pigment=lerp(vec3(0.039,0.024,0.018),s.dye,tone)
  s.dye=pigment*(0.55+0.53*u+0.21*p.varying[2])

func markings(q:Vec3):float32 =
  let brow=tuft((q[1]-0.014-0.74*(q[0]+0.049))*49)*ease(0.007,-0.05,q[0])
  let cheek=tuft((q[0]+0.012)*13)*tuft((q[1]+0.021)*15)
  let side=ease(0.008,0.038,abs(q[2]))
  let mask=tuft((q[0]+0.049)*35)*tuft((q[1]-0.014)*43)
  let grey=0.38*fbm3(q*47,3,888)+0.23*fbm3(q*155,3,578)
  clamp(0.83-side*(0.86*brow+0.69*cheek+1.23*mask)+grey,0'f32,1'f32)

func skinShade(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  velvet(p,s)
  let shade=markings(p.local.rawVec3)
  let q=p.local.rawVec3
  let dark=ease(-0.196,-0.249,q[0])*ease(-0.152,-0.131,q[1])
  let lip=tuft((q[1]+0.135)*111)*ease(-0.189,-0.241,q[0])
  s.dye=lerp(vec3(0.027,0.014,0.008),s.dye,shade)*(1-0.71*dark)*(1-0.78*lip)

let
  ivory=enamel(vec3(0.63,0.469,0.303),0,0.78,sheen=0.17).coated(shader=velvet)
  down=enamel(vec3(0.74,0.615,0.489),0,0.63,sheen=0.11).coated(shader=fleece)
  pale=enamel(vec3(0.69,0.57,0.45),0,0.86,sheen=0.17).coated(shader=skinShade)
  charcoal=enamel(vec3(0.018,0.011,0.008),0,0.53).coated(shader=velvet)
  black=enamel(vec3(0.003,0.002,0.001),0,0.89)
  bead=ball(1,36,24)

func interpolate(points:openArray[Vec4],t:float32):Vec4 =
  let segment=t*points.high.float32
  let i=min(points.high-1,int(segment))
  let a=points[max(0,i-1)]
  let b=points[i]
  let c=points[i+1]
  let d=points[min(points.high,i+2)]
  let u=segment-i.float32
  for k in 0..3:
    let v=(c[k]-a[k])*0.5
    let w=(d[k]-b[k])*0.5
    result[k]=b[k]+u*(v+u*(3*(c[k]-b[k])-2*v-w+u*(2*(b[k]-c[k])+v+w)))

func skull(u,v:float32):Point[Local] =
  const shape:array[12,Vec4]=[
    [-248'f32,-109,-148,1],[-238'f32,-87,-156,32],[-210'f32,-71,-161,46],
    [-173'f32,-40,-151,49],[-125'f32,-4,-133,56],[-87'f32,32,-118,63],
    [-49'f32,68,-110,78],[-10'f32,94,-103,82],[33'f32,97,-88,81],
    [75'f32,73,-73,72],[101'f32,34,-47,49],[113'f32,-4,-11,4]]
  let section=interpolate(shape,v)
  let x=section[0]
  let y=lerp(section[2],section[1],0.5+0.5*cos(u*Turn))
  let eye=tuft((x+49)/22)*tuft((y-14)/18)
  let brow=tuft((x+48)/38)*tuft((y-38)/13)
  let jaw=tuft((x+16)/56)*tuft((y+44)/32)
  let cheek=sin(u*Turn)*(section[3]-10*eye+10*brow+4*jaw)
  localPoint(x*0.001,y*0.001,cheek*0.001)

func facial(q,n:Vec3,v:Variation):Lock =
  let x=q[0]
  let y=q[1]
  let orbit=tuft((x+0.049)/0.022)*tuft((y-0.014)/0.015)
  if orbit>0.32 or (x < -0.193 and y < -0.108) or x < -0.231:return
  let fly=v.draw(0)
  let long=ease(-0.094,0.053,x)*ease(0.042,-0.026,y)
  let parting=fbm3(q*49,3,44)
  let h=max(0.004'f32,0.012+long*0.044+0.007*parting+0.018*ease(0.061,0.089,y))*(1-orbit)*v.draw(1,0.49,1.35)
  let across=0.29*parting+v.draw(3,-0.16,0.16)
  let flow=vec3(1-0.43*long,0.57-1.76*long+across,across+q[2]*2.4)
  Lock(flow:flow,size:metres(h),radius:metres(v.draw(6,0.000098,0.000224)),lift:0.31+0.5*fly,
    crimp:0.058+0.13*long,shade:clamp(markings(q)+v.draw(7,-0.22,0.15),0'f32,1'f32))

func mane(u,v:float32):Point[Local] =
  const shape:array[8,Vec4]=[
    [32'f32,29,32,41],[32'f32,-20,72,76],[49'f32,-96,107,91],
    [78'f32,-166,142,115],[123'f32,-246,198,148],[177'f32,-327,244,175],
    [215'f32,-431,281,195],[216'f32,-654,281,183]]
  let row=interpolate(shape,v)
  let a=u*Turn
  localPoint((row[0]+row[2]*cos(a))*0.001,row[1]*0.001,row[3]*sin(a)*0.001)

func winter(q,n:Vec3,v:Variation):Lock =
  let tuft=fbm3(q*27,3,734)
  let wave=fbm3(q*48,2,82)
  let collar=ease(0.021,-0.135,q[1])
  let size=(0.038+0.053*collar+0.043*tuft)*v.draw(3,0.48,1.82)
  let side=if q[2]<0: -1'f32 else:1'f32
  let shed=v.draw(2)
  let comb=vec3(0.45+tuft*1.66+v.draw(4,-0.14,0.14),-1+0.88*wave,side*0.19+tuft*0.45)
  Lock(flow:comb,size:metres(max(0.008'f32,size)),radius:metres(v.draw(6,0.000123,0.000345)),
    lift:max(0.1'f32,0.53+tuft*0.83+shed*0.84),crimp:0.22+0.49*shed,
    shade:clamp(0.67+1.19*tuft+0.33*wave+v.draw(7,-0.27,0.16),0'f32,1'f32))

func chin(q,n:Vec3,v:Variation):Lock =
  if n[1]>0:return
  let spread=v.draw(1,-0.15,0.15)
  Lock(flow:vec3(0.16+spread,-1,spread*0.6),size:metres(v.draw(2,0.062,0.131)),
    radius:metres(v.draw(3,0.00012,0.00024)),lift:0.21,crimp:0.33,shade:v.draw(4,0.12,0.56))

func hornSurface(u,v:float32):Point[Local] =
  let a=u*Turn
  let ridge=0.5+0.5*cos(v*Turn*(17+v*4)+0.42*sin(2*a)+0.36*sin(v*35))
  let bands=0.5+0.5*cos(v*Turn*7.8+0.16*cos(3*a))
  let r=(0.0008+0.029*pow(1-v,0.76'f32))*(1+(0.043*ridge^4+0.061*bands^3+0.031*cos(4*a+v*3)+0.024*sin(9*a+13*v))*ease(0.91,0.26,v))
  localPoint(-0.015*v+0.148*v*v*v+1.09*r*cos(a),0.283*v-0.039*v*v*v-0.74*r*v*v*cos(a),
    0.069*v-0.025*v*v*v-r*sin(a))

func keratin(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q=p.local.rawVec3
  let scratch=valueNoise3(vec3(q[0]*680,q[1]*127,q[2]*870),41)
  let stain=fbm3(q*66,3,427)
  let ash=0.5+0.5*sin(q[1]*487+3*stain)
  s.dye=s.dye*max(0.21'f32,0.49+1.24*ash+0.68*scratch+0.57*stain+1.38*ease(0.175,0.239,q[1]))
  s.roughness=0.38+0.12*scratch
  s.normal=Normal[World](p.normal.rawVec3+vec3(scratch,0.74*stain,ash-0.5)*0.14)

func leaf(u,v:float32):Point[Local] =
  let a=u*Turn
  let width=0.0009+0.028*pow(max(0'f32,sin(PI.float32*v)),0.75'f32)
  let fold=0.39*cos(a)+1.05*sin(a)*sin(a)
  localPoint(0.092*v-width*fold*0.79,0.031*v+0.011*sin(4*v)+0.003*sin(7*v+a)+width*sin(a),
    0.089*v+width*fold*0.78)

func fringe(q,n:Vec3,v:Variation):Lock =
  Lock(flow:vec3(0.86,v.draw(0,-0.31,0.31),1),size:metres(v.draw(2,0.006,0.022)),
    radius:metres(v.draw(3,0.000085,0.000185)),lift:0.44,crimp:0.13,shade:v.draw(5,0.55,1))

func earLeather(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let edge=abs(sin(Turn*p.u))
  let wax=ease(0.52,0.72,p.v)*ease(0.98,0.89,p.v)
  let velvet=ease(0.48,0.85,edge)
  s.dye=lerp(vec3(0.104,0.043,0.027)+vec3(0.089,0.026,0.018)*wax,s.dye,velvet)*
    (0.81+0.39*valueNoise3(p.local.rawVec3*346,3))

func amber(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q=p.local.rawVec3
  let x=(q[0]+0.0023*p.varying[0])/0.0121
  let y=q[1]/0.010
  let spoke=sin(arctan2(y,x)*76+3*valueNoise3(q*317,17))
  let limbus=ease(0.78,1.14,x*x+y*y)
  let pupil=1-ease(0.91,1.12,(x/0.76)^4+(y/0.32)^4)
  let haze=ease(0.83,1.06,abs(y))
  let colour=vec3(0.086,0.038,0.009)*(0.84+0.19*spoke+0.34*valueNoise3(q*758,4))
  s.dye=lerp(colour,vec3(0.004,0.002,0.001),max(pupil,max(haze,limbus)))
  # Single tear film. Attenuate diffuse light under the upper lid.
  s.dye=s.dye*(1-0.78*ease(0.36,0.96,p.v))
  s.specularFromIor=true
  s.ior=1.336

func honey(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  amber(p,s)
  let q=p.local.rawVec3
  let x=(q[0]+0.0023*p.varying[0])/0.0121
  let y=q[1]/0.010
  let edge=ease(0.73,1.12,(x/0.76)^4+(y/0.32)^4)
  s.dye=s.dye*(1+1.35*edge)
  s.roughness=0.145
  s.coat=0.32
  s.coatRoughness=0.094

func lashLine(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let v=p.v
  s.dye=lerp(vec3(0.015,0.008,0.006),vec3(0.054,0.028,0.017),ease(0.15,0.78,v))
  s.roughness=0.22+0.46*ease(0,0.28,v)
  velvet(p,s)

proc eye(art:var Sculpture,m:Mount,look:Look) =
  # Both lid edges and the visible corneal cap share one aperture.
  let openness=1-0.994*look.blink
  func point(a,v:float32):Point[Local] =
    let arch=sin(a)
    let x=cos(a)*(0.014+0.013*v)
    let height=if arch>0:0.0067'f32 else:0.0051'f32
    let y=arch*(height*openness+0.021*v)-0.00096*look.blink*(1-v)+0.0019*cos(a)
    let z=0.0101-21*x*x-24*y*y+0.0011*sin(17*v)*exp(-4*v)-0.012*v
    localPoint(x,y,z)
  let iris=enamel(vec3(0.31,0.126,0.026),0,0.17).coated(shader=(if look.close:honey else:amber))
  let orb=patch(56,16,proc(u,v:float32):Point[Local]=
    let a=PI.float32*(0.9999-0.9998*u)
    let bottom=point(-a,0)
    let top=point(a,0)
    let x=top.x
    let y=bottom.y+(top.y-bottom.y)*v
    localPoint(x,y,0.0101-21*x*x-24*y*y))
  orb.varying=newSeq[Vec3](orb.vertices.len)
  for item in orb.varying.mitems:item[0]=look.gaze
  art.put(m,"globe",orb,iris)
  let lids=patch(112,22,proc(u,v:float32):Point[Local]=point(u*Turn,v),true)
  art.put(m,"lids",lids,charcoal.coated(shader=lashLine))
  var lashes:seq[Strand]
  for i in 0..53:
    let a=0.077+2.98*i.float32/53
    let p=point(a,0.021).rawVec3
    let tip=vec3(0.0041*cos(a),0.0015*openness,0.0058+0.0017*cos(7*a))
    lashes.add Strand(points: @[p,p+tip*0.68-vec3(0,0.001,0),p+tip],rRoot:0.00012,rTip:0.000051)
  art.put(m,"lashes",buildCurveMesh(lashes),charcoal)

func noseGrain(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let q=p.local.rawVec3
  let b=valueNoise3(q*581,88)
  let grain=fbm3(q*973,2,11)
  s.dye=s.dye*(1.12+0.52*b)
  s.roughness=0.57+0.17*b
  s.specularFromIor=true
  s.ior=1.33
  s.normal=Normal[World](p.normal.rawVec3+vec3(b,grain,valueNoise3(q*1118,5))*0.22)

func muzzle(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  # Follow the recess in the nose mesh. The wet rim catches the sun but
  # the interior of the naris sees almost no sky.
  noseGrain(p,s)
  let q=p.local.rawVec3
  let u=(abs(q[2])-0.027)/0.012
  let v=(q[1]+0.1005-0.003*u+0.003*u*u)/0.0057
  let pit=ease(1.27,0.62,u*u+v*v)*ease(-0.24,-0.247,q[0])
  s.dye=s.dye*(1-0.95*pit)
  s.ior=1.33-0.325*pit
  s.coat*=1-pit
  s.roughness=lerp(s.roughness,0.94,pit)

func russetFace(q,n:Vec3,v:Variation):Lock =
  result=facial(q,n,v)
  if result.size.toFloat32==0:return
  let cheek=ease(-0.205,-0.10,q[0])*ease(0.019,-0.045,q[1])
  let temple=ease(-0.10,-0.01,q[0])*ease(0.092,0.045,q[1])
  let locks=fbm3(q*108,3,895)
  let dark=max(cheek,temple)
  result.shade=clamp(result.shade*(1-0.67*dark)+0.28*locks,0'f32,1'f32)
  result.size=metres(result.size.toFloat32*(1+0.52*cheek+0.32*locks))
  result.flow=result.flow+vec3(locks*0.45,-0.84*cheek+locks*0.56,0)
  result.crimp+=0.19*dark

func withers(u,v:float32):Point[Local] =
  let p=mane(u,v)
  # Carry the near shoulder back into the body instead of ending at the neck.
  let back=ease(0.094,0.47,p.x)*ease(-0.08,-0.28,p.y)
  localPoint(p.x+0.47*back,p.y+0.075*back,p.z*(1+0.47*back))

func saddle(q,n:Vec3,v:Variation):Lock =
  result=winter(q,n,v)
  let flank=ease(-0.02,0.176,q[0]+0.061*fbm3(q*26,3,813))
  result.shade*=1-0.79*flank
  result.flow=result.flow+vec3(0.46*flank,0,0)

func ringlets(q,n:Vec3,v:Variation):Lock =
  result=chin(q,n,v)
  if result.size.toFloat32==0:return
  let wave=sin(279*q[2]+125*q[0])
  result.size=metres(result.size.toFloat32*(0.87+0.22*wave))
  result.shade*=0.42+0.24*wave
  result.flow=vec3(0.33+0.44*wave,-1,0.53*cos(q[2]*267))
  result.crimp=0.36

func jaw(u,v:float32):Point[Local] =
  let p=skull(u,v)
  let cheek=tuft((p.x+0.076)/0.061)*tuft((p.y+0.078)/0.060)
  let ridge=tuft((p.x+0.159)/0.052)*ease(-0.094,-0.041,p.y)
  localPoint(p.x,p.y-0.017*cheek+0.013*ridge,p.z*(1+0.21*cheek+0.12*ridge))

func winterHorn(u,v:float32):Point[Local] =
  # Worn tip, overlapping growth rings on the shaft. Keep the centre
  # line shared with the collision rig and fade the relief at the point.
  let p=hornSurface(u,v)
  let a=u*Turn
  let rings=cos(v*Turn*(17+v*4)+0.42*sin(2*a)+0.36*sin(v*35))
  let h=(0.00096+0.00016*rings)*ease(1,0.90,v)
  p+localOffset(1.09*h*cos(a),-0.74*h*v*v*cos(a),-h*sin(a))

proc makeBilly*(scale=1'f32,russet=false,winterRings=false):Billy =
  if not (scale>=0.05 and scale<=3):raise newException(ValueError,"Invalid groom density")
  proc coat(mesh:Mesh,n:int,field:CoatField,seed:uint32):Coat =
    Coat(hide:mesh,fur:bindPelt(mesh,int(scale*n.float32),seed,field))
  new(result)
  result.russet=russet
  if russet:
    result.face=coat(patch(96,99,jaw,true),80500,russetFace,812)
    result.neck=coat(patch(118,96,withers,true),108000,saddle,222)
  else:
    result.face=coat(patch(96,99,skull,true),61000,facial,812)
    result.neck=coat(patch(92,68,mane,true),63000,winter,222)
  let beard:CoatField=if russet:ringlets else:chin
  result.goatee=coat(bead.deform(proc(p:Point[Local],u,v:float32):Point[Local] =
    localPoint(p.x*0.021-0.193,p.y*0.013-0.151,p.z*0.019)),2500,beard,751)
  for i in 0..1:result.ears[i]=coat(patch(54,30,leaf,true),3200,fringe,uint32(347+i))
  result.horn=if winterRings:patch(64,288,winterHorn,true) else:patch(42,216,hornSurface,true)
  result.nose=bead.deform(proc(p:Point[Local],u,v:float32):Point[Local] =
    let d=tuft((abs(p.z)-0.62)*5)*tuft((p.y-0.11)*4)*ease(0,-0.4,p.x)
    localPoint(p.x*0.024-0.239+0.009*d,p.y*0.024-0.107+0.007*abs(p.z),p.z*0.042*(1+0.21*p.y)))

func skullPose*(state:Look):Pose =
  yaw(radians(state.turn))*roll(radians(state.nod))*pitch(radians(state.tilt))

func headPose*(s:Look):Pose =
  s.skullPose*stretch(0.807,1,1.09)

func hornBase(sign:float32):Pose =
  moveBy(0.008,0.054,0.048)*roll(radians(0.021*sign))*stretch(1,1+0.027*sign,1)

func hornAxis*(s:Look,sign,v:float32):Point[Local] =
  let centre=localPoint(-0.015*v+0.148*v*v*v,0.283*v-0.039*v*v*v,0.069*v-0.025*v*v*v)
  apply(s.headPose*stretch(1,1,sign)*hornBase(sign),centre)

func earPose(s:Look,sign:float32):Pose =
  moveBy(0.051,0.036,0.061)*roll(radians(-0.12+s.ear*sign))*
    yaw(radians(-0.39+0.51*s.ear*sign))

func earTip*(s:Look,sign:float32):Point[World] =
  let parent=s.headPose*stretch(1,1,sign)*s.earPose(sign)
  Point[World](apply(parent,leaf(0,1)).rawVec3)

func nostril*(s:Look,side:float32):Point[World] =
  Point[World](apply(s.headPose,localPoint(-0.258,-0.103,side*0.028)).rawVec3)

proc addBilly*(art:var Sculpture,b:Billy,state:Look,bare=false,base=root()) =
  let head=base.child("head",state.headPose)
  let gust=vec3(state.wind,-0.17,0.17*state.wind)
  proc layer(a:var Sculpture,parent:Mount,name:string,coat:Coat,skin:Mesh,s:Finish,
             wind:Vec3,steps:int) =
    a.put(parent,name,skin,s)
    if not bare:a.put(parent,name & "Fur",coat.fur.combPelt(skin,wind,steps,if name=="beard":vec3(-0.54+state.wind*1.25,-5.1,0.25) else:vec3(0,0,0)),down)
  let neck=b.neck.hide.deform(proc(p:Point[Local],u,v:float32):Point[Local] =
    let a=ease(0.68,0.02,v)
    let swell=1+0.016*state.breath*ease(0.18,0.61,v)
    apply(yaw(radians(state.turn*a))*roll(radians(state.nod*a))*pitch(radians(state.tilt*a)),
      localPoint(p.x,p.y,p.z*swell)))
  art.layer(base,"mantle",b.neck,neck,ivory,gust,4)
  let mask=if b.russet:enamel(vec3(0.31,0.192,0.115),0,0.83,sheen=0.14).coated(shader=skinShade) else:pale
  art.layer(head,"face",b.face,b.face.hide,mask,gust,3)
  art.layer(head,"beard",b.goatee,b.goatee.hide,if b.russet:mask else:ivory,gust*1.23,6)
  let nose=enamel(vec3(0.009,0.007,0.006),0,0.44,coat=0.07,coatRoughness=0.19).coated(shader=(if state.close:muzzle else:noseGrain))
  art.put(head,"nose",b.nose,nose)
  func lip(u:float32):Point[Local]=
    let t=0.273*u*u
    let top=skull(0,t).y
    let bottom=skull(0.5,t).y
    let y= -0.137+0.006*u*u-0.0018*sin(u*4.8)
    let a=arccos((2*y-top-bottom)/(top-bottom))/Turn
    let q=if b.russet:jaw(a,t) else:skull(a,t)
    localPoint(q.x-0.00036*(1-u),q.y,q.z-0.00093*exp(-u*21)+0.00024)
  let split=sweep(lip,proc(t:float32):float32=0.00147-0.0011*t*t,48,7)
  var whiskers:seq[Strand]
  for i in 0..51:
    let v=variation(834,i)
    let p=skull(v.draw(1,0.202,0.287),v.draw(2,0.082,0.24)).rawVec3
    let scale=v.draw(3,0.008,0.038)
    let d=unit(vec3(v.draw(4,-1.3,0.45),v.draw(5,-0.4,0.41),1))*scale
    whiskers.add Strand(points: @[p,p+d*0.47,p+d-vec3(0,scale*0.17,0)],rRoot:0.000078,rTip:0.000047)
  let wisps=buildCurveMesh(whiskers)
  for i in 0..1:
    let sign=if i==0:1'f32 else: -1'f32
    let side=head.child("side" & $i,stretch(1,1,sign))
    let horn=enamel(vec3(0.018,0.011,0.006),0,0.39).coated(shader=keratin)
    art.put(side,"horn",b.horn,horn,hornBase(sign))
    let ear=side.child("ear",state.earPose(sign))
    art.layer(ear,"ear",b.ears[i],b.ears[i].hide,ivory.backlit(0.38).coated(shader=earLeather),gust,3)
    art.eye(side.child("eye",moveBy(-0.049,0.014,0.068)*yaw(radians(-0.411))),state)
    if not state.close:art.put(side,"nostril",bead,black,moveBy(-0.255,-0.103,0.028)*
      yaw(radians(-1.13))*roll(radians(0.39))*stretch(0.0125,0.0056,0.0038))
    art.put(side,"mouth",split,black)
    if not bare:art.put(side,"whiskers",wisps,ivory)
  art.put(head,"cleft",bead,charcoal,moveBy(-0.248,-0.132,0)*stretch(0.0017,0.006,0.0013))
