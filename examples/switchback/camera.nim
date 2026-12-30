import std/math
import ./rig
func camera*(t:float32):tuple[eye,aim:Point[World],mm:float32]=
  let b=stance(t)
  let outtake=ph(t,7.87,11.69)
  let run=ph(t,2.67,5.43)
  let angle=(141-115*ph(t,-0.85,3.57)-17*ph(t,3.38,5.68)-38*ph(t,5.86,9.33)+49*ph(t,9.5,11.75))*PI.float32/180
  let distance=6.85+0.46*cos(t*2)+2.17*run-6.23*outtake-0.69*b.press
  let p=frame(t)
  let eye=p.pointOn(distance*sin(angle),1.61-0.83*ph(t,0,2.8)+0.72*wave(t,3.45,5.25,6.88)+0.46*b.press+3.08*outtake,distance*cos(angle))
  let target=lerp(vec3(0.41*b.press,0.63+0.24*wave(t,3.59,4.52,5.51)+0.7*b.reach+0.726*b.rise-0.46*b.press,0),b.head.translationPart+vec3(0,0.043,0),outtake)
  let aim=p.apply(localPoint(target[0],target[1],target[2])).rawVec3
  (Point[World](eye),Point[World](aim),37'f32-5*run+12*outtake)
