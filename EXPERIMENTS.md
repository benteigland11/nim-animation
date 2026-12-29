# Feasibility tests and evidence

These are small, independent probes for the specification. Their job is to make a proposed invariant falsifiable before it becomes expensive to change. They are deliberately separate from the production modules assigned in [SWARM.md](SWARM.md).

## Reproduce

Use Bash with Nim 2.2.10 and its normal C compiler on Linux. From the package root run the following.

```sh
bash probes/run.sh --core
bash probes/run.sh
```

Core uses only Nim, the C toolchain and normal shell utilities. Full mode additionally needs glslangValidator, EGL and desktop GL headers and link libraries, a surfaceless EGL context with compute support, and a Python interpreter with jsonschema supporting draft 2020-12. Set PYTHON to the desired interpreter. By default the script tries python3 then /usr/bin/python3. The software path uses EGL_PLATFORM=surfaceless and LIBGL_ALWAYS_SOFTWARE=1. For an available device try LIBGL_ALWAYS_SOFTWARE=0 and inspect the actual renderer reported by GL. An environment variable alone cannot prove hardware execution.

The script creates a temporary build tree and removes it on exit. No Nimble downloads, network access or project-local cache are needed. Running it again does not replace the recorded [probe log](evidence/probes.txt). The compiler may print a transient path for the generated compute shader. The log describes a Linux x86-64, Nim 2.2.10, glslang 16.2.0, Mesa 26.3.2 run. GL reported llvmpipe, a software renderer. No discrete or integrated GPU measurement was made.

## Results and implications

| Independent test | Observed | What remains |
|---|---|---|
| [Space and bake](probes/checkspaces.nim) | Four invalid combinations rejected. Typed position was 12 bytes. Sixty positions computed at compile time and checked at runtime. | General space correctness, angle types, arbitrary matrices and large bake costs |
| [Layout](probes/block.vert) | Natural host layout was 40 bytes. Explicit padding and reflected std140 both gave 64 bytes with eye at 16, lights at 32 and stride 16. | A descriptor generator, wrong-layout test and real uniform readback |
| [Forward derivatives](probes/motion.nim) | 3,840 surface samples passed. Maximum absolute normal-speed error 4.7683716 × 10⁻⁷ m/s against an analytic solution. | Automatic graph lowering, nonsmooth fields and device derivatives |
| [Single source](probes/shader.nim) and [dispatch](probes/dispatch.c) | A Nim macro produced an executable Nim function and GLSL from one polynomial. Division was deliberately rejected. All 1,027 primal outputs agreed with an independent float64 calculation within tolerance. Max CPU–GL difference was 0 on this run. | Target device, nontrivial functions, source maps, error recovery and GL derivative readback |
| [Clock and transfer](probes/transfer.nim) | Seven anchors, 240 permuted seeks and 234 shifted cargo samples passed. Frame 30,000 at 30000/1001 mapped to 48,048,000 ticks. | General planner, malformed dependencies, animated camera and production seek performance |
| [Camera envelope](probes/transfer.nim) | Eight extreme corners of a conservative moving-box envelope had a minimum projected margin of 91.16 pixels at 640×360. | Occlusion, pixel coverage, composition and actual visual review |
| [Lifetime](probes/lifetime.nim) | Zero of two nodes in a cycle had been destroyed on function return. Both were destroyed after explicit ORC collection. | Frame latency, leak testing and resource ownership in a running renderer |
| [Contracts](contracts/ports.nim) and [runner](probes/run.sh) | Nim checked shared declarations. Both example records passed schema validation. Four invalid mutations failed validation. | Production implementations matching every port, strict parsing and semantic checks |

### Limits that matter for implementation

- The spatial experiment uses a small standalone row-indexed matrix. The production convention is explicitly column-indexed. The two must not be wire-cast. The production tests must use the contract convention.
- The transfer oracle assumes fixture order, one magnetic head and one binding. It intentionally gives implementers a known numeric result without supplying their general scheduler. It does not render any pixels.
- The field probe uses a tiny, untyped syntax macro and one expression. Its float literals are chosen for exact representation. General syntax handling and arbitrary float formatting require additional tests. It is independent of Shady. The C file is a small test driver with process-lifetime cleanup on error. Production needs cleanup on every return.
- The SPIR-V layout check uses a Vulkan-target vertex shader. The readback test uses a separate OpenGL compute shader with std430 vectors and scalar results. Do not infer verification of the first block's uploaded bytes from the second test.
- The derivative test uses operator-overloaded forward-mode values on CPU. The shader probe measures the scalar field only. The two tests do not establish an end-to-end differentiating shader compiler.
- Compiler checks, arithmetic and projection bounds cannot establish final appearance. No animation or rendered still is claimed in this package. G2 and G4 require separately recorded visual reviews.

## References for implementation decisions

The [Nim manual](https://nim-lang.org/docs/manual.html) covers distinct types, macros, compile-time statement evaluation and generics. The [memory management guide](https://nim-lang.org/docs/mm.html) distinguishes ARC from ORC. The [compiler guide](https://nim-lang.org/docs/nimc.html) explains why a semantic check alone does not exercise every build stage.

[Shady](https://github.com/treeform/shady) documents a Nim shader subset and backend targets. [ComputeSim](https://github.com/planetis-m/compute-sim) covers CPU workgroup simulation and limitations. Neither package is installed or required by these probes. Compare [Slang's automatic differentiation](https://docs.shader-slang.org/en/stable/external/slang/docs/user-guide/07-autodiff.html) when assessing whether to maintain custom derivative code. The [Khronos layout guide](https://docs.vulkan.org/guide/latest/shader_memory_layout.html) and [shader interface rules](https://docs.vulkan.org/spec/latest/chapters/interfaces.html) are relevant to the layout tests.

[Stam and Schmidt on implicit velocity](https://www.cs.jhu.edu/~misha/ReadingSeminar/Papers/Stam11.pdf) motivates the distinction between normal motion and full material velocity. [MoVer](https://arxiv.org/abs/2502.13372) motivates evaluating explicit motion predicates and repair loops. [FrontierAnimation](https://arxiv.org/abs/2612.33372) motivates physical interaction diagnostics. [Agentic Programming of Articulated Motion](https://arxiv.org/abs/2612.25288) motivates persistent editable motion programs. These sources suggest research directions. None establishes a Nim advantage in model performance.
