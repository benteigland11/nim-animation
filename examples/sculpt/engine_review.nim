## Hold the lens, ice, course and starting momentum constant. Only the orders change.
import std/os
import sculpt/[effects,breakup]
import ./full_ahead

when isMainModule:
  let args = commandLineParams()
  if args.len == 0 or args[0] notin ["hold","respond","csv"]:
    quit "usage: engine_review (hold|respond) [film arguments] or engine_review csv",1
  if args[0] == "csv":
    echo "controller,tick,distance_m,speed_mps,throttle,thrust_N,drag_N,ice_N,work_J,contacts"
    for mode in ["hold","respond"]:
      let run = if mode == "hold": voyage(idle) else: voyage()
      for s in run.trip.motion.states:
        echo mode,",",int64(s.tick),",",s.distance.toFloat32,",",s.speedMps,",",s.throttle,",",
             s.thrustN,",",s.waterDragN,",",s.iceLoadN,",",s.workJ,",",s.contacts
  else:
    let run = if args[0] == "hold": voyage(idle) else: voyage()
    film(filmEdit(run,comparison=true),args[1..^1])
