import sculpt/tailoring

const
  build=TorsoBuild.longWaisted
  lift=Stance(shoulders:[shoulderPose(0.21,0.18),ShoulderPose()])
  stance=Stance(turn:0.31,incline:0.12,shoulders:lift.shoulders)
  target=vec3(-0.17,0.33,0.91)
static:
  doAssert abs(stance.reachSpan(build).span-0.493)<1e-6
  const short=fittedTorso(build,338,242,274,236,290,270,715)
  const long=fittedTorso(build,338,242,274,258,290,270,715)
  const wide=fittedTorso(build,366,242,274,236,290,270,715)
  let a=Stance().reachSpan(build,grade=short)
  let b=Stance().reachSpan(build,grade=long)
  let c=Stance().reachSpan(build,grade=wide)
  doAssert a.socket==b.socket and abs(b.span-a.span-0.022)<1e-6
  doAssert a.span==c.span and abs(a.socket[1]-c.socket[1])<1e-6
  doAssert abs(a.socket[0]-c.socket[0]-0.014)<1e-6
  doAssert lift.reachSpan(build,true)==Stance().reachSpan(build,true)
  doAssert lift.reachSpan(build).socket!=Stance().reachSpan(build).socket
  doAssert not compiles(block:
    const bad=stance.reachToward(build,target,1)
    discard bad)

for shape in TorsoBuild.compact..TorsoBuild.broad:
  for left in [false,true]:
    let (socket,span)=stance.reachSpan(shape,left)
    for extent in [0.35'f32,0.98,0.999]:
      let wrist=stance.reachToward(shape,target,extent,left)
      doAssert abs(length(wrist-socket)-span*extent)<1e-6
      doAssert dot(unit(wrist-socket),unit(target-socket))>0.99999
      doAssert length(wrist-socket)<span

template rejects(body:untyped) =
  block:
    var caught=false
    try:discard body
    except ValueError:caught=true
    doAssert caught
rejects stance.reachSpan(TorsoBuild.byCut)
rejects stance.reachToward(build,stance.reachSpan(build).socket)
rejects stance.reachToward(build,vec3(NaN,0,1))
for x in [-0.1'f32,0.0,1.0,NaN.float32,Inf.float32]:
  rejects stance.reachToward(build,target,x)
