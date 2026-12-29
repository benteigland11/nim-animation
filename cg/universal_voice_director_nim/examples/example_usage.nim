import std/json
import ../src/voice_director_lib

castVoice SpeakerA:
  id = "speaker_a"
  age = 52
  gender = "female"
  register = vrAlto
  timbre = "clear, warm alto"
  cadence = "grounded conversational pacing"
  anchorText = "Every measurement on the page tells a quieter story."
  pan = -0.20

castVoice SpeakerB:
  id = "speaker_b"
  age = 60
  gender = "male"
  register = vrBaritone
  timbre = "dry, measured baritone"
  cadence = "unhurried academic rhythm"
  anchorText = "Then check the margin notes before deciding."
  pan = 0.20

dialogueScene demoTable:
  space = asBrickStudy
  scoreDuckDb = -17.0
  strictPronunciation = true

  say SpeakerA, "I {read|red} the logbook. [pause 460] [slow]The clock is running even for the first time all winter.[/slow]":
    tone = btDryHumor
    pauseAfterMs = 380

  say SpeakerB, "Check the pendulum [breath 260] before calling it a miracle.":
    tone = btMeasured
    overlapMs = 45
    pauseAfterMs = 420

let manifest = demoTable.toManifestJson()
let doc = parseJson(manifest)
echo "Compiled scene: ", doc["sceneName"].getStr(), " (", doc["beats"].len, " beats)"
