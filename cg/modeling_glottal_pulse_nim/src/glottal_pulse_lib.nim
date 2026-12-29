## Origin: centre of the glottis. +Z points downstream toward the lips.
## +X and +Y span the opening. Positive flow leaves the folds along +Z.
## A kinematic source, not a tissue or aerodynamic pressure solver.
import std/math

type
  Excitation* = object
    hz*:float64             ## Fundamental, positive Hz below Nyquist.
    effort*:float64         ## Normalized peak flow, 0..1.
    openness*:float64       ## Open fraction of each period, 0.2..0.95.
    breath*:float64         ## Relative aspiration, 0..1.
    instability*:float64    ## Cycle variation in pitch and gain, 0..1.
    closure*:float64        ## Speed up the return phase, -1..1.
    softness*:float64       ## Round the end of the return phase, 0..1.
    leak*:float64           ## Residual flow and aspiration, 0..1.
  Cycle = object
    te,ta,omega,alpha,endSlope,tail,scale:float64
  Pulse* = object
    cycle:Cycle
    phase,detune,gain,hiss:float64
    random:uint32
    rate:float64

func source*(sampleRate:float64,seed:uint32):Pulse =
  if not (sampleRate>0 and sampleRate<Inf) or seed==0:
    raise newException(ValueError,"Invalid rate or zero random seed")
  Pulse(rate:sampleRate,random:seed)

func check*(e:Excitation,rate:float64) =
  if not (e.hz>0 and e.hz*2<rate and e.effort in 0.0..1.0 and
      e.openness in 0.2..0.95 and e.breath in 0.0..1.0 and e.instability in 0.0..1.0 and
      e.closure in -1.0..1.0 and e.softness in 0.0..1.0 and e.leak in 0.0..1.0):
    raise newException(ValueError,"Invalid excitation")

func noise(p:var Pulse):float64 =
  var x=p.random
  x=x xor (x shl 13)
  x=x xor (x shr 17)
  x=x xor (x shl 5)
  p.random=x
  float64(x)/2147483648.0-1.0

func flow*(p:var Pulse,e:Excitation):float64 =
  ## Cosine rise, faster quarter-cosine closure, then a closed interval.
  e.check(p.rate)
  let u=p.phase/e.openness
  let rise=0.74+0.16*e.closure
  let open=if u<rise: 0.5-0.5*cos(PI*u/rise)
           elif u<1:
             let c=cos(0.5*PI*(u-rise)/(1-rise))
             c*(1-e.softness+e.softness*c)
           else: 0.0
  p.hiss+=0.37*(p.noise()-p.hiss)
  result=e.effort*((open+0.12*e.leak*(1-open))*(1+0.09*p.gain*e.instability)+
    e.breath*0.065*p.hiss*(0.24+open+e.leak))
  p.phase+=e.hz*(1+0.024*p.detune*e.instability)/p.rate
  if p.phase>=1:
    p.phase-=1
    p.detune=p.noise()
    p.gain=p.noise()

# The LF derivative uses an exponentially weighted sinusoid followed by a
# truncated exponential. Integrate it here because the tube consumes flow.
# Reference: https://pure.tue.nl/ws/portalfiles/portal/2167417/200311316.pdf
# Appendix I, equations I.1-I.3. Phase is expressed in cycles.
func integral(k:Cycle,t:float64):float64 =
  let w=k.omega
  let a=k.alpha
  (exp(a*(t-k.te))*(a*sin(w*t)-w*cos(w*t))+w*exp(-a*k.te))/(w*w+a*a)

func configure(e:Excitation,variation:float64):Cycle =
  result.te=clamp(e.openness+0.022*variation,0.2,0.95)
  let tp=result.te*(0.77+0.085*e.closure)
  result.omega=PI/tp
  result.ta=min((1-result.te)*0.36,(0.014+0.074*e.softness)*result.te)
  result.endSlope=sin(result.omega*result.te)
  let span=1-result.te
  result.tail=exp(-span/result.ta)
  let returnArea=result.endSlope*(result.ta-span*result.tail/(1-result.tail))
  # Solve for zero net derivative integral. Freeze the shape until wrap.
  var low= -12.0/result.te
  var high=32.0/result.te
  for step in 0..<36:
    result.alpha=(low+high)*0.5
    if result.integral(result.te)+returnArea>0: low=result.alpha
    else: high=result.alpha
  result.scale=1/result.integral(tp)

func volume(k:Cycle,t:float64):float64 =
  if t<k.te: return k.scale*k.integral(t)
  # Integrate backwards from zero flow at the end of the period.
  let remaining=k.ta*(exp(-(t-k.te)/k.ta)-k.tail)-(1-t)*k.tail
  -k.scale*k.endSlope*remaining/(1-k.tail)

func lfFlow*(p:var Pulse,e:Excitation):float64 =
  ## Continuous-phase LF alternative. Select one generator per stream.
  e.check(p.rate)
  if p.cycle.te==0:
    p.cycle=configure(e,p.gain*e.instability)
  let open=p.cycle.volume(p.phase)
  p.hiss+=0.37*(p.noise()-p.hiss)
  result=e.effort*((open+0.12*e.leak*(1-open))*(1+0.09*p.gain*e.instability)+
    e.breath*0.065*p.hiss*(0.24+open+e.leak))
  p.phase+=e.hz*(1+0.024*p.detune*e.instability)/p.rate
  if p.phase>=1:
    p.phase-=1
    p.detune=p.noise()
    p.gain=p.noise()
    p.cycle.te=0
