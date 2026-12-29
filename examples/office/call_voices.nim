## An alternate reading of the window beat. Keep the café casting.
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
  pan = -0.36
  proximity = 0.88
  seed = 307

castVoice Vale:
  id = "VALE"
  age = 61
  gender = "male"
  register = vrBaritone
  timbre = "intimate, dry, measured low baritone"
  backend = tbGeminiTts
  customSpeaker = "en-us-bodi"
  anchorText = "Intimate measured low baritone."
  pan = 0.36
  proximity = 0.88
  seed = 109

dialogueScene atTheGate:
  space = asBrickStudy
  say Vale, "What is it?":
    lineId = "G01"
    style = "quietly distracted, just answered the phone, familiar, conversational"
    pauseAfterMs = 290
  say Corin, "There's a car coming up the drive. [short] No plates.":
    lineId = "G02"
    style = "keeping your voice down to avoid being overheard, understate the concern"
    pauseAfterMs = 540
  say Vale, "Yeah, I see it.":
    lineId = "G03"
    style = "low and close, still watching the car, slight intake of breath"
    pauseAfterMs = 420
  say Corin, "Should I send them away?":
    lineId = "G04"
    style = "a discreet question, quiet, protective, apprehensive"
    pauseAfterMs = 950
  say Vale, "No. [long] Send them up.":
    lineId = "G05"
    style = "softly decisive, a beat of resignation before giving the order, drop the pitch at the end"
    pauseAfterMs = 720

when isMainModule:
  writeFile(paramStr(1),atTheGate.toManifestJson())
