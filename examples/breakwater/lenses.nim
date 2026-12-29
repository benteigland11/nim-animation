import std/math
import ./[blocking,powerclock]

from sculpt/camerawork import CameraTrack, framing, travelBy, addTravel, motionAt

# Each master rides a smooth rail independent of suspension, heel and head
# motion. Positive advance closes the radius. Keep one prime on each rig.
template masterRail(shot:static Angle,prime,bearing:static float32,body:untyped):untyped =
  block:
    var rail=CameraTrack[Angle](frame:framing(shot,mm=prime,arc=bearing))
    template move(first,last:float32,advance=0'f32,rise=0'f32,arc=0'f32):untyped {.inject.} =
      rail.addTravel(first/24,last/24,travelBy(0,rise,advance,arc))
    body
    rail

const
  # Outrun the bumper, drop into the sand and let the wrist pass the lens.
  sandRail=masterRail(skimmer,24,44):
    move(0,51,advance=2.16,rise= -0.96,arc=35)
    move(47,126,advance= -5.48)
    move(52,157,arc= -71,rise=0.64)
    move(148,294,advance=0.96,arc= -32,rise= -0.39)
  # Start aft. Cross above the wheel tracks and descend past the cab.
  jibRail=masterRail(crane,30,139):
    move(0,123,advance=5.3,rise=9.75,arc= -100)
    move(93,208,advance= -10.6,rise= -15.1,arc= -43)
    move(179,310,advance=1.8,rise= -1.04,arc=38)
  # Track the rear shutters around the heel. Come down to back height as
  # the two banks meet, then take the opposite quarter on the step.
  aftRail=masterRail(aft,34,132):
    move(0,88,advance= -3.7,rise=1.46,arc=31)
    move(69,176,advance= -2.35,rise= -4.65,arc=37)
    move(157,311,advance=0.44,rise=1.16,arc=38)
  # Cross the opposite ridge. Let the boot lead, then push to the eyes.
  ridgeRail=masterRail(ridge,60,-17):
    move(0,93,advance=6.0,rise= -3.15,arc= -9)
    move(48,139,advance= -12.5,rise=0.9)
    move(89,257,arc=59)
    move(163,297,advance=19.2,rise=4.9)

  # Overtake on the hand side. Look down into the separating roof, then
  # descend to hub height while the truck slews into the lens.
  pursuitRail=masterRail(pursuit,32,141):
    move(0,108,advance=1.62,arc= -95)
    move(2,49,rise=4.15)
    move(26,64,advance= -2.84)
    move(47,94,rise= -7.81)
    move(66,97,advance=2.18)
    move(77,137,advance= -6.12,rise=0.49,arc= -32)
    move(125,252,arc= -18,rise=0.25)
    move(199,314,advance=11.16,rise=5.28,arc=40)

func masterView(rail:CameraTrack[Angle],p:Deployment,screen,radius,height:float32):
    tuple[eye,aim:Point[World],mm:float32] =
  let m=rail.motionAt(screen/24)
  let a=(rail.frame.arc+m.arc)*Turn/360
  let d=radius-m.advance
  let rise=phase(screen,86,139)
  let step=phase(screen,186,271)
  let braking=phase(screen,71,98)
  let endPush=if rail.frame.subject==ridge:phase(screen,175,287) else:0'f32
  let coast=1.42*(1-exp(p.run/3.4))*phase(screen,52,81)
  let x=p.roadState.rear[0]-0.97*phase(screen,105,149)+0.65*step
  let z=p.run+coast-0.92*phase(screen,113,146)+0.40*step
  let favour=if rail.frame.subject==skimmer:1.94'f32 else:0.87'f32
  let lead=favour*pulse(screen,51,92,126)
  let level=1.61+2.20*rise+0.25*pulse(screen,110,124,139)
  let clearance=if rail.frame.subject==ridge:0.46*pulse(screen,96,114,132) else:0'f32
  let y=level+3.22*endPush+clearance
  let nose=0.60*(1-braking)+0.39*pulse(screen,81,104,130)
  (worldPoint(x+sin(a)*d,height+m.rise,z+cos(a)*d),
    worldPoint(x+lead,y,z+nose),rail.frame.mm)

func camera*(p:Deployment,f,screen:float32,index:Angle,inspect=false):tuple[eye,aim:Point[World],mm:float32] =
  let beats=if inspect:workshop else:story
  let z=p.body.translationPart[2]
  let c=p.pos(p.cab)
  let head=p.pos(p.helmet)
  let quake=sin(f*2.56)*(0.068*pulse(f,118,122,131)+0.095*pulse(f,195,198,207))
  case index
  of bayStudy:
    let u=(screen-insertAt.float32)/72
    let slide=phase(screen,57,132)
    let arc=0.76-1.49*slide
    let d=1.87-0.887*u+0.055*pulse(screen,55,75,95)
    let centre=p.body*p.cab*pumpOrigin.shift
    let eye=centre.apply(localPoint(sin(arc)*d-0.23*slide,-0.439+0.785*u+shudder(screen)*0.62,0.23+cos(arc)*d))
    let aim=centre.apply(localPoint(-0.04-0.235*phase(screen,78,129)+0.22*shudder(screen),0.058+0.053*slide+0.061*pulse(screen,94,110,123),0.18))
    (Point[World](eye.rawVec3),Point[World](aim.rawVec3),56'f32)
  of skimmer:masterView(sandRail,p,screen,8.45,1.49)
  of crane:
    # Give the spread vanes headroom as the jib overtakes the rear axle.
    let room=pulse(screen,25,83,158)
    let view=masterView(jibRail,p,screen,10.4,7.82+5.66*room+1.87*pulse(screen,80,121,163))
    (view.eye,view.aim+worldDirection(-1.29*room,0,-1.06*room),view.mm)
  of ridge:masterView(ridgeRail,p,screen,19.75,4.22)
  of aft:
    let m=aftRail.motionAt(screen/24)
    let angle=(aftRail.frame.arc+m.arc)*Turn/360
    let radius=12.5-m.advance
    let lift=phase(screen,97,145)
    let turn=pulse(screen,64,107,149)
    let step=phase(screen,185,268)
    let x=p.roadState.rear[0]-1.21*lift+0.72*step
    let rail=p.run+0.52*step-0.6*lift
    let aimY=1.68+2.35*lift+0.61*turn+0.08*step
    (worldPoint(x+sin(angle)*radius,7.8+m.rise,rail+cos(angle)*radius),
     worldPoint(x+0.77*turn,aimY,rail-1.18-1.44*turn),aftRail.frame.mm)
  of pursuit:
    let rail=pursuitRail
    let m=rail.motionAt(screen/24)
    let angle=(rail.frame.arc+m.arc)*Turn/360
    let radius=10.38-m.advance
    let lift=phase(screen,97,139)
    let step=phase(screen,186,270)
    let plant=pulse(screen,53,87,123)
    let push=phase(screen,208,294)
    let x=p.roadState.rear[0]-1.14*lift+0.72*step
    let road=p.run-0.76*lift+0.33*step
    # Give the rising wing and then the cab their own tilt. Following the
    # body socket here would put suspension travel into the horizon.
    let level=1.82-0.29*(1-phase(screen,24,49))+2.00*lift+3.05*push+
      1.14*pulse(screen,34,69,88)+0.74*pulse(screen,92,121,149)
    let lead=0.62-1.51*(1-phase(screen,57,87))+0.75*plant-0.83*lift
    (worldPoint(x+radius*sin(angle),4.52+m.rise,road+radius*cos(angle)),
     worldPoint(x+1.41*plant,level,road+lead),rail.frame.mm)
  of wideMaster:
    # One 35 mm lens. Let the truck catch the tracking car. Keep the rail independent
    # of suspension travel as the hand plants and the weight crosses the feet.
    let approach=phase(screen,-15,story.brace.frame.float32)
    let rise=phase(screen,82,139)
    let stride=phase(screen,story.awake.frame.float32,story.finish.frame.float32)
    # Keep a side view of the closing distance. Let the nose turn
    # through the lens while the tracking car coasts past the strike.
    let flank=0.165*pulse(screen,35,81,107)
    let arc=flank-0.655*pulse(screen,81,115,227)+0.89-0.08*approach-0.46*phase(screen,65,173)-0.72*phase(screen,132,311)+
             0.265*phase(screen,109,182)
    let dist=9.45+2.25*(1-phase(screen,-10,45))-0.30*pulse(screen,0,47,76)+6.56*phase(screen,63,129)+
             0.69*pulse(screen,65,103,131)+0.70*stride
    let chase=1.36*(1-phase(screen,28,69))-0.39*pulse(screen,54,73,95)
    # Let the tracking car brake ahead of the pad so its furrow reads.
    let leadStop=2.48*(1-exp(p.run/2.65))*phase(screen,62,85)
    let rail=p.run+leadStop+chase+(ankleZ+reachStep[2])*phase(screen,95,153)+0.62*stride
    let eyeY=2.04-1.17*approach+0.48*pulse(screen,74,110,158)+0.52*stride
    let lead=1.05*approach+0.52*pulse(screen,66,91,115)-1.61*phase(screen,96,148)+
             0.56*phase(screen,190,271)
    let aimY=1.62+2.17*rise+0.23*pulse(screen,112,124,139)-0.08*pulse(screen,64,91,111)+0.06*stride
    (worldPoint(sin(arc)*dist,eyeY,cos(arc)*dist+rail),
      worldPoint(lead,aimY,rail+0.48+0.36*stride),35'f32)
  of tracking:
    let liftStart=beats.brace.frame.float32
    let span=(beats.upright.frame-beats.brace.frame).float32
    let dolly=67+62*(screen-liftStart)/span
    let u=phase(dolly,65,139)
    let rise=phase(f,73,116)
    # One fixed lens. Track along the flank, dip toward the near wheel,
    # then back out to make room for the arm and the rising cab.
    let approach=phase(screen,-12,liftStart+4)
    let brake=beats.brake.frame.float32
    let dip=pulse(screen,-9,brake+3,liftStart+9)
    let arc=0.869-0.019*approach-0.52*u
    let dist=9.15-0.95*dip+rise*5.61+1.12*pulse(f,67,94,117)
    let lead=1.10*approach+0.48*pulse(dolly,67,81,94)-1.83*phase(dolly,85,118)
    let height=0.82+1.17*(1-approach)-0.35*dip+quake+1.27*pulse(dolly,78,97,126)
    let aim=1.53-0.077*dip+2.44*rise-0.62*pulse(f,67,85,106)
    # Dolly past the planted toes on the edit clock. The chassis can fall
    # back onto its heels without dragging the camera with it.
    let rail=z*(1-phase(f,79,90))+ankleZ*phase(dolly,86,130)
    (worldPoint(sin(arc)*dist,height,cos(arc)*dist+rail),worldPoint(lead,aim,z+0.43),35'f32)
  of visor:
    let u=(screen-beats.upright.frame.float32)/(beats.awake.frame-beats.upright.frame).float32
    (worldPoint(-2.08+3.39*u,5.78+1.28*u,c[2]+5.25-0.94*u),
      worldPoint(head[0],head[1]-0.013,head[2]),65'f32)
  of shift:
    let u=(screen-beats.awake.frame.float32)/(beats.step.frame-beats.awake.frame).float32
    (worldPoint(-1.3+u*2.8,1.35+u*0.64,z+14.96-u*0.34),
      worldPoint(-0.32,3.95,z),36'f32)
  of foot:
    let u=(screen-beats.step.frame.float32)/(beats.stride.frame-beats.step.frame).float32
    (worldPoint(5.47,0.52+0.22*u,z+4.98),worldPoint(0.48,1.06,z+0.57+0.60*u),48'f32)
  of hero:
    let u=(screen-beats.stride.frame.float32)/(beats.finish.frame-beats.stride.frame).float32
    let arc= -0.625+0.41*u
    let dist=15.89-0.027*u
    (worldPoint(sin(arc)*dist,0.68+quake+0.815*u,z+cos(arc)*dist),
      worldPoint(0,4.03,z),39'f32)
