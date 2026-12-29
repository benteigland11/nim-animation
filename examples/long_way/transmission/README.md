# The Last Second

Corin and Vale have a twelve-second transmission window. Vale wants to know what she chose to send. A twenty-second, non-canon science-fiction scene using the two actors from [The Long Way](../README.md).

## Script and scenery

| First frame | Picture | Dialogue and sound |
| --- | --- | --- |
| 0 | Grains skim across the ripples. The camera lifts until the dunes fill the horizon. | **Corin, off screen** They gave us twelve seconds to send something home. |
| 84 | Vale searches her face above a cracked dry lake. | **Vale** What did you send? |
| 126 | Corin turns from the dune field. Sand blows past her. | **Corin** The wind. |
| 165 | A wall of water beyond the tidal shelf. Vale looks up. | **Vale** Twelve seconds of wind? |
| 215 | On the glacier, a lift at one corner of Corin’s mouth. | **Corin** Eleven. |
| 258 | A strip of open water runs through the first snow. Vale turns back to her. | **Vale** And the last second? |
| 309 | Light reflects off a channel in the basalt. Corin looks down. | **Corin** Listen. |
| 347 | Watch Vale on the black shore as the receiver plays. | A rush of air. One second of recorded laughter. A click. |
| 394 | Back in the dune field. This time Corin is closer. | **Corin** I forgot I sounded like that. |

## Sources

The opening uses the existing 84-frame [sand animation](../../sculpt/arrakis_shot.nim) and its wind recording. The seven terrain plates are from the project's [planetary terrain](../../sculpt/scifi_worlds.nim) and [biome](../../sculpt/biomes.nim) galleries. Their stills move with the camera and [the weather layer](worlds.py) projects drifting sand and snow. Background geometry, including the water, is fixed in these plates. The two characters are newly rendered in three dimensions at every frame after the opening. Both have separate eyelines, listening reactions, speech-driven expressions and flight or uniform tailoring.

[The readings](lines.tsv) use the established stock voices, Alba and Marius in Pocket TTS, with pitch and timing edits. [The receiver](radio.py) filters one second of the nonverbal OpenAI Sound chuckle from [One More](../../outskirts/ONE_MORE.md). The recording plays over Vale’s reaction. No music.

## Rebuild

Use the same environment as [The Long Way](../README.md). The source directory needs `arrakis_shot.mp4` and seven PNGs named `scifi_arrakis`, `scifi_millers`, `scifi_manns`, `scifi_lv426`, `biome_mojave`, `biome_alpine_snow` and `biome_iceland`. Use the original 1280 × 720 gallery images.

```sh
bash examples/long_way/transmission/render.sh /tmp/last-second /path/to/terrain
```

Append `--cut` to re-encode from completed frames. The shot and reaction tracks are the `-d:transmission` branch of [the common renderer](../journey.nim). The output includes a clean widescreen MP4 at 1152 × 480 and 24 fps, 48 kHz stereo sound, an SRT and a nine-panel illustrated script. The opening is reframed from the original 960 × 540 animation. The [review step](finish.py) checks picture order and audio timing. Mouth timing uses eSpeak NG phonemes fitted to the active interval of each reading and is approximate.
