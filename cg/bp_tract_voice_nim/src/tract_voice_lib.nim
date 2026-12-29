## Voice direction at audio rate. Cross sections run from glottis to lips.
import std/[macros, math]
import glottal_pulse_lib, acoustic_tube_lib
export glottal_pulse_lib, acoustic_tube_lib

type
  Gesture*[N:static int] = object
    areas*:array[N,float64]
    excitation*:Excitation
    seal*,jaw*,rounding*,spread*:float64
    friction*,brightness*:float64
    velum*:float64          ## Relative nasal port area, 0..1.
    pressure*:float64   ## Relative pressure target behind a stop, 0..1.
  Key*[N:static int] = object
    id*,span*:string
    tick*:int
    pose*:Gesture[N]
  Utterance*[N:static int] = object
    rate*:int
    keys*:seq[Key[N]]
  FoldShape* = enum cosinePulse, integratedLF
  Radiation* = object
    fold*:FoldShape
    dampingHz*:float64  ## Two cascaded outlet filters. Zero preserves the dry model.
    coupling*:float64   ## Fractional inlet reflection loss at peak flow, 0..1.
  Voice*[N:static int] = object
    radiation:Radiation
    damping,lip1,lip2,nose1,nose2:float64
    score:Utterance[N]
    walls:Boundaries
    folds:Pulse
    tube:Tube[N]
    side:Tube[16]
    coupled:bool
    sidePrevious,sideSmooth:float64
    cursor,index:int
    previous,smooth,realPart,imagPart,reservoir:float64
    random:uint32

func resampleAreas*[N:static int](areas:openArray[float64]):array[N,float64] =
  ## Keep normalized positions while changing the number of delay cells.
  static: doAssert N>=2
  if areas.len<2: raise newException(ValueError,"Need two or more sections")
  for i in 0..<N:
    let u=i.float64*areas.high.float64/(N-1).float64
    let j=min(int(u),areas.high-1)
    result[i]=areas[j]+(areas[j+1]-areas[j])*(u-j.float64)

func build*[N:static int](rate:int,keys:openArray[Key[N]]):Utterance[N] =
  static: doAssert N>=2
  if rate<=0 or keys.len<2 or keys[0].tick!=0:
    raise newException(ValueError,"Need positive sample rate and at least two keys starting at zero")
  var last = -1
  for key in keys:
    let g=key.pose
    if key.tick<=last: raise newException(ValueError,key.span & " non-increasing sample")
    last=key.tick
    g.excitation.check(rate.float64)
    for a in g.areas:
      if not (a in 1e-8..1e8): raise newException(ValueError,key.span & " invalid area")
    for u in [g.seal,g.jaw,g.rounding,g.spread,g.friction,g.brightness,g.pressure,g.velum]:
      if not (u in 0.0..1.0): raise newException(ValueError,key.span & " invalid gesture")
  Utterance[N](rate:rate,keys: @keys)

macro utterance*(sections,rate,body:untyped):untyped =
  ## Each row is key identifier, sample offset, pose. Last offset is exclusive.
  var rows=newNimNode(nnkBracket)
  var names:seq[NimNode]
  for row in body:
    if row.kind notin {nnkCall,nnkCommand} or row.len!=4 or
        not row[0].eqIdent("key") or row[1].kind!=nnkIdent:
      error("expected key name, sample, gesture",row)
    for name in names:
      if name.eqIdent(row[1]): error("duplicate voice key",row[1])
    names.add row[1]
    let id=newLit(row[1].strVal)
    let span=newLit(row.lineInfo)
    let sample=row[2]
    let pose=row[3]
    rows.add quote do:
      Key[`sections`](id:`id`,span:`span`,tick:`sample`,pose:`pose`)
  if rows.len<2: error("need at least two voice keys",body)
  result=quote do:
    block:
      const compiled=build[`sections`](`rate`,`rows`)
      compiled

func duration*[N](s:Utterance[N]):int = s.keys[^1].tick

func between[N](a,b:Key[N],tick:int):Gesture[N] =
  let t=clamp((tick-a.tick).float64/(b.tick-a.tick).float64,0.0,1.0)
  let u=t*t*(3-2*t)
  template blend(x,y:float64):float64 = x+(y-x)*u
  for i in 0..<N: result.areas[i]=blend(a.pose.areas[i],b.pose.areas[i])
  result.excitation.hz=blend(a.pose.excitation.hz,b.pose.excitation.hz)
  result.excitation.effort=blend(a.pose.excitation.effort,b.pose.excitation.effort)
  result.excitation.openness=blend(a.pose.excitation.openness,b.pose.excitation.openness)
  result.excitation.breath=blend(a.pose.excitation.breath,b.pose.excitation.breath)
  result.excitation.instability=blend(a.pose.excitation.instability,b.pose.excitation.instability)
  result.excitation.closure=blend(a.pose.excitation.closure,b.pose.excitation.closure)
  result.excitation.softness=blend(a.pose.excitation.softness,b.pose.excitation.softness)
  result.excitation.leak=blend(a.pose.excitation.leak,b.pose.excitation.leak)
  result.velum=blend(a.pose.velum,b.pose.velum)
  result.seal=blend(a.pose.seal,b.pose.seal)
  result.jaw=blend(a.pose.jaw,b.pose.jaw)
  result.rounding=blend(a.pose.rounding,b.pose.rounding)
  result.spread=blend(a.pose.spread,b.pose.spread)
  result.friction=blend(a.pose.friction,b.pose.friction)
  result.pressure=blend(a.pose.pressure,b.pose.pressure)
  result.brightness=blend(a.pose.brightness,b.pose.brightness)

func poseAt*[N](s:Utterance[N],tick:int):Gesture[N] =
  if tick<=0: return s.keys[0].pose
  if tick>=s.duration: return s.keys[^1].pose
  var i=0
  while tick>=s.keys[i+1].tick: inc i
  between(s.keys[i],s.keys[i+1],tick)

func voice*[N](score:Utterance[N],walls:Boundaries,seed:uint32,
               radiation=Radiation()):Voice[N] =
  if not (radiation.dampingHz>=0 and radiation.dampingHz<score.rate.float64*0.5 and
          radiation.coupling in 0.0..1.0):
    raise newException(ValueError,"Invalid radiation or coupling")
  result=Voice[N](score:score,walls:walls,random:(seed xor 0xA81B79C5u32) or 1u32,folds:source(score.rate.float64,seed))

  result.radiation=radiation
  result.damping=1-exp(-2*PI*radiation.dampingHz/score.rate.float64)
  for k in score.keys:
    if k.pose.velum>0: result.coupled=true

func nextSample*[N](v:var Voice[N]):float64 =
  if v.cursor>=v.score.duration: raise newException(ValueError,"End of utterance")
  while v.cursor>=v.score.keys[v.index+1].tick: inc v.index
  let g=between(v.score.keys[v.index],v.score.keys[v.index+1],v.cursor)
  inc v.cursor
  let excitation=case v.radiation.fold
    of cosinePulse: v.folds.flow(g.excitation)
    of integratedLF: v.folds.lfFlow(g.excitation)
  var walls=v.walls
  walls.inlet*=1-v.radiation.coupling*clamp(excitation,0.0,1.0)
  template damp(input,a,b:untyped):float64 =
    if v.damping>0:
      a+=v.damping*(input-a)
      b+=v.damping*(a-b)
      b
    else: input
  var flow:float64
  if v.coupled:
    const nasal=[0.8,1.0,1.5,2.1,2.5,2.8,3.0,3.1,3.1,2.9,2.7,2.4,2.1,1.9,1.6,1.3]
    let y=v.tube.branched(v.side,g.areas,nasal,N div 2-1,g.velum,excitation,walls)
    flow=y.mouth
    let nose=damp(y.nose,v.nose1,v.nose2)
    v.sideSmooth+=0.18*(nose-v.sidePrevious-v.sideSmooth)
    v.sidePrevious=nose
  else:
    flow=v.tube.advance(g.areas,excitation,walls)
  flow=damp(flow,v.lip1,v.lip2)
  # Lip radiation approximated by a smoothed first difference.
  v.smooth+=0.48*(flow-v.previous-v.smooth)
  v.previous=flow
  # Outlet turbulence. A damped rotation keeps the resonator stable even
  # when its colour changes rapidly. Brightness shifts /sh/ towards /s/.
  var x=v.random
  x=x xor (x shl 13)
  x=x xor (x shr 17)
  x=x xor (x shl 5)
  v.random=x
  let noise=x.float64/2147483648.0-1.0
  let rate=v.score.rate.float64
  let angle=2*PI*min(0.42,(1500+4700*g.brightness)/rate)
  let decay=exp(-PI*(600+1800*g.brightness)/rate)
  let c=cos(angle)*decay
  let s=sin(angle)*decay
  let r=v.realPart*c-v.imagPart*s+noise*sqrt(1-decay*decay)
  v.imagPart=v.realPart*s+v.imagPart*c
  v.realPart=r
  # A held stop charges over 12 ms. An opening releases trapped air faster.
  # Only a falling target generates turbulence, even on an unvoiced stop.
  let burst=max(0.0,v.reservoir-g.pressure)
  let tau=if burst>0:0.004 else:0.012
  v.reservoir+=(g.pressure-v.reservoir)*(1-exp(-1/(rate*tau)))
  2.5*v.sideSmooth+(1-g.seal)*(4.0*v.smooth+(0.14*g.friction+0.09*burst)*(r+0.16*noise))

import ./voice_direction
export voice_direction
