## The roof becomes a pair of overlapping shoulder guards. The tailgate
## rides up around the heel of each guard and locks over its exposed rails.
import std/math
import sculpt/[tambour,mechanical_rhythm]
from ./powerclock import story
from sculpt/industrial import stampNumber
import ./[foundry,appliance,deployment]

const
  bed* = stackGuide(5,7.54,0.365,0.012)
  gate* = stackGuide(7,2.51,0.147,0.008)
  cabLine=1.94'f32
  aft= -3.976'f32
  # The top catches take up the load while the lower slats zip shut.
  gateSlides = [ram(39,54),ram(40,45),ram(43,52),ram(45,48),ram(40,53),ram(49,54)]
  tailDraw* = gateSlides[^1]
  # Lift just the seam whose slide is about to start. The forward
  # section breaks free first, then the fitted ladder sections follow.
  railLifts = [ram(42,48),ram(48,52),ram(41,49),ram(39,42)]
  railSeats* = [ram(48,63),ram(52,58),ram(49,65),ram(43,51)]
  packSeat* = ram(86,110)
  # Side thrust, sweep in degrees, and encoder marks for the shoulder catches.
  # The tip leads. The scales beneath it lock from the waist up.
  stations = [(0.02'f32,10'f32,66,73),(0.13'f32,18'f32,66,88),
    (0.29'f32,29'f32,70,80),(0.41'f32,28'f32,64,93),(0.45'f32,25'f32,58,70)]
  # The edge catches snap over while the loaded inner rails are
  # still extending. Actual seating times also drive the foley.
  edges* = [ram(65,70),ram(63,82),ram(69,73),ram(66,90),ram(58,65)]
  ribLocks* = [ram(67,83),ram(74,80),ram(72,92),ram(80,84),
               ram(76,97),ram(90,95),ram(88,100)]

checkRhythm(rhythm(),railLifts,railSeats)
checkRhythm(rhythm(minRatio=4,requirePass=true),gateSlides,edges,ribLocks)
checkInterlock(railLifts,railSeats)
# Keep something working through the hand plant, including the slow press.
checkActivity(story.plan,39,story.rise.frame,0,
  @gateSlides & @railSeats & @edges & @ribLocks)

type DeckPose* = object
  rack*:Pose
  trays*:array[bed.count,Pose]
  spurs*:array[bed.count,Pose]
  shutters*:array[gate.count,Pose]

func deckAt*(side:RigSide,f:float32):DeckPose =
  let s=side.signOf
  let t=boomFrame(f,side)
  let swing=phase(t,57,76)
  let lower=phase(t,59,81)
  let dock=packSeat.throwAt(t)
  let lift=phase(t,37,56)
  let pull=phase(t,53,68)-phase(t,91,110)
  let x=s*(1.102+0.214*phase(t,46,63))
  let y=cabLine+0.339*lift-2.446*lower-0.668*dock+0.54*pulse(t,70,80,96)
  let z=aft-0.669*pull+0.52*dock
  result.rack=moveBy(x,y,z)*rx(-73*swing+7*phase(t,86,107))
  var split,travel:array[bed.count-1,float32]
  for i,r in railSeats:
    split[i]=railLifts[i].throwAt(t)
    # The run stops short of a full stack. Rake back the rails and
    # spread the exposed edges as the chassis rises under the shoulder.
    travel[i]=r.throwAt(t)*0.89-0.102*phase(t,67,83)-[0.214'f32,0.259,0.229,0.277][i]*
      phase(t,68+i.float32*3,92+i.float32*4)
  for i,station in stations:
    let (reach,angle,start,stop)=station
    let u=ram(start,stop).throwAt(t)
    result.trays[i]=result.rack*rx(-90)*bed.fanAt(i,split,travel,
      s*reach*u,radians(-s*angle*u*Turn/360))*rx(90)
    let extend=edges[i].throwAt(t)
    result.spurs[i]=result.trays[i]*moveBy(s*(0.14+0.03*i.float32)*extend,0,
      [0.19'f32,0.24,0.28,0.28,0.23][i]*extend)
  # Roll a compressed tailgate around the heel. Use the short rail
  # behind the ladder until the inside edge can clear the last rung.
  let turn=phase(t,54,73)
  let cap=phase(t,87,105)
  let nest=phase(t,63,82)
  let heel=0.89*phase(t,47,70)+0.07*pulse(t,56,68,80)-0.26*pulse(t,69,82,96)
  let recess=0.86*pulse(t,48,74,101)+0.34*pulse(t,68,82,94)
  let post=result.rack*moveBy(0,heel-0.057,0.64*cap-0.089-recess)*
    rx(-90*turn-49*nest)*ry(180)
  var tuck:array[gate.count-1,float32]
  for j in 0..<tuck.len:
    tuck[j]=0.96*gateSlides[j].throwAt(t)-0.922*ribLocks[j+1].throwAt(t)
  for i in 0..<gate.count:
    let u=ribLocks[i].throwAt(t)
    let sweep=45-4.5*i.float32
    result.shutters[i]=post*gate.fanAt(i,phase(t,33,39),tuck,
      s*(0.42-0.106*i.float32)*u,radians(s*sweep*u*Turn/360))

# This covers the actual sockets in chassis space. The dressed test still
# checks panel corners, cargo and sand contact against the solved take.
static:
  for half in 64..228:
    let f=half.float32/2
    for side in RigSide:
      let pose=deckAt(side,f)
      let reach=length(pose.shutters[0].translationPart-pose.rack.translationPart)
      doAssert reach<1.5,"Tailgate root " & $reach & " m from hinge at source frame " & $f

let
  yellow=enamel(vec3(0.94,0.63,0.025),0.07,0.31)
  canvas=enamel(vec3(0.83,0.48,0.074),0.025,0.72)
  flange=enamel(vec3(0.189,0.20,0.214),0.92,0.26)

proc ladder(a:var Sculpture,m:Mount,s:float32) =
  # Join the three sections visually on the truck. Each carries five rungs.
  let rack=m.child("ladder",moveBy(-s*0.136,0.134,0))
  for edge in [-1'f32,1]:
    let x=edge*0.431
    a.bar(rack,bright,x,0,0,0.077,0.138,1.49)
    a.strip(rack,alloy,x,0.071,0,0.099,0.021,1.49)
    a.strip(rack,carbon,x+edge*0.039,0,0,0.013,0.066,1.486)
    for z in [-0.68'f32,0.68]:
      a.bar(rack,joint,x,-0.067,z,0.151,0.035,0.139)
      a.bar(rack,red,x,0.083,z,0.129,0.023,0.047)
  for j in -2..2:
    let z=j.float32*bed.spacing/5
    a.beam(rack,alloy,vec3(-0.4,0.023,z),vec3(0.4,0.023,z),0.035)
    for x in [-0.361'f32,0.361]:
      a.bar(rack,bright,x,0.018,z,0.064,0.084,0.073)

proc hoseLoad(a:var Sculpture,m:Mount,s:float32) =
  let tray=m.child("hose",moveBy(-s*0.135,0.051,0))
  a.bar(tray,rubber,0,0,0,1.105,0.038,1.485)
  for j in -3..3:
    let x=j.float32*0.146
    let h=0.058+0.009*cos(j.float32*5)
    a.bar(tray,if j in [-2,1]:chalk else:canvas,x,h,0,0.138,0.089,1.488)
    a.strip(tray,if j in [-2,1]:wine else:brass,x,h+0.045,0,0.019,0.003,1.485)
  for z in [-0.49'f32,0.49]:
    a.bar(tray,carbon,0,0.132,z,1.152,0.026,0.09)
    a.bar(tray,bright,s*0.421,0.147,z,0.103,0.012,0.12)
    a.strip(tray,dark,s*0.421,0.155,z,0.071,0.005,0.073)

# Pressed lames. The narrow tip slides ahead of its own wider heel.
# The return beneath the bright rub strip belongs to the moving blade.
let
  lance=pressedShell(pressProfile(0.67,0.21,0.39,0.12,0.23))
  keel=pressedShell(pressProfile(0.38,0.80,0.38,0.11,0.16))
  rib=pressedShell(pressProfile(0.38,0.63,0.34,0.11,0.11))

proc spur(a:var Sculpture,m:Mount,i:int,s:float32) =
  let vane=m.child("blade",moveBy(s*0.779,0,0))
  a.casework(vane,cowl,wine,0,-0.012,0,0.621,0.068,1.49)
  a.casework(vane,lance,paint,0,0.057,0,0.61,0.135,1.484)
  a.casework(vane,keel,red,0,-0.07,0,0.528,0.091,1.464)
  a.casework(vane,lance,bright,0,-0.123,0,0.158,0.031,1.387)
  a.casework(vane,keel,alloy,s*0.266,0,0,0.063,0.072,1.48)
  a.bar(vane,paint,s*0.284,-0.076,0,0.055,0.151,1.485)
  a.strip(vane,white,s*0.316,-0.061,0,0.004,0.024,1.482)
  if i==1:
    let cap=vane.child("fill",moveBy(0,0.114,0)*rx(-90))
    a.dial(cap,rubber,0,0,0,0.237,0.046)
    a.dial(cap,bright,0,0,0.029,0.191,0.039)
    a.bar(cap,joint,0,0,0.059,0.28,0.057,0.039)
  else:
    for j in 0..3:
      let z= -0.473+j.float32*0.125
      a.casework(vane,shieldStock,carbon,0,0.125,z,0.352,0.052,0.111,ry(-s*14))
      a.strip(vane,alloy,0,0.151,z,0.236,0.006,0.021,ry(-s*14))
    a.casework(vane,lance,if i==4:tail else:white,0,0.119,0.295,0.117,0.021,0.53)
  for z in [-0.55'f32,0.364]:
    a.dial(vane,brass,-s*0.187,0.103,z,0.039,0.042,rx(-90))

proc platform(a:var Sculpture,m:Mount,i:int,s:float32) =
  let plate=m.child("shell",moveBy(-s*0.313,0,0))
  a.casework(plate,cowl,wine,0,-0.021,0,1.547,0.076,1.49)
  a.casework(plate,shieldStock,paint,0,0.017,0,1.535,0.067,1.483)
  # Vented inner edge. The opposite face is visible during the crane pass.
  a.casework(plate,keel,carbon,0,-0.059,0,1.451,0.065,1.476)
  a.casework(plate,lance,paint,s*0.09,-0.092,0,0.94,0.062,1.472)
  for q in [-1'f32,1]:
    a.casework(plate,rib,bright,q*0.48,-0.095,0,0.086,0.053,1.297,ry(q*11))
  for j in 0..4:
    let z=j.float32*0.128-0.38
    a.bar(plate,joint,0,-0.123,z,0.65-abs(z)*0.52,0.04,0.082,ry(s*17))
  if i<3:
    a.casework(m,cowl,flange,-s*0.874,0.059,0,0.408,0.018,1.486)
    for k in -3..3:
      a.bar(m,alloy,-s*(0.874+0.051*k.float32),0.071,0,0.011,0.009,1.46)
    a.bar(m,joint,s*0.433,0.081,0,0.036,0.095,1.486)
    if s>0:a.ladder(m,s)
    else:a.hoseLoad(m,s)
  elif i==3:
    if s>0:
      a.stampNumber(plate.child("callsign",moveBy(0,0.062,0)*rx(-90)*rz(180)),240,0.661,white)
    else:
      for j in [0,1]:
        a.bar(plate,white,0,0.055,0,if j==0:1.054 else:0.33,0.008,if j==0:0.33 else:1.054)
  else:
    let light=plate.child("beacons",moveBy(0,0.083,0.452))
    a.casework(light,cowl,carbon,0,0,0,1.467,0.071,0.315)
    for j in 0..7:
      let x=(j.float32-3.5)*0.176
      a.bar(light,if j in [1,6]:white else:tail,x,0.067,0,0.167,0.107,0.289)
    a.casework(plate,keel,red,0,0.064,-0.18,1.34,0.097,1.097)
    for k in -3..3:
      a.casework(plate,lance,bright,s*(0.105*k.float32),0.113,-0.19,0.065,0.053,0.623)

# Each half chevron continues across all seven shutter blades.
let markings=block:
  var cut:array[RigSide,array[gate.count,seq[Mesh]]]
  for side in RigSide:
    for i in 0..<gate.count:
      let h=gate.slatHeight*0.499
      for j in -6..2:
        let intercept=0.89*(j.float32-0.4)+(i.float32+0.5)*gate.spacing
        let stripe=bandMesh(-0.92,0.92,-h,h,side.signOf*0.94,intercept,0.214)
        if stripe!=nil:cut[side][i].add stripe
  cut

# The diagonal breaks line up on the road. The back of each shutter is a
# crowned spar with a separate cutting edge and an inset lock at its root.
let
  shutter=facetedPlate([[-1.093'f32,-0.111'f32],[-0.935,-0.174],
    [0.96,-0.174],[1.092,-0.123],[1.092,0.135],[0.934,0.174],
    [-0.942,0.174],[-1.093,0.112]],metres(0.043),crown=0)
  chevron=facetedPlate([[-1.081'f32,-0.06'f32],[-0.839,-0.173],
    [0.37,-0.171],[1.069,0.056],[0.767,0.17],[-0.962,0.17],
    [-1.081,0.079]],metres(0.045),inset=0.155,crown=0.37)
proc vertebra(a:var Sculpture,m:Mount,s:float32,i:int) =
  let edge=m.child("rib",moveBy(0,0,-0.033)*ry(180)*rz(if s<0:180'f32 else:0'f32))
  a.part(edge,chevron,if i in [0,3,6]:wine else:carbon,rx(0))
  a.part(edge,chevron,if i in [0,6]:paint else:joint,
    moveBy(-0.067,0,0.017)*stretch(0.908,0.675,0.583))
  a.casework(edge,lance,bright,0.123,0,0.032,0.062,0.014,1.56,rx(90)*ry(90))
  a.dial(edge,rubber,-0.84,0,0.023,0.126,0.037)
  a.dial(edge,alloy,-0.84,0,0.042,0.087,0.019)
  a.dial(edge,brass,-0.84,0,0.052,0.049,0.011)
  for j in 0..2:
    a.bar(edge,if i in [2,5]:amber else:tail,-0.61+0.087*j.float32,0,0.047,0.049,0.12,0.014,rz(-21))

proc rescueDeck*(a:var Sculpture,base:Mount,f:float32) =
  for side in RigSide:
    let s=side.signOf
    let bank=base.child("deck" & $side,rx(0))
    let pose=deckAt(side,f)
    for i,t in pose.trays:
      a.platform(bank.child("tray" & $i,t),i,s)
      a.spur(bank.child("spur" & $i,pose.spurs[i]),i,s)
      for q in [-0.51'f32,0.18]:
        a.piston(bank.child("spurDrive" & $i,rx(0)),t.socketAt(s*0.363,-0.055,q),
          pose.spurs[i].socketAt(s*0.686,-0.055,q+0.065),0.041)
      if i>0:
        # Twin slides ride the two edge channels between successive trays.
        let jointMount=bank.child("slide" & $i,rx(0))
        for edge in [-0.83'f32,0.334]:
          let lower=pose.trays[i-1].socketAt(s*edge,0.088,0.551)
          let upper=t.socketAt(s*edge,-0.061,-0.554)
          a.piston(jointMount,lower,upper,0.039)
          a.dial(jointMount,brass,lower[0],lower[1],lower[2],0.057,0.095,ry(90))
    for i,t in pose.shutters:
      let gateLeaf=bank.child("tailboard" & $i,t)
      a.part(gateLeaf,shutter,paint,rx(0))
      a.vertebra(gateLeaf,s,i)
      let link=bank.child("ribDrive" & $i,rx(0))
      if i>0:
        a.piston(link,pose.shutters[i-1].socketAt(s*0.84,0,0.032),
          t.socketAt(s*0.84,0,-0.021),0.049)
      else:
        # The hinge travels along twin rails around the tail, with sliding
        # knuckles connecting the root blade to the moving header.
        for q in [-0.63'f32,0.63]:
          let pivot=pose.rack.socketAt(q,0.006,-0.032)
          let endPin=t.socketAt(-q,0,0)
          a.piston(link,pivot,endPin,0.088)
          a.dial(link,alloy,endPin[0],endPin[1],endPin[2],0.068,0.14,ry(90))
      for stripe in markings[side][i]:
        a.part(gateLeaf,stripe,yellow,moveBy(0,0,0.026))
      a.bar(gateLeaf,joint,s*1.002,0,0.024,0.144,gate.slatHeight,0.021)
      if i in [1,5]:
        a.bar(gateLeaf,alloy,s*0.922,0,0.043,0.282,0.066,0.024)
      if i==3:
        a.bar(gateLeaf,rubber,0,0,0.032,0.576,0.23,0.017)
        a.bar(gateLeaf,bright,0,0,0.047,0.33,0.063,0.016)
      a.bar(gateLeaf,carbon,-s*1.004,0,0.026,0.149,0.337,0.017)
      a.bar(gateLeaf,if i in [0,4]:amber else:tail,-s*1.004,0,0.042,0.12,0.24,0.024)
      if i==6:a.casework(gateLeaf,keel,alloy,0,-0.132,0.035,0.063,0.044,2.19,rx(90)*ry(90))
    let truck=bank.child("hoist",rx(0))
    for q in [-1'f32,1]:
      let foot=vec3(s*0.201,0.18+q*0.148,-0.25)
      let bearing=pose.trays[0].socketAt(-s*0.932,-0.062,q*0.529)
      a.piston(truck,foot,bearing,if q>0:0.124 else:0.092)
      let slide=strutFrame(foot,bearing)
      let web=truck.child(if q>0:"drive" else:"return",slide)
      a.bar(web,if q>0:wine else:joint,0,0.421,0,0.228,0.645,0.211)
      a.bar(web,alloy,0,0.739,0,0.243,0.058,0.223)
      a.strip(web,carbon,s*0.116,0.43,0,0.009,0.524,0.096)
      a.dial(truck,brass,bearing[0],bearing[1],bearing[2],0.089,0.28,ry(90))
