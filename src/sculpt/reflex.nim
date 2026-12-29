## Low-amplitude facial activity sampled directly on the 48 kHz scene clock.
## All timing and distances here are art-direction defaults, not clinical data.
import std/math
import ./motion
export api

type
  FaceRhythm* = object
    seed:uint32
    eyes,mouth:float32
  Reflex* = object
    yawDeg*,pitchDeg*:float32
    lid*,squeeze*:array[2,float32]  ## Anatomical right (-X), then left (+X).
    pull*:array[2,float32]
    press*:float32

func faceRhythm*(seed=0'u32,eyes=1'f32,mouth=1'f32):FaceRhythm =
  ## Seed zero derives timing from the cast identity. A fixed nonzero seed
  ## preserves timing across re-sculpts or separates identical twins.
  if not (eyes>=0 and eyes<=2 and mouth>=0 and mouth<=2):
    raise newException(ValueError,"Expected eye and mouth activity in 0..2")
  FaceRhythm(seed:seed,eyes:eyes,mouth:mouth)

func faceKey*(points:openArray[Vec3]):uint32 =
  ## Read only neutral landmarks. Neither object addresses nor scene order
  ## participate, so a cut to another camera preserves the performance.
  result=2166136261'u32
  for i in countup(0,points.high,max(1,points.len div 47)):
    for v in points[i]:
      result=(result xor cast[uint32](v))*16777619'u32

func phase(t:Tick,period:int64,seed:uint32):tuple[event,prior:Variation,u:float32] =
  # Euclidean division also covers negative shutter ticks and long takes.
  var index=int64(t) div period
  var offset=int64(t) mod period
  if offset<0:
    dec index
    offset+=period
  let id=uint32(index and 0xffffffff'i64)
  (variation(seed,int(id)),variation(seed,int(id-1'u32)),offset.float32/period.float32)

func pulse(u,start,rise,hold,fall:float32):float32 =
  ease(start,start+rise,u)-ease(start+rise+hold,start+rise+hold+fall,u)

func reflexAt*(rhythm:FaceRhythm,t:Tick,identity:uint32):Reflex =
  ## A new fixation is shared by both eyes. The second, smaller correction
  ## dies away before the next event. No independent pupil jitter.
  let key=if rhythm.seed==0:identity else:rhythm.seed
  let actor=variation(key,0)
  let (fix,prev,x)=phase(t,int64(actor.draw(0,21800,32400)),key xor 813'u32)
  let onset=fix.draw(0,0.07,0.59)
  let take=ease(onset,onset+0.122,x)+0.13*pulse(x,onset+0.062,0.063,0.018,0.185)
  let (slow,last,y)=phase(t,57713,key xor 2127'u32)
  let drift=ease(0,1,y)
  template move(a,b:Variation,k:uint32,w:float32):float32 =
    a.draw(k,-1,1)*(1-w)+b.draw(k,-1,1)*w
  result.yawDeg=rhythm.eyes*(1.38*move(prev,fix,1,take)+0.27*move(last,slow,1,drift))
  result.pitchDeg=rhythm.eyes*(0.79*move(prev,fix,2,take)+0.21*move(last,slow,2,drift))

  # Incomplete lid sweeps and an occasional lower-lid tightening. Full
  # blinks remain under the author's control. Offset the eyes by milliseconds.
  let (lid,_,u)=phase(t,int64(actor.draw(1,95600,143000)),key xor 4831'u32)
  let start=lid.draw(0,0.095,0.77)
  let (lip,_,v)=phase(t,int64(actor.draw(2,72800,112800)),key xor 3961'u32)
  let begin=lip.draw(0,0.055,0.40)
  let lead=lip.draw(1)
  let tug=lip.draw(2,-0.92,1)
  result.press=rhythm.mouth*lip.draw(3,0.35,1)*pulse(v,begin+0.06,0.106,0.021,0.194)
  for i in 0..1:
    let j=i.uint32
    let lag=lid.draw(4+j,0,0.006)
    result.lid[i]=rhythm.eyes*(lid.draw(1,0.17,0.37)*pulse(u,start+lag,0.032,0.003,0.06)+
      0.047*pulse(x,onset,0.081,0.006,0.19))
    result.squeeze[i]=rhythm.eyes*(slow.draw(3+j,0.023,0.116)*
      pulse(y,slow.draw(5,0.07,0.33)+lag,0.174,0.061,0.29))
    let trailing=(lead<0.5)==(i==1)
    let delay=if trailing:0.044'f32 else:0'f32
    result.pull[i]=rhythm.mouth*tug*(if trailing:0.36'f32 else:1'f32)*
      pulse(v,begin+delay,0.143,0.032,0.277)

func aimOffset*(r:Reflex,center,target:Vec3):Vec3 =
  ## Rotate the one binocular mark, preserving the original target depth.
  let depth=target[2]-center[2]
  target+vec3(r.yawDeg,r.pitchDeg,0)*(depth*Turn/360)

func lipMotion*(r:Reflex,relative:Vec3):Vec3 =
  ## Rest-space displacement in metres. Both sides of the lip seam travel
  ## together. The corners engage a little of the adjacent cheek pad.
  let x=abs(relative[0])
  let y=relative[1]
  if x>0.049 or abs(y)>0.035 or relative[2] < -0.04:return
  let side=ord(relative[0]>0)
  let front=ease(-0.04,-0.012,relative[2])
  let corner=exp(-(((x-0.022)/0.012)^2+((y-0.002)/0.012)^2))*ease(0.001,0.013,x)
  let pad=exp(-(((x-0.032)/0.014)^2+((y-0.015)/0.015)^2))*ease(0.006,0.022,x)
  let lip=exp(-((x/0.016)^2+(y/0.009)^2))
  let pull=r.pull[side]*(corner+0.28*pad)
  let sign=if side==1:1'f32 else: -1'f32
  let settle=lip*r.press
  vec3(sign*0.00036*pull,0.00083*pull+0.00042*settle,
    -0.00021*pull-0.00046*settle)*(front*ease(0.049,0.04,x)*ease(0.035,0.026,abs(y)))
