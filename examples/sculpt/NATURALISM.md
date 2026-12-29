# Programmatic naturalism

An author describes the things in a scene, what they are made of, and what happens to them. The engine should carry the consequences through geometry, motion, light and the camera. A convincing frame is a useful start. The stronger test is whether the scene remains convincing after a change the author did not anticipate.

## A repeatable test for each feature

Choose a real, familiar subject and name the effect a viewer should be able to predict. Lock the rest of the scene. Change one cause. Measure the consequences and the quantities expected to stay fixed. Review the resulting images in motion and at rest. For a claim of photographic realism, compare against a real reference under matched conditions and use blind viewing tests.

| Change | Expected consequences | Expected invariants |
|---|---|---|
| Move a window | Shadow direction, highlights, penumbra and indirect illumination follow | Camera, receiving geometry, surface detail |
| Pull an anchor | Tension travels through the cloth and attached cords | Surface markings stay on the same material coordinates |
| Move the camera | Parallax, occlusion and view-dependent response change | Solved motion at the sampled tick, world-space light sources |
| Wet a porous surface | Wetting front, darkening and changing reflections agree in space and time | Underlying grain, seams and wear |

The [contact test](DYNAMICS.md) covers physical motion, the [relighting test](relight.nim) covers a light moving between two positions, and the [wetting study](wetstone.nim) covers a porous surface under an advancing wetting front.

## Use scene geometry for lighting

```nim
result.light = meshLights(bounces = 2)
let panel = patch(1, 1, proc(u, v: float32): Point[Local] =
  localPoint(0, (u-0.5)*1.9, (v-0.5)*1.4))
let source = enamel(vec3(0,0,0), metal=0, glow=vec3(11,10.3,9.6))
assembly result.art, root():
  part "window", panel, source, moveBy(-2.65,1.96,0.86)
```

Use this inside a shot after calling `composeShot`. The window is a two-sided emitter. It can also be visible to the camera. Its transformed area matters. Doubling panel area at fixed radiance increases total emitted power. Set a positive base `glow` for a shader-driven emitter so the sampler can discover it. The shader can modulate that value. With no emitter and a black background, passive materials stay dark. The default `atelier()` studio remains available to existing shots.

The renderer picks an emitting triangle in proportion to world area times base luminance, samples its surface, traces visibility through layered coverage and evaluates a dual-lobe energy-conserving BSDF (base GGX microfacet + Lambert diffuse under an optional dielectric clearcoat film). At zero bounces the result includes emission and direct lighting. Each extra bounce uses power-heuristic Multiple Importance Sampling (MIS) over area lights and multi-lobe BSDF directions (Heitz GGX VNDF for clearcoat/specular lobes plus cosine hemisphere for diffuse), with path-space roughness regularization on secondary bounces to suppress caustic fireflies. The light sampler accounts for direct emission once. See [Physically Based Rendering on area lights](https://pbr-book.org/4ed/Light_Sources/Area_Lights) for the underlying model.

Limitations include noisy results at low sample counts, especially with small bright lights, a fixed ray tolerance in metres, two-sided emitter surfaces, and up to eight bounces. This mode does not trace refractive caustics or ideal delta mirrors. The environment callback is a camera backdrop. Artistic key, rim, bulb and fill settings are ignored. Emission is linear RGB radiance in relative units. Treat photographic indistinguishability as an open question.

## Reproduce the lighting comparison

```sh
nim c -d:release -r -o:/tmp/test-light tests/sculpt/transport.nim
nim c -d:release -o:/tmp/relight examples/sculpt/relight.nim
/tmp/relight /tmp/lighting-pair 0 2 864 1024 20 1 --passes
cmp /tmp/lighting-pair/0000.ids /tmp/lighting-pair/0001.ids
cmp /tmp/lighting-pair/0000.depth /tmp/lighting-pair/0001.depth
```

The two frames represent separate lighting conditions. Use 64 samples for a quick preview. The numerical suite reads linear values before tone mapping and checks emission scaling, falloff, opaque and partially covered light paths, a moving shadow, and color transfer from a red surface into shadow.

## Author coupled physical materials and reproduce the wetting study

The `material` macro in [surface.nim](../../src/sculpt/surface.nim) compiles declarative substrate properties, seeded 3D procedural fields (`valueNoise3`, `fbm3`, `ridged3`, `voronoi2`, `voronoi3`), automatic tangent-frame micro-relief normals (`relief`), and physical layers (`blend`, `wet`, `wear`, `dust`, `patina`, `emission`) into zero-allocation `gcsafe` shaders with compile-time structural and range checks.

```sh
nim c -d:release -r -o:/tmp/test-surface tests/sculpt/surface.nim
nim c -d:release -o:/tmp/wetstone examples/sculpt/wetstone.nim
/tmp/wetstone /tmp/wetstone-pair 0 1 640 128 12 1 --passes
/tmp/wetstone /tmp/wetstone-pair 48 49 640 128 12 1 --passes
/tmp/wetstone /tmp/wetstone-pair 96 97 640 128 12 1 --passes
cmp /tmp/wetstone-pair/0000.ids /tmp/wetstone-pair/0096.ids
cmp /tmp/wetstone-pair/0000.depth /tmp/wetstone-pair/0096.depth
```

The causal suite verifies compile-time macro rejection of invalid parameters, transformed auto-relief normal accuracy, MIS glossy/clearcoat energy conservation, bitwise ID/depth invariance across dry, mid-front, and wet frames, porous darkening outside the specular corridor, stronger window reflections inside the wet film, and material-coordinate grain/seam correlation across the dry-to-wet transition.
