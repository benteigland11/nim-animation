# A Nim compiler for editable 3D animation

**Design baseline 1 • December 26, 2026 • proposed implementation**

The unit of creative work is an editable shot. An author writes ordinary Nim to describe shapes, motion, relations and appearance. A compiler checks that program, turns it into a replayable scene, and explains failures in terms of the author's objects. A human can ask for a precise change and expect everything outside its consequences to remain stable.

[Swarm instructions](SWARM.md) · [Evidence](EXPERIMENTS.md) · [Data contracts](contracts/v1.nim) · [Function contracts](contracts/ports.nim)

## 1. What success looks like

A director gives an agent this note.

> Let the magnet hesitate for six more frames before it makes contact. Keep the lift smooth, keep the load attached, leave the camera alone, and show me where it lands.

The agent changes one timing dependency. The compiler resolves downstream events, checks the available time, evaluates the changed motion, and returns the exact frames worth reviewing. The camera and all unrelated assets keep their identities. The director can compare the revised shot against the original without generating either one again from a prompt.

A second note asks for a status light on the magnet that pulses while the load is attached. Its procedural field has a single editable expression. The author can inspect its value and derivatives in Nim, generate a shader, trace a bad pixel back to a source location and run the same test again after a change.

### 1.1 Product hypotheses

1. Explicit types and relations reduce the number of visible faults that reach the first render.
2. A common representation for numerical kernels reduces the cost of isolating differences between host math and shader execution.
3. Stable identities, absolute sampling and named events make revisions cheaper than repeating a whole shot.
4. A small, well-documented vocabulary can offset a model's relative unfamiliarity with Nim. Measure this against matched alternatives in §16.

A fast renderer helps iteration. The primary measures are time to an accepted edit, untouched details preserved, failure localization and repair cost. A benchmark that rewards a fast black frame fails the product goal.

### 1.2 Scope by release

| Gate | Deliverable | Evidence required |
|---|---|---|
| G0 | Shared vocabulary and executable probes | Clean checkout builds contracts and runs core checks |
| G1 | Direct Nim authoring and strict JSON interchange for the same transfer shot | Identical resolved content, event table, shuffled seek test and failing mutations |
| G2 | CPU reference preview and frame inspection | Complete 240-frame run, images, IDs, depth, manifests and visual review |
| G3 | Restricted kernel compiler, derivatives, layout and compute dispatch | CPU, independent reference, reflected layout and actual shader readback including gradients |
| G4 | One combined procedural shot, edit and verification | Animated field mounted on the moving head, hardware run, reviewed output and repair transcript |
| G5 | Reusable production tools | Mesh assets, materials, constraints, export, cache economics and comparative model evaluation |

G2 and G3 may proceed in parallel. Each earlier artifact remains runnable. A software GL result qualifies the portable part of G3. G4 requires a separately identified physical graphics device. Skip unsupported targets explicitly.

**Deferred beyond G4** — full global illumination, cloth, character rigs, general rigid-body dynamics, arbitrary shader control flow, differentiating a renderer, node editors, distributed rendering and multiple graphics platforms. Keep extension seams for these without making them prerequisites. No user account, cloud inference, plugin service or proprietary model is needed to build or play a local shot.

## 2. Architecture and execution boundaries

```text
trusted Nim builder ─┐
                     ├─ Shot → validation → Plan → sample(tick) → Snapshot
strict JSON reader ──┘                                  │            │
                                                        │       CPU reference
Nim scalar expression → validated Kernel → value + d     │            │
                              └→ GLSL + line map → GL dispatch       │
                                                        └─ combined frame
                                                              │
                                               inspect → evidence → revision
```

There are two representations. The scene owns entities, tracks, timing and material references. A kernel owns an acyclic numerical expression. Both carry source locations. A scene can refer to a kernel by stable ID. A kernel receives only declared numeric inputs and cannot access the scene graph. Never lower arbitrary filesystem operations, memory management, framework callbacks or a whole animation program into shader code.

### 2.1 Components and responsibilities

| Component | Consumes | Produces | Forbidden coupling |
|---|---|---|---|
| Authoring | Nim values, builders, restricted macro calls | Shot, Kernel, source spans | Graphics context at import time |
| Reader | Versioned UTF-8 JSON | Checked Shot or issues | Evaluating embedded expressions |
| Planner | Shot | Immutable Plan and ordered cues | Wall clock, mutable global registry |
| Sampler | Plan and integer tick | Self-contained Snapshot | Previous frame state in G1 |
| Field compiler | Validated scalar graph | CPU evaluation, Jet, shader, source map | Backend-specific types in author API |
| Backend | Snapshot, shader, explicitly packed resources | Image or readback, capabilities, logs | Retiming or rewriting animation |
| Inspector | Frame data, image passes and task expectations | Issues, witness frames and numeric measurements | Treating detected intent as proof |
| Driver | Commands, artifacts, budgets | Exit status, manifests, evidence | Global edits to the user's source |

Use Nim 2.2.10, its C backend, ORC, checked development builds and an optimized build with explicit validation retained. Linux x86-64 is the initial reference environment. Pin versions in the build report. Keep core modules on the standard library. Use small isolated C bindings where platform headers are needed. Python is acceptable for independent test tooling. A deployed scene must not require Python for evaluation.

### 2.2 Public boundary

[contracts/v1.nim](contracts/v1.nim) is the only definition of shared in-memory records for G1–G3. [contracts/ports.nim](contracts/ports.nim) specifies procedure signatures. Assign each implementation to its corresponding proc type in a compile test. Use direct calls in hot code. Pass collections as borrowed read-only values by convention. Never mutate a caller's sequence through an alias. Never serialize a Nim object by dumping its memory.

A Report with at least one error has no usable value. Warnings can accompany a value. Translate expected user faults into issues. Treat assertion failures and broken internal invariants as defects. Keep the original error and suppress duplicate downstream symptoms. No global last-error slot.

The following is the target authoring style. Only the contracts and files in probes exist at handoff. Builder names below are proposed public names. Normalize them to the contract before evaluation.

```nim
let contact = shot.at("contact", frame = 36)
let locked  = shot.after("locked", contact, frames = 6)
let lift    = shot.after("lift", locked, frames = 2)
let high    = shot.after("high", lift, frames = 30)

shot.move(head, lift, high,
          worldPoint(-1, 0.7, 0), worldPoint(-1, 1.7, 0))
shot.attach(head, cargo, locked, release, localOffset(0, -0.4, 0))
```

Provide a compilable, complete example first. Add syntax sugar only after it lowers to identical records and produces diagnostics at the call site. Every convenience macro needs an expansion test, a readable expanded form and a plain procedure alternative. Restrict creativity least at the scene level and most at the numerical boundary.

### 2.3 Trust model

Authoring Nim is executable code, including during compilation. Treat externally supplied scenes as data by default. The reader accepts the closed JSON schema and never invokes Nim. For trusted source, a separate build process produces a scene artifact. For automated generation, isolate compiler and executable with a read-only toolchain, explicit input mounts, a temporary writable output directory, no credentials or network, and time, disk and memory limits. Pass argument vectors, avoid shell interpolation, and reject absolute asset paths, traversal and symlink escapes. A macro whitelist alone cannot sandbox Nim. Never accept raw shader strings in the public JSON path.

## 3. Space, dimensions and representation

### 3.1 World coordinate convention

Use metres, seconds, radians and linear RGB. World space is right-handed, +Y up. A camera looks along local −Z, +X right. A view-space point in front has negative Z. Use column vectors and matrices indexed as cols[column][row]. Transform application reads right to left. The product view × model maps local to view. G1 instances contain translation only and store full linear dimensions separately.

A camera constructs forward = normalize(target − eye), right = normalize(cross(forward, up)), corrected up = cross(right, forward). Reject coincident eye and target, an up vector parallel to forward, nonfinite values, a field of view outside (0, π) and clipping intervals failing 0 < near < far. Use vertical FOV. Perspective divide has a separate check on w. The OpenGL reference convention is NDC depth [−1,1]. Explicit conversion belongs at any later zero-to-one backend boundary. Image row zero is top. Readback has exactly one origin conversion.

### 3.2 Semantic types and permitted operations

| Input | Operation | Result |
|---|---|---|
| Point[S], Point[S] | subtract | Direction[S] |
| Point[S], Direction[S] | add | Point[S] |
| Affine[A,B], Point[A] | apply with w=1 | Point[B] |
| Affine[A,B], Direction[A] | apply with w=0 | Direction[B] |
| Affine[A,B], Normal[A] | inverse transpose, normalize | Report of Normal[B] |
| Affine[B,C], Affine[A,B] | compose | Affine[A,C] |
| View position, projection | project | Four-component clip coordinate before division |

The math owner supplies distinct angular, length and duration types at the user boundary and explicitly named conversion procedures. In the transfer interchange, suffixes and field definitions specify units. A raw float is permitted at the decoder, numeric kernel and packing boundaries. Ban implicit converters between spaces. Treat explicit casts as auditable escape hatches. Generic Local prevents mixing local with world. Two different object-local frames still need matching owner IDs or separate phantom tags. The compiler cannot infer handedness or guarantee semantic truth from mislabeled values.

Reject inverse operations on singular or badly conditioned transforms. Test a nonuniform scale and oblique normal against transformed tangents, with normalized dot magnitude below 1e−5. Test point vs direction under translation, composition order and projection of the target to image center. Include failing-compile tests alongside positive controls so a missing import cannot make the negative suite green.

### 3.3 Numerical rules

Animation time and dependency resolution use checked integers. Use float64 for interval ratios, reference calculations and sensitive reductions. Store GPU-facing values as float32. Compare using absolute plus relative tolerance with finite operands. NaN and infinity always fail before a tolerance comparison. Distinguish normalization at zero, domain errors and nondifferentiable inputs. Never silently replace invalid geometry with the origin. A diagnostic preview may highlight invalid pixels in magenta and must still exit as failed.

## 4. Scene format, identity and planning

[transfer.json](contracts/transfer.json) defines the baseline. Its [schema](contracts/transfer.schema.json) describes the wire structure. The reader must also enforce semantics. The implementation may validate manually in Nim. Reject duplicate JSON keys before lossy decoding, trailing data, unknown fields, unsupported versions, numeric overflow, invalid UTF-8 and missing IDs. Cap the input at 16 MiB and nesting at 32 levels. The schema caps record collections at 65,536. The initial renderer may enforce smaller documented capacity limits before allocation.

| Record | Wire order and meaning |
|---|---|
| rate | [positive numerator, positive denominator] frames per second |
| boxes | Each box has a stable id, world center, full extent and linear diffuse albedo |
| events | [id, predecessor or empty origin, nonnegative integer delta in frames] |
| tracks | [target box, first event, last event, world start center, world end center] |
| bindings | [parent, child, inclusive first event, exclusive last event, offset in parent local metres] |
| camera | World eye, look target, up hint, vertical angle in radians and clipping distances in metres |

IDs match the schema, are case-sensitive and unique within entity and event namespaces. References are explicit. UTF-8 source paths are relative to the package. A source Span uses one-based line and byte column. Use empty path and zero coordinates only for generated code without an author location. Sort instances by ascending ASCII ID for stable label assignment. Removing an entity may change labels, so compare object IDs across revisions.

### 4.1 Resolution algorithm

1. Parse into temporary records carrying frame deltas. Reduce the rational rate by gcd and reject rates outside 1–240 fps for this release.
2. Validate identifiers, references, bounds and finite geometry. Build the event dependency graph independent of declaration order. Each event has at most one predecessor. Origin is frame zero.
3. Resolve absolute frame numbers with a stable topological traversal. Use ID as the tie breaker. Report a concrete cycle path or missing predecessor. Enforce the shot domain before converting to ticks.
4. Map each absolute frame to its nearest tick. Store Event.delta in the in-memory Shot as the difference between the rounded absolute event and predecessor ticks. For an origin event subtract zero. Both high-level builders and JSON must use this normalization. Preserve frame expressions in editable source. A retime recompiles those expressions.
5. Resolve the normalized Shot to Plan. Sort cues by (tick, ID). Reject empty and reversed spans, overlapping writers and discontinuities. Validate binding dependencies at each interval boundary. For G1 permit at most one binding per child, no nested bindings and no track on a bound child. Reject richer graphs explicitly.
6. Freeze the plan. Keep external resources out of it. Snapshot evaluation is read-only. Reordering independent inputs produces identical motion and labels.

Track ranges are half-open. At the final tick a track has reached its exact endpoint. Before its first segment an entity stays at home. In gaps hold the previous endpoint. At a shared boundary both endpoint values must agree within 1e−6 m. Match the first segment start to home. Interpolate in world metres with s = u²(3 − 2u), u = clamp((t − start)/(end − start),0,1). Endpoints have zero velocity. Do not assume zero acceleration or physical actuation.

For active bindings place the child at the parent's sampled center plus the offset. At bind time match the previous unconstrained child pose within 1e−5 m. At release freeze the child at the parent's pose sampled at the exact release tick plus offset. This calculation must work on a cold seek. The baseline magnet is idealized, with no dynamic simulation. Check transfer-specific ordering through the example's named assertions. Avoid special-casing the words “lift” or “cargo” in the general planner.

## 5. Time, sampling and reproducibility

Use 48,000 ticks per second. Origin is frame 0. For a reduced rate n/d compute tick(f) = floor((f × 48000 × d + floor(n/2)) / n) for nonnegative frames. Check all products for overflow. Exact halves round up. For example, frame 44 at 30 fps is tick 70,400. At 30000/1001 fps, frame 30,000 is tick 48,048,000. Never accumulate rounded frame durations.

A shot of N frames samples [0,N). An event may land at N as an interval endpoint. The sampler accepts ticks in [0,tick(N)) and may internally evaluate terminal values at tick(N). Reject other requests. A loop resolves by explicit modulo only if marked as a loop in a future contract. Validate position and derivative at the seam. The transfer is a one-way move.

G1 has no frame-to-frame integration. Later simulations must freeze the solver version, fixed substep, reduction order, iteration count and seed. For random seeking restore the latest preceding checkpoint and replay. Key randomness by global seed, stable entity ID, named stream and integer sample index. Never consume a global random stream during traversal. Compare decoded scene state bitwise for the same executable and profile. Cross-device comparisons use numeric and visual tolerances. Avoid promises of bitwise identical vendor math.

## 6. Canonical shot and edit oracle

The magnet starts above the left side of an industrial floor. It descends, acquires the orange crate, lifts it, crosses the floor and lowers it onto the right side. After release the magnet retracts. At 30 fps, 240 output frames cover eight seconds. The head bottom at contact must coincide with the cargo top at y=0.6 m. The crate bottom rests at y=0. The camera remains fixed.

| Frame | Action | Head center (x,y) | Cargo center (x,y) |
|---:|---|---|---|
| 0 | Establish | (−1,1.7) | (−1,0.3) |
| 36 | Contact | (−1,0.7) | (−1,0.3) |
| 42 | Lock | (−1,0.7) | (−1,0.3) |
| 44 | Lift begins | (−1,0.7) | (−1,0.3) |
| 59 | Half lift | (−1,1.2) | (−1,0.8) |
| 74–84 | High hold | (−1,1.7) | (−1,1.3) |
| 114 | Mid transfer | (0,1.7) | (0,1.3) |
| 144–154 | Over destination | (1,1.7) | (1,1.3) |
| 169 | Half descent | (1,1.2) | (1,0.8) |
| 184 | Land | (1,0.7) | (1,0.3) |
| 190 | Release | (1,0.7) | (1,0.3) |
| 196 | Retract begins | (1,0.7) | (1,0.3) |
| 226–239 | Final hold | (1,1.7) | (1,0.3) |

All z centers are zero. Compare against the table within 1e−5 m. Check all frames and quarter-frame samples for penetration greater than 1e−5 m and separation while locked. These samples offer evidence for this shot. For the simple monotonic tracks also bound the extrema analytically. Discrete tests alone do not establish continuous collision freedom for new motion.

**Edit A.** Change contact's 36 to 42. The initial descent stretches. Lock moves to 48, lift to 50 and park to 232. For f=0…233, revised cargo(f+6) must equal baseline cargo(f). Head motion matches under that shift from baseline frame 36. Camera, floor, albedos, object IDs, frame count and frame rate remain unchanged.

**Edit B.** Starting from A, pin lift to [lift,start,44]. Expect TIME003 at frame 44 with the four-frame discrepancy and a suggested repair. Keep the previous good plan usable. Repair the link to locked + 2, then verify the same result as A. This is the origin of [issue.json](contracts/issue.json).

**Edit C.** Change cargo albedo only. All transforms, labels, depth and motion measurements must be identical. In the direct-light G2 reference only visible cargo color may change. Later indirect illumination will require a broader image expectation.

## 7. Numerical kernel compiler

### 7.1 Authoring and lowering

The first field is F(x,y,z,t) = (x−2t)² + y² + z² − (1+0.5t)². Its zero set is a sphere moving at 2 m/s along X while expanding at 0.5 m/s. Use seconds for t. F has units of squared length. It is **not** a signed distance function. Marching rays by F can skip the surface. Use analytic intersection for this sphere, a bracketed root search on bounded segments, or an independently justified distance bound.

Accept only x, y, z, t, finite float32 literals, parentheses, binary addition, subtraction and multiplication for G3. Express unary minus as zero minus operand or normalize it at the frontend. Reject calls, captured variables, division, mutation, pointers, indexing, implicit integer conversions and runtime loops with KERN001 and the source span. Provide a plain typed builder for the same graph. The source macro parses a small expression tree without executing it. A typed call outside the subset is still outside the subset.

Lower once to a topologically ordered array of Instructions (Instr). Indices are zero-based. An input or literal has both operands −1. An arithmetic op has two earlier operands. The last instruction is the result. Kernel ID is stable. Reject zero length, more than 4,096 nodes, invalid indices and nonfinite constants. Validate before evaluation or lowering. Map each instruction to the originating expression. Preserve all generated line associations when common subexpressions merge.

Emit simple statements with named temporaries in graph order and explicit parentheses. Generate float literals that round-trip to the same float32. Fold only operations with matching target semantics. Do not reorder arithmetic, apply fast-math identities or assume fused execution. Keep a dump command for input graph, optimized graph, source map and final shader. Limit generated shader size to 1 MiB for this stage. Reject expansion over budget with the contributing source span.

### 7.2 Differentiation and control cases

Use forward-mode automatic differentiation over the graph for the first implementation. Every scalar carries a value and four partials in x,y,z,t order. Inputs get the corresponding unit basis, literals get zero. The backend emits a value-only variant for work that never requests a derivative.

| Node | Primal | Derivative |
|---|---|---|
| add(a,b) | a+b | da+db |
| sub(a,b) | a−b | da−db |
| mul(a,b) | ab | b da+a db |

Generate both CPU and GLSL from those operations. Avoid an unbounded expansion of symbolic trees. Compare the generated path against a separately written float64 analytic oracle. For the sphere with q=x−2t and r=1+0.5t, the partials are (2q,2y,2z,−4q−r). Include negative coordinates, zeros, arbitrary off-surface points and points on both sides of the boundary. The CPU and GPU paths sharing the same mistake must fail against the oracle.

Where the spatial gradient g has length above 1e−7 in this fixture, the normalized gradient gives the outward normal and −Ft/length(g) gives signed normal speed on the zero set. At t=0 the +X, −X and +Y poles have signed speeds 2.5, −1.5 and 0.5 m/s. At the center report an invalid normal. General fields require a scale-aware threshold. Tangential velocity is underdetermined. Carry a material coordinate map or explicit velocity when motion blur, surface tracking or friction requires it.

Later extend the rule table with division, sqrt, sin, cos, abs, min, max, dot, length and smooth unions. Each new operation needs a domain, derivative, CPU implementation, lowering, edge tests and target error budget. Define a deterministic winner at a hard CSG tie and flag the derivative as undefined there. A gradient is not a proof that a field is safe for sphere tracing. Classify fields by exact distance, conservative bound or general implicit before selecting an intersection method.

**Optimization experiment.** Compare forward propagation with simplified symbolic derivatives on a shared DAG and a central-difference baseline. Measure compile time, instruction count, temporary pressure, device time and normal error separately. Include a deep repeated blend and a hard seam. Adopt symbolic rewriting only when it wins a measured case without reducing diagnostics.

## 8. Graphics interface and memory layout

### 8.1 Initial backend choice

Start with desktop GLSL 430 compute, OpenGL 4.3 or higher and an EGL headless test context on Linux. It is a narrow way to exercise generated code and retrieve numeric results. Keep the CPU renderer usable without an EGL library. An alternate backend can later consume the same graph. Evaluate Shady on the pinned toolchain as an adapter, including error locations and supported operations. Use it if the tested subset and layout contract match. Direct small GLSL lowering is the baseline fallback. Neither a successful translation nor a simulated subgroup establishes device correctness.

### 8.2 Portable transfer records

The canonical std140 Scene block is a float time, a vec3 eye and vec3 lights[2], in that order. Define one ordered field descriptor. Generate shader declaration, host writer, manifest and static size assertions from it. Verify independently against compiler reflection. The first transfer target is little-endian IEEE float32.

| Bytes | Content |
|---|---|
| 0–3 | time |
| 4–15 | zero padding |
| 16–27 | eye xyz |
| 28–31 | zero padding |
| 32–43 | lights[0] xyz |
| 44–47 | zero padding |
| 48–59 | lights[1] xyz |
| 60–63 | zero padding |

PackScene writes exactly 64 bytes. Validate byte-for-byte with distinct positive and negative test values. Reflect names, offsets, scalar width, array count, stride and block size. A shader that never reads a member may optimize it away. Use a sentinel pass that reads every member back. On a mismatch fail with LAYOUT001 before submitting scene work. Keep this std140 example separate from the std430 data buffers below. Query device alignment for buffer range offsets. Array stride and buffer range alignment are separate properties.

For G3 numeric comparison bind read-only vec4 samples to std430 binding 0, write-only float primal values to binding 1 and write-only vec4 derivatives to binding 2. Strides are 16, 4 and 16 bytes. Allocate N records in each buffer, validate equal capacities, initialize output with NaN sentinels and read each written component. Empty input returns an empty result without dispatch. Use 64 invocations per workgroup and ceil(N/64) groups with an out-of-range guard. Check device workgroup and buffer limits before allocation. Split larger workloads deterministically or reject with a capacity issue. No inter-group synchronization in G3.

Make memory writes visible to the consumer. For GL buffer readback, issue GL_BUFFER_UPDATE_BARRIER_BIT before glGetBufferSubData. Different consumers need their own appropriate barriers. Own GL state on one thread, capture compile/link logs and renderer identity, and destroy buffers, programs, contexts and surfaces on success or failure. Avoid blocking readback in interactive rendering except when a probe requests it.

### 8.3 Acceptance matrix

- Run N = 0, 1, 63, 64, 65 and 1,027. Include an unsupported op and a corrupt index. Compare each backend to independent expected numbers, including all derivative lanes, using abs(error) ≤ 2e−5 + 3e−6 × abs(reference) for the bounded fixture inputs. Report max, p99 and failing coordinates.
- Change one packing stride in a test double. Require LAYOUT001 before dispatch. Drop the last invocation in a test double and verify the sentinel is detected.
- Save vendor, renderer, driver, GL version, shader digest and layer used. Distinguish validation only, software dispatch, hardware dispatch and skipped. A CPU fallback must be visible to the caller.
- Target-specific layouts for WGSL, Metal, HLSL or Vulkan must pass their own reflection and readback suite. A new target changes no author syntax.

## 9. Reference image and combined shot

### 9.1 G2 reference

A minimal CPU ray/box renderer gives reviewers an independent geometric reference while the field compiler is being built. Ray origins are at the eye. For pixel (i,j), use u=2(i+0.5)/width−1, v=1−2(j+0.5)/height. Normalize forward + right × u × aspect × tan(vfov/2) + correctedUp × v × tan(vfov/2). Intersect the three axis-aligned boxes by slabs, explicitly handling a zero direction component. Select the nearest positive intersection inside the camera's view-depth interval. Break exact ties in stable ID order. Use outward face normals. Record positive linear view depth, independent of ray length.

Use a fixed directional light toward normalize(−3,5,4), a diffuse factor 0.22 + 0.78 max(0,dot(n,L)) and componentwise multiplication by albedo. Background linear RGB is (0.025,0.035,0.055). Alpha is one. No postprocessing, auto-exposure, antialiasing, shadows or random sampling in the reference profile. A review profile may enable better finishes while keeping the reference output repeatable. This first image exists to expose geometry, orientation, constraints and framing.

Image arrays contain exactly width × height elements in row-major order. Allocate using checked products. Reject zero dimensions, more than 16,777,216 pixels or a job above its byte budget. Use 640×360 for regression and 1280×720 for review. Label 0 and depth 0 mean background. Other labels are sorted instance index + 1. Assert that visible depth is finite and positive, no invalid labels occur, and both head and cargo each cover at least 0.05% of the regression image with a two-pixel margin. Report individual bounds, coverage and depth. A visibility pass does not establish aesthetic quality.

Write binary P6 PPM as the dependency-free reference artifact. Use the sRGB transfer per component after clamping to [0,1]. For c ≤ 0.0031308 emit 12.92c, otherwise 1.055c^(1/2.4) − 0.055. Quantize floor(255 × encoded + 0.5). Persist debug label and depth data as little-endian uint32 and float32 planes with dimensions in a sidecar. Production can add lossless PNG, linear EXR and video after this reference is stable.

### 9.2 G4 combination

Mount a small circular indicator on the visible +Z face of the magnetic head. Use a head-local center (0,0,0.232) m and a 0.055 m maximum radius. A ring on the housing makes the indicator readable while off. Evaluate the luminous disk procedurally in local coordinates. The camera sees its front throughout the transfer. Keep the baseline geometry and the G2 reference profile unchanged.

The host computes a pulse r = 0.046 + 0.009 sin(2π × 2 × secondsSinceLock) while locked, and 0.037 otherwise. Translate the disk's in-plane local coordinates into normalized units by dividing by r on the host. In G4 use a second kernel x²+y²−1 and the same G3 dispatch port. Negative or zero covers the disk. Use a warm dim surface while open and green emission while locked. The host supplies time and state explicitly. Do not silently extend the shader subset with sine. Bound the dispatch to the projected indicator region and test occlusion against scene depth. Include an offscreen and an edge-on test. Keep semantic label head. At physical release the light must switch to open at frame 190, or 196 under Edit A.

This is a deliberate joint test. The illumination follows the moving part, local coordinates survive camera projection, the shader executes in the sampled shot, and one edit retimes both attachment and appearance. Compare CPU and GL mask outputs, inspect the first failing pixel with its local coordinates, and report ambiguous edge samples within the numeric tolerance separately. Reject mismatches outside that band. Capture cold and warm latency including transfers. Hardware rendering of the full scene is a later optimization.

### 9.3 Review protocol

Render all 240 frames of baseline and Edit A. Inspect the opening, approach, both sides of lock, mid lift, center crossing, touchdown, both sides of release and final hold. In particular compare 41/42 and 189/190 plus the retimed pairs. Watch the sequence at playback speed and scrub through close contacts. Check floor contact, sliding, occlusion, attachment popping, inverted lighting, pulse aliasing, unexpected camera motion, object readability and final framing. Save the contact sheet, exact inspected frame numbers, playback observations, failures and rerun results. Human or multimodal visual review is separate from automated acceptance. A successful render with no inspection remains unreviewed.

## 10. Runtime data, ownership and lifetime

Use a scene-building phase that favors clear ownership, followed by a frozen representation favoring iteration and predictability. Keep named editor relationships in records. Resolve entity references to bounded dense indices before inner loops. The plan owns arrays, the sampler owns temporary storage and the backend owns all graphics handles. A command can discard an entire failed build without changing the active plan.

- Use short-lived scratch buffers for temporary transforms and intersections. Reuse frame buffers only after all consumers finish. Bound outstanding jobs and measure the peak with two consecutive full-shot renders.
- Use value records for small math objects. Avoid ref-counted allocation in per-pixel loops. Freeze parallel inputs. Workers write disjoint output tiles. Sort or reduce in a stable order. Keep the serial reference runnable.
- ORC supports cycles. Collection time is not a synchronization primitive. Prefer an owning mesh with integer half-edge indices, an owning skeleton with parent indices and flat arrays for traversal. Validate reciprocal links and index bounds. A cyclic authoring graph may use refs if tested. Never rely on collection to release a GPU resource before the next job.
- When live editing arrives, give reused slots a generation counter. Reject stale handles. Publish a complete replacement at a frame boundary and retain the old generation until its final fence signals. On context loss mark all dependent handles unusable, report the failure and rebuild from immutable CPU data.
- Test mid-build cancellation, malformed assets, repeated load/release, context creation failure, allocation rejection and teardown after shader failure. Require all resource counters to return to baseline. A stable process RSS alone cannot prove release.

## 11. Baking and incremental work

Classify a computation by cost, inputs and invalidation frequency. Bake a small, pure and bounded value in NimVM when it materially simplifies the artifact. Use a versioned native Nim job for substantial meshes, environment maps, BRDF integrations and spatial acceleration structures. Leave animated parameters in the execution plan. No network or untracked filesystem input during compilation. Include an explicit data dependency for any source asset.

Start with a tiny const fixture plus a matching native generator. Compare 64 deterministic samples exactly when using integers or with a declared tolerance for floating point. Measure compiler time, peak memory and executable-size delta at increasing table sizes. Initial policy moves candidates over 64 KiB of output or 100 ms of added median compilation into the cached job path. These thresholds are proposed tuning knobs. Record the measurement before changing them.

A bake key covers the schema version, generator and dependency digests, normalized inputs, seed, compiler version, numeric profile, relevant target features and source assets by content. Use an established digest implementation. Canonicalize sorted object keys, reduced rates, byte order and finite scalar encodings. Preserve order where semantics require it. Exclude timestamps, machine paths and log text. Store byte count and payload digest alongside each entry. Stage into a temporary sibling, verify, then atomically publish. Concurrent identical jobs may share the completed artifact. Readers never consume partial files.

| Change | Recompute | Reuse |
|---|---|---|
| Delay contact | Dependent cues, track intervals, sampled poses and affected images | Mesh, material, camera and compiled shader |
| Move camera | Projection, visibility and view-dependent shading | World transforms and static geometry |
| Recolor crate | Material parameters and affected lighting | Shape, timing and depth in direct-light profile |
| Change field expression | Kernel, derivative graph, target source, affected bounds and dependent bakes | Other kernels and unrelated entities |
| Change device driver | Relevant device binaries and measured baselines | Target-independent graph and source assets |

Run an edit with the cache disabled and compare results to a warm incremental rebuild. Corrupt one entry and require detection, clean recovery and a visible cache miss. Reject unbounded precomputation even when inputs come from a trusted example.

## 12. Driver, diagnostic protocol and artifacts

The temporary executable name is anim. Use a local CLI so models can inspect the same evidence as people. The following commands describe the acceptance interface. All paths are explicitly scoped to the command.

```sh
anim doctor --json
anim check contracts/transfer.json --profile transfer --out out/check
anim plan contracts/transfer.json --out out/plan
anim sample contracts/transfer.json --frame 114 --out out/f114
anim render contracts/transfer.json --frames 0:240 --size 640x360 --backend cpu --out out/base
anim inspect out/base --profile transfer --out out/review
anim compare out/base out/delayed --edit contact-plus-six --out out/diff
anim kernel sphere --dump --backend gl --out out/kernel
```

Frame ranges are start inclusive and end exclusive. Accept either frame or tick during sampling. Print one JSON summary on stdout with version, command, status, issue counts, backend actually used and manifest path. Send human progress to stderr. For machine use, write issues.jsonl in the run directory even when empty. Exit 0 for success, 2 for bad invocation or input, 3 for semantic failure, 4 for unavailable capabilities, 5 for render or numerical failure, 6 for failed inspection and 1 for internal faults. Fail at the earliest fatal stage. Preserve useful partial evidence in a clearly failed run. Reject a conflicting output path unless an explicit replacement policy is supplied.

A diagnostic is a JSON object following [diagnostic.schema.json](contracts/diagnostic.schema.json). Its code is stable. The message gives expected and observed facts. The hint identifies a local edit or inspection. Subject is the entity, cue or kernel ID. Global issues use an empty subject and tick −1. Sort by stage order, tick, subject, code and source span. Collapse repeated frame failures into a primary record plus ranges in measurements.json. Preserve the first failing input and worst witness. Stage strings and severity must match the schema exactly.

| Code | Trigger | Required witness |
|---|---|---|
| READ001 | Invalid schema, duplicate key or value | Relative source and offending field |
| REF001 | Duplicate or missing ID | ID and referring record |
| TIME001 | Cycle | Ordered predecessor path |
| TIME002 | Overflow, range or nonpositive interval | Frame, rate and interval |
| TIME003 | Named ordering assertion | Both events and discrepancy |
| TRACK001 | Conflicting writes or discontinuity | Target, interval and both writers |
| BIND001 | Invalid ownership, offset or attach jump | Pair and measured gap |
| MATH001 | Invalid transform, camera or normalization | Operation and offending magnitude |
| KERN001 | Unsupported expression | Operator and original span |
| KERN002 | Invalid graph, domain or budget | Node index and violated limit |
| LAYOUT001 | Host and reflected interface disagree | Field, expected and actual offset or stride |
| GL001 | Context, compiler, linking or dispatch failure | Driver identity and mapped log |
| NUM001 | Nonfinite or out-of-tolerance value | Sample, lane, reference, actual and tolerance |
| VIEW001 | Missing, clipped or obscured subject | Frame, ID, bounds and coverage |
| CONTACT001 | Motion violates a named contact | Pair, time, tolerance and gap in metres |
| IO001 | Output or cache failure | Relative artifact and failed operation |
| CAP001 | Unsupported mode or workload | Requested and supported limits |

### 12.1 Run directory

```text
manifest.json          version, status, inputs, versions, device, options, digests
issues.jsonl           one diagnostic per line
plan.json              resolved stable IDs and ticks
measurements.json      timing, bounds, counts, tolerances and failure intervals
frames/000114.ppm      deterministic color reference
frames/000114.ids      row-major uint32 labels
frames/000114.depth    row-major float32 view depth
frames/000114.json     tick, size, camera, label table and per-ID poses
kernels/               graph, source, mapping, reflection and failing samples
review/                contact sheet, observations and change comparison
```

Emit only relevant entries for each command. Files use UTF-8 and LF for text. Keep deterministic content digests separate from elapsed times and machine metadata. Mark partial output explicitly. Record version, rate, frame count, sampled range, coordinate convention, seed, build flags, input digests, requested and actual backend, render dimensions and evidence paths. Capture elapsed monotonic wall time per stage including initialization and readback. An agent should be able to reproduce a failure from this directory and the recorded source revision.

## 13. Extension path after the combined shot

### Geometry and materials

Start with indexed triangle meshes, normals, tangent handedness, UVs and stable submesh IDs. Reject invalid indices, nonfinite positions, degenerate triangles beyond a declared threshold and inconsistent attribute counts. Define weld tolerance in metres. Keep render vertices separate at UV and hard-normal seams. A mesh generator returns bounds, provenance and optional collision proxies. Require tests for winding under reflection and correct normals under nonuniform scale. Build a BVH only after measurement shows traversal is limiting. Compare hits to brute force over seeded rays.

For asset interchange begin with a documented glTF 2.0 subset. A versioned importer converts coordinates, units, material color encodings, winding and hierarchy once. Log ignored extensions and reject unsupported required ones. Keep an original source digest and license record. Round-trip a fixture with shared meshes, nonuniform scale and a rotated child. Bake topology where necessary and preserve named transform tracks when exporting. Procedural programs need an explicit baked export policy.

Add a physically based material profile separately from the deterministic reference. Use linear albedo and emission, named metallic and roughness controls, a pinned normal convention, declared HDR exposure and an explicit display transform. Test grazing angles, zero roughness policy, finite highlights and energy behavior. Save untonemapped values for diagnosis. Keep camera and lighting changes independent of geometry generation.

### Articulation and constraints

Introduce rigid poses, named sockets, pivot frames, joint limits, parent-relative offsets and quaternion interpolation. Resolve object hierarchy separately from the event graph. Bind in world space by computing inverse(parentWorld) × childWorld at the chosen instant. Specify whether the offset is authored or captured. Test scale and shear policies. Shortest-arc interpolation needs a separate explicit spin count for intentional multi-turn rotations.

For inverse kinematics begin with a two-link arm, pole vector and reachable target. Test full extension, unreachable goals, singularities and joint-limit errors. Record residual distance and angle. Preserve the distinction between authored motion, solved pose and dynamic simulation. Later support constraints with priorities and bounded iterations, reporting unsatisfied conditions. For any transfer between kinematic and dynamic control, define position, orientation, linear velocity and angular velocity handed to the receiving solver.

### Model-facing library

Every reusable primitive documents coordinate space, units, defaults, allowed domains, complexity, bounds, dependencies, editable parameters, diagnostic codes and a compiling example. Include a small invalid example and its localized repair. Generate a compact signature index from the public API. Keep example selection task-specific. An author should be able to add an unusual function without learning the internals of the renderer. Preserve an escape hatch to trusted Nim that still produces checked records.

## 14. Testing and acceptance

The probes are reference experiments. Production acceptance requires independent tests importing the production owners' code. They must never shell out to the probes for results. Keep input fixtures fixed, including the deliberately failing mutations. Require a clean build with no dependencies on a developer's home directory.

| Test family | Minimum adversarial case | Pass condition |
|---|---|---|
| Type system | Wrong direction, wrong space, normal as point, wrong angle | Each specific misuse fails compilation, paired valid use passes |
| Reader | Unknown field, duplicate key, duplicate ID, bad rate, missing predecessor | Correct source and code, no partial plan |
| Clock | Fractional rate, terminal tick, shuffled order, cycle | Exact integer ticks, cycle path and bounds |
| Tracks | Reversed span, discontinuity, double writer | Rejected before rendering |
| Binding | Wrong offset, attach cycle, release cold seek | Gap or graph reported, no stale parent |
| Motion | Edits A/B/C, forward, reverse and fixed permutation | Expected state and unchanged properties |
| Kernels | Unsupported op, bad operand, zero gradient, missing write | Local diagnostics, clean failure and correct fallback status |
| Backend | Wrong stride, missing EGL, shader compile failure | No silent fallback, useful logs and cleanup |
| Render | Vertical flip, clipped cargo, NaN depth, wrong ID | Inspector detects injected fault with witness |
| Cache | Interrupted write, changed input, old generator | No stale reuse or partial read |
| Lifetime | Repeated reload, abandoned run, lost context | Resource counts back to baseline |
| Packaging | Fresh extraction in path with spaces | Commands work, temporary builds isolated |

Use generated test cases with a logged seed for transforms, graph order and numerical inputs. Minimize a failing case and keep it as a permanent fixture. Report tests skipped by environment. A missing external dependency is a capability issue. Passing a CPU test never marks a hardware row as passed.

## 15. Performance budgets and profiling

These are starting engineering targets for measuring tradeoffs. The included experiments have not demonstrated these budgets. Pin a named machine, build mode, sample size and quality settings before treating results as release gates.

| Workload | Proposed target | How to measure |
|---|---:|---|
| Warm semantic validation of the transfer in-process | p95 ≤ 10 ms | 1,000 runs excluding process startup |
| Sample 1,000 boxes with 1,000 active tracks | p95 ≤ 2 ms | 1,000 permuted ticks, report allocation count |
| CPU reference, 640×360, three boxes | median ≤ 50 ms/frame | Full shot, separate image I/O |
| One source edit to first reviewed frame | median ≤ 2 s locally | Include Nim compilation and link, 20 edits |
| Interactive device preview, 1280×720 | p95 ≤ 33.3 ms/frame | Warm device run, include uploads and presentation |
| Static memory growth | Zero unreleased owned resources | 100 reloads, capture peak and end state |

Use monotonic timing, record first-run cost separately and report p50, p95 and maximum with sample count. For GPU timings distinguish command submission from completed execution with device queries or a documented synchronization point. Report throughput and end-to-end latency. Measure 1, 100, 1,000 and 10,000 entities at fixed image complexity and scale image size separately. If a target is missed, preserve a reproducible trace before adopting a new backend or intrusive optimization.

## 16. Does Nim actually help the model?

Run two experiments. First compare equal authoring operations and the same downstream evaluator exposed through Nim, Python and C++ builders. This measures authoring and compiler feedback. Then compare complete toolchains on the same creative brief, assets, review criteria and time budget. This measures practical utility. Keep their conclusions separate.

Use at least six held-out briefs such as a door with a moving hinge, a gripper transfer, a procedurally flexing fin, a localized material edit, a camera orbit with a visibility constraint and a moving implicit object. Include two surprise revisions per brief. Avoid naming the solution in the prompt. Randomize language order and use fresh contexts. Record model version, sampling settings, exposed tools, examples, token limits, hardware and at least three independent attempts per condition. Include failed and timed-out attempts.

Score runnable first pass, correct behavior before preview, preserved constraints after edits, time to first accepted frame and final sequence, generated tokens, tool calls, renderer invocations, wall time, visible defects and human preference under blinded review. Separate taste from factual violations. A model cannot improve its score by removing a required object or disabling checks. For each failure classify syntax, API discovery, temporal reasoning, geometry, appearance, backend or evaluation. Publish paired results with uncertainty and examples of both wins and losses.

Run ablations with type distinctions, structured diagnostics, rendered feedback and reusable examples each removed independently. If the main improvement comes from the library or the feedback loop, keep that finding visible. The decision to expand the language surface should follow measured improvements in accepted edits.

## 17. Decision record and release boundary

| Decision | Reason | Revisit when |
|---|---|---|
| Ordinary Nim plus a restricted numerical subset | Scene code stays expressive and kernels stay inspectable | A held-out brief repeatedly requires unsupported math |
| Integer absolute time | Exact seeking and deterministic event boundaries | Audio synchronization or faster solvers require a finer grid |
| Independent CPU reference and GL compute | Failure isolation on headless machines | Measured preview speed or target coverage demands another path |
| Forward-mode derivatives first | Four inputs and simple local rules | Symbolic simplification or reverse mode wins measured workloads |
| Data-first fixtures and named ports | Independent work can converge on a shared shot | A reviewed change needs a new field or behavior |
| One procedural industrial shot | Clear physical evidence and small edit surface | The full path works and diverse briefs can test generality |

The minimum convincing demonstration is a reproducible two-revision shot with an intentionally broken edit detected before rendering, a repaired edit, a checked procedural field, and inspected visual evidence. List any missing device validation, unresolved defects, benchmark misses and unsupported operations in the release notes. A demo is evidence about that shot. Broader claims require the evaluation in §16.
