# Directing a story beat in Nim

[The Answer](answer.nim) is a silent seven-second lighting study. A trawler signals, waits, and gets a reply. The [second cut](coverage.nim) uses the same action and visits the lantern room for 22 frames. No footage, pre-rendered elements, Blender or external scene assets are used.

## Try the edit

From the checkout or extracted archive root on Linux with Nim 2.2.10, Embree 4 (libembree4.so.4), FFmpeg with libx264, ffprobe and Bash, choose fresh output directories.

```sh
WIDTH=1280 SPP=5 WORKERS=22 bash examples/sculpt/shoot.sh examples/sculpt/answer.nim /tmp/answer-wide 168
WIDTH=1280 SPP=5 WORKERS=18 bash examples/sculpt/shoot.sh examples/sculpt/coverage.nim /tmp/answer-cut 168
```

The output in each directory is shot.mp4. Use 640 pixels and two samples for iteration. To inspect only the first moment of the reply, compile the second cut and render four frames with object IDs, depth, source locations and camera cues.

```sh
nim c -d:release --path:src --nimcache:/tmp/answer-cache -o:/tmp/angles examples/sculpt/coverage.nim
/tmp/angles /tmp/reply 82 86 640 2 12 1 --passes
bash tests/sculpt/check.sh
```

## Start with the decisions

```nim
score story:
  launch = seconds(0.75)
  fadeOut = launch + seconds(1.75)
  listen = fadeOut + seconds(0.40)
  reply = fadeOut + seconds(0.95)
  sweepStart = reply + seconds(0.36)
  found = sweepStart + seconds(1.72)
```

Change the reply delay to 1.40 seconds. The flare still flies at the same time. The lantern ignites later, the close-up holds longer, the search starts later and the cabin brightens later. The sea and camera keep moving throughout the wait. Change launch instead to shift all six beats. Extend the render range if the new ending needs more room.

The score macro emits a constant tuple of named beats at 48,000 ticks per second. Each expression is a typed duration or an earlier name plus a nonnegative duration. The compiler rejects wrong units, undeclared or forward references and duplicate names. Use `beat.age(t)` for signed seconds, `beat.progress(t,duration)` for a clamped linear control, `beat.fade(t,duration)` for eased motion and `a.until(b)` for a positive interval.

```nim
edit(answer, story.listen.cut(lantern), story.sweepStart.cut(answer))
```

The selected camera owns every shutter sample of a frame. Each composition receives the same absolute clock. Camera changes occur at the first nominal frame on or after the beat. Cuts must advance in time. The close-up calls the wide shot function, changes the camera, adds fine lens rings and refines the mist grid. Geometry outside the frame is still built. In the supplied cut the insert occupies frames 70 through 91 inclusive.

## Reuse the effect in another world

In any function returning Exposure, supply a path in world metres, sampled by age since emission. This example needs only the normal `import sculpt` and a score with launch and fadeOut.

```nim
result.light.air = mist(worldPoint(-10,-2,-10), worldPoint(10,12,10),
                        0.035, vec3(0.03,0.06,0.1))
proc tracer(age: Seconds): Point[World] =
  let s = age.toFloat32
  worldPoint(-4+3*s, 1+9*s-4.905*s*s, 0)
result.flare("rescue", story.launch, story.fadeOut, tracer,
             vec3(1,0.095,0.012), wind=vec3(1,0.65,0))
```

The core, flickering point source, smoke deposits and fragments sample that trajectory. The path is evaluated at each particle's birth time. Moving a source today therefore leaves yesterday's trail behind. Use a unique name for each rig and change its seed to vary the particles. The preset uses fixed particle counts, so a longer burn spreads the same births over more time. Tune individual `smokeTrail` and `sparks` calls for a different effect. The preset's power scales the light source. Color also drives core and particle radiance.

For a floating source sample `Sea.at(t)` at the launch tick, then transform the launch point by `afloat`. The mesh and the prop sample one wave field. The smooth normal detail and foam in this example live in the water shader. They do not modify the support heights.

## Lighting and limits

* Point lights and spots work on surfaces with either lighting mode, including when no emissive triangle exists. A spot takes a **half angle**. Radius softens the inverse-square falloff and excludes the end of the shadow ray, so match it to the source housing. A large exclusion can skip nearby blockers.
* Mist is bounded in world space. Extinction is in inverse metres. The optional field returns a nonnegative density multiplier. Puff kernels add local density and emission. Camera rays integrate trilinearly sampled radiance and extinction in order between surface hits. IDs and depth identify surfaces. A pure volume has no object label.
* Each shutter slice bakes the field once and shares it among workers. Grid storage is 16 bytes per node, capped at 8,388,608 nodes. Increase resolution for small lights or puffs. Reduce the ray step for fine gradients. Use `regrid` to concentrate samples for another camera. Changing bounds can alter attenuation. Overlapping the separate distance-haze control adds further extinction.
* This is an approximation with isotropic single scattering. Lighting paths use the uniform base density, and spot and point shadow rays treat intersected geometry as opaque. Reflected rays do not integrate the volume. Smoke is advected procedural density. Sparks follow ballistic paths without collisions. Water uses superposed waves and an estimated floating pose, with no fluid or rigid-body coupling. The wide study uses the stylized atelier studio. The result is a directing proof, with no claim of photographic equivalence.
* The story regression in [story.nim](../../tests/sculpt/story.nim) compares a rig replayed one second later at the same age across different worker counts. It checks exact linear pixels, depth and labels with the world held fixed. The full film intentionally keeps the sea, clouds and camera on absolute time, so changing the launch also changes the sampled sea state.
