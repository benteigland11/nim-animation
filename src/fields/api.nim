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

