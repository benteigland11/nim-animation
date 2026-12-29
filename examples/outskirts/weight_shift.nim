## Same actor and external forces. Compare span-only and articulated walking.
import sculpt/recovery

const spanOnly* = walkingIntent(loose,afterRecovery=true,mobility=0.0)

when isMainModule:
  import std/os
  import ./crossing, ./regain, ./steady, ./principals
  let args=commandLineParams()
  if args.len<4 or args[1] notin ["front","prior","angle","control"]:
    quit "weight_shift folder front|prior|angle|control width workers [frames]"
  let intent=if args[1] in ["prior","control"]:spanOnly else:crossHall
  let take=crossing(true,intent)
  doAssert int64(take.lastBalanceTick)==int64(stopTick) and take.balanceAt(stopTick).phase!=lost
  let rig=steadyActor(edrinVale,take,frameCount=durationFrames)
  renderReturn(edrinVale,rig,args,if args[1] in ["front","prior"]:0'f32 else: -0.99'f32)
