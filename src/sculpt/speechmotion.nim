## Upper-body phrasing on the speech clock. The shoulders follow a broader,
## later curve than the head. Sample before followThrough and resolve the
## partner's world-space eye target from the resulting pose.
import ./subtext, ./tailoring
from ../../cg/data_performance_cues_nim/src/performance_cues_lib import cueKernel

type
  Inflection* {.pure.} = enum offer, qualify, deny, insist, withdraw, interject
  SpeechBeat* = object
    at:int
    kind:Inflection
    weight:float32
  SpeechMotion* = object
    beats:seq[SpeechBeat]
    side:float32
  SpeechPosture* = object
    stance*:Stance
    turn,tilt,bank,reach,lift:float32

func inflect*(tick:int,kind:Inflection,weight=1'f32):SpeechBeat =
  ## Tick is the landing point, in 48 kHz samples from line start.
  if tick<0 or not (weight>0 and weight<=1):
    raise newException(ValueError,"Invalid speech beat or strength")
  SpeechBeat(at:tick,kind:kind,weight:weight)

func speechMotion*(beats:openArray[SpeechBeat],mirror=false):SpeechMotion =
  ## A const score catches missing, crowded or reversed word marks in NimVM.
  for i,b in beats:
    if b.weight==0 or (i>0 and b.at-beats[i-1].at<9600):
      raise newException(ValueError,"Separate speech beats by at least 200 ms")
    result.beats.add b
  result.side=if mirror: -1 else: 1

type Shape=tuple[turn,tilt,bank,reach,lift,twist,sway,incline:float32]
# Head angles in degrees, neck travel in mm, torso angles in radians.
func shape(turn,tilt,bank,reach,lift,twist,sway,incline:float32):Shape =
  (turn,tilt,bank,reach,lift,twist,sway,incline)

const targets:array[Inflection,Shape]=[
  Inflection.offer:     shape( 4.2,-3.0, 2.7, 5, 3, 0.065,-0.022, 0.030),
  Inflection.qualify:   shape(-4.4,-4.1,-5.3,-4, 3,-0.065, 0.034,-0.043),
  Inflection.deny:      shape( 6.0, 1.5, 2.3, 2,-2, 0.042,-0.013, 0.016),
  Inflection.insist:    shape( 3.0, 3.3, 3.5, 9,-4, 0.088,-0.027, 0.062),
  Inflection.withdraw:  shape(-3.6,-2.5,-2.3,-6, 0,-0.056, 0.018,-0.054),
  Inflection.interject: shape( 2.5,-2.8, 1.6, 6, 3, 0.055,-0.014, 0.046)]

func postureAt*(line:SpeechMotion,tick:int):SpeechPosture =
  ## Overlapping accents blend into a single bounded pose. No per-frame
  ## velocity history or periodic motion is needed during pauses.
  var headMass,bodyMass:float32
  const trail=cueKernel(9,-8,-4,5)
  for b in line.beats:
    if tick < b.at-24000:break
    let delta=tick-b.at
    if delta>60000:continue
    let s=float32(delta)/48000
    let target=targets[b.kind]
    let attack=if b.kind==Inflection.deny:0.21'f32 else:0.36'f32
    let release=if b.kind==Inflection.interject:0.43'f32 else:0.86'f32
    let w=b.weight*beat(-attack,0.042,0.079,release,s)
    var follow=0'f32
    for i,k in trail.weights:
      follow+=k*beat(-attack-0.09,0.055,0.12,release+0.10,s+(i-8).float32*0.024)
    follow*=b.weight/trail.total
    headMass+=w
    bodyMass+=follow
    result.turn+=w*target.turn
    if b.kind==Inflection.deny:
      # One corrective reversal, then settle into the following word.
      result.turn-=b.weight*9.6*beat(0.046,0.263,0.285,0.62,s)
    result.tilt+=w*target.tilt
    result.bank+=w*target.bank
    result.reach+=w*target.reach
    result.lift+=w*target.lift
    result.stance=result.stance.bodyAccent(min(follow,1'f32),
      Stance(turn:target.twist*line.side,bank:target.sway*line.side,incline:target.incline))
  let scale=1/max(1'f32,headMass)
  result.turn*=scale*line.side*Turn/360
  result.bank*=scale*line.side*Turn/360
  result.tilt*=scale*Turn/360
  result.reach*=scale*0.001
  result.lift*=scale*0.001
  if bodyMass>1:result.stance=Stance().bodyAccent(1/bodyMass,result.stance)

func carrySpeech*(pose:ActingPose,p:SpeechPosture,nodShare=1'f32):ActingPose =
  ## Carry the collar with the spine. Turn the skull about the upper neck,
  ## leaving the gaze target, facial articulation and jaw hinge alone.
  ## Restrain vertical emphasis independently of the spine and lateral motion.
  if not (nodShare>=0 and nodShare<=1):
    raise newException(ValueError,"Expected nod share between zero and one")
  result=pose
  if p==default(SpeechPosture):return
  let shift=p.stance.shift
  let travel=moveBy(shift[0],shift[1],shift[2])
  let neck=moveBy(0,p.lift*nodShare-0.064,p.reach)*yaw(radians(p.turn))*
    pitch(radians(p.tilt*nodShare))*roll(radians(p.bank))*moveBy(0,0.064,0)
  result.body.head=travel*neck*pose.body.head
  result.body.collar=travel*pose.body.collar
