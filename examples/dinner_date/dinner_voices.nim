## "Table for Two" — 12-second Couple Dinner Date Short (Lucas & Claire)
##
## Uses `tbGeminiTts` (`gemini-3.8-flash-tts`) via `universal_voice_director_nim`:
##   - Locked conversational voices (`en-us-rami` for Lucas, `callirrhoe` for Claire)
##   - Native organic `[chuckle]` and `[laugh]` cues lowered at compile time to Gemini `<...>` tags
##   - Intimate candlelit bistro table (`asCanteenBackTable`) with natural overlapping banter

import std/os
import ../../cg/universal_voice_director_nim/src/voice_director_lib

castVoice Lucas:
  id = "LUCAS"
  age = 29
  gender = "male"
  register = vrBaritone
  timbre = "warm indie-film conversational voice"
  backend = tbGeminiTts
  customSpeaker = "en-us-rami"
  anchorText = "Warm indie-film conversational male."
  pan = -0.26
  proximity = 0.88
  seed = 401

castVoice Claire:
  id = "CLAIRE"
  age = 27
  gender = "female"
  register = vrMezzo
  timbre = "easy-going, relaxed, warm young adult female"
  backend = tbGeminiTts
  customSpeaker = "callirrhoe"
  anchorText = "Easy-going relaxed warm young adult female."
  pan = 0.26
  proximity = 0.88
  seed = 509

dialogueScene dinnerDate:
  space = asCanteenBackTable
  strictPronunciation = true

  say Lucas, "I told the host we were celebrating... [chuckle] so he gave us the best table.":
    lineId = "D01"
    style = "warm, playful, quietly proud, smiling through the line"
    pauseAfterMs = 120

  say Claire, "[chuckle] Lucas, you told him it was our anniversary— [laugh] we met last Tuesday!":
    lineId = "D02"
    style = "delighted, teasing disbelief breaking into a genuine bright laugh"
    overlapMs = 140
    pauseAfterMs = 100

  say Lucas, "[laugh] Hey, it worked, didn't it?":
    lineId = "D03"
    style = "caught off guard, warm genuine laugh into affectionate grin"
    overlapMs = 180
    pauseAfterMs = 180

  say Claire, "[chuckle] Best table in the room.":
    lineId = "D04"
    style = "soft fond chuckle, warm and close"
    overlapMs = 80
    pauseAfterMs = 300

when isMainModule:
  let outPath =
    if paramCount() >= 1: paramStr(1)
    else: "build/dinner_date/manifest.json"
  createDir(parentDir(outPath))
  writeFile(outPath, dinnerDate.toManifestJson())
  echo "Compiled Nim Voice Director manifest -> ", outPath,
       " (", dinnerDate.actors.len, " actors, ", dinnerDate.beats.len, " beats)"
