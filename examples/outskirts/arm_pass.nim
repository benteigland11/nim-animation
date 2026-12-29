## An uninterrupted walk. Keep both cameras on the same motor clock.
import sculpt/recovery
import ./passage, ./regain, ./principals
from ./ensemble import builds

func quiet(t:Tick):Vec3=default(Vec3)
proc armPass*(who:Player,intent=walkingIntent(loose)):BalanceTake =
  dynamicWalk(quiet,stopTick,styles[who],builds[who],intent)

when isMainModule:
  import std/os
  import ./steady
  let args=commandLineParams()
  if args.len<4 or args[1] notin ["side","front","fixed-side","fixed-front","prior-side","prior-front","before-side","before-front"]:
    quit "arm_pass folder side|front|fixed-side|fixed-front|prior-side|prior-front|before-side|before-front width workers [frames]"
  let intent=case args[1]
    of "before-side","before-front":walkingIntent(loose,armFollow=0.0)
    of "fixed-side","fixed-front":walkingIntent(loose,shoulderFollow=0.0)
    of "prior-side","prior-front":walkingIntent(loose,fitArms=false)
    else:walkingIntent(loose)
  let take=armPass(edrinVale,intent)
  doAssert int64(take.lastBalanceTick)==int64(stopTick) and take.balanceAt(stopTick).phase!=lost
  let rig=steadyActor(edrinVale,take,frameCount=durationFrames)
  renderReturn(edrinVale,rig,args,if args[1] in ["side","fixed-side","prior-side","before-side"]: -1.51'f32 else:0'f32)
