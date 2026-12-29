# Chipped

Four mugs share a shelf. One hides the chip in its rim. Each day another mug is taken, until a stormy night when someone switches on a lamp.

The film runs for 22 seconds with no people and no dialogue. It is the worked example for the [write-scene skill](../../.agents/skills/write-scene/SKILL.md).

![The timing sheet with frames under each beat](../../docs/gallery/chipped-plan.jpg)

## Read it in this order

1. [beats.nim](beats.nim) is the script. It holds what we see, why it follows, how long it lasts and what the light is doing.
2. [chipped.nim](chipped.nim) builds the scene. It asks the plan for every cut, scoot, sun angle and sound cue.

Change `seconds` on a beat and everything after it moves, sound included.

## Choices worth stealing

- **The wide shot repeats.** The same framing returns with fewer mugs, so the empty places tell us that days have passed.
- **The lamp is the event.** The first note of hope is a change of light with a click and two footsteps. Nobody appears.
- **The turn is slow.** The mug tests a small movement, stops, then goes all the way round. The chip stays in the light for more than a second before the cut.
- **The pour starts early.** We hear it over the last moments of the shelf, before we see where the mug went.
- **The first day's bell returns** under the last shot.

One early test had the dusk shot reading brighter than the evening before it. `./sculpt story --against` caught that before the final render.

## Making it look real

The first version had good light and clean materials, and it looked like a game. The renderer was not the limit. Rendering with 20 times the samples showed no more texture.

- **It needed a room.** `unseenRoom` puts walls, a floor and a ceiling around the shelf, all out of shot. Shadows became deeper and took on the colour of the walls.
- **It needed a window to reflect.** `skyPane` shows up as a barred highlight in the glaze.
- **It needed history.** The wood has rings, pores, old mug stains and dust. The glaze is crazed and stained at the rim. Paint has worn off some board edges.
- **It needed mistakes.** The mug is slightly out of round, its throwing lines wander, and no two boards sit quite alike.

## Build it

Run these from the repository root. The scene needs Embree 4 and Open Image Denoise 2.

```sh
./sculpt story examples/chipped/beats.nim
nim c -d:release --threads:on --path:src --path:. -o:build/chipped/chipped examples/chipped/chipped.nim
build/chipped/chipped --width=640 --out=build/chipped/scout                  # one still per beat
./sculpt story examples/chipped/beats.nim --against build/chipped/scout

build/chipped/chipped --film --width=1920 --spp=8 --out=build/chipped/final
build/chipped/chipped --sound=build/chipped/mix.wav
ffmpeg -framerate 24 -i build/chipped/final/frame_%04d.png -i build/chipped/mix.wav \
  -c:v libx264 -crf 16 -pix_fmt yuv420p -c:a aac -b:a 256k build/chipped/chipped.mp4
```

To render faster on a machine with many cores, run several processes with `--range=0..178 --workers=7` and so on. Finished frames are skipped, so an interrupted render can resume.
