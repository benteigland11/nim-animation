## Showcase G5 SDF/Fields and SPEC §7.2 Differentiation Benchmark Harness.
## Optional GPU dispatch is strictly guarded by `when defined(animWithGl):`
## so `--core` builds retain zero GL/EGL dependencies.

import std/[math, monotimes, strutils, times]
import ../../contracts/v1
import ../kernel/api as kernelApi
import ./types
import ./optimize
import ./dsl
import ./diff
import ./glsl

when defined(animWithGl):
  import ../device/api as deviceApi

# ---------------------------------------------------------------------------
# Built-in showcase G5 fields
# ---------------------------------------------------------------------------

proc pulsingDiskGpu*(): FieldGraph =
  ## GPU-native pulsing indicator disk SDF matching SPEC §9.2 pulse radius:
  ## F(x, y, z, t) = sqrt(x^2 + y^2) - (0.046 + 0.009 * sin(4*pi*t))
  let raw = sdfField("pulsing_disk_gpu", fcExactSdf,
    sqrt(x * x + y * y) - (0.046'f32 + 0.009'f32 * sin(12.5663706'f32 * t)))
  optimizeField(raw).value

proc morphingSculptureRaw*(): FieldGraph =
  ## Unoptimized AST expansion of the animated G5 morphing sculpture
  ## (moving sphere + pulsing torus + twisted rounded box via smoothUnion).
  sdfField("morphing_sculpture", fcConservativeBound,
    smoothUnion(
      smoothUnion(
        sdSphere(
          translate(vec3(x, y, z), vec3(0.45'f32 * sin(1.5'f32 * t), 0.2'f32 * cos(2.0'f32 * t), 0.0'f32)),
          0.55'f32
        ),
        sdTorus(
          translate(vec3(x, y, z), vec3(-0.35'f32, 0.0'f32, 0.0'f32)),
          0.65'f32 + 0.1'f32 * sin(t),
          0.22'f32
        ),
        0.25'f32
      ),
      sdBox(
        twistY(translate(vec3(x, y, z), vec3(0.0'f32, -0.35'f32, 0.25'f32)), 0.35'f32 * sin(t)),
        vec3(0.35'f32, 0.35'f32, 0.35'f32)
      ) - 0.06'f32,
      0.2'f32
    )
  )

proc morphingSculpture*(): FieldGraph =
  ## CSE + constant-folded G5 morphing sculpture (fcConservativeBound).
  optimizeField(morphingSculptureRaw()).value

proc deepBlendBenchmarkRaw*(): FieldGraph =
  ## SPEC §7.2 deep repeated 8-stage smoothUnion blend + hard `min` CSG seam.
  sdfField("deep_blend_benchmark", fcConservativeBound,
    min(
      smoothUnion(
        smoothUnion(
          smoothUnion(
            smoothUnion(
              smoothUnion(
                smoothUnion(
                  smoothUnion(
                    smoothUnion(
                      sdSphere(translate(vec3(x, y, z), vec3(-1.4'f32, 0.1'f32 * sin(t), 0.0'f32)), 0.42'f32),
                      sdSphere(translate(vec3(x, y, z), vec3(-1.0'f32, 0.2'f32 * cos(t), 0.15'f32)), 0.38'f32),
                      0.22'f32
                    ),
                    sdSphere(translate(vec3(x, y, z), vec3(-0.6'f32, -0.15'f32 * sin(t), -0.15'f32)), 0.4'f32),
                    0.22'f32
                  ),
                  sdSphere(translate(vec3(x, y, z), vec3(-0.2'f32, 0.25'f32 * sin(1.5'f32 * t), 0.1'f32)), 0.36'f32),
                  0.22'f32
                ),
                sdSphere(translate(vec3(x, y, z), vec3(0.2'f32, -0.2'f32 * cos(1.5'f32 * t), -0.1'f32)), 0.41'f32),
                0.22'f32
              ),
              sdSphere(translate(vec3(x, y, z), vec3(0.6'f32, 0.15'f32 * sin(2.0'f32 * t), 0.2'f32)), 0.37'f32),
              0.22'f32
            ),
            sdSphere(translate(vec3(x, y, z), vec3(1.0'f32, -0.1'f32 * cos(2.0'f32 * t), -0.2'f32)), 0.39'f32),
            0.22'f32
          ),
          sdTorus(translate(vec3(x, y, z), vec3(0.0'f32, 0.0'f32, 0.0'f32)), 0.85'f32, 0.16'f32),
          0.25'f32
        ),
        sdSphere(translate(vec3(x, y, z), vec3(1.4'f32, 0.0'f32, 0.0'f32)), 0.42'f32),
        0.22'f32
      ),
      # Hard CSG seam: box intersecting the blended spine
      sdBox(translate(vec3(x, y, z), vec3(0.0'f32, -0.55'f32, 0.0'f32)), vec3(1.6'f32, 0.22'f32, 0.45'f32))
    )
  )

proc deepBlendBenchmark*(): FieldGraph =
  optimizeField(deepBlendBenchmarkRaw()).value

# ---------------------------------------------------------------------------
# SPEC §7.2 Differentiation Optimization Experiment
# ---------------------------------------------------------------------------

func normalErrorAgainst(refJet, testJet: FieldJet, gradEps = 1e-6'f64): float64 =
  ## Computes Euclidean error between unit spatial normals when |g_ref| > gradEps.
  let rx = float64(refJet.d[0]); let ry = float64(refJet.d[1]); let rz = float64(refJet.d[2])
  let rLen = sqrt(rx * rx + ry * ry + rz * rz)
  if rLen <= gradEps:
    return 0.0
  let tx = float64(testJet.d[0]); let ty = float64(testJet.d[1]); let tz = float64(testJet.d[2])
  let tLen = sqrt(tx * tx + ty * ty + tz * tz)
  if tLen <= gradEps:
    return 2.0
  let dx = (rx / rLen) - (tx / tLen)
  let dy = (ry / rLen) - (ty / tLen)
  let dz = (rz / rLen) - (tz / tLen)
  sqrt(dx * dx + dy * dy + dz * dz)

proc runDiffExperiment*(g: FieldGraph, samples: openArray[Vec4],
                        eps: float32 = 1e-4'f32,
                        preferHardware: bool = false,
                        cpuIters: int = 5): Report[FieldExperimentReport] =
  ## Runs the SPEC §7.2 comparison of:
  ## 1. Forward-mode AD over the DAG
  ## 2. Simplified Symbolic Derivative shared DAG
  ## 3. Central-difference baseline
  ## Measures build/lower time, instruction count, temp pressure, CPU eval time,
  ## optional GPU dispatch time (under -d:animWithGl), and normal error.
  let valIssues = validateField(g)
  if kernelApi.hasErrors(valIssues):
    return Report[FieldExperimentReport](issues: valIssues)

  var rows: seq[FieldBenchRow] = @[]
  let iters = max(1, cpuIters)
  var sampleSeq = @samples

  # 1. Forward-mode AD (reference exact derivative baseline for normal comparison)
  let tfBuild0 = getMonoTime()
  let fwdShaderRep = lowerField(g)
  let tfBuild1 = getMonoTime()
  if kernelApi.hasErrors(fwdShaderRep.issues):
    return Report[FieldExperimentReport](issues: fwdShaderRep.issues)

  let tfEval0 = getMonoTime()
  var fwdJets: seq[FieldJet] = @[]
  for _ in 0 ..< iters:
    let r = evalForwardBatch(g, samples)
    if kernelApi.hasErrors(r.issues):
      return Report[FieldExperimentReport](issues: r.issues)
    fwdJets = r.value
  let tfEval1 = getMonoTime()

  var fwdGpuMs = -1.0
  var fwdGpuOk = false
  var fwdGpuRenderer = "cpu-only"
  when defined(animWithGl):
    block:
      var ledger: deviceApi.ResourceCounters
      let cfg = deviceApi.DispatchConfig(preferHardware: preferHardware)
      let tg0 = getMonoTime()
      let gRep = deviceApi.dispatchWithConfig(fwdShaderRep.value, sampleSeq, cfg, ledger)
      let tg1 = getMonoTime()
      if kernelApi.isOk(gRep):
        fwdGpuMs = float64(inNanoseconds(tg1 - tg0)) / 1e6
        fwdGpuOk = true
        fwdGpuRenderer = gRep.value.device.renderer

  rows.add(FieldBenchRow(
    methodKind: dmForward,
    buildMs: float64(inNanoseconds(tfBuild1 - tfBuild0)) / 1e6,
    instrCount: g.ops.len,
    tempPressure: computeFieldTempPressure(g, 5),
    cpuEvalMs: float64(inNanoseconds(tfEval1 - tfEval0)) / (1e6 * float64(iters)),
    gpuDispatchMs: fwdGpuMs,
    gpuExecuted: fwdGpuOk,
    gpuRenderer: fwdGpuRenderer,
    maxValErr: 0.0,
    maxNormalErr: 0.0,
    samples: samples.len
  ))

  # 2. Simplified Symbolic Derivative Shared DAG
  let tsBuild0 = getMonoTime()
  let symRep = buildSymbolicGrad(g)
  if kernelApi.hasErrors(symRep.issues):
    return Report[FieldExperimentReport](issues: symRep.issues)
  let symShaderRep = lowerSymbolic(symRep.value)
  let tsBuild1 = getMonoTime()
  if kernelApi.hasErrors(symShaderRep.issues):
    return Report[FieldExperimentReport](issues: symShaderRep.issues)

  let tsEval0 = getMonoTime()
  var symJets: seq[FieldJet] = @[]
  for _ in 0 ..< iters:
    let r = evalSymbolicBatch(symRep.value, samples)
    if kernelApi.hasErrors(r.issues):
      return Report[FieldExperimentReport](issues: r.issues)
    symJets = r.value
  let tsEval1 = getMonoTime()

  var symValErr = 0.0
  var symNormErr = 0.0
  for i in 0 ..< samples.len:
    symValErr = max(symValErr, abs(float64(symJets[i].value) - float64(fwdJets[i].value)))
    if not fwdJets[i].derivUndefined:
      symNormErr = max(symNormErr, normalErrorAgainst(fwdJets[i], symJets[i]))

  var symGpuMs = -1.0
  var symGpuOk = false
  var symGpuRenderer = "cpu-only"
  when defined(animWithGl):
    block:
      var ledger: deviceApi.ResourceCounters
      let cfg = deviceApi.DispatchConfig(preferHardware: preferHardware)
      let tg0 = getMonoTime()
      let gRep = deviceApi.dispatchWithConfig(symShaderRep.value, sampleSeq, cfg, ledger)
      let tg1 = getMonoTime()
      if kernelApi.isOk(gRep):
        symGpuMs = float64(inNanoseconds(tg1 - tg0)) / 1e6
        symGpuOk = true
        symGpuRenderer = gRep.value.device.renderer

  rows.add(FieldBenchRow(
    methodKind: dmSymbolic,
    buildMs: float64(inNanoseconds(tsBuild1 - tsBuild0)) / 1e6,
    instrCount: symRep.value.ops.len,
    tempPressure: computeSymbolicTempPressure(symRep.value),
    cpuEvalMs: float64(inNanoseconds(tsEval1 - tsEval0)) / (1e6 * float64(iters)),
    gpuDispatchMs: symGpuMs,
    gpuExecuted: symGpuOk,
    gpuRenderer: symGpuRenderer,
    maxValErr: symValErr,
    maxNormalErr: symNormErr,
    samples: samples.len
  ))

  # 3. Central-difference baseline
  let tcBuild0 = getMonoTime()
  let cdShaderRep = lowerCentralDiff(g, eps)
  let tcBuild1 = getMonoTime()
  if kernelApi.hasErrors(cdShaderRep.issues):
    return Report[FieldExperimentReport](issues: cdShaderRep.issues)

  let tcEval0 = getMonoTime()
  var cdJets: seq[FieldJet] = @[]
  for _ in 0 ..< iters:
    let r = evalCentralDiffBatch(g, samples, eps)
    if kernelApi.hasErrors(r.issues):
      return Report[FieldExperimentReport](issues: r.issues)
    cdJets = r.value
  let tcEval1 = getMonoTime()

  var cdValErr = 0.0
  var cdNormErr = 0.0
  for i in 0 ..< samples.len:
    cdValErr = max(cdValErr, abs(float64(cdJets[i].value) - float64(fwdJets[i].value)))
    if not fwdJets[i].derivUndefined:
      cdNormErr = max(cdNormErr, normalErrorAgainst(fwdJets[i], cdJets[i]))

  var cdGpuMs = -1.0
  var cdGpuOk = false
  var cdGpuRenderer = "cpu-only"
  when defined(animWithGl):
    block:
      var ledger: deviceApi.ResourceCounters
      let cfg = deviceApi.DispatchConfig(preferHardware: preferHardware)
      let tg0 = getMonoTime()
      let gRep = deviceApi.dispatchWithConfig(cdShaderRep.value, sampleSeq, cfg, ledger)
      let tg1 = getMonoTime()
      if kernelApi.isOk(gRep):
        cdGpuMs = float64(inNanoseconds(tg1 - tg0)) / 1e6
        cdGpuOk = true
        cdGpuRenderer = gRep.value.device.renderer

  rows.add(FieldBenchRow(
    methodKind: dmCentralDiff,
    buildMs: float64(inNanoseconds(tcBuild1 - tcBuild0)) / 1e6,
    instrCount: g.ops.len * 9, # 9 primal evaluations per sample
    tempPressure: computeFieldTempPressure(g, 1) + 5,
    cpuEvalMs: float64(inNanoseconds(tcEval1 - tcEval0)) / (1e6 * float64(iters)),
    gpuDispatchMs: cdGpuMs,
    gpuExecuted: cdGpuOk,
    gpuRenderer: cdGpuRenderer,
    maxValErr: cdValErr,
    maxNormalErr: cdNormErr,
    samples: samples.len
  ))

  discard sampleSeq
  Report[FieldExperimentReport](
    value: FieldExperimentReport(
      fieldId: string(g.id),
      fieldClass: g.class,
      rows: rows
    ),
    issues: @[]
  )

proc formatExperimentTable*(rep: FieldExperimentReport): string =
  var lines: seq[string] = @[]
  lines.add("=== SPEC §7.2 Experiment: " & rep.fieldId & " [" & $rep.fieldClass & "] (N=" &
            (if rep.rows.len > 0: $rep.rows[0].samples else: "0") & ") ===")
  lines.add("Method        | Build(ms) | Ops  | Temp(f32) | CPU(ms) | GPU(ms) | MaxValErr | MaxNormErr | Renderer")
  lines.add("--------------+-----------+------+-----------+---------+---------+-----------+------------+---------")
  for r in rep.rows:
    let gpuStr = if r.gpuExecuted: formatFloat(r.gpuDispatchMs, ffDecimal, 2) else: "n/a"
    lines.add(
      alignLeft($r.methodKind, 13) & " | " &
      align(formatFloat(r.buildMs, ffDecimal, 3), 9) & " | " &
      align($r.instrCount, 4) & " | " &
      align($r.tempPressure, 9) & " | " &
      align(formatFloat(r.cpuEvalMs, ffDecimal, 3), 7) & " | " &
      align(gpuStr, 7) & " | " &
      align(formatFloat(r.maxValErr, ffScientific, 2), 9) & " | " &
      align(formatFloat(r.maxNormalErr, ffScientific, 2), 10) & " | " &
      r.gpuRenderer
    )
  lines.join("\n") & "\n"
