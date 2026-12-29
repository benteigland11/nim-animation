## A second push during swing. Both walks start from the same catch.
import sculpt/recovery
import ./principals, ./passage, ./steady, ./regain
from ./ensemble import builds

const crossHall* = walkingIntent(loose,afterRecovery=true)

const reducedDrive* = walkingIntent(loose,afterRecovery=true,
  legs=effort(strength=0.85,rise=0.009,release=0.012))

func interruption*(t:Tick):Vec3 =
  let extra=shoveScore t:
    push Tick(176000),Tick(178000),Tick(182000),Tick(184000),vec3(90,0,-245)
  impulse(t)+extra

proc crossing*(disturbed:bool,intent=crossHall,ticks=100):BalanceTake =
  let push:PushTrack=if disturbed:interruption else:impulse
  dynamicWalk(push,stopTick,styles[edrinVale],builds[edrinVale],intent,ticks=ticks)

when isMainModule:
  import std/os
  let args=commandLineParams()
  if args.len<4 or args[1] notin ["steady","push"]:
    quit "crossing folder steady|push width workers [frames]"
  let take=crossing(args[1]=="push")
  doAssert int64(take.lastBalanceTick)==int64(stopTick) and take.balanceAt(stopTick).phase!=lost
  renderReturn(edrinVale,steadyActor(edrinVale,take,frameCount=durationFrames),args)
