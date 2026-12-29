## The routes share a clock, never a pivot. Author one side and reflect
## its local rail and angles, then score the opposite side independently.
import sculpt/socketrail
import ./blocking
export blocking

func route(s:float32,beats:array[4,int],stopAt:float32,points:openArray[Vec3],a,b,c:Vec3,turn=0.54'f32):SocketRail =
  let start=beats[0].float32/24
  let stop=beats[3].float32/24
  var knots:seq[Point[Local]]
  for p in points:knots.add localPoint(p[0]*s,p[1],p[2])
  func angles(v:Vec3):Vec3=vec3(v[0],v[1]*s,v[2]*s)
  socketRail(start,stop,knots,track(cue(seconds(start),angles(a)),
    cue(seconds(start+(stop-start)*turn),angles(b)),cue(seconds(stop),angles(c)))).indexedFeed(beats[1].float32/24,beats[2].float32/24,stopAt)

type Routes = object
  lamp,glass,hatch,tank:SocketRail

func paths(side:RigSide):Routes =
  let s=side.signOf
  template beats(near,far:array[4,int]):array[4,int] =
    if side==port:far else:near
  # The near lamp pulls clear of the grille, goes around the wheel, then
  # banks into the receiving cradle. The far windshield leads the counterturn.
  result.lamp=route(s,beats([68,75,79,86],[84,91,94,101]),0.48,[
    vec3(1.474,-0.166,1.51),vec3(1.94,-0.16,1.72),vec3(2.57,0.11,1.83),
    vec3(2.99,0.77,1.49),vec3(2.62,0.58,1.17),vec3(2.53,0.37,1.06)],
    vec3(0,14,0),vec3(-23,37,-32),vec3(4,9,-73),0.41)
  result.glass=route(s,beats([96,103,108,115],[79,85,89,97]),0.46,[
    vec3(0.696,0.619,0.815),vec3(0.76,0.89,1.19),vec3(1.27,1.17,1.46),
    vec3(1.37,0.89,1.55),vec3(0.895,0.544,1.367)],
    vec3(-21,8,0),vec3(-36,41,51),vec3(-8,17,24))
  result.hatch=route(s,beats([86,92,98,104],[108,112,117,124]),0.42,[
    vec3(1.245,0.372,0.167),vec3(1.776,0.092,0.52),vec3(2.034,-0.824,0.526),
    vec3(1.765,-1.284,0.33),vec3(1.484,-1.14,0.805)],
    vec3(0,90,0),vec3(23,48,39),vec3(-7,23,-18))
  result.tank=route(s,beats([92,98,103,110],[71,77,81,88]),0.54,[
    vec3(0,0.623,0),vec3(0.136,0.85,0.03),vec3(0.426,0.922,0.074),
    vec3(0.607,0.676,0.137),vec3(0.667,0.626,0.089)],
    vec3(0,0,0),vec3(0,19,-44),vec3(0,0,-90))

const choreography=[paths(port),paths(starboard)]

type Conversion* = object
  lamp*,glass*,hatch*,tank*:Carriage

func conversion*(f:float32,side:RigSide):Conversion =
  let r=choreography[ord(side)]
  let s=side.signOf
  let t=seconds(f/24)
  let unlock=phase(f,57,81)
  result.lamp=r.lamp.carriageAt(t,vec3(s*(unlock-1)*0.248,0,0),shoulderOffset(f,side))
  result.glass=r.glass.carriageAt(t)
  result.hatch=r.hatch.carriageAt(t)
  result.tank=r.tank.carriageAt(t)

# Compile the director's frame counts into ordinary Sculpt tracks.
template cascade(n,first,open,hold,close,lag:static[int]):untyped =
  pawlBank(n,seconds(first/24),seconds(open/24),seconds(hold/24),seconds(close/24),seconds(lag/24))

const
  canopy* = [cascade(6,74,5,8,3,1),cascade(6,90,4,4,3,1)]
  cuffs* = [cascade(8,104,5,6,3,1),cascade(8,96,4,6,3,1)]
  gills* = [cascade(5,135,4,1,2,1),cascade(5,143,3,2,2,1)]

func flap*(stroke:PawlStroke,f:float32):float32=stroke.opening(seconds(f/24))
func latched*(stroke:PawlStroke,a,b:float32):bool=stroke.lockedBetween(seconds(a/24),seconds(b/24))
