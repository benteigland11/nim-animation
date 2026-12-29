# Duet

A 24-frame acting test with Tovin on the left and an experimental procedural head on the right. The second actor has no story assignment. Each takes the same direction in world space on the same set. Watch the eyes lead the turn, the blink at frame 6 and the small change at the corners of the mouth.

## Using the rigs

Import `sculpt/portraitcast` and the adult basis from `examples/outskirts/adult`. Create the actor once with `castPortrait(adultBasis, shape, filmSkin=true)`. Give either actor the same `addCastHead` call with a crown mount, expression and world-space target. Dimensions are metres. Cast left means the actor’s left.

- The portrait keeps its own subdivision topology. A local weighted fit transfers the adult basis offsets in eye-relative coordinates. The same settings give related proportions across meshes. They cannot guarantee the same likeness.
- The native portrait blink, brow and smile deltas combine with the adult rig’s narrowing, jaw, lip and nostril controls. Its mouth has a continuous seam. Use the film cast for dialogue and exposed teeth.
- The default projected iris uses a curved surface and refracted iris lookup. The film cast samples the posed lid margins. The portrait approximates their clearance. Both accept `optics=layeredCornea` for experiments. It produced a bright iris ring on Tovin in the studio.
- With `filmSkin=true` only the base color of the supplied finish is used. Lip and flush masks move to UV, leaving the interpolated rest positions available for the film skin shader. Leave it off for the original portrait finish.
- The swept hair styles use the fitted scalp. Set `draped=true` for the portrait’s long groom. Vale and Corin can opt into fine hair with `fineHair=true`.

## Render and compare

Use the dependencies in TOVIN.md. Run from the repository or extracted source root.

```sh
nim c -d:release --path:src -o:duet examples/outskirts/duet.nim
./duet left 448 20 12 $(seq 0 23)
./duet right 448 24 12 $(seq 24 47)
ffmpeg -framerate 24 -i left/%04d.ppm -framerate 24 -start_number 24 -i right/%04d.ppm -filter_complex hstack=shortest=1 -frames:v 24 -c:v libx264 -crf 12 -pix_fmt yuv420p -movflags +faststart Duet.mp4
nim c -r -d:release --path:src tests/sculpt/portraitcast.nim
```

For a controlled comparison of Tovin's eyes, use the same studio frame and sample budget for both builds.

```sh
nim c -d:release --path:src -o:projected examples/outskirts/rell.nim
nim c -d:release -d:layeredEyes --path:src -o:layered examples/outskirts/rell.nim
./projected control 600 44 12 50
./layered candidate 600 44 12 50
```
