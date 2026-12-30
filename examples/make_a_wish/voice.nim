## Corin's performance for Make a Wish. Almost all of it is breath.
## Each moment has a few readings. The chosen ones are in `voices`. Corin keeps the café casting.
## Usage: voice MANIFEST.json
import std/os
import ../../cg/universal_voice_director_nim/src/voice_director_lib

castVoice Corin:
  id = "CORIN"
  age = 59
  gender = "female"
  register = vrAlto
  timbre = "resonant, witty mature alto"
  backend = tbGeminiTts
  customSpeaker = "en-us-commercial-11"
  anchorText = "Resonant and witty mature alto."
  proximity = 0.95
  seed = 307

dialogueScene makeAWish:
  space = asDryStudio

  say Corin, "Please, [short] please, please.":
    lineId = "wish_a"
    style = "barely voiced whisper to yourself with eyes shut, making a birthday wish, private and hopeful"
  say Corin, "Please, please, please.":
    lineId = "wish_b"
    style = "tiny breathy whisper under the breath, quick and hopeful, almost no voice"

  say Corin, "[inhale] Hoooo.":
    lineId = "soft_a"
    style = "a soft breath in, then gently blowing out one candle through pursed lips, only air, no voice"
  say Corin, "[inhale] Phhhooo.":
    lineId = "soft_b"
    style = "blowing out a birthday candle softly, unvoiced airy breath through rounded lips"

  say Corin, "Mmm.":
    lineId = "smile_a"
    style = "small private satisfied hum with lips closed, very quiet, smiling"
  say Corin, "Mm-hm.":
    lineId = "smile_b"
    style = "tiny contented hum with lips closed, quiet, pleased with yourself"

  say Corin, "Hm?":
    lineId = "stare_a"
    style = "puzzled little hum with lips closed, suspicious, quiet"
  say Corin, "Hmm.":
    lineId = "stare_b"
    style = "slow deadpan unimpressed hum, lips closed, narrowing your eyes at a candle"

  say Corin, "[gasp] Phhhoooooo!":
    lineId = "hard_a"
    style = "a huge determined breath in, then blowing as hard as you can at a stubborn candle, all air, no voice"
  say Corin, "[inhale] Hoooooooo!":
    lineId = "hard_b"
    style = "deep loud breath in through the mouth, then a long forceful angry blow of air, unvoiced"

  say Corin, "[sigh]":
    lineId = "sigh_a"
    style = "long exasperated sigh, defeated by a trick candle, amused underneath"
  say Corin, "Ohh, [sigh]":
    lineId = "sigh_b"
    style = "weary exasperated breathy sigh, giving up"

  say Corin, "[chuckle]":
    lineId = "laugh_a"
    style = "a helpless quiet laugh that starts in the nose and slips out, alone in a kitchen at night"
  say Corin, "[laugh]":
    lineId = "laugh_b"
    style = "soft low genuine laugh, giving in, warm, a few short puffs then a breath in"
  say Corin, "Heh. [chuckle] [inhale]":
    lineId = "laugh_c"
    style = "one small disbelieving puff, then a warm low chuckle that fades, then a breath in"

  say Corin, "[chuckle] [laugh] [inhale]":
    lineId = "laugh_d"
    style = "giving in to a silly joke at your own expense, quiet breathy chuckle that builds a little and trails off, late at night"
  say Corin, "[laugh] [chuckle]":
    lineId = "laugh_e"
    style = "caught out and delighted, soft low breathy laugh trying to stay quiet, four or five light puffs"

  # A breath in sounds natural when it leads somewhere. Cut it before the word.
  say Corin, "[inhale] Okay.":
    lineId = "in_a"
    style = "a calm slow breath in through the mouth, then barely whispering"
  say Corin, "[inhale] Hooooo.":
    lineId = "in_b"
    style = "gentle hopeful breath in, then softly blowing out a single birthday candle, all air, no voice"
  say Corin, "[inhale] All right.":
    lineId = "in_c"
    style = "a soft unhurried breath in, gathering yourself, then whispering"
  say Corin, "Hm?":
    lineId = "stare_c"
    style = "light, high, questioning little hum with lips closed, rising pitch, surprised, bright mature alto"
  say Corin, "Mm?":
    lineId = "stare_d"
    style = "small bright confused hum, rising at the end, lips closed, head tilted"

when isMainModule:
  writeFile(paramStr(1), makeAWish.toManifestJson())
