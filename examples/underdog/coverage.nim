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

proc cameraAtSource*(shot:FightView,t,screen:float32,m:Bout,hits:openArray[Flash]):CameraCue =
  var sway=0.05'f32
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
      # He rips the cab out of the road and slings it. We drop back and down as it goes up, so
      # it comes over the small one at us, hits the road ahead and slides by on our left.
      const back=line(mark(7.5,6.4,3.6,-7.4,rest),mark(8.3,5.6,3.4,-8.8),mark(8.9,4.6,2.0,-10.4),mark(9.45,4.0,1.2,-11.2),mark(9.85,4.1,1.3,-10.4),mark(10.25,4.6,3.2,-6.4,rest))
      const heed=line(mark(7.5,0,0,0,rest),mark(8.1,0.50,0,0),mark(8.8,0.55,0,0),mark(9.4,0.52,0,0),mark(9.75,0.40,0,0),mark(10.15,0,0,0,rest))
      let own=u(t,7.5,8.3)
      let cab=m.carAt(m.street.cars[m.street.named("cab")],t).translationPart
      result.eye=lerp(result.eye,back.at(t),own)
      let here=result.eye
      result.aim=here+unit(lerp(unit(result.aim-here),unit(cab-here),heed.at(t)[0]))*14'f32
      result.mm=lerp(k[2],lerp(28'f32,22'f32,u(t,8.8,9.5)),own*(1-u(t,9.9,10.2)))
    sway=0.075
  of ride:
    # Off the ground with it, up to his shoulders, and all the way round the two of them
    # level with his head while it hammers, until he has it by the arm.
    const ring=line(mark(9.4,10.8,1.4,90,rest),mark(10.05,11.0,2.0,104),mark(10.9,12.0,7.4,118),mark(12.2,10.6,9.0,100),mark(13.3,10.0,9.4,70),mark(14.15,11.5,6.8,50,rest))
    const look=line(mark(9.4,0.82,0.3,24,rest),mark(10.9,0.56,0.4,23),mark(12.2,0.60,0.7,27),mark(13.3,0.60,0.7,27),mark(14.15,0.5,0.6,25,rest))
    let k=look.at(t)
    let r=ring.at(t)
    result=(m.follow(t,0.5,0.15).around(r[0],r[1],r[2]),m.follow(t,k[0],0.05)+vec3(0,k[1],0),k[2])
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
    const chase=line(mark(17.4,5.3,0.7,5.6,rest),mark(17.95,5.2,0.5,5.5),mark(18.35,4.7,0.6,6.0),mark(18.85,3.8,2.5,8.0),mark(19.35,3.4,1.2,7.6),mark(19.9,3.6,0.1+over*0.55,6.2),mark(20.4,4.6,0.1+over,4.2),mark(21.15,6.4,0.3,1.8,rest))
    const ahead=line(mark(17.4,0.94,0,24,rest),mark(18.35,0.92,0,23.5),mark(18.9,0.80,0.3,24),mark(19.5,0.72,0.4,22),mark(20.4,0.62,0.6,21),mark(21.15,0.66,0.4,21,rest))
    let on=u(w,17.45,18.35)
    let k=look.at(w)*(1-on)+ahead.at(w)*on
    let along=m.follow(t,1,0.03)+chase.at(w)
    result=(lerp(eye.at(w),along,on),m.follow(t,k[0],0.05)+vec3(0,k[1],0),k[2])
    sway=0.055
  of last:
    # It slides at us and opens. Round with it as it stands and turns, then back down the road
    # until he is lying in front of us and it is up there against the sun. Keep going back
    # on a longer and longer lens: he stays the size he is, and it grows over him.
    const eye=line(mark(21.1,12.6,1.5,-6.5,rest),mark(21.8,14.2,1.9,-1.5),mark(22.4,13.8,2.6,6.5),mark(23.2,12.4,3.0,18),mark(24.1,10.8,2.6,31),mark(25.0,9.6,2.2,37.5),mark(26.2,9.0,2.3,43),mark(27.5,8.6,2.4,47,rest))
    const look=line(mark(21.1,0.95,0.2,21,rest),mark(22.3,0.97,0.4,24),mark(23.2,0.92,0.3,25),mark(24.1,0.74,0.2,25),mark(25.0,0.60,0.5,28),mark(26.2,0.60,0.6,40),mark(27.5,0.62,0.6,54,rest))
    let k=look.at(w)
    result=(eye.at(w),m.follow(t,k[0],0.10)+vec3(0,k[1],0),k[2])
    sway=0.035
  of leaves:
    # The other side of it, close, with him lying behind. It folds up in front of us, backs
    # off, whips its nose round past us, and we step out behind it to watch it go, with his leg lying there.
    const eye=line(mark(28.0,13.2,2.6,-6.2,rest),mark(28.9,12.8,1.8,-5.9),mark(29.5,12.2,1.3,-4.0),mark(30.4,12.7,1.1,-2.9),mark(31.4,11.7,1.1,-2.7),mark(32.2,9.9,1.1,-2.4),mark(33.0,7.6,1.1,-1.9),mark(34.7,6.0,1.1,-1.8,rest))
    const look=line(mark(28.0,0.95,0.3,23,rest),mark(29.3,0.96,0.2,29),mark(30.3,1.0,0.2,26),mark(31.2,1.0,0.2,33),mark(32.2,1.0,0.3,34),mark(34.7,1.0,0.6,46,rest))
    let k=look.at(w)
    result=(eye.at(w),m.follow(t,k[0],0.04)+vec3(0,k[1],0),k[2])
    sway=0.045
  result.eye=result.eye+hand(screen,sway)
  let kick=hits.jolt(t,result.eye)
  result.eye=result.eye+kick
  result.aim=result.aim+hand(screen+3.7,sway*2.2)-kick*3.4'f32
  result.eye[1]=max(result.eye[1],0.28)
