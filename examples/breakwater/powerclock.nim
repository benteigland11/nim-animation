## The same take and independently timed mechanisms feed every shot.
import std/math
import sculpt/gearwork
import ./[blocking,machine,hoist]
export gearwork

import sculpt/actionscore
export actionscore

type Angle* = enum tracking,bayStudy,visor,shift,foot,hero,wideMaster,skimmer,crane,ridge,aft,pursuit

func masterAngle*(name:string):Angle =
  if name=="wide":return wideMaster
  for shot in skimmer..high(Angle):
    if name == $shot:return shot
  raise newException(ValueError,"Expected wide, skimmer, crane, ridge, aft or pursuit")

template performance(inspect:static bool):untyped =
  # Durations in frames. Unspecified advances follow the output clock.
  # Brake and open the grille in the same shot. Only the workshop version
  # gives the latch a separate camera and its full 72-frame bench cycle.
  actionScore(24):
    shot tracking:
      beat brake,40,40,(if inspect:40 else:55)
      beat release,15,15,(if inspect:15 else:32)
    shot (if inspect:bayStudy else:tracking):
      beat brace,(if inspect:72 else:19),12,(if inspect:72 else:40)
    shot tracking:
      beat palm,14,10
      beat press,8,2
      beat rise,24,21,28
      # Carry the push through the balance point. Spend the extra time on
      # compression, the visor and loading the support leg before the step.
      beat transfer,5,5,7
      beat load,15,15,21
      beat settle,7,4,9
      beat upright,9,5,11
    shot visor:
      beat awake,33,25,25
    shot shift:
      beat step,30,22,22
    shot foot:
      beat stride,18
    shot hero:
      beat finish,58

const
  story* = performance(false)
  workshop* = performance(true)
  widePlan* = story.plan.singleAngle(wideMaster)
  filmFrames* = story.finish.frame
  insertAt* = workshop.release.frame
  returnAt* = workshop.brace.frame
  extra* = filmFrames-frameCount
  drive* = gearCrank(36,18,0.014,0.072,0.224)
  pumpOrigin* = vec3(0,-0.238,1.186)

static:
  doAssert story.finish.source==frameCount and workshop.finish.source==frameCount
  doAssert int64(gather[port].toe)<int64(outrigger.release)
  doAssert int64(gather[port].heel)<int64(gather[starboard].toe)
  doAssert int64(gather[starboard].heel)<=story.load.source*2000
  doAssert story.finish.aux==workshop.finish.aux

func mechanismTick*(t:Tick):Tick=story.plan.actionAt(t).source
func rigFrame*(t:Tick):float32=int64(story.plan.actionAt(t).aux).float32/2000

func gateStop*(s:float32):float32 =
  if s<0:75'f32 else:86'f32
func gateOpen*(f,s:float32):float32 =
  let endAt=gateStop(s)
  let start=if s<0:60'f32 else:68'f32
  0.24*phase(f,start,start+3)+0.76*phase(f,start+6,endAt)
func driveAngle*(f:float32):float32 =
  # Integrate a linear spin-up and coast down to a slower idle.
  func run(t,d:float32):float32 =
    if t<=0:0'f32
    elif t>=d:t-0.5*d
    else:t*t/(2*d)
  Turn*(run(f-64,17)/34-run(f-182,38)/51)

func pumpStroke*(angle,s:float32):CrankSample =
  let left=s<0
  drive.crankAt(angle.float64,if left:PI else:0.0,if left:PI/2 else:0.0)

from sculpt/industrial import stopRecoil

func gateKick*(f,s:float32):float32 =
  0.025*stopRecoil((f-gateStop(s))/24,4.68,9.1)

func gatePose*(f,s:float32):Pose =
  let open=gateOpen(f,s)+gateKick(f,s)
  let lift=phase(f,57,66)
  moveBy(s*(0.332+0.749*open),0.067+0.038*open,
    0.307+0.089*lift+0.085*open)*ry(-s*open*37)*rz(s*open*12)

func shudder*(f:float32):float32 =
  gateKick(f,1)+0.71*gateKick(f,-1)+0.006*stopRecoil((f-60.5)/24,6.1,15)+
    0.009*stopRecoil((f-arriveAt)/24,5.2,18)-
    0.006*stopRecoil((f-lockAt)/24,6.7,22)+
    0.004*stopRecoil((f-lockAt-lagFrames)/24,6.7,22)
