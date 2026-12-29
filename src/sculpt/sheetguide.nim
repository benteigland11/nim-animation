## Record a strip of cloth motion for use as kinematic pins or loose tethers.
import ./dynamics
export dynamics

type SheetGuide* = ref object
  sheet:Sheet
  origin,step:int64
  frames:seq[ParticleFrame]

proc recordSheet*(sim:Simulation,sheet:Sheet,first,last:Tick,step:int):SheetGuide =
  ## Record inclusive endpoints at uniformly spaced physical ticks.
  let a=int64(first)
  let b=int64(last)
  if sim==nil or step notin 1..48000 or a<low(int64) div 2 or b>high(int64) div 2 or
     b<=a or (b-a) mod step!=0 or sheet.cols<=0 or sheet.rows<=0:
    raise newException(ValueError,"Invalid sheet recording range or step")
  result=SheetGuide(sheet:sheet,origin:a,step:step)
  for t in countup(a,b,step):
    let f=sim.sample(Tick(t))
    discard f.position(sheet.node(sheet.cols,sheet.rows))
    result.frames.add f

func anchorAt*(path:SheetGuide,u,v:float32):PathFn =
  ## Same barycentric coordinates throughout the performance. Between
  ## samples interpolate only the guide, never the new simulation state.
  if path==nil or not (u>=0 and u<=1 and v>=0 and v<=1):
    raise newException(ValueError,"Invalid material coordinates")
  result=func(t:Tick):Point[Local]=
    if int64(t)<path.origin or int64(t)>int64(path.frames[^1].time):
      raise newException(ValueError,"Outside recorded sheet motion")
    let elapsed=int64(t)-path.origin
    let k=elapsed div path.step
    let p=path.sheet.pointAt(path.frames[k],u,v)
    if elapsed mod path.step==0:return p
    lerp(p,path.sheet.pointAt(path.frames[k+1],u,v),float64(elapsed mod path.step)/path.step.float64)
