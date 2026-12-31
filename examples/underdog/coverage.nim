## Seven long shots. Each one travels to wherever the next thing is best seen from: the
## road, its shoulder, level with his eyes, a crane. The camera stays on
## the east side, so up the avenue is always screen left. When they change ends it is
## because we watched one of them go past the other. Whenever the small one changes
## shape the camera is close to it, moves with it, and keeps him in the same picture.
import std/math
import sculpt/[compose,brawl,ragdoll,wreckage,fightcam]
import ./[takes,sequence]

type CameraCue* = tuple[eye,aim:Vec3,mm:float32]

func u(t,a,b:float32):float32=smoothstep(a,b,t)
proc follow(m:Bout,t:float32,share:float32,late=0.09'f32):Vec3 =
  ## A point between the two machines, smoothed like a heavy fluid head.
  let last=m.past(m.cuts.high)-1e-3'f32
  var weight=0'f32
  for i in 0..6:
    let s=clamp(t-late*(i.float32-1.5)*0.6,0'f32,last)
    let w=exp(-0.3'f32*(i.float32-1.5)*(i.float32-1.5))
    result=result+(m.centre(false,s)*(1-share)+m.centre(true,s)*share)*w
    weight+=w
  result=result*(1/weight)

proc paced(m:Bout,t:float32):float32 =
  ## The moves below are written against the first cut's clock. In traffic the small one is
  ## back on its wheels and at his leg sooner, and the camera has to be there when it is.
  when defined(busy):
    let beats=[(16.04'f32,m.fold),(17.82'f32,m.folded),(20.37'f32,m.strike2),(20.87'f32,m.clear)]
    if t<=beats[0][1]:return t
    for i in 1..beats.high:
      let (a,b)=(beats[i-1],beats[i])
      if t<b[1]:return lerp(a[0],b[0],(t-a[1])/(b[1]-a[1]))
    t+beats[^1][0]-beats[^1][1]
  else:t

proc facing(eye:Vec3,heading,rise:float32):Vec3 =
  ## What a head on `eye` points at: 0 is down the avenue, 90 across it, 180 back up it.
  let h=heading*PI.float32/180
  eye+vec3(-sin(h),rise,-cos(h))*10'f32

proc planned(shot:FightView,t:float32,m:Bout,sway:var float32):CameraCue =
  ## Where the shot wants the camera, before anybody has to carry it.
  sway=0.05
  var steady=0'f32
  let w=m.paced(t) # The clock the later moves run on.
  let f=t-contact # Seconds since the solver took both. The later beats run on this.
  case shot
  of over:
    # From behind his heels, with it coming between them, up his back as his fists rise, and
    # over his shoulder to look straight down on them hitting nothing.
    const eye=line(mark(0,0.6,0.8,14.6,rest),mark(0.75,0.7,1.0,13.9),mark(1.75,5.2,7.6,12.2),mark(2.45,7.6,11.8,9.6),mark(3.2,8.0,12.4,9.2,rest))
    const aim=line(mark(0,0.05,3.2,4,rest),mark(0.75,0,2.6,-2),mark(1.75,0,5.6,3.2),mark(2.45,0,1.6,0.4),mark(2.75,0,0.9,3.6),mark(3.15,0,0.7,11.5,rest))
    result=(eye.at(t),aim.at(t),lerp(26,21,u(t,1.0,2.4)))
    sway=0.03
  of opens:
    # Close enough to see the panels go, then up with it to its own height as it stands.
    # He is what it is turning round to look at.
    let k=u(t,brakeAt+0.25,halt+0.1)
    let z=avenue(t)
    result=(vec3(4.0+1.8*k,1.2+3.4*k,z+4.4+3.0*k),vec3(0.2,lerp(0.8,3.1,k),z-0.4*k),lerp(24,26,k))
    sway=0.05
  of beneath:
    # Running with it over its shoulder, at something twice its height. Down on the road
    # beside it as his fist goes over, up to see the arc its claws cut behind him, and in
    # low at its back as it sets off.
    const eye=line(mark(4.9,2.8,3.0,7.4,rest),mark(6.0,3.8,2.3,6.4),mark(6.6,5.6,0.0,2.6),mark(7.1,6.0,-0.2,-1.6),mark(7.65,6.2,1.8,-5.2),mark(8.35,5.6,4.6,-6.8),mark(9.5,4.6,-0.4,-7.8,rest))
    const look=line(mark(4.9,0.42,1.1,23,rest),mark(6.2,0.50,0.8,22),mark(6.8,0.62,0.5,22),mark(7.6,0.80,0.3,24),mark(8.4,0.86,0,25),mark(9.5,0.72,0.6,26,rest))
    let k=look.at(t)
    result=(m.follow(t,1,0.03)+eye.at(t),m.follow(t,k[0],0.05)+vec3(0,k[1],0),k[2])
    when defined(busy):
      # One tracking shot, low and wide. From behind its shoulder, where the road between them
      # can be read, out to the kerb and along beside it. We are square to the two of them in the
      # mouth of the side street as it goes under his fist, far enough off to hold him whole.
      # Then on round behind it, where we stop for good. It stands on the right, he is beyond
      # it, and the cab comes over the road at us and out past the left.
      # There is no cut from its standing up: the camera is already there, and goes with it.
      # Half a turn is a lot. It is taken at one even rate all the way, 47 degrees a second,
      # on the smoothest path that never lets either of them out of the picture.
      const rail=line(mark(4.5,5.8,4.6,44.6,rest),mark(5.1,7.0,4.2,43.2),mark(5.5,8.6,3.6,39.6),mark(5.9,10.4,2.8,33.3),mark(6.3,11.7,2.0,25.9),mark(6.7,12.1,1.6,18.5),mark(7.1,12.0,1.5,11.1),mark(7.5,11.2,1.7,3.9),mark(7.9,9.0,2.2,-2.7),mark(8.3,6.4,2.7,-8.0),mark(8.5,5.4,2.9,-9.6),mark(8.8,4.9,3.0,-10.4,rest))
      const head=line(mark(4.5,35.5,-0.15,26,rest),mark(5.1,35,-0.13,24.5),mark(5.5,40,-0.08,23),mark(5.9,49,0.0,22),mark(6.3,62,0.08,22),mark(6.7,80,0.12,22),mark(7.1,98,0.12,22),mark(7.5,117,0.10,22),mark(7.9,136,0.05,22.4),mark(8.3,155,0,23.2),mark(8.5,164,-0.02,23.7),mark(8.8,169,-0.03,24,rest))
      steady=u(t,7.5,8.8)
      let turn=head.at(t)
      let at=rail.at(t)
      result=(at,at.facing(turn[0],turn[1]),turn[2])
    sway=lerp(0.075'f32,0.03'f32,steady)
  of ride:
    # Off the ground with it, up to his shoulders, and all the way round the two of them
    # level with his head while it hammers, until he has it by the arm.
    const ring=line(mark(9.4,10.8,1.4,90,rest),mark(10.05,11.0,2.0,104),mark(10.9,12.0,7.4,118),mark(12.2,10.6,9.0,100),mark(13.3,10.0,9.4,70),mark(14.15,11.5,6.8,50,rest))
    const look=line(mark(9.4,0.82,0.3,24,rest),mark(10.9,0.56,0.4,23),mark(12.2,0.60,0.7,27),mark(13.3,0.60,0.7,27),mark(14.15,0.5,0.6,25,rest))
    let k=look.at(t)
    let r=ring.at(t)
    result=(m.follow(t,0.5,0.15).around(r[0],r[1],r[2]),m.follow(t,k[0],0.05)+vec3(0,k[1],0),k[2])
    when defined(busy):
      # We cut on the push. Square to the jump and low, on one lens, with the road it leaves on
      # the right and him on the left, drifting along with it. When it has landed we go up to them.
      let near=u(t,10.75,12.1)
      let over=2.6'f32*u(t,9.6,10.9)
      result.eye=lerp(vec3(14.2,1.3,6.9+over),result.eye,near)
      result.aim=lerp(vec3(0.5,4.2,8.0+over),result.aim,near)
      result.mm=lerp(20'f32,result.mm,near)
    sway=0.06
  of thrown:
    # From up the road, so it is thrown at us. We run from it, it comes down beside us, and
    # what drops on to its wheels is a car.
    const eye=line(mark(14.0,5.6,3.0,38,rest),mark(14.9,5.6,2.6,44),mark(15.5,5.4,2.0,53),mark(16.1,2.9,1.4,59.6),mark(16.9,1.2,1.2,65.2),mark(17.4,0.9,1.2,69.2),mark(17.95,1.4,1.7,70.6,rest))
    const look=line(mark(14.0,0.45,0.4,28,rest),mark(15.2,0.80,0.2,25),mark(16.1,0.93,0.1,23),mark(16.9,0.90,0.2,23),mark(17.95,0.88,0.2,24,rest))
    # The same shot goes on. Down to the back tyre as it bites, up out of the smoke to see
    # how far off he is, then on the road behind it, flat out, and through his leg.
    # In traffic there is a car stopped behind him, and the camera goes over its roof.
    const over=when defined(busy):1.9'f32 else:0'f32
    # There we stay behind it. Without one, we draw level.
    const level=when defined(busy):0'f32 else:1'f32
    const chase=line(mark(17.4,5.3,0.7,5.6,rest),mark(17.95,5.2,0.5,5.5),mark(18.35,4.7,0.6,6.0),mark(18.85,3.8,2.5,8.0),mark(19.35,3.4,1.2,7.6),mark(19.9,3.6-0.2*(1-level),0.1+over*0.55,6.2+1.2*(1-level)),mark(20.4,4.6-1.2*(1-level),0.1+over,4.2+3.2*(1-level)),mark(21.15,6.4-3*(1-level),0.3,1.8+5.6*(1-level),rest))
    const ahead=line(mark(17.4,0.94,0,24,rest),mark(18.35,0.92,0,23.5),mark(18.9,0.80,0.3,24),mark(19.5,0.72,0.4,22),mark(20.4,0.62,0.6,21),mark(21.15,0.66,0.4,21,rest))
    let on=u(w,17.45,18.35)
    let k=look.at(w)*(1-on)+ahead.at(w)*on
    let along=m.follow(t,1,0.03)+chase.at(w)
    result=(lerp(eye.at(w),along,on),m.follow(t,k[0],0.05)+vec3(0,k[1],0),k[2])
    when defined(busy):
      # It catches the van and swings round it. We run backwards in front of them, so that both
      # of them, its hands and him down the street are in one picture, up a little as they
      # come round, then out to the side and down to its wheels as they take the road.
      let s=t-m.fold
      let own=u(s,-1.0,-0.25)*(1-u(t,m.folded-0.1,m.folded+0.55))
      if own>0:
        const beside=line(mark(-1.0,7.4,1.4,15,rest),mark(-0.1,5.6,1.2,10.6),mark(0.45,2.6,1.5,9.4),mark(1.0,0.9,2.1,9.2),mark(1.5,3.2,1.4,7.4),mark(2.0,5.2,0.5,5.5,rest))
        let van=m.carAt(m.street.cars[m.street.named("van")],t).translationPart
        let with=0.48'f32*u(s,-0.6,0.1)*(1-u(t,m.swing.letGo,m.swing.letGo+0.7))
        let mid=m.follow(t,1,0.03)
        result.eye=lerp(result.eye,mid+beside.at(s),own)
        result.aim=lerp(result.aim,lerp(mid,van,with)+vec3(0,0.6,0),own)
        result.mm=lerp(result.mm,lerp(25'f32,27'f32,u(s,0.4,1.4)),own)
    sway=0.055
  of last:
    # It slides at us and opens. Round with it as it stands and turns, then back down the road
    # until he is lying in front of us and it is up there against the sun. Keep going back
    # on a longer and longer lens: he stays the size he is, and it grows over him.
    const eye=line(mark(21.1,12.6,1.5,-6.5,rest),mark(21.8,14.2,1.9,-1.5),mark(22.4,13.8,2.6,6.5),mark(23.2,12.4,3.0,18),mark(24.1,10.8,2.6,31),mark(25.0,9.6,2.2,37.5),mark(26.2,9.0,2.3,43),mark(27.5,8.6,2.4,47,rest))
    const look=line(mark(21.1,0.95,0.2,21,rest),mark(22.3,0.97,0.4,24),mark(23.2,0.92,0.3,25),mark(24.1,0.74,0.2,25),mark(25.0,0.60,0.5,28),mark(26.2,0.60,0.6,40),mark(27.5,0.62,0.6,54,rest))
    let k=look.at(w)
    result=(eye.at(w),m.follow(t,k[0],0.10)+vec3(0,k[1],0),k[2])
    when defined(busy):
      # We stand at the corner, square to it, and turn our head with it as it comes out from
      # under him, slides, opens and gets up, with him behind it on the left. The same even turn
      # goes on into one slow move round and down, until his face is in front of us with the
      # other one standing behind him, and we stay there while it looks at him.
      const rail=line(mark(20.40,20.3,1.5,14.8,rest),mark(20.85,20.3,1.5,14.5),mark(21.30,20.2,1.5,13.9),mark(21.74,19.9,1.5,13.9),mark(22.19,19.2,1.5,15.1),mark(22.64,18.2,1.5,17.4),mark(23.09,17.0,1.5,20.3),mark(23.54,15.6,1.5,23.7),mark(23.98,14.0,1.5,27.2),mark(24.43,12.3,1.4,30.5),mark(24.88,10.6,1.3,33.3),mark(25.33,8.8,1.1,35.4),mark(26.00,6.9,1.0,36.6,rest))
      const head=line(mark(20.40,121,0.030,22,rest),mark(20.85,118,0.043,22),mark(21.30,106,0.057,22),mark(21.74,90,0.090,22),mark(22.19,74,0.129,22),mark(22.64,59,0.132,22),mark(23.09,45,0.135,22),mark(23.54,32,0.137,22.3),mark(23.98,24,0.140,22.9),mark(24.43,20,0.153,23.9),mark(24.88,19,0.166,25.2),mark(25.33,19,0.180,26.3),mark(26.00,19,0.200,27,rest))
      let turn=head.at(t)
      let at=rail.at(t)
      result=(at,at.facing(turn[0],turn[1]),turn[2])
    sway=0.035
  of leaves:
    # The other side of it, close, with him lying behind. It folds up in front of us, backs
    # off, whips its nose round past us, and we step out behind it to watch it go, with his leg lying there.
    const eye=line(mark(28.0,13.2,2.6,-6.2,rest),mark(28.9,12.8,1.8,-5.9),mark(29.5,12.2,1.3,-4.0),mark(30.4,12.7,1.1,-2.9),mark(31.4,11.7,1.1,-2.7),mark(32.2,9.9,1.1,-2.4),mark(33.0,7.6,1.1,-1.9),mark(34.7,6.0,1.1,-1.8,rest))
    const look=line(mark(28.0,0.95,0.3,23,rest),mark(29.3,0.96,0.2,29),mark(30.3,1.0,0.2,26),mark(31.2,1.0,0.2,33),mark(32.2,1.0,0.3,34),mark(34.7,1.0,0.6,46,rest))
    let k=look.at(w)
    result=(eye.at(w),m.follow(t,k[0],0.04)+vec3(0,k[1],0),k[2])
    when defined(busy):
      # Off the end of that move and in again from the corner, square to it and eight metres
      # off, and we do not leave it. It springs across in front of us, lands a car, backs round
      # in its own smoke and goes away up the road.
      result=(vec3(17.5,1.5,14),m.centre(true,t)+vec3(0,0.35,0),lerp(24'f32,28'f32,u(t,31.6,34.4)))
    sway=0.045

when defined(busy):
  const cuts=(proc():seq[float32] = # Shots that run on from each other are one, however it is scored.
    for r in timeline.shotRanges:
      if r.angle!=FightView.beneath:result.add r.first.frame.float32/24
    result.add timeline.actionEnd.frame.float32/24)()
  proc carried(t:float32,m:Bout,sway:var float32):CameraCue =
    ## The same heavy head on every shot. What it does is the plan over the third of a second
    ## either side, so it starts, stops and turns round without a jerk, and never late. At a
    ## cut the time either side runs out, and it is where the plan says.
    var (first,past)=(cuts[0],cuts[^1])
    for i in 1..cuts.high:
      if t<cuts[i]:
        (first,past)=(cuts[i-1],cuts[i])
        break
    const steps=6
    let reach=0.42'f32
    var weight=0'f32
    var look=vec3(0,0,0)
    for k in -steps..steps:
      let s=clamp(t+reach*k.float32/steps.float32,first,past-0.001'f32)
      let w=exp(-2.2'f32*(k*k).float32/(steps*steps).float32)
      var own:float32
      let c=timeline.actionAt(Tick(int64(s*48000))).angle.planned(s,m,own)
      result.eye=result.eye+c.eye*w
      look=look+(c.aim-c.eye)*w
      result.mm+=c.mm*w
      sway+=own*w
      weight+=w
    result.eye=result.eye*(1/weight)
    result.aim=result.eye+look*(1/weight)
    result.mm/=weight
    sway/=weight

proc cameraAtSource*(shot:FightView,t,screen:float32,m:Bout,hits:openArray[Flash]):CameraCue =
  var sway=0'f32
  when defined(busy):
    result=carried(t,m,sway)
    sway=min(sway,0.04'f32)
  else:result=shot.planned(t,m,sway)
  result.eye=result.eye+hand(screen,sway)
  let kick=hits.jolt(t,result.eye)
  result.eye=result.eye+kick
  result.aim=result.aim+hand(screen+3.7,sway*2.2)-kick*3.4'f32
  result.eye[1]=max(result.eye[1],0.28)
