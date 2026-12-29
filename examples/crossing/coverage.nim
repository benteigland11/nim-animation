import sculpt/compose
import ./stunt
import ../breakwater/[blocking,loose_sand]
type
  CameraCue* = tuple[eye,aim:Point[World],mm:float32]

func cameraAtSource*(shot:CityView,s:float32,rig:ContactTake):CameraCue =
  let gt=gtPoint(s)
  template lensAt(x,y,z,tx,ty,tz,focal:float32) =
    result=(worldPoint(x,y,z),worldPoint(tx,ty,tz),focal)
  case shot
  of sprint:
    let u=phase(s,-0.8,4.4)
    lensAt(gt[0]-5.6+3.4*u,2.95-2.42*u,gt[2]-10.8+5.1*u,gt[0],1.4-0.74*u,gt[2]-0.61,42)
  of intercept:
    let r=rig.poseTruck(s).pose.body.translationPart
    let u=phase(s,3.4,8.44)
    let v=phase(s,6.77,10.78)
    lensAt(4.5+8.1*u-6*v,0.83+1.44*u-1.63*v,r[2]+11.68-6.32*u+8.1*v,
      r[0]+0.47*u,1.69+2.14*v+1.10*pulse(s,5,6.54,7.29)+1.37*pulse(s,7.41,8.68,10.1),r[2]+0.77-0.6*u,29.5)
  of challenge:
    let u=phase(s,10.26,12.69)
    lensAt(6.27-0.76*u,1.37-0.24*u,gt[2]+6.7-0.66*u,0.25,1.89,gt[2]-4,27)
  of flyover:
    # Cross the street before reaching the next facade. Settle on the
    # front three-quarter of the car as its doors latch, looking back.
    let rise=phase(s,12.24,14.59)
    let swing=phase(s,14.92,17.26)
    let pick=phase(s,15.53,17.29)
    let glide=phase(s,17.21,19.61)
    let extra=if actionPace:1'f32 else:0'f32
    let x=lerp(29.5-4.4*rise+11.25*extra*(1-rise),gt[0]+4.9-2.73*glide,swing)
    let z=lerp(1.48-2.98*rise-4.82*extra*(1-rise),gt[2]-10.1+4.24*glide-3.41*extra*pulse(s,15.01,16.12,17.31),swing)
    let y=lerp(1.17+0.87*rise,1.15-0.44*glide,swing)+(4.91+1.6*extra)*pulse(s,15.03,16.22,17.71)
    let pan=pulse(s,15.24,16.23,17.45)
    let aimY=lerp(4.34+3.02*rise,gt[1]+0.28,pick)+0.58*pan
    let zoom=25.8+6.4*rise-8.8*pan+3.8*pulse(s,16.96,17.94,19.53)
    lensAt(x,y,z,lerp(0.72,gt[0]-0.72,pick),aimY,
      lerp(gt[2]*(0.42+0.035*extra),gt[2]+1.1,phase(s,15.1,17.21)),zoom)
  of pivot:
    let run=escapeAt(s)
    let truck= -run.distance-1.62
    let u=phase(s,19.39,25.6)
    let h=phase(s,19.76,21.02)
    lensAt(7.26+5.34*pulse(s,19.39,21.61,25.6)-2.9*u,1.22+1.62*pulse(s,19.45,21.22,24.41)-0.62*u,
      truck-10.76+4.16*pulse(s,19.44,21.65,24.81),0.25-run.offset,
      3.98-2.22*h+0.72*pulse(s,20.1,21.22,23.5),truck,28.5)
  of pursuitShot:
    let u=phase(s,24.47,28.31)
    let run=escapeAt(s)
    lensAt(-8.92+6.33*u,1.27+9.76*u,-run.distance+6.58+18.4*u,0.32-run.offset,1.66,-run.distance-2.82-u*7,32)


func frameAt*(shot:CityView,t:Tick,rig:ContactTake):CameraCue =
  shot.cameraAtSource(timeline.sourceSeconds(t),rig)
