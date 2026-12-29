## Public API facade for Ticket G5-KERN (src/fields/api.nim):
## Extended Differentiable SDF/Field Compiler, DAG Optimizer, Three Differentiation
## Engines (Forward AD, Simplified Symbolic DAG, Central Difference), GLSL 430 Lowering,
## and SPEC §7.2 Optimization Experiment.
## Zero GL/EGL dependencies in `--core`; optional GPU dispatch guarded by `-d:animWithGl`.

import ./types
import ./optimize
import ./dsl
import ./diff
import ./glsl
import ./showcase

export types, optimize, dsl, diff, glsl, showcase

when defined(animWithGl):
  import ../../contracts/v1
  import ../kernel/api as kernelApi
  import ../device/api as deviceApi

  proc dispatchField*(g: FieldGraph, inputs: seq[Vec4],
                      preferHardware: bool = false,
                      ledger: var deviceApi.ResourceCounters): Report[deviceApi.DispatchResult] =
    ## Lowers `g` to SPEC §8.2 GLSL 430 compute shader and dispatches on EGL/GL device.
    let shRep = lowerField(g)
    if kernelApi.hasErrors(shRep.issues):
      return Report[deviceApi.DispatchResult](issues: shRep.issues)
    let cfg = deviceApi.DispatchConfig(preferHardware: preferHardware)
    deviceApi.dispatchWithConfig(shRep.value, inputs, cfg, ledger)
