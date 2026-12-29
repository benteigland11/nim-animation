## Change only the pilot. Fracture cells, lighting and overhead camera stay fixed.
import sculpt/[effects, breakup]
import ./passage

func alternate*(t: Tick): Course =
  let original = route(t)
  course(original.x, original.z-3.8'f32, original.heading)

when isMainModule: film(passage(alternate))
