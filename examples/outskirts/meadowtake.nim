## May I? Keep the listener on the selected camera path for both edits.
import std/json
import sculpt/[rounddance,foley,fittedcast]
import ./invitation

const reverseAt* = Tick(264000) # 5.5 seconds at 48 kHz

func driftEye*(t:Tick):Point[World] =
  let s=t.int64.float32/48000
  let u=1-s/5.5
  treeMark(3.13+0.43*u+4.97*u*u,0.89+0.48*u,2.68-1.64*u+2.24*u*u)
func driftMark*(t:Tick):Point[World] =
  let s=t.int64.float32/48000
  let close=ease(0,4.4,s)
  treeMark(-0.11-0.31*beat(0.4,2.32,3.08,4.34,s)+0.36*ease(4.27,5.76,s),
    1.025+0.465*(1-close)-0.065*ease(4.48,5.55,s),-0.36+0.77*close)
func returnEye*(t:Tick):Point[World] =
  let s=t.int64.float32/48000
  let wide=ease(6.57,10.76,s)
  treeMark(0.61+0.15*(s-5.5)+5.16*wide,1.02+0.085*(s-5.5)+1.28*wide,
    1.32+0.079*(s-5.5)+3.37*wide)
func returnMark*(t:Tick):Point[World] =
  let s=t.int64.float32/48000
  let wide=ease(6.64,10.71,s)
  treeMark(0.076+0.35*wide,0.875+0.49*wide,-0.019+0.22*wide-0.69*ease(8.2,10.34,s))

func waltzEye*(t:Tick):Point[World] =
  # Track across the tree on a fixed lens. Keep moving sideways through
  # the hand offer, then give Eden space for the return turn.
  let s=t.int64.float32/48000
  let u=1-s/5.5
  let lift=ease(4.3,10.9,s)
  treeMark(3.71+0.43*u+4.46*u*u-1.26*lift,
    0.91+0.44*u+1.06*lift,2.94-1.38*u+1.92*u*u+1.21*lift)

func waltzMark*(t:Tick):Point[World] =
  let s=t.int64.float32/48000
  let close=ease(0,4.4,s)
  let pass=ease(4.15,6.38,s)
  let away=ease(6.5,10.45,s)
  treeMark(-0.11-0.31*beat(0.4,2.32,3.08,4.34,s)+0.63*pass,
    1.02+0.465*(1-close)+0.38*away,-0.36+0.77*close-0.24*pass-0.44*away)

proc meadowSound*(eden:Fitting,waltz=false):JsonNode =
  # Measure the first 79 ms of each landing and follow the turning skirt at 60 Hz.
  let h=eden.walk.human
  const span=480000
  var stage=soundStage(Tick(span))
  func mic(t:Tick):Listener =
    if waltz:listener(waltzEye(t),waltzMark(t))
    elif t.int64<reverseAt.int64:listener(driftEye(t),driftMark(t))
    else:listener(returnEye(t),returnMark(t))
  stage.impact("chuckle",smallLaughAt,1,mic(smallLaughAt),treeMark(0,0.828,0.076))
  for hit in h.skeleton.toeStrikes(Tick(span),window=Tick(3800)):
    stage.impact("grass",hit.at,hit.impulse,mic(hit.at),hit.point)
  var last:Vec3
  for n in 0..<span div 800:
    let t=Tick(n*800)
    let w=h.motion(t)
    let p=apply(w.placement,Point[Local](w.gait.pelvis+vec3(0.21,-0.45,0.11))).rawVec3
    let speed=if n==0:0'f32 else:length(p-last)*60
    stage.control("hem",t,speed,mic(t),Point[World](p))
    last=p
  stage.cueSheet()
