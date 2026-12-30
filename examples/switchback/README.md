# Switchback

One 11-second tracking shot on [Eighth Avenue](../crossing/README.md). Apex
takes the air. Breakwater braces under his weight. Switchback keeps the rear
tires rolling, reaches past them and skates around the planted hand. The
opening speed is 36 m/s. The hand touches down at 5.98 s and releases at
7.37 s. This is a directed stunt with analytical braking and suspension.

## Direct the machinery

Keep the weight transfer in `stance` and the road speed in `drive`. Give each
subassembly its own clock below that moving frame. The doors, lights, grille
and hood turn in two strokes with a stop between them. While a big part is
at its stop, its small parts can still be moving.

- [Clockwork](clockwork.nim) uses two constant `driveBank` calls per
  `shuttleBank`. Each relative effort controls how long a plate takes.
  `reverseReturn=true` brings the last plate back first. The hood uses this
  order. The glass returns rear first so the door carriers can pass.
- [Body](body.nim) cuts the loft at shared stations. Mount the pinstripe,
  vane and fasteners on the same moving leaf. The local hinge stays along
  the car's Z axis so the glass stays inside its own slice.
- [Motor](motor.nim) exports the onset and seat times. [Mix](mix.py)
  alternates sides for selected clicks, leaving room for the heavier locks.
  Regenerate both files after changing any schedule.
- Watch frames 89–124 at 24 fps for the roof, hood and shins. Watch 133–155
  for the brake vents, then 212–254 for the vents, crest and cheek locks.

Run `./sculpt show drive-bank` to reuse the timing controls in another rig.

## Cast him again

- Import [rig](rig.nim). For a chase, call `art.roadCoupe(site, t, load)`
  with a physical clock in seconds and a `RoadLoad` returning a `DriveState`
  along local +Z. The mount sets the lane origin. The body, steering and wheel
  travel follow that clock without opening the car. [pace](pace.nim) borrows
  Apex's opening road timing and checks all four tires through 118 mph.
  This is a prescribed path, not a measurement of achievable vehicle speed.
- For the moving transformation, use the mount and distance in [reel](reel.nim).
  [clockwork](clockwork.nim) derives drive banks and skid times from
  [beats](beats.nim). Change the mechanical cue once and regenerate the mix.
  Sparks leave the moving hand in street space, so place them with the same
  street transform if you relocate the shot.
- A single [body](body.nim) loft supplies both halves, wheel arches, lamp
  positions and grille edges. Run `./sculpt show coach-line` for the split
  panel API. Keep trim on the carrier of its parent panel. Raise the canopy
  before moving the center deck. Give the free wrist room to turn inside
  the grille as the bracing hand comes off the pavement.
- [hardware](hardware.nim) builds the face, folding hands, bearings and links.
  [metal](metal.nim) shares stocks with Breakwater and Apex.
- [machinery](machinery.nim) uses `assetCraft` to share fluted collars,
  springs and gear carriers across the chest and joints. Keep the bearing race
  fixed and rotate the carrier inside it. Pass both moving endpoints to
  `damper` and `supply` so spring length and hose fittings follow the stroke.
- For detail that reads in a wide shot, leave space between the plates.
  In `hoodLeaves`, the inbound `cascadeAt` values set the height and angle
  of each plate after it rides out. The same plates form one continuous
  hood at rest. Check the underside against the grille around frames 96–103,
  the gaps between ribs at 127 and the little cam covers at 262.

## Rehearse and render from the repository root

Use a fresh output directory. The development render uses the discrete
7900 XTX and the same city shaders and optical print as Eighth Avenue.
The stereo mix uses the local sound department recordings and Python
dependencies, including NumPy, SciPy and SoundFile.

```bash
B=build/switchback-take
mkdir -p "$B"
flags=(-d:release --threads:on -d:sculptDevelopment)
./sculpt story examples/switchback/beats.nim
./sculpt test coach-line
./sculpt test drive-bank
./sculpt test machined-sleeve
nim c "${flags[@]}" -o:"$B/check" examples/switchback/check.nim
"$B/check" > "$B/clearance.log"
nim c -r "${flags[@]}" -o:"$B/pace" examples/switchback/pace.nim
nim c "${flags[@]}" -o:"$B/motor" examples/switchback/motor.nim
"$B/motor" "$B"
python3 examples/switchback/mix.py "$B"
./sculpt inspect examples/switchback/reel.nim --frames 0,46,110,160,188,230,263 --audio "$B/mix.wav" --json
nim c "${flags[@]}" -d:animWithGl -d:sculptRayQuery -o:"$B/play" examples/switchback/reel.nim
"$B/play" "$B" scout 0 51 87 106 126 160 188 230 263
"$B/play" "$B" film 0 264
bash examples/switchback/deliver.sh "$B" "$B/review"
```

The street foundation extends 24 cm below grade. The vehicle check uses
the actual road at zero, with 1 mm tolerance for rear tire and fingertip
contact. It samples triangle crossings at 48 Hz across 31 named exterior
groups. Closed seams are registered at rest and under braking. After 3.75 s
even those contacts fail. This test excludes internal linkages and contacts within the same group, cannot
detect complete containment, and does not test between samples. The final
push intentionally crops in from the whole body to the eyes.
