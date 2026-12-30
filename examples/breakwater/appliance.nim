## Engine 240. Measure the body from the road sill, then package the
## running gear behind it. Each bay remains on its original carrier.
import std/math
import ./foundry, ./deployment
import ./services
import sculpt/tambour
from sculpt/industrial import stampNumber, coachPaint, brushedStock

const
  sill=0.235'f32
  waist=0.604'f32
  curtain* = tambour(16,1.184,0.208,0.009,0.002)
  deck=1.419'f32
  wall=2.209'f32
  breaks* = [0.478'f32,-1.124,-2.404,-3.836]
  lockerDrives* = [ram(43,62),ram(50,56),ram(56,69)]
let
  white* = enamel(vec3(0.735,0.712,0.639),0.18,0.255,coat=0.77,coatRoughness=0.125).coachPaint
  paint* = enamel(vec3(0.227,0.021,0.012),0.23,0.204,coat=0.98,coatRoughness=0.09).coachPaint
  bright* = enamel(vec3(0.48,0.502,0.523),0.956,0.16).brushedStock
  stripe = enamel(vec3(0.921,0.888,0.743),0.06,0.30,glow=vec3(0.099,0.078,0.047))
  window = enamel(vec3(0.013,0.038,0.056),0.45,0.09,coat=0.94)
  blade = blockMesh(bevel=metres(0.028),segments=1)

proc band(a:var Sculpture,m:Mount,y,z,w:float32) =
  a.strip(m,stripe,0,y,z,w,0.142,0.009)


proc cabDoor*(a:var Sculpture,m:Mount,s,u,w:float32,crew:static bool) =
  # Independent side glass runs down inside the lower door on release.
  a.bar(m,rubber,0,0,0,w,0.539,0.071)
  a.strip(m,paint,0,0,0.041,w+0.012,0.596,0.032)
  a.band(m,waist-sill-0.293,0.062,w+0.013)
  let sash=m.child("sash",moveBy(0,0.633-0.664*u,-0.086))
  a.bar(sash,dark,0,0,0,w+0.028,0.795,0.108)
  a.bar(sash,rubber,0,-0.018,0.067,w-0.014,0.695,0.038)
  a.bar(sash,window,0,-0.017,0.09,w-0.043,0.662,0.021)

  a.bar(sash,paint,0,0.382,-0.121,w+0.038,0.119,0.421)
  # Drip rail, exterior grab and closing posts on the cab jambs.
  a.strip(sash,paint,0,0.372,0.093,w+0.04,0.096,0.034)
  a.bar(sash,amber,0.28*w*s,0.369,0.088,0.082,0.031,0.026)
  a.beam(m,bright,vec3(s*0.429*w,-0.216,0.12),vec3(s*0.429*w,0.076,0.12),0.016)
  for y in [-0.216'f32,0.076]:
    a.beam(m,bright,vec3(s*0.429*w,y,0.06),vec3(s*0.429*w,y,0.12),0.019)
  let post=m.child("jamb",moveBy((if crew: -s else:s)*(w*0.5+0.04-0.19*u),0.331,-0.065-0.23*u))
  a.bar(post,dark,0,0.305-0.618*u,-0.135*u,0.145,0.806,0.15)
  a.bar(post,paint,0,-0.348,0.012,0.148,0.588,0.177)
  a.band(post,-0.295,0.105,0.148)
  a.bar(m,red,0,-0.273,-0.11,w-0.019,0.068,0.309)
  a.bar(m,paint,0,-0.282,0.048,w-0.015,0.027,0.05)
  a.bar(m,dark,0,0.291,0.06,w-0.032,0.026,0.036)
  let latch=(if crew: -s else:s)*w*0.36
  a.bar(m,carbon,latch,0.174,0.061,0.153,0.072,0.028)
  a.bar(m,nickel,latch,0.19,0.081,0.135,0.019,0.026)
  for j in [-1'f32,1'f32]:
    a.bar(m,alloy,-latch*1.29,0.185*j,0.061,0.048,0.072,0.013)
  when crew:
    a.stampNumber(m.child("unit",moveBy(0,-0.173,0.064)),240,0.143,white)
  else:
    a.strip(m,white,-s*0.227,-0.165,0.062,0.208,0.043,0.007)
    a.strip(m,white,-s*0.227,-0.165,0.062,0.043,0.186,0.007)
    let pillar=sash.child("cornerPost",moveBy(-s*(w*0.5-0.041),0,-0.311)*ry(s*19))
    a.bar(pillar,dark,0,0,0,0.145,0.801,0.655,rz(-s*7))
    a.bar(pillar,paint,0,0.381,-0.118,0.207,0.108,0.784)
    a.bar(pillar,rubber,-s*0.092,-0.006,-0.184,0.026,0.701,0.053,rz(-s*7))
    let corner=m.child("valance",moveBy(-s*(w*0.5-0.038),-0.034,-0.352)*ry(s*(23+55*u)))
    a.bar(corner,paint,0,0,0,0.188,0.568,0.731)
    a.bar(corner,stripe,-s*0.097,0.077,0,0.011,0.142,0.727)

    a.bar(corner,alloy,-s*0.095,-0.244,0,0.022,0.043,0.733)
    a.bar(corner,amber,-s*0.112,-0.142,-0.154,0.023,0.061,0.161)
    let mirror=sash.child("mirror",moveBy(-s*w*0.42,-0.048,0.113)*ry(s*66*u))
    for j in [-1'f32,1'f32]:
      a.beam(mirror,alloy,vec3(0,j*0.176,0),vec3(-s*0.13,j*0.12,0.224),0.018)
    a.bar(mirror,rubber,-s*0.133,0,0.235,0.081,0.346,0.186,ry(s*18))
    a.bar(mirror,nickel,-s*0.111,0,0.237,0.061,0.315,0.161,ry(s*18))

func travel*(f:float32,side:RigSide,i:int):float32 =
  lockerDrives[i].throwAt(boomFrame(f,side))

# Clip a continuous livery band to each part in the closed pose.
proc bandMesh*(x0,x1,y0,y1,slope,intercept,halfWidth:float32):Mesh =
  var outline= @[[x0,y0],[x1,y0],[x1,y1],[x0,y1]]
  for sign in [-1'f32,1'f32]:
    var clipped:seq[array[2,float32]]
    for j,b in outline:
      let a=outline[(j+outline.high) mod outline.len]
      template d(v:untyped):float32 =
        (v[1]-intercept-v[0]*slope)*sign-halfWidth
      let da=d(a)
      let db=d(b)
      if (da<0)!=(db<0):
        let t=da/(da-db)
        clipped.add [lerp(a[0],b[0],t),lerp(a[1],b[1],t)]
      if db<0:clipped.add b
    outline=clipped
  if outline.len>=3:result=extrude(outline,metres(0.001))

let graphics=block:
  var kit:array[3,array[curtain.count,Mesh]]
  for bay in 1..2:
    for i in 0..<curtain.count:
      let y=sill+curtain.spacing*i.float32
      kit[bay][i]=bandMesh(-breaks[bay],-breaks[bay+1],y+0.001,y+curtain.spacing-0.001,
        0.347,waist-1.124*0.347,0.071)
  kit

proc locker(a:var Sculpture,m:Mount,w,u,s:float32,bay:int) =
  a.dial(m,joint,0,deck,-curtain.radius,0.18,w-0.03,ry(90))
  for j in [-1'f32,1'f32]:
    a.dial(m,carbon,j*(w*0.5-0.027),deck,-curtain.radius,0.20,0.047,ry(90))
    for i in 0..3:
      let k=i.float32
      let y=sill+(k+0.5)*0.296+(3-k)*0.296*u
      a.bar(m,carbon,j*(w*0.5-0.032),y,-0.055-k*0.032,0.051,0.301,0.031)
  let head=m.child("header",moveBy(0,deck+0.094,0))
  a.strip(head,paint,0,0,0,w-0.002,0.19,0.011)
  a.bar(head,rubber,0,0.086,-0.13,w-0.002,0.042,0.269)
  a.strip(head,dark,0,0.018,0.007,w-0.001,0.044,0.004)
  if bay==2:
    a.bar(head,tail,s*(w*0.5-0.149),0.018,0.012,0.236,0.024,0.014)
  let track=m.child("guide",moveBy(0,sill,0))
  for i in 0..<curtain.count:
    let slat=track.child("slat" & $i,curtain.slatAt(i,u))
    let width=w-0.004
    a.part(slat,blade,paint,stretch(width,curtain.slatHeight,curtain.gauge))
    if i in 4..5 and bay==0:
      a.strip(slat,stripe,0,0,0.005,width,curtain.slatHeight,0.001)
    if graphics[bay][i]!=nil:
      let dx=(breaks[bay]+breaks[bay+1])*0.5
      let y=sill+curtain.spacing*(i.float32+0.5)
      let xf=if s>0:rx(0) else:ry(180)
      a.part(slat,graphics[bay][i],stripe,moveBy(s*dx,-y,if s>0:0.0046 else:0.0056)*xf)
    if i==1:a.bar(slat,rubber,0,0,0.005,0.159,0.026,0.005)
    if i==0:a.strip(slat,carbon,0,-0.023,0.006,width,0.023,0.003)

proc bodywork*(a:var Sculpture,m:Mount,side:RigSide,l:Limb,f:float32) =
  let s=side.signOf
  let delay=if side==port:5'f32 else:0'f32
  let u=phase(f-delay,42,57)
  let door=l.arm*moveBy(s*(0.61+0.088*u),-0.164+0.219*u,0.43-0.065*u)*ry(90*s)*rz(s*13*u)
  a.cabDoor(m.child("crewDoor",door),s,u,1.036,true)
  for i in 0..2:
    let w=breaks[i]-breaks[i+1]
    let z=(breaks[i]+breaks[i+1])*0.5
    let open=travel(f,side,i)
    let slide=phase(f-delay,55+8*i.float32,65+8*i.float32)
    let carrier=if i==0:l.fore elif i==1:l.thigh else:l.shin
    let road=if i==0:vec3(1.54,0.725,-0.67) elif i==1:vec3(0.72,0,-0.81) else:vec3(0.72,0,-2.39)
    let anchor=vec3(s*(wall-road[0]),-road[1],z-road[2])
    let dock=case i
      of 0:vec3(s*1.19,-1.397,-0.135)
      of 1:vec3(s*0.815,0.285,0.47)
      else:vec3(s*0.195,0.152,-0.376)
    let shuttle=lerp(anchor,dock,slide)+vec3(0,0,if i==0:0.124*pulse(f-delay,40,54,75) else:0'f32)
    # Pull the long shutter up its forearm rail as the cab swings
    # across the wrist. Leave the bottom shoe bearing on the sand.
    let retract=if i==0 and l.contactKit and side==starboard:
                  0.243*(phase(f,82,89)-phase(f,93,99))
                else:0'f32
    let rack=carrier*shuttle.shift*moveBy(0,0,retract)*ry(s*90)
    let bin=m.child("locker" & $i,rack)
    a.locker(bin,w,open,s,i)
    for j in [-1'f32,1'f32]:
      a.piston(m,carrier.apply(localPoint(s*0.368,0.24,j*0.388)).rawVec3,
        rack.apply(localPoint(j*w*0.389,deck,-0.216)).rawVec3,0.044)
  let stow=phase(f,76,101)
  let skid=m.child("runningBoard",moveBy(s*(1.88-1.252*stow),-0.326-0.165*stow,
    0.05+1.282*stow+0.15*pulse(f,78,87,98))*ry(s*(90-80*stow))*rz(s*9*stow))
  a.panel(skid,red,0,0,0,1.126,0.838,0.227)
  a.panelPump(skid,s,f,stow)
  a.bar(skid,dark,0,-0.268,0.11,1.19,0.195,0.091)
  a.bar(skid,carbon,0,-0.35,0.148,1.194,0.044,0.086)
  a.coolerCore(skid.child("sill",moveBy(0,-0.212,0.156)),service,0.812,0.08,0.024,pulse(f-4*s,88,101,151))
  a.bar(skid,amber,0,-0.272,0.16,0.146,0.035,0.021)
# The flat front of a cab-over. Its daylight lamps sit in one black
# reveal and the lower grille winds into the bumper before the lift.
const blind* = tambour(16,1.184,0.213,0.009,0.002)
proc cabOver*(a:var Sculpture,m:Mount,s,f:float32) =
  let release=phase(f,42,61)
  let tuck=phase(f,61,77)
  let rail=moveBy(s*(0.961-0.146*tuck),
    -0.816+0.151*tuck,2.071-1.608*tuck)*ry(s*69*tuck)*rz(180)
  let hinge=m.child("faceRail" & $s,rail)
  for k in [-1'f32,1'f32]:
    a.piston(m,vec3(s*(0.84+k*0.289),-0.665,0.938),
      rail.apply(localPoint(-s*k*0.633,0,-blind.radius)).rawVec3,0.066)
  let width=1.92'f32
  let sign= -s
  let barrel=hinge.child("barrel",moveBy(0,0,-blind.radius))
  a.dial(barrel,carbon,0,0,0,0.184,width,ry(90))
  a.bar(barrel,dark,0,0.029,0.208,width,0.19,0.175)
  a.bar(barrel,joint,0,0.082,0.298,width,0.031,0.018)
  if s>0:
    let tag=barrel.child("tag",moveBy(0.949,-0.042,0.308)*rz(180))
    a.bar(tag,alloy,0,0,0,0.459,0.155,0.023)
    a.bar(tag,dark,0,0,0.015,0.443,0.14,0.009)
    a.stampNumber(tag.child("unit",moveBy(0,0,0.021)),240,0.091,white)
  for j in 0..<blind.count:
    let i=blind.count-1-j
    let pose=moveBy(0,-blind.height,0)*blind.slatAt(i,release)
    let strip=hinge.child("front" & $j,pose)
    let mat=if j in 0..2:carbon elif j in 4..8:dark else:paint
    a.part(strip,blade,mat,stretch(width,blind.slatHeight,blind.gauge))
    if j in 1..2:
      a.strip(strip,rubber,0,0,0.006,width-0.37,0.024,0.005)
    if j in 4..8:
      a.strip(strip,carbon,-sign*0.46,0,0.005,1.12,0.024,0.003)
    if j==10 or j==11:
      a.strip(strip,carbon,-sign*0.521,0,0.006,0.877,0.071,0.004)
      for k in 0..11:
        a.strip(strip,joint,-sign*(0.111+0.071*k.float32),0,0.009,0.011,0.069,0.004)
    if j==7:
      a.strip(strip,ice,sign*0.564,0.003,0.006,0.781,0.033,0.005)
      a.strip(strip,alloy,-sign*0.46,0.003,0.006,1.118,0.018,0.005)
    if j==5:
      a.strip(strip,glass,sign*0.54,0,0.006,0.743,0.07,0.005)
      for k in 0..3:
        a.strip(strip,white,sign*(0.451+k.float32*0.126),0,0.009,0.107,0.057,0.003)
    if j==2:
      a.strip(strip,amber,sign*0.61,0,0.008,0.234,0.027,0.006)
    if j==12:a.strip(strip,stripe,0,0,0.005,width,0.07,0.002)
    if j==13:a.strip(strip,stripe,0,0,0.005,width,0.07,0.002)

  # Rolled corners carry the bands and lighting around the front radius.
  let corner=m.child("noseReturn" & $s,moveBy(s*(2.132-0.705*tuck),-0.224+0.32*tuck,1.304-0.878*tuck)*ry(s*90)*rx(84*tuck))
  a.bar(corner,paint,0,0.042,0,1.134,1.276,0.064)
  a.strip(corner,carbon,0,-0.481,0.034,1.134,0.222,0.012)
  a.strip(corner,dark,0,-0.111,0.037,1.134,0.367,0.012)
  a.strip(corner,ice,-s*0.353,-0.04,0.047,0.427,0.031,0.01)
  a.strip(corner,amber,s*0.398,-0.041,0.047,0.184,0.032,0.01)
  a.strip(corner,stripe,0,0.491,0.044,1.172,0.14,0.01,rz(s*12))
  for j in 0..6:
    let q=(j.float32+0.5)/7
    let theta=q*Turn*0.25
    let bend=corner.child("bend" & $j,moveBy(-s*(0.56+0.242*cos(theta)),0,-0.212+0.242*sin(theta))*ry(s*(90*q-90)))
    a.strip(bend,paint,0,0,0,0.061,1.184,0.025)
    a.strip(bend,dark,0,-0.111,0.014,0.063,0.367,0.012)
    a.strip(bend,carbon,0,-0.481,0.014,0.063,0.222,0.012)
    a.strip(bend,stripe,0,0.37,0.016,0.063,0.142,0.012)
    a.strip(bend,ice,0,-0.04,0.023,0.063,0.032,0.009)

const glazing*:StackGuide = stackGuide(9,1.045,0.009,0.002)

# Match the rake across each return instead of leaving a staircase of
# daylight at the corner. The same shoe mirrors onto the opposite side.
const rakeStep=glazing.spacing*0.32492'f32
let postShoe=block:
  let h=glazing.slatHeight/2
  extrude(@[[-0.051'f32-rakeStep,-h],[0'f32,-h],[0'f32,h],[-0.051'f32,h]],metres(glazing.gauge))

proc cabGlass*(a:var Sculpture,m:Mount,s,f:float32) =
  # Each light stows in its own brow. The return folds behind the centre
  # light while the outboard brow crosses in front, wiper still on the sill.
  let pull=glassDock.throwAt(f)
  let road=1-pull
  let frame=rx(21*road)*ry(-s*8*road)*
    moveBy(s*(-0.169*road+0.051*4*road*pull),0.757*road+0.58*pull,0.947*road+0.65*pull)*rx(-18*road)
  let windshield=m.child("roadGlass",frame)
  let bridge=m.child("browDrive",frame)
  # Twin telescoping links carry the crosshead above the lanes. All
  # connections go over the brows so none runs through a rising light.
  for edge in [-1'f32,1]:
    let x=edge*0.274
    a.piston(m,vec3(x,0.466,0.114),frame.socketAt(x,0.156,-0.329),0.051)
    a.beam(bridge,alloy,vec3(x,0.156,-0.329),vec3(x,0.156,0.036),0.043)
    a.dial(bridge,brass,x,0.156,-0.329,0.068,0.108,ry(90))
  a.bar(bridge,carbon,0,0.156,0.036,0.652,0.083,0.071)
  a.bar(bridge,joint,0,0.156,-0.329,0.586,0.084,0.071)
  let turn=glassTurn.throwAt(f)
  let local=glassFrame(f,s)
  for i in 0..2:
    let carrier=case i
      of 0:moveBy(0,0,0)
      of 1:moveBy(s*1.05*(1-glassTraverse[0].throwAt(f)),0,0.171*glassClear.throwAt(f))
      else:moveBy(s*(1.05-0.745*glassTraverse[1].throwAt(f)),0,-0.19*turn-0.47*4*turn*(1-turn))*
        rx(18*(1-turn))*moveBy(s*(0.617+1.88*turn)*(1-turn),0,-0.406*(1-turn))*ry(s*90*(1-turn))
    let pane=windshield.child("pane" & $i,carrier)
    let foot=carrier.socketAt(0,0.094,0.036)
    let pin=carrier.socketAt(0,0.156,0.036)
    a.beam(bridge,joint,foot,pin,0.036)
    if i==1:a.piston(bridge,vec3(0.258*s,0.156,0.036),pin,0.036)
    if i==2:a.piston(bridge,vec3(0,0.156,-0.329),pin,0.039)
    let width=if i==2:0.807'f32 else:1.044'f32
    a.bar(pane,paint,0,0.046,0.035,width,0.087,0.098)
    a.strip(pane,dark,0,-0.058,-0.013,width,0.116,0.012)
    if i==1:a.bar(pane,paint,s*(width/2+0.035),0.046,0.035,0.07,0.087,0.098)
    if i!=2:
      for k in -2..2:
        a.bar(pane,if abs(k)==1:tail else:glass,0.19*k.float32,0.042,0.089,0.174,0.056,0.016)
    let lift=glassLift[i].throwAt(local)
    let split=phase(local,[41,45,40][i].float32,[45,49,44][i].float32)
    for j in 0..<glazing.count:
      let leaf=pane.child("light" & $j,glazing.stackAt(j,split,lift))
      let extra=if i==2:j.float32*rakeStep else:0'f32
      let w=width+extra
      let x= -s*extra/2
      a.strip(leaf,window,x,0,0,w-0.032,glazing.slatHeight,glazing.gauge)
      for edge in [-1'f32,1]:
        a.strip(leaf,dark,x+edge*(w/2-0.008),0,0,0.016,glazing.slatHeight,glazing.gauge)
      if i==2:
        a.part(leaf,postShoe,dark,moveBy(x-s*w/2,0,-s*glazing.gauge/2)*ry(if s>0:0 else:180))
      if i==1:
        # The A-pillar is integral with the outer light, including its sill.
        a.strip(leaf,carbon,s*(w/2+0.035),0,0,0.07,glazing.slatHeight,glazing.gauge)
      if j==glazing.count-1:
        a.strip(leaf,rubber,x,-0.033,0.013,w,0.045,0.017)
        if i==0:
          a.bar(leaf,carbon,0,0.005,0.038,0.94,0.021,0.022,rz(-4*s))
          a.beam(leaf,carbon,vec3(-0.429*s,-0.041,0.031),vec3(0,0.006,0.038),0.014)
