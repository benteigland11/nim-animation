## Six parallel return springs. Sample the same preload and shoe travel
## from every camera, including subframes of the moving shutter.
import sculpt/[compose,loadbank]
import ./[timing,circuit]
const returns=loadBank([0.002'f32,0.008,0.016,0.023,0.030,0.039],
                       0.12,0.76,0.023,22,0.63,4800)
proc depth(t:Tick):array[6,float32] =
  let s=raceTime(t)
  for i in 0..5:
    let delay=0.012*i.float32
    let load=phase(s,2.00+delay,thrust)*(1-phase(s,thrust,2.36+delay*1.5))
    result[i]=0.134*load+0.33*max(impactTravel(s-delay),0'f32)

let response=returns.bakeLoad(Tick(int64(duration*48000)),depth)
proc pressureAt*(s:float32):array[6,float32] =
  response.strokeAt(Tick(int64(s*48000)))
