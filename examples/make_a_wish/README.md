# Make a Wish

A 30-second film at 24 fps. Someone leans into the light of one candle, makes a wish and blows it out. It is a trick candle.

[Beats](beats.nim) holds the story plan and its timing. [Kitchen](kitchen.nim) holds the room, table, cake and candle. [Make a Wish](make_a_wish.nim) holds the performance, the two breaths, the cameras and the sound. [Voice](voice.nim) is the script for Corin's whispers, breaths, hums and laugh. The chosen readings are in `voices`. [Flame test](flame_test.nim) looks at the candle alone. [Screen test](screen_test.nim) puts six actors in front of one small light.

## One set of events

`softBlow`, `hardBlow`, `firstLight`, `secondLight`, `sighAt` and `puffs` drive everything. The face shapes the breath, the breath is a jet of air aimed from the lips, the jet bends the flame, and the flame lights the face. The soundtrack reads the same recorded flame, so moving an event moves picture and sound together. The laugh and the whisper work the other way round. The recording comes first, and the jaw, shoulders and lips are timed from it.

## What is simulated and what is directed

The flame, smoke and wax are simulated. When the flame goes out depends on the air that reaches the wick. When it comes back is directed, as are the sparks. The fringe lifts by an angle set in `fringeLift`, not by the jet. The film opens up by 1.7 times in the dark. An unseen moon in front of the actor keeps the face readable there.

## Rebuild

Run from the repository root.

```sh
export LD_LIBRARY_PATH="$PWD/build/oidn-2.5.1.x86_64.linux/lib:${LD_LIBRARY_PATH:-}"
nim c --threads:on -d:release -d:sculptDevelopment -d:animWithGl --path:src --path:. \
  -o:build/make_a_wish/make_a_wish examples/make_a_wish/make_a_wish.nim
build/make_a_wish/make_a_wish build/make_a_wish/look 480 8 look 45,194,258,300,480,570,615,662
build/make_a_wish/make_a_wish build/make_a_wish/frames 960 24 film 0 710
build/make_a_wish/make_a_wish sound build/make_a_wish/sound.wav
./sculpt audio-check build/make_a_wish/sound.wav
```

Output is twice the given width. `SCULPT_GPU` picks the graphics card. The film uses the GPU pipeline, about 1.0 s a frame on an RX 7900 XTX and 1.25 s on an RX 7900 XT. For the XT, also set `ROCR_VISIBLE_DEVICES=1 HIP_VISIBLE_DEVICES=0`. Default delivery is faster at 4 samples, but it adds blue to skin lit only by the flame. To split the film between cards, start each part on a cut (frames 72, 149, 240, 281, 353, 401, 432, 494 and 547).

To record the voice again, build `voice.nim`, write its manifest and pass that to `departments/voice/tts_bridge.py` with `--device none --skip-align`. Copy the readings you want into `voices`, named by line.

## Notes for a retake

* Pass `flameGlsl` as `extraMaterialGlsl`. Without it the flame lights the room but is not drawn.
* Give the wick a black metal finish. An ordinary black one still reflects a few percent of a flame that touches it, and shows white.
* Keep the jaw nearly shut for a blow. `roundLips` and `protrude` make the shape; `partLips` turns it into a shout.
* Do not synthesize breaths or laughs from filtered noise. The first version did, and it sounded like wind.
* A wide laugh leaves the upper teeth floating in a dark mouth. Raise the upper lip and open the jaw less.
