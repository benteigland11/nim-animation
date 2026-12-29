import sculpt/compose

proc main() =
  let mug = ceramicMugSpec(hot = true)
  let sc = composeScene("sip_test"):
    actors:
      actor "sal", at = (0.0'f32, 0.0'f32, 0.0'f32), facing = (0.0'f32, 0.0'f32, 5.0'f32)
      grab "sal", prop = "mug", atSec = 0.0'f32, hand = "right"
    raw:
      discard scene.addNamedVessel("mug", spec = mug, at = vec3(0.25'f32, 0.90'f32, 0.30'f32))
      discard scene.addSip("sal", "mug", atSec = 1.5'f32, duration = 1.4'f32, tiltDeg = 22.0'f32)
      discard scene.addVesselShock("mug", atSec = 1.1'f32, amplitude = vec3(0.04'f32, 0.0'f32, 0.04'f32))
  sc.ensureCastCompiled(secs(4.0'f32))
  let carryY = sc.actorPropPose("sal", "mug", secs(1.3'f32)).translationPart[1]
  let peakY  = sc.actorPropPose("sal", "mug", secs(2.2'f32)).translationPart[1]
  let endY   = sc.actorPropPose("sal", "mug", secs(3.2'f32)).translationPart[1]
  echo "carryY=", carryY, " peakY=", peakY, " endY=", endY
  doAssert peakY > carryY + 0.25'f32, "Mug must rise to mouth height during sip"
  doAssert abs(endY - carryY) < 0.02'f32, "Mug must return to carry height after sip"
  echo "PASS stage_sip"

main()
