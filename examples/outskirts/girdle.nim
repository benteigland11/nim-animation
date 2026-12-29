## Track the same shoulder exchange from behind and from the side.
import std/os
import sculpt/recovery
import ./arm_pass, ./regain, ./principals, ./steady

when isMainModule:
  let args=commandLineParams()
  if args.len<4 or args[1] notin ["back","side","old-back","old-side"]:
    quit "girdle folder back|side|old-back|old-side width workers [frames]"
  let old=args[1] in ["old-back","old-side"]
  let take=armPass(edrinVale,if old:walkingIntent(loose,shoulderFollow=0.0) else:walkingIntent(loose))
  doAssert int64(take.lastBalanceTick)==int64(stopTick) and take.balanceAt(stopTick).phase!=lost
  let rig=steadyActor(edrinVale,take,frameCount=durationFrames)
  let angle=if args[1] in ["back","old-back"]: -3.10'f32 else: -1.70'f32
  renderReturn(edrinVale,rig,args,angle,upperBody=true)
