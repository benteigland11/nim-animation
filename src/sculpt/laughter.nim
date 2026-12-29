## A breath group with individual expulsions. Sample the same score for
## facial articulation, shoulder motion and the dry voice envelope.
import ./subtext, ./tailoring
export subtext

type
  LaughPuff* = tuple[onset, length, strength:float32]
  Laughter* = object
    pulses:seq[LaughPuff]
  LaughSample* = object
    jaw*,air*,squeeze*,bounce*:float32

func chuckle*(pulses:openArray[LaughPuff]):Laughter =
  ## Times in seconds. The jaw anticipates the first audible air, and
  ## cheek and shoulder recoveries can overlap the next breath.
  if pulses.len==0:raise newException(ValueError,"Expected at least one puff")
  for i,p in pulses:
    if not (isFinite(p.onset) and p.length in 0.08'f32..0.8'f32 and
            p.strength>0 and p.strength<=1 and
            (i==0 or p.onset>=pulses[i-1].onset+pulses[i-1].length)):
      raise newException(ValueError,"Expected ordered, separate laugh pulses")
    result.pulses.add p

func laughAt*(phrase:Laughter,t:Tick):LaughSample =
  let s=int64(t).float32/48000
  for p in phrase.pulses:
    let u=(s-p.onset)/p.length
    if u < -0.36 or u>1.85:continue
    template layer(field:untyped;a,b,c,d:float32) =
      # Saturating union of envelopes, so a short second beat rides on
      # the residual displacement of the first.
      result.field+=(1-result.field)*p.strength*beat(a,b,c,d,u)
    layer(jaw,-0.36,0.14,0.34,1.21)
    layer(air,0,0.19,0.27,1)
    layer(squeeze,-0.12,0.33,0.55,1.45)
    layer(bounce,0.05,0.49,0.57,1.85)

func laughing*(face:Expression,l:LaughSample):Expression =
  # An open vowel already supplies part of the laugh's aperture. Use
  # remaining travel, including on each eye independently during a wink.
  let spare=1-ease(0,0.42,face[partLips]+0.35*(face[upperLipUp]+face[lowerLipDown]))
  face.accent(l.jaw,(partLips,0.276'f32*spare),(seal,-0.48'f32),
    (lowerLipDown,0.12'f32*spare),(upperLipUp,0.074'f32*spare)).accent(l.squeeze,
    (narrowL,0.28'f32*(1-face[narrowL])),(narrowR,0.33'f32*(1-face[narrowR])),
    (wrinkleL,0.18'f32),(wrinkleR,0.14'f32),(corners,0.11'f32*(1-face[corners])))

func laughing*(pose:Stance,l:LaughSample):Stance =
  pose.bodyAccent(l.bounce,Stance(incline:0.032,bank: -0.009,
    shoulders:[shoulderPose(0.087,0.039),shoulderPose(0.063,0.042)]))
