## Few shots, held long, each one there to show the next thing that happens. The
## camera stays on the east pavement, so the GT always comes from the left and
## Breakwater always stands on the right. It moves when the machines do, a beat late.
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

proc cameraAtSource*(shot:FightView,t,screen:float32,m:Bout,hits:openArray[Flash]):CameraCue =
  let gt=m.follow(t,1,0.05)
  let bw=m.follow(t,0)
  var sway=0.05'f32
  case shot
  of waiting:
    # Behind his heels. Who, where, and what is coming.
    # Then the lens snaps through his legs onto the car.
    let k=u(t,0,1.3)
    let eye=vec3(0.42-0.2*k,0.75+0.1*k,-21.0+1.6*k)
    let car=m.centre(true,t)+vec3(0,0.25,0)
    result=(eye,lerp(vec3(0.05,2.75-0.35*k,0),car,u(t,0.38,0.72)),crashZoom(t,0.38,0.74,40,125))
    sway=0.03
  of charge:
    # Alongside from the car to the hit. The camera car brakes late and lets it go by,
    # and there he is.
    let lead=lerp(1.2,5.6,u(t,2.9,4.1))
    let z=max(gt[2]+lerp(3.4,lead,u(t,1.1,2.4)),2.4'f32)
    let x=lerp(6.4,9.6,u(t,3.0,4.3))
    let pair=m.follow(t,0.45)+vec3(0,0.7,0)
    result=(vec3(x,1.05,z),lerp(gt+vec3(0,0.45,-1.0),pair,u(t,3.45,4.25)),lerp(24,27,u(t,3.2,4.2)))
    sway=0.06
  of clinch:
    # In close for the hammer. The shove sends it past the lens, and the lens goes along.
    let go=u(t,6.25,7.7)
    result=(vec3(8.8+1.2*go,1.15-0.35*go,-6.2+7.2*go),m.follow(t,lerp(0.45,0.62,go))+vec3(0,lerp(0.7,0.35,go),0),lerp(27,27,go))
    sway=0.075
  of answer:
    # Down on the road behind the GT. It gets up into the frame, and he fills the rest.
    let k=u(t,7.8,10.8)
    result=(vec3(8.6+1.3*k,0.6+0.4*k,6.9-1.6*k),m.follow(t,0.42)+vec3(0,0.75,0),lerp(30,33,k))
    sway=0.055
  of reel:
    # Square on for the haymaker, then a slow walk round with him.
    let k=u(t,12.2,15.2)
    result=(vec3(13.0-0.6*k,1.0,-1.0+3.8*k),m.follow(t,lerp(0.4,0.5,k),0.14)+vec3(0,0.6,0),lerp(29,31,k))
    sway=0.06
  of sentence:
    # At his knee, looking up at two fists, and down with them.
    let k=u(t,16.0,16.9)
    result=(vec3(10.4,0.42,0.9+0.5*k),m.follow(t,0.42)+vec3(0,1.5-1.1*k,0),24'f32)
    sway=0.045
  of aftermath:
    let k=u(t,17.0,20.8)
    result=(vec3(16.6-1.4*k,0.7+0.6*k,1.5+1.8*k),m.follow(t,0.5,0.2)+vec3(0,0.9+0.3*k,0),29'f32)
    sway=0.035
  result.eye=result.eye+hand(screen,sway)
  let kick=hits.jolt(t,result.eye)
  result.eye=result.eye+kick
  # A shaken tripod tilts more than it travels.
  result.aim=result.aim+hand(screen+3.7,sway*2.2)-kick*3.4'f32
  result.eye[1]=max(result.eye[1],0.28)
