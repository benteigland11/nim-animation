## "Table for Two" — Full ~90-Second 3-Character Narrative Short (Lucas, Claire & Marcel)
##
## Uses `tbGeminiTts` (`gemini-3.8-flash-tts`) via `universal_voice_director_nim`:
##   - Locked 3-character cast:
##       * Lucas  (`en-us-rami`): 29yo warm conversational East Coast male
##       * Claire (`callirrhoe`): 25yo easy-going bright General American female
##       * Marcel (`en-us-concierge-1`): 47yo warm, natural, refined fine-dining waiter
##   - Native organic `[chuckle]` and `[laugh]` cues lowered at compile time to Gemini `<...>` tags
##   - 4-Act structure across `asCanteenBackTable` including the 2.6 s silent comedy pause

import std/os
import ../../cg/universal_voice_director_nim/src/voice_director_lib

castVoice Lucas:
  id = "LUCAS"
  age = 29
  gender = "male"
  register = vrBaritone
  timbre = "warm conversational East Coast male"
  backend = tbGeminiTts
  customSpeaker = "en-us-rami"
  anchorText = "Warm conversational East Coast male."
  pan = -0.26
  proximity = 0.88
  seed = 401

castVoice Claire:
  id = "CLAIRE"
  age = 25
  gender = "female"
  register = vrMezzo
  timbre = "easy-going bright General American female"
  backend = tbGeminiTts
  customSpeaker = "callirrhoe"
  anchorText = "Easy-going bright General American female."
  pan = 0.26
  proximity = 0.88
  seed = 509

castVoice Marcel:
  id = "MARCEL"
  age = 47
  gender = "male"
  register = vrBaritone
  timbre = "warm, natural, refined Hotel Concierge male"
  backend = tbGeminiTts
  customSpeaker = "en-us-concierge-1"
  anchorText = "Warm, natural, refined fine-dining waiter."
  pan = 0.04
  proximity = 0.84
  seed = 733

dialogueScene fullDinnerDate:
  space = asCanteenBackTable
  strictPronunciation = true

  # Act 1 — Warm Chemistry & The Bluff
  say Lucas, "Okay, be honest... how did I do on the restaurant?":
    lineId = "F01"
    style = "warm, playful, quietly hopeful, slight grin"
    pauseAfterMs = 180

  say Claire, "[chuckle] Honestly? This corner table is unreal. How did you even get it on a Friday night?":
    lineId = "F02"
    style = "genuinely impressed, warm amazed chuckle"
    pauseAfterMs = 160

  say Lucas, "Well... [chuckle] I may have told the host we were celebrating something special.":
    lineId = "F03"
    style = "sheepishly proud, amused confession"
    pauseAfterMs = 140

  say Claire, "[chuckle] Wait... Lucas, what did you tell him?":
    lineId = "F04"
    style = "playful narrowing suspicion, already smiling"
    overlapMs = 80
    pauseAfterMs = 120

  say Lucas, "Nothing crazy! Just... that it was a milestone.":
    lineId = "F05"
    style = "warm relaxed baritone male voice, amused easygoing shrug, playful casual defense"
    pauseAfterMs = 120

  say Claire, "[laugh] You told him it was our anniversary, didn't you? We met last Tuesday!":
    lineId = "F06"
    style = "delighted teasing disbelief breaking into a genuine bright laugh"
    overlapMs = 100
    pauseAfterMs = 100

  say Lucas, "[laugh] Hey, look around—it worked, didn't it?":
    lineId = "F07"
    style = "caught off guard, warm genuine laugh into fond grin"
    overlapMs = 140
    pauseAfterMs = 1400

  # Act 2 — Enter Marcel & The Complimentary Dessert
  say Marcel, "Good evening. Compliments of the chef... for the happy couple.":
    lineId = "F08"
    style = "gracious, warm, refined fine-dining hospitality, unhurried"
    pauseAfterMs = 320

  say Lucas, "Oh, wow—thank you so much, you really didn't have to.":
    lineId = "F09"
    style = "pleasantly caught off guard, polite slightly flustered warmth"
    pauseAfterMs = 180

  say Marcel, "Of course, sir. Our host mentioned the celebration—may I ask how many years tonight?":
    lineId = "F10"
    style = "warm genuine delight, polite unhurried charm"
    pauseAfterMs = 2600

  # Act 3 — The Awkward Pause & Claire's Double-Down
  say Claire, "Three... wonderful years.":
    lineId = "F11"
    style = "completely poised deadpan warmth, tiny mischievous sparkle"
    pauseAfterMs = 420

  say Lucas, "[chuckle] Best three years of my life.":
    lineId = "F12"
    style = "barely holding a straight face, quick dry deadpan backup"
    pauseAfterMs = 240

  say Claire, "Though honestly... [chuckle] it still feels like we just met last week.":
    lineId = "F13"
    style = "sweet innocent poise with a wicked barely suppressed giggle"
    pauseAfterMs = 280

  say Marcel, "Ah, that is the secret. Enjoy your evening.":
    lineId = "F14"
    style = "genuinely touched, warm fond smile, gracious farewell"
    pauseAfterMs = 2400

  # Act 4 — The Release, Genuine Overlapping Laughter & Real Crystal Clink
  say Lucas, "[laugh] Three wonderful years? You didn't even blink!":
    lineId = "F15"
    style = "bursting into genuine warm amazed laughter once the waiter leaves"
    pauseAfterMs = 100

  say Claire, "[laugh] Well, I wasn't going to give back free chocolate tart!":
    lineId = "F16"
    style = "bright infectious laughing reply, delighted"
    overlapMs = 140
    pauseAfterMs = 260

  say Lucas, "[chuckle] Fair point. Happy anniversary, Claire.":
    lineId = "F17"
    style = "softening into genuine romantic warmth, fond soft chuckle"
    pauseAfterMs = 220

  say Claire, "[chuckle] Best table in the room.":
    lineId = "F18"
    style = "soft fond glowing chuckle, intimate and warm"
    pauseAfterMs = 2400

when isMainModule:
  let outPath =
    if paramCount() >= 1: paramStr(1)
    else: "build/dinner_date/full_manifest.json"
  createDir(parentDir(outPath))
  writeFile(outPath, fullDinnerDate.toManifestJson())
  echo "Compiled Nim Voice Director manifest -> ", outPath,
       " (", fullDinnerDate.actors.len, " actors, ", fullDinnerDate.beats.len, " beats)"
