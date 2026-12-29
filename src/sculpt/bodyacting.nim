## Whole-body phrasing on top of the solved walk and before wrist IK.
## Metres, radians and absolute 48 kHz ticks. No camera-local state.
import std/math
import ./[actorplan,procession,acting]
from ./motion import variation, draw

type
  Bearing = object
    lean,shoulder,swing,elbow,travel,tension:float32
    interval:int64
  BodyPhrase* = object
    shift*:Vec3
    turn*,bank*,incline*,rounding*,swing*,nod*,tilt*:float32
    lift*,reach*,flex*,release*,curl*:array[2,float32]

func bearing(lean,shoulder,swing,elbow,travel,tension,pause:float32):Bearing =
  if lean notin -0.1'f32..0.1'f32 or abs(shoulder)>0.12 or swing notin 0.5'f32..1.4'f32 or
      elbow notin 0'f32..0.28'f32 or travel notin 0'f32..1'f32 or
      tension notin 0'f32..1'f32 or pause notin 1.12'f32..8'f32:
    raise newException(ValueError,"Invalid body bearing")
  Bearing(lean:lean,shoulder:shoulder,swing:swing,elbow:elbow,travel:travel,
    tension:tension,interval:int64(pause*48000))

# NimVM verifies a complete set of directions whenever the cast vocabulary changes.
const bearings:array[Temperament,Bearing]=[
  Temperament.settled:bearing(0.004,-0.023,1,0.025,0.43,0.16,3.65),
  Temperament.antsy:bearing(0.056,0.057,1.12,0.18,1,0.63,1.52),
  Temperament.stern:bearing(-0.026,0.012,0.73,0.052,0.25,0.86,5.4)]

const
  landingLead* = 0.19'f32  ## Seconds before arrival that the hips start braking.
  landingTail* = 0.84'f32  ## Seconds needed to release into a hold.

func bodyPhrase*(plan:ActorPlan,play:PerformanceSample,w:WalkBeat,t:Tick,
                 arrivalAge=10'f32,precision=0'f32,commit=0'f32):BodyPhrase =
  ## Rest, movement and prop contact use the same underlying performance.
  ## Precision protects close work. Commit accents the taking of weight.
  let traits=plan.bodyTraits
  let style=bearings[traits.temperament]
  let gain=traits.mobility
  if gain==0:return
  let sec=int64(t).float32/48000
  let mood=plan.emotionLevels(sec)
  let nerves=mood[Emotion.nervous]
  let anger=mood[Emotion.angry]
  let sad=mood[Emotion.sad]
  let relief=mood[Emotion.relieved]
  let travel=clamp(style.travel+0.55*nerves-0.25*anger-0.23*sad,0.09'f32,1.15'f32)
  let tension=clamp(style.tension+0.34*nerves+0.46*anger-0.50*relief,0'f32,1'f32)
  let freedom=gain*(1-ease(0.05,0.85,precision))
  let stride=w.supportDrive
  let phase=w.gait.phase
  let breath=clamp((play.speech.breath-0.1)*12,-1'f32,1'f32)
  # A short adjustment with a distinct release, then a genuine hold. The
  # identity selects side, start and intensity, independent of seek order.
  let clock=max(0'i64,int64(t))
  let slot=variation(traits.identity,int(clock div style.interval))
  let u=(clock mod style.interval).float32/48000
  let onset=slot.draw(20,0.02,style.interval.float32/48000-1.09)
  let side=traits.side*(if slot.draw(21)<0.5: -1'f32 else:1'f32)
  let scale=slot.draw(22,0.58,1)*travel
  template motion(lag:float32):float32 =
    scale*beat(0,0.21,0.36,0.90,u-onset-lag)
  let load=motion(0)
  let ribs=motion(0.075)
  let hand=motion(0.155)
  # Hips absorb the final plant before shoulders and fingers let go.
  let land=beat(-landingLead,0.02,0.07,0.42,arrivalAge)
  let settle=beat(-0.10,0.16,0.24,0.72,arrivalAge)
  let catch=beat(0.05,0.26,0.35,landingTail,arrivalAge)
  let sway=side*load*(1-0.72*stride)
  result.shift=vec3(0.019*sway+0.003*stride*travel*sin(phase),
    -0.009*land-0.004*load-0.005*sad,0)*freedom
  result.incline=freedom*(style.lean+0.042*anger+0.055*sad-0.016*relief+
    0.012*breath+0.031*land-0.017*settle+0.018*ribs+0.018*play.brace)
  result.rounding=freedom*(0.023*nerves+0.064*sad+0.016*travel)
  result.turn=freedom*(0.042*side*ribs+0.024*travel*stride*sin(phase-0.38))
  result.bank=freedom*(-0.021*sway+0.014*traits.side*settle)
  result.nod=gain*(0.011*breath+0.022*land-0.015*settle+0.014*ribs)
  result.tilt=gain*(0.019*side*ribs+0.009*travel*stride*sin(phase-0.7))
  result.swing=gain*(style.swing-1-0.14*anger-0.10*sad)*stride
  # A single side leads each correction. The other arm responds less.
  template arm(i:static int) =
    block:
      const sign=float32(2*i-1)
      let lead=if sign==side:1'f32 else:0.27'f32
      let guard=lead*hand+0.52*catch*travel
      result.lift[i]=freedom*(style.shoulder+0.032*breath+0.062*lead*ribs+
        0.042*settle+0.062*nerves+0.025*anger-0.074*relief-0.049*sad)
      result.reach[i]=freedom*(0.033*lead*ribs+0.050*nerves+0.038*sad-
        0.025*tension+sign*0.021*stride*travel*sin(phase))
      result.flex[i]=gain*(style.elbow+0.14*guard+0.055*commit+0.077*nerves-
        0.018*relief+0.019*sign*stride*travel*cos(phase))
      result.release[i]=gain*(0.089*guard+0.016*breath+0.036*catch-0.034*land)
      result.curl[i]=gain*(0.12*tension+0.095*guard-0.046*relief+0.051*commit)
  arm(0)
  arm(1)

func embody*(w:var WalkBeat,style:WalkStyle,phrase:BodyPhrase) =
  ## Move the hip sockets and solve back to the same ankle, heel and toe.
  ## Reserve extension in both legs rather than dragging a planted shoe.
  if phrase==default(BodyPhrase):return
  var delta=phrase.shift
  if delta!=vec3(0,0,0):
    for leg in w.gait.legs:
      let v=leg.hip+delta-leg.ankle
      let span=style.thigh+style.shin-0.0005
      delta[1]+=min(0'f32,sqrt(max(0'f32,span*span-v[0]*v[0]-v[2]*v[2]))-v[1])
    for leg in w.gait.legs.mitems:
      let old=leg.ankle-leg.hip
      let pole=leg.knee-leg.hip
      let aim=pole-old*(dot(pole,old)/dot(old,old))
      leg.hip=leg.hip+delta
      leg.solveKnee(style.thigh,style.shin,aim)
    w.gait.pelvis=w.gait.pelvis+delta
  let prior=w.stance.shift
  var accent=Stance(turn:phrase.turn,bank:phrase.bank,
    incline:phrase.incline,rounding:phrase.rounding)
  for i,arm in w.stance.arms.mpairs:
    arm.swing+=phrase.swing*arm.swing+phrase.release[i]-0.46*phrase.flex[i]
    arm.flexion+=phrase.flex[i]
    w.wristPitch[i]+=phrase.release[i]
    accent.shoulders[i]=shoulderPose(phrase.lift[i],phrase.reach[i])
  w.stance=w.stance.bodyAccent(1,accent)
  w.lift=w.lift+delta+w.stance.shift-prior
