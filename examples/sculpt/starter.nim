## Copy this file anywhere. Use shoot.sh or compile with --path:<project>/src.
import std/math
import sculpt

const
  period = Tick(96000)
  ceramic = enamel(vec3(0.04, 0.24, 0.51), metal = 0.72, roughness = 0.26)
  brass = enamel(vec3(0.8, 0.34, 0.046), metal = 0.84, roughness = 0.23)

proc study(t: Tick): Exposure =
  let a = Turn * cycle(t, period)
  result = composeShot(t, worldPoint(2.4, 2.1, 4.3), worldPoint(0,0,0))
  let slat = blockMesh(vec3(0.09, 0.52, 1.65), bevel = metres(0.026))
  assembly result.art, root():
    repeatAlong "key", 31, i, moveBy((i.float32-15)*0.126, 0, 0):
      part "slat", slat, (if i mod 6 == 0: brass else: ceramic),
        pitch(radians(0.93*sin(a-i.float32*0.23)))

when isMainModule: film(study)
