# LookDev & Photorealism Department (Workstation Workshop)

How this workstation calibrates, benchmarks, renders, measures, and visually audits photorealistic 3D animation shots in Nim.

## Golden Rule
**Never trust a passing numeric test alone, and never judge photorealism from a single uncalibrated still.**
Every rendering, spectral, optical, volumetric, or material change must be proven against:
1. Independent analytical / physical oracles (energy conservation, Snell's law, Beer-Lambert, strain causality).
2. Linear pre-tonemap radiance & perceptual metrics (`metrics.py`: luminance percentiles, dynamic range in stops, highlight chroma skew, spatial noise, delta-E, temporal flicker RMSE).
3. Side-by-side A/B contact sheets and direct visual inspection (`review.py`).

## Contents
- `workstation.json` — Local tool paths (`nim`, `gcc`, `ffmpeg`, `ffprobe`, `glslangValidator`), native libraries (`libembree4.so.4`, `libOpenImageDenoise.so.2`, `libcairo.so.2`), GPU hardware manifest (`RX 7900 XTX`, `RX 7900 XT`, `Ryzen 9 7900X` iGPU, `llvmpipe`), and render quality presets (`draft`, `proof`, `hero`).
- `doctor.py` — Run `python3 departments/lookdev/doctor.py` (or `.cartograph/departments/lookdev/doctor.py`) to verify Nim, C compiler, Embree 4, OIDN 2, Cairo 2, FFmpeg, Pillow, `glslangValidator`, and available DRM render nodes.
- `metrics.py` — Reads linear float32 RGB dumps (`.lin`) and display `.png`/`.ppm` frames to compute linear luminance percentiles, dynamic range in stops, highlight clipping & hue-skew diagnostics, spatial noise, A/B delta-E76/RMSE/PSNR, and sequence temporal flicker RMSE.
- `review.py` — Builds labeled contact sheets, A/B side-by-side comparisons, and amplified difference heatmaps (PNG + Markdown summary) for multimodal visual inspection.
- `bench.py` — Single-command runner for the canonical 5-shot Photorealism Benchmark Suite (`bench_colorchecker`, `bench_wetstone`, `bench_portrait`, `bench_window_volume`, `bench_motion`), emitting linear `.lin`, display `.png`, passes, `metrics.json`, and `contact_sheet.png`.

## Installed & Checked-In Cartograph Widgets (`.cartograph/library/modeling/`)
All five core photorealism primitives have been authored, validated, and checked into Cartograph under `modeling` and installed into `cg/`:
- `modeling-mesh-clearance-nim` — Mesh clearance & collision margin verification
- `modeling-spectral-optics-nim` (`v1.1.1`, Gate P1) — Distinct physical units (`Nanometres`/`Kelvin`/`EvStops`), 4-lane hero-wavelength colorimetry, D65 reflectance/radiance, Planckian & narrow-band discharge illuminants, Cauchy dispersion, Airy thin-film interference, Jacques biophysical skin optics, row-major AgX filmic tonemapping
- `modeling-sobol-sampler-nim` (`v1.0.0`, Gate P2) — Owen-scrambled 8D Joe–Kuo Sobol QMC, ReSTIR weighted reservoir resampling, O(log N) SAH Light BVH
- `modeling-optical-lens-nim` (`v1.0.0`, Gate P3) — Multi-element sequential spherical/cylindrical lens tracer (`doubleGauss50mm`, `cookeTriplet40mm`, `anamorphic50mm`), paraxial focus-breathing solver, Cauchy chromatic aberration, polygonal diaphragm blades, mechanical cat's-eye vignetting
- `modeling-strain-displacement-nim` (`v1.0.0`, Gate P4) — Per-vertex Cauchy deformation strain tensor, biomechanical skin blanching & wrinkle coupling, view-adaptive silhouette micro-displacement tessellation
- `modeling-diff-calibrate-nim` (`v1.1.0`, Gate P5) — Forward-mode autodiff GGX+Lambert+Clearcoat BSDF + Adam inverse material calibrator with log-radiance loss and Nim `material` DSL emitter
