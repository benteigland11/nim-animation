## The turn, flight and run-out share a continuous world-space centreline.
import std/math
import sculpt/[compose,auto_body]
from ../breakwater/foundry import bar, strip, carbon, rx, ry, rz
import ./timing
from ./apex_gt import gtStrength
import sculpt/landinggear
const
  drive* = vaultDrive(gtStrength.kg.float32,(launch-thrust)*replayRate,airSeconds,1.05,163000,13000)
  stroke* = drive.rise


const bend* = racingBend(bendRadius,98)
func phase*(t,a,b:float32):float32 = smoothstep(a,b,t)
func raceTime*(t:Tick):float32 = max(0'f32,int64(t).float32/48000)
func rigTime*(s:float32):Tick =
  if s<=launch:return Tick(0)
  Tick(round(48000*clamp(s-shift-0.05*(1-phase(s,launch,3.1)),0.0,4.5)).int64)
func station*(s:float32):float32 =
  if s<slowStart:return roadSpeed*(s-launch)
  if s<launch:
    # Integral of the smooth playback-rate change, with no speed step at release.
    let u=(s-slowStart)/(launch-slowStart)
    return roadSpeed*(s-launch)+releaseZ*u*u*u*(2-u)
  if s<touch:return releaseZ+roadSpeed*replayRate*(s-launch)
  let u=clamp((s-touch)/(stop-touch),0.0,1.0)
  touchdownZ+(finishZ-touchdownZ)*u*(2-u)
func airborne*(s:float32):float32 =
  if s>=touch:return 0
  if s<launch:return drive.thrustAt((s-thrust)*replayRate).height
  # The rotation datum rises as the car stands up. Remove this same height
  # from the ballistic displacement so unfolding cannot add a second jump.
  drive.flightAt((s-launch)*replayRate)-1.05*phase(s,2.63,3.49)
func impactTravel*(s:float32):float32 =
  drive.compressionAt(max(0'f32,s-touch)*replayRate)
func squat*(s:float32):float32 =
  let settle=phase(s,touch,touch+0.27)*(1-phase(s,5.12,5.97))
  (impactTravel(s)+0.31*settle)*(1-phase(s,5.84,6.36))/0.575
func splitReach*(s:float32):float32 =
  phase(s,4.16,4.66)*(1-phase(s,5.17,5.89))
func stepZ*(s,side:float32):float32 =
  (if side<0:0.51'f32 else: -0.67'f32)*splitReach(s)
func bootLift*(s:float32):float32 =
  # Fold the free leg, then let its toe sweep down through the first compression.
  let u=clamp((s-4.64)/(catchToe-4.64),0.0,1.0)
  0.445*phase(s,4.21,4.64)*(1-u*u)
func lineOffset(s:float32):float32 =
  -1.75 + 5.1*phase(s,-0.38,1.10) - 3.35*phase(s,1.10,launch)
func raceFrame*(s:float32):Pose =
  bend.roadFrame(station(s))*moveBy(lineOffset(s),0,0)
func raceAttitude*(s:float32):Pose =
  let slip=0.104*phase(s,0.03,0.98)-0.176*phase(s,1.05,1.81)+0.072*phase(s,1.81,2.5)
  # Tuck accelerates the forward somersault. Open out on the descent.
  let spin=clamp((s-2.52)/2.17,0.0,1.0)
  let turn=0.36*spin+0.64*phase(s,2.52,4.69)
  let turnY= -0.43*phase(s,2.62,3.13)+1.25*phase(s,3.11,3.91)-0.96*phase(s,3.84,4.64)+0.14*phase(s,4.67,stop)
  let pivot=0.53+1.05*phase(s,2.63,3.49)
  let bank= -0.37*phase(s,2.73,3.29)+0.85*phase(s,3.28,3.94)-0.48*phase(s,3.94,4.68)
  moveBy(0,airborne(s)+pivot,0)*yaw(radians(float32(slip+turnY)))*
    roll(radians(float32(bank)))*pitch(radians(float32(2*PI*turn)))*
    moveBy(0,-pivot,0)
func rolling*(s,lateral:float32):float32 =
  let air=clamp(s-launch,0.0,1.16)
  bend.wheelRun(min(station(s),releaseZ.float32),lateral)+50+roadSpeed*replayRate*air*(1-air/2.32)
func steering*(s:float32):float32 = 0.077*(1-phase(s,1.86,2.50))

let
  white=enamel(hexColor("#ABA79D"),0.02,0.68)
  vermilion=enamel(hexColor("#813128"),0.06,0.38)
  blue=enamel(hexColor("#253643"),0.22,0.34)
  fence=enamel(vec3(0.13,0.16,0.18),0.77,0.39)
  concrete=enamel(hexColor("#736F69"),0.04,0.76)
  turf=enamel(vec3(0.085,0.113,0.026),0.0,0.92)
  stripe=enamel(vec3(0.017,0.020,0.021),0.0,0.79)
  pane=enamel(vec3(0.027,0.054,0.069),0.61,0.096,coat=0.94)
func roadPoint(d,x,y:float32):Point[Local] =
  bend.roadFrame(d).apply(localPoint(x,y,0))
proc ribbon(x,w,h:float32):Mesh =
  patch(128,1,proc(u,v:float32):Point[Local]=roadPoint(-92+192*u,x+w*(v-0.5),h))
proc buildCircuit():Sculpture =
  let m=root().child("circuit",moveBy(0,0,0))
  for side in [-1'f32,1]:
    let bank=m.child("edge" & $side,moveBy(0,0,0))
    result.put(bank,"white",ribbon(side*5.18,0.135,0.003),white)
    result.put(bank,"verge",ribbon(side*8.46,5.0,0.007),turf)
    for n in 0..96:
      let d=n.float32*1.75-81
      let b=bank.child("sector" & $n,bend.roadFrame(d))
      let length=1.75*(if d<0 and d > -61.6: 1-side*5.62/bendRadius else: 1.0)
      result.strip(b,if n mod 2==0:vermilion else:white,side*5.62,0.01625,0,0.76,0.0325,length+0.015)
      let span=1.75*(if d<0 and d > -61.6: 1-side*8.72/bendRadius else: 1.0)
      result.strip(b,concrete,side*8.72,0.39,0,0.34,0.79,span+0.06)
      for j in 0..1:
        result.strip(b,fence,side*8.50,0.36+0.215*j.float32,0,0.125,0.176,span+0.04)
      if n mod 2==0:
        result.strip(b,fence,side*8.73,1.65,0,0.072,2.1,0.08)
        result.strip(b,fence,side*8.55,2.85,0,0.05,0.52,0.052,rz(45*side))
      if n mod 11 in 0..4:
        result.strip(b,blue,side*8.385,0.93,0,0.066,0.59,span+0.025)
        for j in -1..1:
          result.strip(b,if j==0:vermilion else:white,side*8.34,0.93,0.27*j.float32,0.04,0.37,0.13,rx(28))
    for j in 0..4:
      let y=1.10+j.float32*0.39
      result.put(bank,"wire" & $j,ribbon(side*8.69,0.018,y),fence)
    for j in 0..7:
      let d= -54 + 16*j
      let b=bank.child("lamps" & $j,bend.roadFrame(d.float32)*moveBy(side*10.3,0,0)*ry(-90*side))
      result.bar(b,fence,0,3.65,0,0.12,7.3,0.12)
      result.bar(b,carbon,0,7.22,0,2.22,0.68,0.12)
      for q in -3..3:
        result.bar(b,white,q.float32*0.30,7.22,0.08,0.26,0.53,0.06,rx(22))
  # Cantilevered pit galleries and garage fronts along the outside of the turn.
  for j in 0..15:
    let d= -68+9*j
    let b=m.child("pit" & $j,bend.roadFrame(d.float32)*moveBy(-15,0,0))
    let w=if d<0 and d > -62: 12.75'f32 else:9.1'f32
    result.strip(b,concrete,0,2.47,0,5,4.95,w)
    result.strip(b,pane,2.54,3.98,0,0.12,1.68,w)
    for k in -3..3:result.strip(b,carbon,2.64,3.98,w*k.float32/7,0.11,1.68,0.071)
    for k in [-1'f32,1]:
      result.strip(b,carbon,2.54,1.41,k*w*0.25,0.1,2.82,w*0.45)
      for r in 0..8:
        result.strip(b,fence,2.61,0.16+r.float32*0.31,k*w*0.25,0.07,0.29,w*0.43)
    result.strip(b,vermilion,2.9,3.05,0,1.1,0.16,w)
    result.strip(b,carbon,1.2,4.99,0,7.2,0.19,w)
    result.strip(b,white,4.81,5.08,0,0.1,0.32,w)
  for j in 0..2:
    let b=m.child("gantry" & $j,bend.roadFrame([-38'f32,-5,60][j]))
    for k in [-1'f32,1]:
      result.bar(b,carbon,7.79*k,2.97,0,0.34,5.94,0.44)
      result.bar(b,vermilion,7.79*k,1.42,0,0.36,2.35,0.46)
      result.strip(b,fence,0,5.45,0.32*k,15.8,0.14,0.12)
    result.strip(b,blue,0,6.28,0,16,1.43,0.70)
    for k in -12..12:
      for q in [-1'f32,1]:
        let fin=if abs(k)<4:vermilion elif abs(k)<7:white else:fence
        result.strip(b,fin,k.float32*0.58,6.28,q*0.365,0.35,1.14,0.03,rz(28))
  # Foothills with overlapping silhouettes, beyond the run-off.
  for j in 0..2:
    let r=65+j.float32*11
    let rock=enamel(vec3(0.061,0.085,0.088)+vec3(0.052,0.062,0.075)*j.float32,0,1)
    result.put(m,"ridge" & $j,patch(360,1,proc(u,v:float32):Point[Local]=
      let az=u*2*PI.float32
      let h=6+j.float32*3.0+3*sin(7*az+j.float32)+1.9*cos(13*az)+0.49*sin(57*az)+0.23*sin(139*az)
      localPoint(10+r*sin(az),v*max(0.02'f32,h-1),r*cos(az)),wrapU=true),rock)
let trackArt=buildCircuit()
proc addCircuit*(art:var Sculpture) =
  art.pieces.add trackArt.pieces

func cameraAt*(t:Tick):tuple[eye,aim:Point[World]] =
  # A single 25.5 mm lens. Work in the moving tangent frame so the orbit
  # travels with the car through the apex, then rolls into a low dolly.
  let s=actionTime(t)
  let clock=raceTime(t)
  let base=raceFrame(s)
  template point(x,y,z:float32):Point[World] = Point[World](base.apply(localPoint(x,y,z)).rawVec3)
  let lift=airborne(s)
  let pass=phase(s,-0.23,2.18)
  let wide=phase(s,2.38,2.93)
  let rise=phase(s,2.55,3.42)
  let settle=phase(s,4.0,5.13)
  let advance=phase(clock,8.64,12.31)
  let orbit= 0.43*phase(s,3.48,4.77)*(1-phase(s,4.85,5.98))-2.45+1.63*pass+1.35*phase(s,2.42,5.98)-0.57*phase(clock,8.03,13.28)
  let radius=0.53*phase(s,4.08,4.7)*(1-phase(s,5.38,5.94))+4.85+1.21*phase(s,1.67,2.53)+3.60*wide-2.75*settle-
    0.86*phase(s,3.17,4.18)*(1-phase(s,4.77,5.67))-
    0.52*phase(s,5.02,6.58)-3.74*advance
  let height=1.23-0.72*pass+0.73*lift+0.22*wide+1.28*advance
  let shock=0.027*sin(64*(s-touch))*squat(s)*(1-phase(s,4.82,5.27))
  let lookY=0.58-0.13*phase(s,1.65,2.55)*(1-phase(s,2.69,3.08))+lift+0.93*rise+0.64*wide*(1-phase(s,2.95,3.29))+
    0.26*phase(s,3.56,4.07)-0.21*squat(s)+0.995*advance-0.105*settle*(1-advance)
  result=(point(sin(orbit)*radius,height+shock,cos(orbit)*radius),
          point(0,lookY+shock, -0.22+0.35*pass-0.18*rise+0.22*advance))

proc lens*(eye:bool):PointTrack =
  result=proc(t:Tick):Point[World]=
    let c=cameraAt(t)
    if eye:c.eye else:c.aim

func shoeMark*(s,side:float32):Vec3 =
  # World line of the leading tread as the car sheds its last few degrees of yaw.
  let x=side*(0.556+0.08*splitReach(s))
  let z=0.22984-0.213*side+stepZ(s,side)
  posePoint(raceFrame(s)*raceAttitude(s),vec3(x,0,z))

proc scrape*(a:var Sculpture,s:float32) =
  ## Flecks leave each sole in world space. Once emitted they follow gravity.
  if s<touch:return
  let sparks=root().child("skid",moveBy(0,0,0))
  let hot=enamel(vec3(1,0.32,0.04),0.8,0.3,glow=vec3(13,3.9,0.43))
  for i in 0..469:
    let sign=if i mod 2==0:1'f32 else: -1'f32
    let released=touch+i.float32*0.002
    let age=s-released
    if age<0 or age>0.52 or (sign>0 and released<catchToe):continue
    let pad=shoeMark(released,sign)
    let v=1-i.float32/530
    let x=sin(i.float32*46.73)
    let z=cos(i.float32*13.41)
    let y=0.009+age*(1.49+1.38*sin(i.float32*116.57))*v-4.905*age*age
    if y<0.004:continue
    a.strip(sparks,hot,pad[0]+sign*(0.16+age*(2.9+x*4.5)*v),y,pad[2]-0.04+age*(3+6*z),
      0.008,0.007,0.096*v,ry(sign*(59+x*28))*rx(39*age-14))
  for side in [-1'f32,1]:
    let side=side # closures need their own copy
    let onset=if side<0:touch else:catchToe
    let last=min(s,stop)
    if last<=onset+0.001:continue
    for j in -1..1:
      let centre=side*0.01+j.float32*0.123
      let path=patch(32,1,proc(u,v:float32):Point[Local]=
        let p=shoeMark(lerp(onset.float32,last,u),side)
        localPoint(p[0]+centre+(v-0.5)*0.093,0.0007,p[2]))
      a.put(sparks,"rubber" & $side & "_" & $j,path,stripe)

func engineDistance*(t:float64):float64 =
  let tk=Tick(round(t*48000).int64)
  let ear=cameraAt(tk).eye.rawVec3
  let motorPos=posePoint(raceFrame(actionTime(tk))*raceAttitude(actionTime(tk)),vec3(0,0.57,-1.47))
  float64(length(ear-motorPos))
