import std/[math, strformat]
import container_slosh_lib

proc main() =
  let vessel = initCavityProfile([
    CavityStation(y: 0.000'f32, innerR: 0.000'f32, outerR: 0.036'f32),
    CavityStation(y: 0.009'f32, innerR: 0.032'f32, outerR: 0.037'f32),
    CavityStation(y: 0.050'f32, innerR: 0.036'f32, outerR: 0.040'f32),
    CavityStation(y: 0.095'f32, innerR: 0.040'f32, outerR: 0.044'f32)
  ], baseY = 0.009'f32, rimY = 0.094'f32)

  let params = initSloshParams(fillY = 0.072'f32, damping = 0.12'f32, meniscusM = 0.0022'f32)
  var state: SloshState
  var peakSample: SloshSample

  for step in 0..<80:
    let t = float32(step) * 0.01'f32
    let accelX = if t < 0.25'f32: 2.8'f32 * sin(t / 0.25'f32 * float32(PI)) else: 0'f32
    let accelZ = if t > 0.15'f32 and t < 0.45'f32: -1.6'f32 else: 0'f32
    let heave = if step == 20: 0.35'f32 else: 0'f32
    let sample = stepSlosh(state, vessel, params, [-accelX, -9.81'f32, -accelZ], 0.01'f32, heave)
    if sample.waveEnergy > peakSample.waveEnergy:
      peakSample = sample

  let mesh = buildConformingLiquidMesh(vessel, params, peakSample, radialRings = 14, angularSides = 40)
  echo fmt"Peak slosh slope=({peakSample.slopeX:.3f}, {peakSample.slopeZ:.3f}) ripple={peakSample.ripple*1000:.2f}mm energy={peakSample.waveEnergy:.5f} spilling={peakSample.spilling}"
  echo fmt"Conforming liquid mesh: {mesh.vertices.len} vertices, {mesh.triangles.len} triangles"

main()
