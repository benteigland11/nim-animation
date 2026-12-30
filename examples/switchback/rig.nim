## Each shell keeps its trim in vehicle space throughout. The wheel pair
## becomes a pair of skates, with one palm adding the turning impulse.
import std/math
import ./[body,hardware,machinery]
export body,hardware

type Stance* = object
  rise*,press*,drag*,reach*:float32
  spine*,head*:Pose
  hip*:Vec3

func stance*(t:float32):Stance =
  let rise=ph(t,release+0.41,catch+0.51)
  let press=ph(t,catch-0.65,contact+0.26)*(1-ph(t,releaseHand-0.57,exitAt+1.23))
  let drag=ph(t,catch-0.28,contact)*(1-ph(t,releaseHand,exitAt+0.54))
  let reach=ph(t,release+0.23,catch-0.15)
  let settle=wave(t,exitAt+0.67,exitAt+1.25,exitAt+1.79)
  let pivot=wave(t,catch-0.28,6.67,exitAt+1.92)
  let x=0.56*press-0.165*settle
  let hip=vec3(0.47*x,0.371+1.38*rise-0.59*press-0.09*settle,-0.51+0.39*rise)
  let center=vec3(x,0.477+1.28*reach+1.26*rise-0.827*press-0.12*settle,
    0.477-0.45*rise+0.416*press)
  let spine=center.shift*rz(-21*press+3*settle)*ry(-26*pivot+7*wave(t,8,9.64,11.7))*rx(19*press+4*rise)
  let sight=ph(t,release+1.01,catch+0.03)
  let head=spine*moveBy(0,-0.073+0.852*sight+0.015*sin(4*t),-0.121+0.323*rise)*
    rz(16*press)*ry(-17*ph(t,5.15,6.3)+33*ph(t,7.1,8.25)-29*ph(t,9.08,9.67))*
    rx(19*(1-sight)-21*press-7*rise+6*wave(t,9.23,9.58,10.49))
  Stance(rise:rise,press:press,reach:reach,drag:drag,spine:spine,head:head,hip:hip)

func palm*(b:Stance,s,t:float32):Vec3 =
  let hand=if s>0:vec3(2.29,0.3845,1.15-1.75*ph(t,contact-0.1,releaseHand)) else:
    vec3(-2.17,2.53+0.32*wave(t,6,6.75,7.55),-0.72)
  let outboard=vec3(s*(1.46+0.29*wave(t,4.13,5.15,6)),b.spine.translationPart[1]-1.27,
    0.738+s*0.27+0.14*sin(t*2))
  let weight=if s>0:b.drag else:b.press
  let socket=vec3(s*0.378,0.513,1.192)
  lerp(socket,lerp(outboard,hand,weight),ph(t,release+0.66,catch-0.10))

proc core(a:var Sculpture,m:Mount,b:Stance,t:float32) =
  let r=b.reach
  let chest=m.child("thorax",b.spine)
  let waist=m.child("pelvis",b.hip.shift)
  let neck=b.spine.pointOn(0,-0.14,0)
  a.link(m.child("keel",rx(0)),b.hip,neck,0.29+0.021*b.rise,r,deep)
  a.casework(waist,blade,deep,0,0,0,0.98,0.43,0.49)
  a.casework(waist,wedge,satin,0,0.058,0.246,0.47,0.147,0.067)
  a.casework(waist,blade,ink,0,-0.074,0.264,0.361,0.257,0.124)
  a.reduction(waist.child("differential",moveBy(0,-0.036,0.324)),0.111,68*t)
  for s in [-1'f32,1]:
    let buckle=waist.child("lock" & $s,moveBy(s*0.176,0.008,0.309)*rz(s*21))
    a.casework(buckle,spar,iron,0,0,0,0.099,0.236,0.083)
    a.casework(buckle,blade,mill,0,0.014,0.048,0.057,0.134,0.035)
    for y in [-0.078'f32,0.085]:a.socket(buckle,0,y,0.043,0.017)
  a.casework(chest,spar,carbon,0,0,0,1.47,0.5,0.449)
  a.casework(chest,blade,deep,0,0.014,0.127,1.064,0.553,0.404)
  a.sternum(chest,t,b.reach)
  a.bearing(chest.child("flywheel",moveBy(0,-0.241,0.351)),0.149,372*t)
  for s in [-1'f32,1]:
    let localVanes=vanes.cascadeAt(seconds(t-sideLag(-s)),0,1)
    let p=chest.child("compressor" & $s,moveBy(0.574*s,-0.079,0.224)*ry(18*s))
    a.bearing(p,0.228,t*272*s)
    for j in 0..2:
      let k=j.float32
      let origin=b.hip+vec3(s*(0.24+0.084*k),0,0.04*k)
      a.piston(m,origin,b.spine.pointOn(s*(0.319+0.11*k),-0.171,0.065*k),0.048)
      a.beam(m,burnt,origin+vec3(0,0,-0.1),b.spine.pointOn(s*0.57,0,-0.134+k*0.056),0.021)
    for j,v in localVanes:
      let k=j.float32
      let pos=lerp(b.hip,neck,0.19+k*0.086)
      let cover=m.child("rib" & $s & "_" & $j,pos.shift*moveBy(s*0.143*(1-v),0,0.113*(1-v))*rz(s*(6+25*v))*ry(s*15))
      a.casework(cover,wedge,if j mod 3==0:ink else:steel,
        s*(0.18+k*0.017),0,0.301+k*0.014,0.34+0.029*k,0.071,0.058)
      a.socket(cover,s*(0.26+k*0.023),0,0.33+k*0.014,0.019)
    a.neckLines(m,b.spine,b.head,s,b.reach)
    a.piston(m,b.spine.pointOn(s*0.23,0.13,-0.02),b.head.pointOn(s*0.152,-0.133,0),0.062)
  for k in 0..4:
    let v=k.float32
    let neckPiece=lerp(b.spine.translationPart,b.head.translationPart,0.26+v*0.107)
    a.dial(m,if k mod 2==0:joint else:burnt,neckPiece[0],neckPiece[1],neckPiece[2],0.166-v*0.009,0.053,rx(90))
  a.faceplate(m.child("helmet",b.head),t)

func skateAt*(b:Stance,s,t:float32):Vec3 =
  let f=t-release-sideLag(s)
  lerp(vec3(s*trackX(-1),radius(-1),-axleZ),vec3(s*(0.837+0.428*b.press),
    radius(-1),s*(0.438+0.477*b.press)-0.145),ph(f,0.53,2.67))

proc sideRig(a:var Sculpture,m:Mount,b:Stance,t,s,distance:float32,coupling:Pose,steer=0'f32) =
  let sign=sideLag(s)
  let f=t-release-sign
  let r=b.reach
  let h=b.rise
  let drag=b.drag
  let spin=distance*118*s
  let turn=wave(t,4.46,5.36,6.58)
  let stroke=ph(f,0.36,2.21)
  let split=ph(f,0.085,1.1)
  let piv=ph(f,0.63,2.4)
  let root=m.child(if s>0:"right" else:"left",rx(0))
  let hub0=vec3(s*trackX(1),radius(1),axleZ)
  let shoulder=lerp(vec3(0.474*s,0.44,0.81),b.spine.pointOn(s*0.96,0.039,-0.011),r)
  let arm=lerp(vec3(s*0.441,0.37,0.121),b.spine.pointOn(s*(1.405+0.26*turn),-0.623,-0.152),r)
  let elbow=lerp(arm,if s>0:vec3(2.13,0.979,0.166-0.6*ph(t,6,7.46))
                     else:vec3(-1.594,2.41,-0.13),if s>0:drag else:b.press)
  let hand=b.palm(s,t)
  let ankle=b.skateAt(s,t)
  let knee=lerp(vec3(s*0.438,0.408,-1.19),vec3(s*(0.715+0.149*b.press),1.047-0.264*b.press,
    0.51+s*(0.224+0.414*b.press)+0.195*b.press),ph(f,0.74,2.72))
  let thigh=b.hip+vec3(0.347*s,0,0)
  let shin=ankle+vec3(-s*0.231,0,0)
  let shoe=ph(f,1.03,2.3)
  let heel=ankle+vec3(-s*0.336,0,0.021)
  let skate=root.child("skate",heel.shift*ry(s*(12*shoe+14*b.press)))
  let rear=root.child("rearWheel",coupling*ankle.shift*ry(s*8*b.press))
  a.wheel(rear,s,-1,distance)
  for k in 0..3:
    let j=k.float32
    let p=skate.child("sole" & $k,moveBy(0,-0.118-0.024*j,0.073+0.079*j+0.185*shoe)*rx(6))
    a.casework(p,blade,if k==3:ink else:iron,0,0,0,0.354+0.018*j,0.083,0.211)
    a.casework(p,spar,satin,0,0.021,0.062,0.31,0.031,0.125)
  a.casework(skate,cowl,carbon,0,-0.208,0.236,0.37,0.109,0.71)
  a.bearing(skate.child("bushing",moveBy(0,0,0.127)),0.168,spin*0.24)
  a.link(root.child("femur",rx(0)),thigh,knee,0.187,stroke,ink,t-sign-0.176,false)
  a.link(root.child("shin",rx(0)),shin,knee,0.16,h,deep,t-sign-0,false)
  let cap=root.child("knee",knee.shift*ry(s*14))
  a.bearing(cap,0.196,spin*0.13)
  a.jointFork(cap,0.196,spin*0.13)
  let hip=root.child("trunnion",thigh.shift*ry(s*29))
  a.jointFork(hip,0.181,s*44*b.press)
  for k in [-1'f32,1]:
    a.damper(root,shin+vec3(k*0.102,0.006,0.17),knee+vec3(k*0.163,-0.025,0.131),0.041)
    a.supply(root,thigh+vec3(k*0.122,0.063,0.13),knee+vec3(k*0.154,0.113,0.092),
      vec3(k*0.085,-0.06,0.075),0.023,if k<0:steel else:burnt)
  a.casework(cap,wedge,ink,0,0.187,0.11,0.427,0.221,0.154,rx(-19))
  for edge in [-1'f32,1]:
    let clip=cap.child("guard" & $edge,moveBy(edge*0.114,0.162,0.191)*rz(edge*31)*rx(-18))
    a.casework(clip,spur,iron,0,0,0,0.172,0.053,0.044)
    a.strip(clip,satin,0,0.01,0.022,0.141,0.011,0.006)
    a.socket(clip,edge*0.054,0,0.021,0.014)
  for q in [-1'f32,1]:
    a.piston(root,shin+vec3(0.154*q,0,0.06),knee+vec3(q*0.142,0,-0.062),0.048)
    a.piston(root,thigh+vec3(q*0.151,0,-0.04),knee+vec3(q*0.2,0,-0.124),0.042)
  a.link(root.child("upper",rx(0)),shoulder,elbow,0.179,split,ink,t-sign-0.189,true)
  a.link(root.child("lower",rx(0)),elbow,hand,0.163,stroke,ink,t-sign-0,true)
  # The grille rides out on its two links as the free wrist rolls past.
  let guardSlide=if s<0:wave(t,7.49,7.85,8.22) else:0'f32
  let guard=lerp(hand,elbow,0.604)+vec3((0.391+0.103*guardSlide)*s,0.192,0.523+0.081*guardSlide)
  for k in [-1'f32,1]:
    let q=lerp(hand,elbow,0.5+0.232*k)
    a.piston(root,q+vec3(0.071*s,0,0.092),guard+vec3(s*0.046*k,-0.21*k,-0.047),0.038)
  let wrist=root.child("palm",hand.shift*ry(-s*24*(1-drag))*rz(-s*13*r*(1-drag)))
  a.hand(wrist,s,t,drag)
  let jointSite=root.child("elbow",elbow.shift*ry(57*s))
  a.bearing(jointSite,0.166,spin*0.37)
  a.jointFork(jointSite,0.166,s*t*89)
  a.bearing(root.child("shoulder",shoulder.shift*ry(12*s)),0.235,spin*0.11)
  let teeth=latches.cascadeAt(seconds(t),0,1)
  for j,u in teeth:
    let k=j.float32
    let stop=root.child("rack" & $j,lerp(shoulder,elbow,0.17+0.098*k).shift*
      ry(28*s)*rz(s*(16+15*u)))
    a.casework(stop,blade,if j mod 3==0:ink else:mill,s*0.098,0,0.14+0.046*u,0.248,0.05,0.098)
    a.socket(stop,s*0.157,0,0.198+0.046*u,0.015)
  let frontTarget=b.spine.pointOn(1.081*s,0.083,-0.355)
  let front=lerp(hub0,frontTarget,stroke)+vec3(s*0.51,0.157,-0.23)*(4*stroke*(1-stroke))
  let hubFrame=front.shift*rz(-s*12*stroke)*ry(s*16*stroke)
  let rollout=release+0.41+sign
  let rollTravel=if t<rollout:distance else:
    drive(rollout).distance+drive(rollout).speed*(1-exp((rollout-t)*1.8))/1.8
  let steered=if steer==0:hubFrame else:hubFrame*yaw(radians(steer))
  a.wheel(root.child("frontWheel",coupling*steered),
    s,1,rollTravel)
  a.piston(root,shoulder,front,0.081)
  # Late engagement lets each wheel unhook before the return of its fairing.
  template carrier(name:string,origin,dest,angles,arc:Vec3,u,v:float32):Mount =
    root.child(name,panelTravel(origin,dest,angles,u,v,arc))
  # The upper mounts inherit shoulder yaw and lean once they dock.
  let carry= b.spine*shift(b.spine.translationPart * -1)
  let start= b.spine.translationPart
  template seat(x,y,z:float32):Vec3 = start+vec3(x,y,z)
  let doorPose=moveBy(0,0.352*wave(f,0.17,0.54,1.02),0)*carry*panelTravel(vec3(s*0.876,0.467,0),seat(s*1.264,0.012,-1.469),
    vec3(-87,s*4,-s*9),ph(f,-0.12,1.88),bankDoor.at(seconds(f)),vec3(1.18*s,0.16,-0.66))
  a.door(root.child("door",doorPose),s)
  a.piston(root,b.spine.pointOn(s*0.454,0,-0.136),doorPose.pointOn(s*0.861,0.414,0.12),0.057)
  let roofPose=moveBy(0,0.22*wave(f,-0.16,0.48,0.94),0)*carry*panelTravel(vec3(s*0.415,1.042,-0.41),
    seat(s*0.45,-0.477,-1.275),vec3(-90,0,0),
    ph(f,-0.06,2.42),bankRoof.at(seconds(f)),vec3(s*0.219,1.432,-0.884))
  a.canopy(root.child("glass",roofPose),s,t)
  a.piston(root,b.spine.pointOn(s*0.36,0.10,-0.27),roofPose.pointOn(s*0.529,1.12,-0.375),0.05)
  a.deck(root.child("floor",moveBy(0,0.935*wave(f,0.265,1.121,2.004),0)*carry*panelTravel(vec3(s*0.262,0.85,0),seat(s*0.303,-0.33,-0.785),
    vec3(-84,0,0),ph(f,-0.09,1.25),ph(f,0.09,1.61),vec3(0,0.615,-0.306))),s,-0.774,0.776)
  let hood=moveBy(0,0.221*wave(f,0.11,0.5,1.075),0)*carry*panelTravel(vec3(s*0.264,0.68,1.472),seat(s*0.49,0.068,0.427),
    vec3(72,s*12,-s*16),ph(f,0.16,2.04),bankHood.at(seconds(f)),vec3(s*0.12,0.34,0.418))
  a.hoodLeaves(root.child("hood",hood),s,t)
  for k in 0..2:
    let mark=hood.pointOn(s*0.104,0.742-k.float32*0.021,1.21+0.21*k.float32)
    a.piston(root,b.spine.pointOn(s*0.268,-0.12*k.float32,0.181),mark,0.033)
  let lampTarget=seat(s*1.181,0.224,0.485)
  let lampPose=carry*panelTravel(vec3(s*0.693,0.618,1.835),lampTarget,
    vec3(21,s*16,-s*24),ph(f,0.023,1.94),bankLamp.at(seconds(f)),vec3(0.61*s,0.29,0.315))
  a.sheet(root.child("light",lampPose),s,1,true)
  var guides:array[2,Vec3]
  for k in 0..1:
    let x=s*(0.41+0.27*k.float32)
    let pivot=b.spine.pointOn(x,0,-0.29)
    let eye=doorPose.pointOn(0.841*s,0.64,0.43-0.86*k.float32)
    a.piston(root,pivot,eye,0.049)
    let guide=lerp(pivot,eye,0.52'f32)
    guides[k]=guide
    a.damper(root,guide,doorPose.pointOn(0.842*s,0.312,0.39-0.78*k.float32),0.048)
    a.supply(root,pivot,eye,vec3(-0.042*s,0.129+0.039*k.float32,-0.084),0.022,
      if k==0:burnt else:carbon)
  a.beam(root,iron,guides[0],guides[1],0.049)
  a.piston(root,shoulder,lampPose.pointOn(0.7*s,0.613,1.79),0.041)
  for j in 0..2:
    let k=j.float32
    let plug=lampPose.pointOn(s*(0.592+0.075*k),0.524,1.682)
    let barrel=b.spine.pointOn(s*(0.46+0.115*k),0.12,0.097)
    a.supply(root,barrel,plug,vec3(s*0.11,r*(0.32+0.075*k),-0.09),0.027+0.005*k,
      [steel,carbon,burnt][j])
    a.damper(root,barrel-vec3(0,0.097,0),plug-vec3(0,0.079,0),0.038)
  let archFrame=hubFrame*moveBy(0,0.038*split,0)*shift(hub0 * -1)
  a.sheet(root.child("arch",archFrame),s,1,false)
  a.bumper(carrier("jaw",vec3(0.395*s,0.322,2.248),
    guard,vec3(0,s*9,-s*74),
    vec3(s*0.56,0.044,0.17),ph(f,0.29,2.12),bankJaw.at(seconds(f))),s,1,t)
  let lower=ph(f,0.08,2.46)
  let calfPose=ankle.shift*ry(s*8*b.press)*moveBy(-s*trackX(-1),-radius(-1)+0.012*lower,axleZ)
  a.sheet(root.child("calf",calfPose),s,-1,false)
  a.sheet(root.child("heel",calfPose*moveBy(0,0.022*shoe,-0.003-0.025*shoe)),s,-1,true)
  let heelFold=calfPose*moveBy(s*0.092*lower,0.061*lower,-0.183*lower)*moveBy(0,0,-2.1)*ry(-s*8*lower)*moveBy(0,0,2.1)
  a.bumper(root.child("tailLamp",heelFold),s,-1)
  let thighSkin=root.child("tailDeck",calfPose*moveBy(0.001*s*lower,0.124*lower,0.029*lower)*
    moveBy(0,0.853,-1.36)*rx(-3*lower)*moveBy(0,-0.853,1.36))
  a.deck(thighSkin,s,-2.1,-0.774)
  a.gills(thighSkin,s,-1.97,-1.41,shoe,9)
  a.spoiler(root.child("foil",carry*panelTravel(vec3(s*0.41,0.958,-1.94),
    seat(s*0.584,0.433,-1.883),vec3(-23,s*21,s*18),
    ph(f,-0.24,2.42),ph(f,0.61,2.18),vec3(s*0.491,0.57,-1.07))),s,ph(t,1.4,2.46))

proc switchback*(a:var Sculpture,m:Mount,t,distance:float32) =
  let b=stance(t)
  let springs=rideAtTime(t)
  let chassis=m.child("chassis",springs.body)
  a.core(chassis,b,t)
  for s in [-1'f32,1]:
    a.sideRig(chassis,b,t,s,distance,springs.axle)

proc roadCoupe*(a:var Sculpture,m:Mount,t:float32,load:RoadLoad) =
  ## A director can cast the closed car on any +Z road for an arbitrary
  ## duration. Wheel travel and suspension stay on the physical chase clock.
  let path=load(t)
  let springs=ride.rideAt(t,load)
  let place=moveBy(path.offset,0,path.distance)*yaw(radians(path.heading))
  let chassis=m.child("chassis",place*springs.body)
  let closed=stance(0)
  a.core(chassis,closed,0)
  for s in [-1'f32,1]:
    a.sideRig(chassis,closed,0,s,path.distance,springs.axle,path.steeringAngle(2*axleZ))

func contactPoint*(t:float32):Vec3 =
  let hand=stance(t).palm(1,t)
  frame(t).pointOn(hand[0],0.019,hand[2])

proc skidSparks*(a:var Sculpture,t:float32) =
  if t<contact or t>releaseHand+0.8:return
  let skidSite=root().child("skid",rx(0))
  let ember=enamelHex("#FF7F24",0.41,0.22,glow=vec3(17,3.2,0.37))
  let hot=enamelHex("#FFBA5A",0.42,0.2,glow=vec3(38,15,2.43))
  # Release at the bearing in world space. Detached grains keep their
  # original trajectory while the wrist pivots away from them.
  for i in 0..<1170:
    let seed=variation(833,i)
    let whenHit=lerp(contact,releaseHand,pow(seed.draw(0),1.47'f32))
    let age=t-whenHit
    if age<0 or age>0.7:continue
    let force=0.31+0.69*skid(whenHit).road.speed/9.1
    let v=vec3(seed.draw(1,-0.91,5.32),seed.draw(2,0.58,4.13),seed.draw(3,-6.6,3.1))*force
    let p=contactPoint(whenHit)+vec3(seed.draw(4,-0.13,0.13),0,0)+v*age-vec3(0,4.905*age*age,0)
    if p[1]<0.014:continue
    let u=v-vec3(0,9.81*age,0)
    let bright=age<0.138 and i mod 3!=0
    a.beam(skidSite,if bright:hot else:ember,p,p+u*seed.draw(5,0.004,0.015),
      seed.draw(6,0.002,0.009)*(1-age))
